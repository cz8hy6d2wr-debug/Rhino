import Dispatch
import Foundation
import Combine
import WhoopProtocol
import WhoopStore
import StrandAnalytics

private final class RescoreQueuedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set(_ newValue: Bool) { lock.withLock { value = newValue } }
}

@MainActor
final class IntelligenceEngine: ObservableObject {

    static let minHrSamples = 200

    private let dayCycleCache = DayCycleIntelligenceIntegration.Cache()
    private let repo: Repository
    private let profile: ProfileStore

    private let deviceId: String

    @Published var results: [Computed] = []
    @Published var computing = false
    @Published var note: String?

    private var pendingForcedRescore = false

    private let rescoreQueued = RescoreQueuedFlag()

    private var runningPassStart: UInt64?
    private var runningPassDays = 0

    private var healRearmedThisCycle = false

    private var dayScanCache: [String: (key: String, scan: DayScan)] = [:]

    private var dayScanCacheRead = false
    private var dayScanCacheKept: (config: String, keys: [String: String]) = ("", [:])

    private static let stepsMotionCacheDefaultsKey = "analyzeRecent.stepsMotionCache.v1"

    private static let stepsGravityMarkKey = "analyzeRecent.stepsGravityMark.v1"

    private var stepsMotionCacheLoaded = false

    private var stepsMotionCachePersisted = ""

    private var stepsMotionCache: [String: (key: String, motion: Double)] = [:]

    private var dayScanCacheConfigSig = ""

    nonisolated static func heldUpByWorkouts(_ daily: DailyMetric, workouts: [WorkoutRow],
                                             tzOffsetSeconds: Int, method: StrainScorer.Method) -> DailyMetric {
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: tzOffsetSeconds)
        let own = workouts.filter { row in
            WorkoutSource.classify(row.source) != .detected
                && format.string(from: Date(timeIntervalSince1970: TimeInterval(row.startTs))) == daily.day
        }
        let held = DayStrainScorer.holding(daily.strain, workouts: own.map(\.strain), method: method)
        guard let strain = held, strain != daily.strain else { return daily }
        return DailyMetric(day: daily.day, totalSleepMin: daily.totalSleepMin, efficiency: daily.efficiency,
            deepMin: daily.deepMin, remMin: daily.remMin, lightMin: daily.lightMin,
            disturbances: daily.disturbances, restingHr: daily.restingHr, avgHrv: daily.avgHrv,
            recovery: daily.recovery, strain: strain, exerciseCount: daily.exerciseCount,
            spo2Pct: daily.spo2Pct, skinTempDevC: daily.skinTempDevC, respRateBpm: daily.respRateBpm,
            steps: daily.steps, activeKcalEst: daily.activeKcalEst, spo2Red: daily.spo2Red,
            spo2Ir: daily.spo2Ir, avgSdnn: daily.avgSdnn,
            skinTempC: daily.skinTempC, sleepHrOnly: daily.sleepHrOnly)
    }

    nonisolated static let dayCacheConfigFields: [String] = [
        "hrvBaseline", "rhrBaseline", "age", "sex", "stepTicksPerStep", "weightKg", "heightCm", "maxHROverride",
        "tzOffset", "sleepNeedHours", "sleepConsistency", "habitualMidsleep",
        "experimentalSleepV2", "motionAwareWake", "deepHrvWindow", "spo2CandidateDisplay",
        "effortMethod", "dayCycleMode", "dailyStrainRecipe", "dismissedWorkouts",
    ]

    nonisolated static func changedConfigField(previous: String, current: String) -> String {
        if previous.isEmpty { return "first" }
        let a = previous.split(separator: "|", omittingEmptySubsequences: false)
        let b = current.split(separator: "|", omittingEmptySubsequences: false)
        guard a.count == b.count, b.count == dayCacheConfigFields.count else { return "unknown" }
        let moved = b.indices.filter { a[$0] != b[$0] }.map { dayCacheConfigFields[$0] }
        return moved.isEmpty ? "none" : moved.joined(separator: "+")
    }

    static func sleepStagesLogToken(deep: Double?, rem: Double?, light: Double?) -> String {
        guard let deep, let rem, let light else { return "nil" }
        return "\(Int(deep.rounded()))+\(Int(rem.rounded()))+\(Int(light.rounded()))=\(Int((deep + rem + light).rounded()))"
    }

    enum DaySource: Equatable {

        case computed

        case whoopImport

        case appleHealth

        var badge: String {
            switch self {
            case .computed:    return String(localized: "On-device")
            case .whoopImport: return "Whoop"
            case .appleHealth: return "Apple Health"
            }
        }

        var logToken: String {
            switch self {
            case .computed:    return "computed"
            case .whoopImport: return "imported:whoop"
            case .appleHealth: return "imported:apple"
            }
        }

        static func classify(day: String, importedWhoopDays: Set<String>,
                             appleHealthDays: Set<String>) -> DaySource {
            if importedWhoopDays.contains(day) { return .whoopImport }
            if appleHealthDays.contains(day) { return .appleHealth }
            return .computed
        }
    }

    private struct DayScan: Codable {
        let result: AnalyticsEngine.DayResult
        let rhrLine: String?

        let rhrBinLine: String?

        let respLine: String?

        let readOwner: String
        let hrRows: Int

        let sleepTrace: [String]

        let stepsTrace: [String]

        let hrvTrace: [String]

        let hrvDiag: String?

        let spo2Candidate: Int?

        let hrvOverCounted: Bool?

        let primarySessionRHR: Double?

        let primarySessionRHRCoverage: PrimarySessionRestingHR.Coverage?
    }

    private struct LegacyScoreSnapshot {
        let avgHrv: Double
        let recovery: Double?
        let respRateBpm: Double?
        let avgSdnn: Double?
        let recoverySource: String?
    }

    struct Computed: Identifiable {
        let day: String
        let recovery: Double?
        let strain: Double?
        let sleepMin: Double?
        let hrv: Double?
        let rhr: Int?

        var source: DaySource = .computed

        var confidence: ScoreConfidence = .solid

        var drivers: [ChargeDriver] = []

        var skinTempRel: SkinTempRelative? = nil
        var id: String { day }

        func withLegacyScore(hrv: Double, recovery: Double?) -> Computed {
            Computed(day: day, recovery: recovery, strain: strain, sleepMin: sleepMin, hrv: hrv, rhr: rhr,
                     source: source, confidence: confidence, drivers: drivers, skinTempRel: skinTempRel)
        }
    }

    var diagnosticSink: ((String, TestDomain?) -> Void)?

    init(repo: Repository, profile: ProfileStore, deviceId: String) {
        self.repo = repo; self.profile = profile; self.deviceId = deviceId
    }

    nonisolated static func vitalityInputs(days: [DailyMetric], age: Int, sex: String,
                                           vo2max: Double?,
                                           sleepSessions: [(start: Int, end: Int)] = []) -> VitalityEngine.Inputs {
        let nights = days.compactMap { $0.totalSleepMin }.map { $0 / 60.0 }.filter { $0 > 0 }
        let hrvs = days.compactMap { $0.avgHrv }
        let rhrs = days.compactMap { $0.restingHr }.map(Double.init)
        let steps = days.compactMap { $0.steps }.map(Double.init)
        func mean(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        return VitalityEngine.Inputs(
            chronoAge: Double(age),
            restingHR: rhrs.isEmpty ? nil : medianOf(rhrs),
            restingHRNorm: VitalityEngine.restingHRNorm(forAge: Double(age), sex: sex),
            vo2max: vo2max,
            expectedVO2max: vo2max.map { _ in VitalityEngine.vo2maxNorm(forAge: Double(age), sex: sex) },
            sleepHours: mean(nights),

            sleepConsistency: SleepRegularity.observedConsistency(sessions: sleepSessions)
                ?? VitalityEngine.sleepConsistency(nightlyHours: nights),
            rmssd: hrvs.isEmpty ? nil : medianOf(hrvs),
            rmssdNorm: VitalityEngine.rmssdNorm(forAge: Double(age)),
            steps: mean(steps),
            nightsObserved: nights.count)
    }

    nonisolated static func medianOf(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted(); let n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    nonisolated static func respRateLogLine(day: String,
                                            respRateBpm: Double?,
                                            beatAccurate: Double? = nil,
                                            rrIntegrity: String? = nil) -> String {
        let base = "resp day=\(day) rpm=\(respRateBpm.map { String(format: "%.1f", $0) } ?? "nil")"
        guard respRateBpm == nil, let beatAccurate else { return base }

        let acc = beatAccurate.isNaN ? "NaN" : String(format: "%.2f", beatAccurate)
        let gate = String(format: "%.2f", HRVAnalyzer.beatAccuracyMinFraction)
        let integrity = rrIntegrity ?? "unknown"
        if beatAccurate < HRVAnalyzer.beatAccuracyMinFraction {
            return "\(base) beatAccurate=\(acc)<\(gate) rrIntegrity=\(integrity) — RSA gate refused the R-R"
        }
        return "\(base) beatAccurate=\(acc)>=\(gate) rrIntegrity=\(integrity) — gate passed, cause is elsewhere"
    }

    nonisolated static func rhrFloorMeanLogLine(day: String, floor: Int, inBedBpms: [Int]) -> String {
        let meanLog: String = inBedBpms.isEmpty ? "nil"
            : String(Int((Double(inBedBpms.reduce(0, +)) / Double(inBedBpms.count)).rounded()))
        return "rhr day=\(day) floor=\(floor) nightMean=\(meanLog) inBedSamples=\(inBedBpms.count) "
            + "(floor = lowest-sustained = NOOP RHR; mean = sleeping-HR-app number)"
    }

    nonisolated static func sleepReadWindowEnd(dayStart: Int, nowLocalMidnight: Int, now: Int) -> Int {
        let nextMidnight = dayStart + 86_400
        return dayStart < nowLocalMidnight ? nextMidnight : min(nextMidnight, now)
    }

    nonisolated static func longestProvidedForDiag(_ sessions: [SleepSession]) -> SleepSession? {
        return sessions.max(by: { ($0.end - $0.start, $0.end) < ($1.end - $1.start, $1.end) })
    }

    nonisolated static func mergedDayDiag(_ hrvDiag: String?, _ extra: [String]) -> String? {
        var parts: [String] = []
        if let hrvDiag, !hrvDiag.isEmpty { parts.append(hrvDiag) }
        parts.append(contentsOf: extra)
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    nonisolated static func sleepDetectNoNightLogLine(day: String, hrCount: Int, rrCount: Int,
                                                      respCount: Int, gravCount: Int, stepCount: Int,
                                                      providedCount: Int, providedEndingOnDay: Int,
                                                      providedLongestMin: Int?,
                                                      providedLongestEndDay: String?,
                                                      windowHours: Int,
                                                      skinCount: Int) -> String {

        let reason: String
        if gravCount > 0 {
            reason = "staged-none"
        } else {
            reason = providedCount > 0 ? "no-motion-provided-unused" : "no-motion"
        }

        var atCap: [String] = []

        if gravCount >= StreamReadCap.gravity { atCap.append("grav") }
        if skinCount >= StreamReadCap.skin { atCap.append("skin") }
        let capNote = atCap.isEmpty ? "" : " atCap=" + atCap.joined(separator: ",")

        let providedNote: String
        if providedCount > 0 {
            providedNote = " providedHere=\(providedEndingOnDay)"
                + " providedLongest=\(providedLongestMin.map(String.init) ?? "nil")"
                + " providedLongestEnd=\(providedLongestEndDay ?? "nil")"
        } else {
            providedNote = ""
        }
        return "sleep-detect day=\(day) NO-NIGHT hr=\(hrCount) rr=\(rrCount) resp=\(respCount) "
            + "grav=\(gravCount) skin=\(skinCount) steps=\(stepCount) provided=\(providedCount)"
            + providedNote + " "
            + "window=\(windowHours)h reason=\(reason)" + capNote
    }

    nonisolated static func sleepDivergenceLogLine(day: String, totalSleepMin: Int, editFold: Int) -> String {
        return "sleep divergence day=\(day) totalSleepMin=\(totalSleepMin) matched=0 editFold=\(editFold)"
    }

    nonisolated static func healDeviceIds(computedId: String, registeredIds: [String]) -> [String] {
        Set([computedId] + registeredIds).sorted()
    }

    static func saturdayKey(onOrBefore dayStr: String) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        let fmt = DateFormatter(); fmt.calendar = cal; fmt.timeZone = cal.timeZone
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd"
        guard let d = fmt.date(from: dayStr) else { return dayStr }
        let back = cal.component(.weekday, from: d) % 7
        let sat = cal.date(byAdding: .day, value: -back, to: d) ?? d
        return fmt.string(from: sat)
    }

    static func fitnessAgeRows(
        gateDays: [DailyMetric], age: Int, sex: String, waistCm: Double, heightCm: Double, weightKg: Double,
        computedId: String, satKey: String,
    ) -> [MetricPoint] {
        let rhrs = gateDays.compactMap { $0.restingHr }.map(Double.init)
        let strains = gateDays.compactMap { $0.strain }.filter { $0 >= 30 }
        let meanStrain = strains.isEmpty ? 0 : strains.reduce(0, +) / Double(strains.count)
        let waist: Double? = waistCm > 0 ? waistCm : nil
        let ready = FitnessAgeEngine.assessReadiness(
            hasAge: age > 0, hasSex: !sex.isEmpty,
            rhrDays: rhrs.count, activityDays: gateDays.compactMap { $0.strain }.count,
            hasHeightWeight: heightCm > 0 && weightKg > 0, hasWaist: waist != nil)
        guard ready.canCompute,
              let res = FitnessAgeEngine.compute(
                age: Double(age), sex: sex,
                restingHR: medianOf(rhrs),
                paIndex: FitnessAgeEngine.physicalActivityIndexFromStrain(
                    activeDaysPerWeek: strains.count, meanActiveStrain: meanStrain),
                waistCm: waist) else { return [] }
        var rows = [MetricPoint(day: satKey, key: "fitness_age", value: res.fitnessAge)]

        let vo2 = res.vo2max
            ?? Calories.vo2maxFor(hrmax: StrainScorer.estimateHRmax([], age: Double(age)).0, restingHR: medianOf(rhrs))
        if let v = vo2 { rows.append(MetricPoint(day: satKey, key: "vo2max_est", value: v)) }
        return rows
    }

    static func vo2MaxProvenance(
        points: [MetricPoint], waistCm: Double
    ) -> [ScoreInputProvenanceRow] {
        guard let point = points.first(where: { $0.key == "vo2max_est" }) else { return [] }
        return [ScoreInputProvenanceRow(
            day: point.day,
            key: point.key,
            sourceId: Vo2MaxEstimator.forWaistCm(waistCm).rawValue
        )]
    }

    nonisolated static func stressProxyRows(days: [DailyMetric]) -> [MetricPoint] {
        var rows: [MetricPoint] = []
        for (idx, today) in days.enumerated() {
            let baseline = idx > 0 ? Array(days[0..<idx].suffix(30)) : []
            let rhrBase = baseline.compactMap { $0.restingHr }.map(Double.init)
            let hrvBase = baseline.compactMap { $0.avgHrv }
            let meanRHR = StressMath.mean(rhrBase)
            let sdRHR = StressMath.std(rhrBase, mean: meanRHR)
            let meanHRV = StressMath.mean(hrvBase)
            let sdHRV = StressMath.std(hrvBase, mean: meanHRV)
            let rhrToday = today.restingHr.map(Double.init)
            let hrvToday = today.avgHrv
            guard (rhrToday != nil && meanRHR != nil) || (hrvToday != nil && meanHRV != nil) else { continue }
            let raw = StressMath.rawScore(rhrToday: rhrToday, meanRHR: meanRHR, sdRHR: sdRHR,
                                          hrvToday: hrvToday, meanHRV: meanHRV, sdHRV: sdHRV)
            rows.append(MetricPoint(day: today.day, key: "stress", value: StressMath.squash(raw)))
        }
        return rows
    }

    func recomputeFitnessAgeOnly(maxDays: Int = 21) async -> Bool {
        guard let store = await repo.storeHandle() else { return false }
        let computedId = deviceId + "-noop"
        let now = Int(Date().timeIntervalSince1970)
        let tzOffset = TimeZone.current.secondsFromGMT()
        let nowLocalMidnight = Self.midnightLocal(now, offsetSec: tzOffset)
        let newestDay = AnalyticsEngine.dayString(nowLocalMidnight, offsetSec: tzOffset)
        let oldestDay = AnalyticsEngine.dayString(nowLocalMidnight - (maxDays - 1) * 86_400, offsetSec: tzOffset)
        let gate7 = Array((await repo.dailyMetrics(fromDay: oldestDay, toDay: newestDay))
            .sorted { $0.day < $1.day }.suffix(7))
        let rows = Self.fitnessAgeRows(
            gateDays: gate7, age: profile.age, sex: profile.sex, waistCm: profile.waistCm,
            heightCm: profile.heightCm, weightKg: profile.weightKg, computedId: computedId,
            satKey: Self.saturdayKey(onOrBefore: newestDay))
        if !rows.isEmpty {
            try? await store.persistMetricSeriesWithProvenance(
                points: rows,
                provenance: Self.vo2MaxProvenance(points: rows, waistCm: profile.waistCm),
                deviceId: computedId
            )
        }
        return !rows.isEmpty
    }

    static let effortRescoreFlagKey = "intelligence.effortRescore.v313.done"

    func runEffortRescoreIfNeeded(historyDays: Int = 4000) async {
        await runHistoryRepairIfNeeded(historyDays: historyDays)
    }

    static let sleepWearRescoreFlagKey = "intelligence.sleepWearRescore.v1.done"

    static let chargeBaselineRescoreFlagKey = "intelligence.chargeBaselinePerDay.v1.done"

    static let noFootfallStepsRescoreFlagKey = "intelligence.noFootfallSteps.v1.done"
    private var sleepWearRescoreRunning = false

    static func historyRepairIsPending(effortDone: Bool, sleepWearDone: Bool, chargeBaselineDone: Bool,
                                       noFootfallStepsDone: Bool = true) -> Bool {
        !effortDone || !sleepWearDone || !chargeBaselineDone || !noFootfallStepsDone
    }

    func runSleepWearRescoreIfNeeded(historyDays: Int = 4000) async {
        await runHistoryRepairIfNeeded(historyDays: historyDays)
    }

    private func runHistoryRepairIfNeeded(historyDays: Int) async {
        guard Self.historyRepairIsPending(
                  effortDone: UserDefaults.standard.bool(forKey: Self.effortRescoreFlagKey),
                  sleepWearDone: UserDefaults.standard.bool(forKey: Self.sleepWearRescoreFlagKey),
                  chargeBaselineDone: UserDefaults.standard.bool(forKey: Self.chargeBaselineRescoreFlagKey),
                  noFootfallStepsDone: UserDefaults.standard.bool(forKey: Self.noFootfallStepsRescoreFlagKey)),
              !sleepWearRescoreRunning, !computing, !Task.isCancelled,
              !RescoreBackgroundScheduler.isBackgrounded else { return }

        sleepWearRescoreRunning = true
        defer { sleepWearRescoreRunning = false }
        await analyzeRecent(maxDays: historyDays, triggerLabel: "sleep-wear-history-repair",
                            preserveUnscoredHistory: true) {
            UserDefaults.standard.set(true, forKey: Self.effortRescoreFlagKey)
            UserDefaults.standard.set(true, forKey: Self.sleepWearRescoreFlagKey)
            UserDefaults.standard.set(true, forKey: Self.chargeBaselineRescoreFlagKey)
            UserDefaults.standard.set(true, forKey: Self.noFootfallStepsRescoreFlagKey)
        }
    }

    static let timestampHealFlagKey = "intelligence.timestampHeal.v547.done"

    static let timestampHealPendingKey = "intelligence.timestampHeal.v547.pending"

    static func requestTimestampReheal() {
        UserDefaults.standard.set(true, forKey: timestampHealPendingKey)
    }

    func runTimestampHealIfNeeded(historyDays: Int = 4000) async {

        let pending = UserDefaults.standard.bool(forKey: Self.timestampHealPendingKey)
        guard pending || !UserDefaults.standard.bool(forKey: Self.timestampHealFlagKey) else { return }
        guard let store = await repo.storeHandle() else { return }
        let result: WhoopStore.TimestampHealResult
        do {
            result = try await store.healImplausibleTimestamps()
        } catch {
            NSLog("IntelligenceEngine: timestamp heal (#547) FAILED , \(error); will retry next launch")
            return
        }
        if result.didChange {
            diagnosticSink?("Heal(#547): purged \(result.rawRowsDeleted) raw + \(result.computedRowsDeleted) computed row(s) with implausible (bad-clock) timestamps; rescoring the real days.", nil)

            await analyzeRecent(maxDays: historyDays)

            guard !computing else { return }
        }
        UserDefaults.standard.set(true, forKey: Self.timestampHealFlagKey)

        UserDefaults.standard.set(false, forKey: Self.timestampHealPendingKey)
    }

    nonisolated static let staleSuspendedPassSeconds: TimeInterval = 10 * 60

    nonisolated static func staleSuspendedPass(startedAt: Date, now: Date, forcedPending: Bool) -> Bool {
        forcedPending && now.timeIntervalSince(startedAt) > staleSuspendedPassSeconds
    }

    nonisolated static func frozenPass(elapsed: TimeInterval, cpuSeconds: Double?) -> Bool {
        guard let cpuSeconds, elapsed > staleSuspendedPassSeconds else { return false }
        return cpuSeconds / elapsed < 0.1
    }

    func analyzeRecent(maxDays: Int = 21, force: Bool = true, skipIfUnchanged: Bool = false,
                       triggerLabel: String? = nil, preserveUnscoredHistory: Bool = false,
                       onPersisted: (() -> Void)? = nil) async {

        guard !computing else {
            if force {

                if !pendingForcedRescore, let started = runningPassStart {
                    let heldFor = Int(Double(DispatchTime.now().uptimeNanoseconds &- started) / 1_000_000_000)
                    diagnosticSink?("re-score: queued behind a \(runningPassDays)-day pass running for \(heldFor) s", nil)
                }
                pendingForcedRescore = true
                rescoreQueued.set(true)
            }
            return
        }

        computing = true
        rescoreQueued.set(false)
        runningPassStart = DispatchTime.now().uptimeNanoseconds
        runningPassDays = maxDays
        defer {
            computing = false
            runningPassStart = nil

            Task { @MainActor in
                if await self.repo.autoLogDetectedActivities() > 0 { await self.repo.refresh() }
            }
            if pendingForcedRescore {
                pendingForcedRescore = false

                let followUpDays = preserveUnscoredHistory ? 21 : maxDays
                Task {
                    await self.analyzeRecent(maxDays: followUpDays, force: true)
                }
            }
        }
        guard let store = await repo.storeHandle() else { note = String(localized: "No on-device store yet."); return }
        guard let hrvCfg = Baselines.metricCfg["hrv"],
              let rhrCfg = Baselines.metricCfg["resting_hr"],
              Baselines.metricCfg["resp"] != nil,
              Baselines.metricCfg["skin_temp"] != nil else { return }

        let rawAnalysisFingerprint = (try? await store.analysisFingerprint()) ?? ""

        let effortMethodGlobal = PuffinExperiment.effortMethod
        let dismissedWorkoutWindows = repo.dismissedWorkoutWindows

        let stepExclusionSpans = WorkoutCatalog.stepExclusionSpans(await repo.workoutRows(days: maxDays + 2))
        let dailyStrainIdentity = DayStrainScorer.cacheIdentity(method: effortMethodGlobal)
        let wmKey = Self.analysisWatermark(rawFingerprint: rawAnalysisFingerprint,
                                          dailyStrainIdentity: dailyStrainIdentity)

        let storedWatermark = UserDefaults.standard.string(forKey: Self.analyzeWatermarkKey)
        if !force, !wmKey.isEmpty, storedWatermark == wmKey {
            return
        }

        if force, skipIfUnchanged, !wmKey.isEmpty, storedWatermark == wmKey {

            let skipped = triggerLabel ?? "post-offload"
            diagnosticSink?("re-score: trigger=\(skipped) newData=no — skipped (nothing changed since last run)", nil)
            return
        }

        let trigger = triggerLabel ?? (!force ? "idle" : (skipIfUnchanged ? "post-offload" : "forced"))
        let hadNew = Self.rawAnalysisInputsChanged(rawFingerprint: rawAnalysisFingerprint,
                                                   storedWatermark: storedWatermark)
        let scoringChanged = !wmKey.isEmpty && storedWatermark != wmKey && !hadNew
        diagnosticSink?("re-score: trigger=\(trigger) "
                        + "newData=\(hadNew ? "yes" : "no")"
                        + (scoringChanged ? " scoringChanged=yes" : (hadNew ? "" : " (nothing changed since last run)")), nil)

        let reScoreStart = DispatchTime.now().uptimeNanoseconds

        let reScoreWallStart = Date()
        let reScoreStartedBackgrounded = RescoreBackgroundScheduler.isBackgrounded
        let reScoreCPUStart = RescoreBackgroundScheduler.processCPUSeconds()
        let reScoreExpiriesAtStart = RescoreBackgroundScheduler.assertionExpiries

        let owedToken = RescoreBackgroundScheduler.markRescoreOwed(passStarting: true)
        let up = UserProfile(weightKg: profile.weightKg, heightCm: profile.heightCm,
                             age: Double(profile.age), sex: profile.sex,
                             stepTicksPerStep: profile.stepTicksPerStep)

        let maxHR = profile.hrMaxOverride > 0 ? Double(profile.hrMaxOverride) : nil
        let now = Int(Date().timeIntervalSince1970)

        let tzOffset = TimeZone.current.secondsFromGMT()

        let hist = ((try? await store.dailyMetrics(deviceId: deviceId, from: "0000-01-01", to: "9999-12-31")) ?? [])
            .sorted { $0.day < $1.day }

        let hrvBase1 = Baselines.foldHistory(hist.map { $0.avgHrv }, dayKeys: hist.map { $0.day }, cfg: hrvCfg)
        let rhrBase1 = Baselines.foldHistory(hist.map { $0.restingHr.map(Double.init) }, dayKeys: hist.map { $0.day },
                                             cfg: rhrCfg, baselineEpoch: Baselines.recoveryBaselineEpoch())
        let baselines1 = AnalyticsEngine.ProfileBaselines(hrv: hrvBase1, restingHR: rhrBase1)

        var scoredNights: [(daily: DailyMetric, strain: Double?, cachedSleep: [CachedSleepSession],
                            workouts: [ExerciseSession], nightlySkin: Double?,
                            sessionMotion: [Int: [Double]],
                            sessionSleepState: [Int: [Int]],
                            hrvDiag: String?,

                            detectionFunnel: WorkoutDetector.DetectionFunnel?)] = []

        var nightlyHrvByDay: [String: Double?] = [:]
        var nightlyRhrByDay: [String: Double?] = [:]

        var nightlyRespByDay: [String: Double?] = [:]
        var nightlySkinByDay: [String: Double?] = [:]

        var strapWornByDay: [String: Double] = [:]

        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)

        let regDevices: [PairedDevice]
        do {
            regDevices = try registry.all()
        } catch {
            regDevices = []
            diagnosticSink?(AnalyticsEngine.registryUnavailableLine(importedDeviceId: deviceId), nil)
        }
        let regActiveId = (try? registry.activeDeviceId()) ?? deviceId

        let nowLocalMidnight = Self.midnightLocal(now, offsetSec: tzOffset)

        let (habitualMidsleepSec, nightlyHours, habitualSessions, needNights) = await Self.computeHabitualSleep(
            store: store, importedId: deviceId, computedId: deviceId + "-noop",
            windowStart: nowLocalMidnight - maxDays * 86_400 - StreamReadCap.lookbackSeconds,
            windowEnd: now, finishedBefore: nowLocalMidnight, offsetSec: tzOffset, nightsLookbackDays: 90)

        let sleepConsistency = SleepRegularity.observedConsistency(sessions: habitualSessions)
            ?? VitalityEngine.sleepConsistency(nightlyHours: Array(nightlyHours.suffix(28)))

        let sleepNeedHours = SleepNeedPrefs.userMinutes().map { $0 / 60 }
            ?? AnalyticsEngine.Rest.personalizedNeedHours(nightlyHours: nightlyHours, age: profile.age)
        AnalyticsEngine.Rest.personal = .init(needHours: sleepNeedHours, consistency: sleepConsistency,
                                              nightNeedHoursByDay: AnalyticsEngine.Rest.personal?.nightNeedHoursByDay ?? [:],
                                              nightConsistencyByDay: AnalyticsEngine.Rest.personal?.nightConsistencyByDay ?? [:])

        let computedId = deviceId + "-noop"

        let measuredMaxHR = await Self.measuredMaxHRLevels(repo: repo, store: store, strapId: deviceId,
                                                           computedId: computedId, age: Double(profile.age),
                                                           maxDays: maxDays, now: now, tzOffset: tzOffset)

        let ownerFallbackId = deviceId

        let sleepTraceActive = TestCentre.active(.sleep)

        let hrvTraceActive = TestCentre.active(.hrv)

        let deepHrvWindow = UserDefaults.standard.string(forKey: UnitPrefs.hrvWindowKey) == HrvWindow.deep.rawValue

        let stepsTraceActive = TestCentre.active(.steps)

        let spo2CandidateDisplayOn = PuffinExperiment.spo2CandidateDisplayEnabled
        let dayCycleMode = DayCycleMode.persisted(UserDefaults.standard.string(forKey: DayCycleMode.storageKey))

        _ = StoreProbeRecorder.take()

        let useSleepStagerV2Global = PuffinExperiment.experimentalSleepV2Enabled
        let useMotionAwareWakeGlobal = PuffinExperiment.motionAwareWakeEnabled

        let dayCacheEligible = true

        let dayCacheConfigSig = ["rhino-1",
            String(describing: baselines1.hrv),
            String(describing: baselines1.restingHR),
            String(up.age.bitPattern), up.sex, String(up.stepTicksPerStep.bitPattern),

            String(up.weightKg.bitPattern), String(up.heightCm.bitPattern),
            (maxHR.map { String($0.bitPattern) } ?? "nil") + "|" + (measuredMaxHR.values.max { $0.confirmedOn < $1.confirmedOn }?.stored ?? ""),
            "\(tzOffset)",
            String(sleepNeedHours.bitPattern),
            sleepConsistency.map { String($0.bitPattern) } ?? "nil",
            habitualMidsleepSec.map { "\($0)" } ?? "nil",
            "\(useSleepStagerV2Global)", "\(useMotionAwareWakeGlobal)", "\(deepHrvWindow)",
            "\(spo2CandidateDisplayOn)",

            "\(effortMethodGlobal)",
            dayCycleMode.rawValue,
            dailyStrainIdentity,
            "\(dismissedWorkoutWindows.map { "\($0.start):\($0.end)" })",
        ].joined(separator: "|")

        if !dayScanCacheRead {
            dayScanCacheRead = true
            if dayScanCache.isEmpty,
               let kept = await Task.detached(priority: .userInitiated, operation: {
                   KeptScans.load("days", as: DayScan.self)
               }).value, dayScanCache.isEmpty {
                dayScanCache = kept.days.mapValues { (key: $0.key, scan: $0.scan) }
                dayScanCacheConfigSig = kept.config
                dayScanCacheKept = (kept.config, kept.days.mapValues(\.key))
            }
        }
        var dayCacheConfigDropped = false
        var dayCacheConfigMoved = ""
        if dayCacheConfigSig != dayScanCacheConfigSig {
            dayCacheConfigMoved = Self.changedConfigField(previous: dayScanCacheConfigSig,
                                                          current: dayCacheConfigSig)
            dayScanCache.removeAll()
            dayScanCacheConfigSig = dayCacheConfigSig
            dayCacheConfigDropped = true
        }
        let inDayScanCache = dayScanCache

        let queuedFlag = rescoreQueued

        let passPriority: TaskPriority = reScoreStartedBackgrounded ? .utility : .userInitiated
        let loopStart = DispatchTime.now().uptimeNanoseconds
        let (scanned, skippedDayLines, updatedDayScanCache):
            ([DayScan], [String], [String: (key: String, scan: DayScan)]) = await Task.detached(priority: passPriority) {
            var out: [DayScan] = []

            var skippedDayLines: [String] = []

            var skippedSleepDays: [(day: String, hrSamples: Int)] = []

            let skinAnchorScanFrom = nowLocalMidnight - (maxDays - 1) * 86_400 - StreamReadCap.lookbackSeconds
            let skinAnchorScanTo = nowLocalMidnight + 18 * 3_600
            var skinAnchorByOwner: [String: Double] = [:]
            var skinAnchorResolvedOwners = Set<String>()

            var dayScanCacheLocal = inDayScanCache
            var dayCacheReused = 0

            var dayCacheMissBy: [String: Int] = [:]

            if dayCacheConfigDropped { dayCacheMissBy["configDropped(\(dayCacheConfigMoved))"] = 1 }

            var dayPrepSeconds = 0.0
            var dayScoreSeconds = 0.0

            var dayCacheCacheable = 0

            let hrWindow = SlidingStreamWindow<HRSample>(tsOf: { $0.ts }, limit: StreamReadCap.hr) { o, f, t in
                try? await store.hrSamples(deviceId: o, from: f, to: t, limit: StreamReadCap.hr)
            }
            let activeWhoop5RR = (try? await store.isWhoop5RRSource(deviceId: regActiveId)) ?? true
            let rrWindow = SlidingStreamWindow<RRInterval>(tsOf: { $0.ts }, limit: StreamReadCap.rr) { o, f, t in
                try? await store.rrIntervals(deviceId: o, from: f, to: t, limit: StreamReadCap.rr,
                                            unlabelledAliasOfWhoop5: activeWhoop5RR && o == Repository.whoopSource)
            }
            var paceMark = DispatchTime.now().uptimeNanoseconds
            for offset in 0..<maxDays {

                let elapsed = Date().timeIntervalSince(reScoreWallStart)
                let cpu = RescoreBackgroundScheduler.processCPUSeconds().flatMap { end in reScoreCPUStart.map { end - $0 } }
                if !preserveUnscoredHistory, maxDays <= 21,
                   reScoreStartedBackgrounded || IntelligenceEngine.frozenPass(elapsed: elapsed, cpuSeconds: cpu),
                   IntelligenceEngine.staleSuspendedPass(startedAt: reScoreWallStart, now: Date(),
                                                         forcedPending: queuedFlag.isSet) { break }
                if offset > 0 { await RescoreBackgroundScheduler.paceIfBackgrounded(since: &paceMark) }

                let (dayStart, dayTzOffset) = Self.localDay(daysBefore: offset, nowLocalMidnight: nowLocalMidnight,
                                                            nowOffset: tzOffset)
                let day = AnalyticsEngine.dayString(dayStart, offsetSec: dayTzOffset)

                let from = dayStart - StreamReadCap.lookbackSeconds

                let to = Self.sleepReadWindowEnd(dayStart: dayStart,
                                                 nowLocalMidnight: nowLocalMidnight,
                                                 now: now)

                let owner = await Self.resolveDayOwner(day: day, from: from, to: to, store: store,
                                                       devices: regDevices, activeId: regActiveId,
                                                       registry: registry, fallbackDeviceId: ownerFallbackId)

                var dayCacheKey: String? = nil
                if dayCacheEligible,
                   let ownerFamily = DeviceFamily.forRegistryDevice(
                        model: regDevices.first(where: { $0.id == owner })?.model,
                        brand: regDevices.first(where: { $0.id == owner })?.brand) {

                    if ownerFamily == .whoop4, !skinAnchorResolvedOwners.contains(owner) {
                        let windowSkin = (try? await store.skinTempSamples(deviceId: owner,
                                                                           from: skinAnchorScanFrom,
                                                                           to: skinAnchorScanTo,
                                                                           limit: StreamReadCap.skin)) ?? []
                        if let anchor = Whoop4SkinTemp.deviceAnchorRaw(windowSkin.map { $0.raw }) {
                            skinAnchorByOwner[owner] = anchor
                        }
                        skinAnchorResolvedOwners.insert(owner)
                    }
                    if let fp = try? await store.hrFingerprint(deviceId: owner, from: from, to: to),
                       let streamFp = try? await store.dayStreamFingerprint(deviceId: owner, from: from, to: to) {
                        let key = AnalyzeRecentDayCache.cacheKey(
                            owner: owner, hrCount: fp.count, hrMaxTs: fp.maxTs,
                            skinAnchorRaw: skinAnchorByOwner[owner],

                            streams: streamFp + "|rrAlias5=\(activeWhoop5RR && owner == Repository.whoopSource)"
                                + "|noFootfall=\(Self.daySpans(stepExclusionSpans, dayStart: dayStart).map { "\($0.lowerBound)-\($0.upperBound)" })",

                            hrvWindowDetail: hrvTraceActive && dayStart == nowLocalMidnight)
                        dayCacheKey = key
                        if dayScanCacheLocal[day] == nil {

                            dayCacheMissBy["absent", default: 0] += 1
                        }
                        if let cached = dayScanCacheLocal[day] {
                            if cached.key == key {
                                out.append(cached.scan)
                                dayCacheReused += 1
                                continue
                            }
                            let why = AnalyzeRecentDayCache.missReason(cachedKey: cached.key, freshKey: key)
                            dayCacheMissBy[why, default: 0] += 1
                        }
                    }
                }

                let tPrep0 = Date()
                let hr = await hrWindow.rows(owner: owner, from: from, to: to)
                guard hr.count >= IntelligenceEngine.minHrSamples else {

                    dayPrepSeconds += Date().timeIntervalSince(tPrep0)
                    skippedSleepDays.append((day: day, hrSamples: hr.count))
                    continue
                }
                let strictWhoop5RR = (try? await store.isWhoop5RRSource(deviceId: owner,
                    unlabelledAliasOfWhoop5: activeWhoop5RR && owner == Repository.whoopSource)) ?? true
                let rr = await rrWindow.rows(owner: owner, from: from, to: to, allowReuse: !strictWhoop5RR)

                let respRows = (try? await store.respSamples(deviceId: owner, from: from, to: to,
                                                             limit: 200_000)) ?? []
                let resp = OuraRespScale.forScoring(respRows, deviceId: owner)
                let vendorResp = OuraRespScale.forVendorRate(respRows, deviceId: owner)
                let grav = (try? await store.gravitySamples(deviceId: owner, from: from, to: to,
                                                            limit: StreamReadCap.gravity)) ?? []
                let steps = (try? await store.stepSamples(deviceId: owner, from: from, to: to, limit: 200_000)) ?? []
                let skin = (try? await store.skinTempSamples(deviceId: owner, from: from, to: to, limit: StreamReadCap.skin)) ?? []

                let spo2 = (try? await store.spo2Samples(deviceId: owner, from: from, to: to, limit: 200_000)) ?? []

                let skinFamily = Self.skinTempFamily(forOwner: owner, devices: regDevices)

                let skinWornToleranceSec = Self.skinTempWornToleranceSec(forOwner: owner, devices: regDevices)

                let skinAnchorRaw: Double?
                if skinFamily == .whoop4 {
                    if !skinAnchorResolvedOwners.contains(owner) {
                        let windowSkin = (try? await store.skinTempSamples(deviceId: owner,
                                                                           from: skinAnchorScanFrom,
                                                                           to: skinAnchorScanTo,
                                                                           limit: StreamReadCap.skin)) ?? []
                        if let anchor = Whoop4SkinTemp.deviceAnchorRaw(windowSkin.map { $0.raw }) {
                            skinAnchorByOwner[owner] = anchor
                        }
                        skinAnchorResolvedOwners.insert(owner)
                    }
                    skinAnchorRaw = skinAnchorByOwner[owner]
                } else {
                    skinAnchorRaw = nil
                }

                let wristEvents = (try? await store.events(deviceId: owner, from: from, to: to, limit: 50_000)) ?? []
                let wristOff = AnalyticsEngine.offWristIntervals(events: wristEvents, windowEnd: to, hr: hr)

                let dayMid = Self.midnightLocal(dayStart, offsetSec: dayTzOffset)
                let dayEnd = dayMid + 86_400 - 1
                let dayHrEndTimestamp = Double(min(dayEnd + 1, now))

                let dayHr: [HRSample]
                if let slice = AnalyticsEngine.daySliceFromNight(hr, nightLo: from, nightHi: to,
                                                                 dayLo: dayMid, dayHi: dayEnd, ts: { $0.ts }) {
                    dayHr = slice
                } else {
                    dayHr = (try? await store.hrSamples(deviceId: owner, from: dayMid, to: dayEnd, limit: 200_000)) ?? []
                }
                let daySteps: [StepSample]
                if let slice = AnalyticsEngine.daySliceFromNight(steps, nightLo: from, nightHi: to,
                                                                 dayLo: dayMid, dayHi: dayEnd, ts: { $0.ts }) {
                    daySteps = slice
                } else {
                    daySteps = (try? await store.stepSamples(deviceId: owner, from: dayMid, to: dayEnd, limit: 200_000)) ?? []
                }

                let dayGrav: [GravitySample]
                if let slice = AnalyticsEngine.daySliceFromNight(grav, nightLo: from, nightHi: to,
                                                                 dayLo: dayMid, dayHi: dayEnd, ts: { $0.ts }) {
                    dayGrav = slice
                } else {
                    dayGrav = (try? await store.gravitySamples(deviceId: owner, from: dayMid, to: dayEnd, limit: 200_000)) ?? []
                }

                var bandSleepState = (try? await store.sleepStateSamples(deviceId: owner, from: from, to: to))?
                    .map { (ts: $0.ts, state: $0.state) } ?? []
                if bandSleepState.isEmpty {
                    bandSleepState = await Self.bandSleepStateSamples(computedId: computedId,
                                                                     from: from, to: to, store: store)
                }

                let alarmRings = await AlarmRings.heard(store: store, deviceId: owner, from: from, to: to)

                let useSleepStagerV2 = PuffinExperiment.experimentalSleepV2Enabled

                let useMotionAwareWake = PuffinExperiment.motionAwareWakeEnabled

                var sleepTrace: [String] = []
                let traceSink: ((String) -> Void)? = sleepTraceActive ? { sleepTrace.append($0) } : nil

                var hrvTrace: [String] = []
                let hrvTraceSink: ((String) -> Void)? = hrvTraceActive ? { hrvTrace.append($0) } : nil

                let providedSleep: [SleepSession]

                let nightGrav = SleepStager.nightMotionRows(grav, dayStart: dayStart)
                if nightGrav < 2 {
                    let persisted = (try? await store.sleepSessions(deviceId: owner, from: from, to: to,
                                                                    limit: 4000)) ?? []
                    let stored = persisted.compactMap { AnalyticsEngine.sleepSession(fromProvided: $0) }
                    if owner != Repository.whoopSource, !stored.isEmpty {
                        traceSink?(SleepStager.GateTrace.hrOnlyGateLine(
                            day: day, attempted: false, reason: "stored-hypnogram",
                            gravRows: nightGrav, windowGravRows: grav.count, storedNights: stored.count))
                        providedSleep = stored
                    } else if !stored.isEmpty {
                        traceSink?(SleepStager.GateTrace.hrOnlyGateLine(
                            day: day, attempted: false, reason: "stored-sessions-exist",
                            gravRows: nightGrav, windowGravRows: grav.count, storedNights: stored.count))
                        providedSleep = []
                    } else {

                        traceSink?(SleepStager.GateTrace.hrOnlyGateLine(
                            day: day, attempted: true, reason: "no-motion-no-hypnogram",
                            gravRows: nightGrav, windowGravRows: grav.count, storedNights: 0))
                        providedSleep = SleepStager.hrOnlySessions(day: day, hr: hr, rr: rr, resp: resp,
                                                                   traceSink: traceSink)
                    }
                } else {
                    providedSleep = []
                }

                let tScore0 = Date()
                dayPrepSeconds += tScore0.timeIntervalSince(tPrep0)

                var strainDiagLines: [String] = []
                let res = AnalyticsEngine.analyzeDay(day: day,
                                                     strainDiag: { strainDiagLines.append($0) },
                                                     hr: hr, rr: rr, resp: resp,
                                                     vendorResp: vendorResp, gravity: grav,
                                                     steps: steps, dayHr: dayHr,
                                                     dayHrEndTimestamp: dayHrEndTimestamp,
                                                     daySteps: daySteps,
                                                     stepExclusions: Self.daySpans(stepExclusionSpans, dayStart: dayStart),
                                                     dayGravity: dayGrav,
                                                     skinTemp: skin,
                                                     skinTempFamily: skinFamily,
                                                     skinTempAnchorRaw: skinAnchorRaw,
                                                     skinTempWornToleranceSec: skinWornToleranceSec,
                                                     spo2: spo2,
                                                     profile: up, baselines: baselines1, maxHROverride: maxHR ?? measuredMaxHR[day].map { $0.bpm }.flatMap { MaxHeartRate.resolve(override: nil, age: up.age, measured: $0).bpm },
                                                     tzOffsetSeconds: dayTzOffset, wristOff: wristOff,
                                                     sleepNeedHours: sleepNeedHours,
                                                     sleepConsistency: sleepConsistency,
                                                     habitualMidsleepSec: habitualMidsleepSec,
                                                     bandSleepState: bandSleepState,
                                                     alarmRings: alarmRings,

                                                     useSleepStagerV2: useSleepStagerV2,

                                                     useMotionAwareWake: useMotionAwareWake,

                                                     mixNightTimes: true,
                                                     phoneUse: PhoneUse.intervals(from: from, to: to),

                                                     providedSleep: providedSleep,
                                                     traceSink: traceSink,
                                                     hrvTraceSink: hrvTraceSink,

                                                     hrvWindowDetail: dayStart == nowLocalMidnight,
                                                     deepHrvWindow: deepHrvWindow,
                                                     effortMethod: effortMethodGlobal)
                dayScoreSeconds += Date().timeIntervalSince(tScore0)

                let sleepRrRows = AnalyticsEngine.hrvDiagnosticRows(
                    rr, mainNight: res.mainNightBlocks,
                    fallback: res.cachedSleep.map { SleepStageTotals.NightBlock(start: $0.startTs, end: $0.endTs) })
                let sleepRr = sleepRrRows.map { Double($0.rrMs) }
                let hrvDiag: String?
                let hrvOverCounted: Bool?

                var respGateAcc: Double?
                var respGateIntegrity: String?
                if sleepRr.isEmpty {
                    hrvOverCounted = nil

                    if res.cachedSleep.isEmpty {

                        let windowHours = (to - from) / 3_600

                        let longestProvided = Self.longestProvidedForDiag(providedSleep)
                        hrvDiag = Self.sleepDetectNoNightLogLine(
                            day: day, hrCount: hr.count, rrCount: rr.count, respCount: resp.count,
                            gravCount: grav.count, stepCount: steps.count,
                            providedCount: providedSleep.count,
                            providedEndingOnDay: providedSleep.filter {
                                AnalyticsEngine.dayString($0.end, offsetSec: dayTzOffset) == day
                            }.count,
                            providedLongestMin: longestProvided.map { ($0.end - $0.start) / 60 },
                            providedLongestEndDay: longestProvided.map {
                                AnalyticsEngine.dayString($0.end, offsetSec: dayTzOffset)
                            },
                            windowHours: windowHours,
                            skinCount: skin.count)
                    } else {
                        hrvDiag = nil
                    }
                } else {
                    let h = HRVAnalyzer.analyze(rawRR: sleepRr)
                    func ms(_ v: Double?) -> String { v.map { String(format: "%.0f", $0) } ?? "nil" }
                    let rej = h.nInput > 0 ? String(format: "%.0f", 100 * (1 - Double(h.nClean) / Double(h.nInput))) : "0"

                    let ts = sleepRrRows.map { $0.ts }

                    let covVal = HRVAnalyzer.rrCoverage(tsSec: ts, rrMs: sleepRr)
                    let cov = String(format: "%.2f", covVal)

                    let colCovVal = HRVAnalyzer.collapsedCoverage(tsSec: ts, rrMs: sleepRr)
                    let colCov = String(format: "%.2f", colCovVal)
                    let dup = HRVAnalyzer.duplicateBeatCount(tsSec: ts, rrMs: sleepRr)

                    let verdict = HRVAnalyzer.classifyCoverage(coverage: covVal, collapsed: colCovVal)

                    let accVal = HRVAnalyzer.beatAccurateFraction(tsSec: ts, rrMs: sleepRr)
                    respGateAcc = accVal
                    let acc = String(format: "%.2f", accVal)
                    let sdnnField = HRVAnalyzer.beatSpreadIsTrustworthy(verdict)
                        && HRVAnalyzer.beatValuesAreTrustworthy(beatAccurateFraction: accVal)
                        ? "\(ms(h.sdnn))ms" : "withheld"
                    var diagLine = "hrv diag day=\(res.daily.day) rmssd=\(ms(h.rmssd))ms sdnn=\(sdnnField) "
                        + "meanNN=\(ms(h.meanNN))ms rr=\(h.nInput)/\(h.nClean) rejected=\(rej)% coverage=\(cov) collapsedCov=\(colCov) dupBeats=\(dup) "
                        + "beatAccurate=\(acc) "
                        + "rrIntegrity=\(verdict.rawValue)"
                        respGateIntegrity = verdict.rawValue

                    if verdict == .crossSecondOverCount || verdict == .sameSecondOverCount {

                        let rrOrds = sleepRrRows.map { $0.ord }
                        let sample = HRVAnalyzer.densestSecondWindowSample(
                            tsSec: ts, rrMs: sleepRr, srcCodes: sleepRrRows.map { $0.srcChannel?.rawValue },
                            ords: rrOrds)
                        if !sample.isEmpty { diagLine += "\nhrv rrsample day=\(res.daily.day) \(sample)" }

                        let deliveries = HRVAnalyzer.deliveryHistogram(
                            tsSec: ts, rrMs: sleepRr, ords: rrOrds)
                        if !deliveries.isEmpty { diagLine += "\n\(deliveries) day=\(res.daily.day)" }

                        let dupPairs = HRVAnalyzer.duplicatePairRatios(
                            tsSec: ts, rrMs: sleepRr, ords: rrOrds)
                        if !dupPairs.isEmpty { diagLine += "\n\(dupPairs) day=\(res.daily.day)" }

                        let ex = HRVAnalyzer.collapseOverCount(tsSec: ts, rrMs: sleepRr, rrTolMs: 0)
                        let dd = HRVAnalyzer.collapseOverCount(tsSec: ts, rrMs: sleepRr)
                        let hDd = HRVAnalyzer.analyze(rawRR: dd.rrMs)
                        let covEx = HRVAnalyzer.rrCoverage(tsSec: ex.tsSec, rrMs: ex.rrMs)
                        let covDd = HRVAnalyzer.rrCoverage(tsSec: dd.tsSec, rrMs: dd.rrMs)
                        let accDd = HRVAnalyzer.beatAccurateFraction(tsSec: dd.tsSec, rrMs: dd.rrMs)
                        diagLine += "\nhrv dedup day=\(res.daily.day) exactN=\(ex.rrMs.count)/\(sleepRr.count) "
                            + "covExact=\(String(format: "%.2f", covEx)) | ch40N=\(dd.rrMs.count) "
                            + "cov40=\(String(format: "%.2f", covDd)) beatAcc40=\(String(format: "%.2f", accDd)) "
                            + "rmssd40=\(ms(hDd.rmssd))ms sdnn40=\(ms(hDd.sdnn))ms meanNN40=\(ms(hDd.meanNN))ms "
                            + "| collapse candidates only; the DELIVERY histogram above sizes the fix"

                    }
                    hrvDiag = diagLine

                    hrvOverCounted = (verdict == .crossSecondOverCount || verdict == .sameSecondOverCount)
                }

                var stepsTrace: [String] = []

                if stepsTraceActive && !daySteps.isEmpty {
                    stepsTrace = StepsEstimateEngine.rawCounterTrace(
                        daySteps: daySteps, dayKey: day, tzOffsetSeconds: dayTzOffset,
                        ticksPerStep: up.stepTicksPerStep)
                }

                var rhrLine: String?
                var rhrBinLine: String?
                if let floor = res.daily.restingHr {
                    let inBedBpms = hr.filter { s in
                        res.cachedSleep.contains { s.ts >= $0.startTs && s.ts < $0.endTs }
                    }.map { $0.bpm }
                    rhrLine = Self.rhrFloorMeanLogLine(day: res.daily.day, floor: floor, inBedBpms: inBedBpms)

                    rhrBinLine = SleepStager.rhrBinGateLogLine(
                        day: res.daily.day,
                        sessions: res.cachedSleep.map { ($0.startTs, $0.endTs) },
                        hr: hr, shippedFloor: floor)
                }

                let respLine: String? = Self.respRateLogLine(day: res.daily.day,
                                                            respRateBpm: res.daily.respRateBpm,
                                                            beatAccurate: respGateAcc,
                                                            rrIntegrity: respGateIntegrity)

                var spo2CandidateMean: Int? = nil
                if spo2CandidateDisplayOn {

                    let ownerIsOura = DeviceBrandCatalog.isOura(owner)
                    if ownerIsOura {
                        if let cand = AnalyticsEngine.nightlySpo2CeilingMean(res.sleepSessions, spo2: spo2) {
                            spo2CandidateMean = cand.mean
                        }
                    } else {
                        let auxSamples = (try? await store.v18AuxSamples(
                            deviceId: owner, from: from, to: to, limit: 200_000)) ?? []
                        if !auxSamples.isEmpty {
                            if let cand = AnalyticsEngine.nightlySpo2CandidateMean(res.sleepSessions, aux: auxSamples) {
                                spo2CandidateMean = cand.mean
                            }
                        }
                    }
                }

                let (primarySessionRHR, primarySessionRHRCoverage) =
                    AnalyticsEngine.primarySessionRestingHRWithCoverage(sessions: res.sleepSessions, hr: hr)
                let scan = DayScan(result: res, rhrLine: rhrLine, rhrBinLine: rhrBinLine,
                                   respLine: respLine,
                                   readOwner: owner, hrRows: hr.count,
                                   sleepTrace: sleepTrace, stepsTrace: stepsTrace, hrvTrace: hrvTrace,
                                   hrvDiag: Self.mergedDayDiag(hrvDiag, strainDiagLines),
                                   spo2Candidate: spo2CandidateMean,
                                   hrvOverCounted: hrvOverCounted,
                                   primarySessionRHR: primarySessionRHR,
                                   primarySessionRHRCoverage: primarySessionRHRCoverage)

                if let key = dayCacheKey {
                    dayScanCacheLocal[day] = (key: key, scan: scan)
                    dayCacheCacheable += 1
                }
                out.append(scan)
            }

            let dayCacheWindow = Set((0..<maxDays).map {
                AnalyticsEngine.dayString(nowLocalMidnight - $0 * 86_400, offsetSec: tzOffset) })
            dayScanCacheLocal = dayScanCacheLocal.filter { dayCacheWindow.contains($0.key) }
            if let line = skippedSleepDaysLine(skippedSleepDays, minHrSamples: IntelligenceEngine.minHrSamples) {
                skippedDayLines.append(line)
            }

            var missBy = ""
            if !dayCacheMissBy.isEmpty {
                let parts = dayCacheMissBy.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
                missBy = " missBy=" + parts.joined(separator: ",")
            }
            skippedDayLines.append("analyzeRecent dayCache reused=\(dayCacheReused)/"
                                   + "\(dayCacheReused + dayCacheCacheable) "
                                   + "size=\(dayScanCacheLocal.count) days=\(maxDays)\(missBy)")

            skippedDayLines.append("analyzeRecent cost prep=\(Int(dayPrepSeconds * 1000))ms "
                                   + "score=\(Int(dayScoreSeconds * 1000))ms")

            skippedDayLines.append(WindowedStreamPlan.logLine(
                hrRead: hrWindow.rowsRead, hrServed: hrWindow.rowsServed,
                hrTruncated: hrWindow.truncatedReads,
                rrRead: rrWindow.rowsRead, rrServed: rrWindow.rowsServed,
                rrTruncated: rrWindow.truncatedReads,
                hrOwnerFlips: hrWindow.ownerFlips, rrOwnerFlips: rrWindow.ownerFlips,
                hrReuseOff: hrWindow.reuseOffReads, rrReuseOff: rrWindow.reuseOffReads))
            return (out, skippedDayLines, dayScanCacheLocal)
        }.value

        dayScanCache = updatedDayScanCache

        let keptKeys = updatedDayScanCache.mapValues(\.key)
        if keptKeys != dayScanCacheKept.keys || dayCacheConfigSig != dayScanCacheKept.config {
            dayScanCacheKept = (dayCacheConfigSig, keptKeys)
            let file = KeptScans.File(stamp: KeptScans.buildStamp, config: dayCacheConfigSig,
                                      days: updatedDayScanCache.mapValues { KeptScans.File<DayScan>.Day(key: $0.key, scan: $0.scan) })
            Task.detached(priority: .utility) { KeptScans.save(file, name: "days") }
        }

        let loopEnd = DispatchTime.now().uptimeNanoseconds
        diagnosticSink?("re-score: stages beforeLoop=\(Int((loopStart &- reScoreStart) / 1_000_000))ms "
                        + "loop=\(Int((loopEnd &- loopStart) / 1_000_000))ms priority=\(passPriority.rawValue)", nil)

        let passElapsed = Date().timeIntervalSince(reScoreWallStart)
        let passCPU = RescoreBackgroundScheduler.processCPUSeconds().flatMap { end in reScoreCPUStart.map { end - $0 } }
        if !preserveUnscoredHistory, maxDays <= 21,
           reScoreStartedBackgrounded || Self.frozenPass(elapsed: passElapsed, cpuSeconds: passCPU),
           Self.staleSuspendedPass(startedAt: reScoreWallStart, now: Date(), forcedPending: pendingForcedRescore) {
            diagnosticSink?("re-score: discarded — inputs read \(Int(Date().timeIntervalSince(reScoreWallStart) / 60)) min ago "
                            + "and newer data is queued; the queued pass scores it", nil)
            return
        }

        var postLoopPhases: [(name: String, seconds: Double)] = []
        var postLoopMark = Date()
        func markPostLoopPhase(_ name: String) {
            let now = Date()
            postLoopPhases.append((name: name, seconds: now.timeIntervalSince(postLoopMark)))
            postLoopMark = now
        }

        for line in skippedDayLines { diagnosticSink?(line, nil) }

        var readOwnerByDay: [String: (owner: String, hrRows: Int)] = [:]
        var resolvedScoreOwnerByDay: [String: String] = [:]

        var spo2CandidateByDay: [String: Int] = [:]

        var rhinoWindows: [String: (Int, Int)] = [:]
        var hrvOverCountByDay: [String: Bool] = [:]

        var primarySessionRHRByDay: [String: Double] = [:]

        var primarySessionRHRCoverageByDay: [String: PrimarySessionRestingHR.Coverage] = [:]

        let dismissedForDays = repo.sleepSkipWindows()
        for scan in scanned {
            let res = scan.result
            if let a = res.rhinoAccepted, let n = res.rhinoTotal {
                rhinoWindows[res.daily.day] = (a,n)
            }
            readOwnerByDay[res.daily.day] = (scan.readOwner, scan.hrRows)
            resolvedScoreOwnerByDay[res.daily.day] = scan.readOwner
            nightlyHrvByDay[res.daily.day] = res.daily.avgHrv
            nightlyRhrByDay[res.daily.day] = res.daily.restingHr.map(Double.init)
            nightlyRespByDay[res.daily.day] = res.daily.respRateBpm
            nightlySkinByDay[res.daily.day] = res.nightlySkinTempC
            if let worn = res.strapWornSeconds { strapWornByDay[res.daily.day] = worn }

            if let cand = scan.spo2Candidate {
                spo2CandidateByDay[res.daily.day] = cand
            }

            if let oc = scan.hrvOverCounted {
                hrvOverCountByDay[res.daily.day] = oc
            }

            if let v = scan.primarySessionRHR {
                primarySessionRHRByDay[res.daily.day] = v
            }
            if let cov = scan.primarySessionRHRCoverage {
                primarySessionRHRCoverageByDay[res.daily.day] = cov
            }
            if let line = scan.rhrLine { diagnosticSink?(line, nil) }
            if let line = scan.rhrBinLine { diagnosticSink?(line, nil) }
            if let line = scan.respLine { diagnosticSink?(line, nil) }

            for line in scan.sleepTrace { diagnosticSink?(line, .sleep) }

            for line in scan.hrvTrace { diagnosticSink?(line, .hrv) }

            for line in scan.stepsTrace { diagnosticSink?(line, .steps) }

            var dayDaily = res.daily
            if let main = res.cachedSleep.max(by: { ($0.endTs - $0.startTs) < ($1.endTs - $1.startTs) }),
               DismissedSleepSpans.isSuppressed(sessionStart: main.startTs, sessionEnd: main.endTs,
                                                windows: dismissedForDays) {
                dayDaily = res.daily.with(totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil)
            }
            scoredNights.append((daily: dayDaily, strain: res.strain, cachedSleep: res.cachedSleep,
                                 workouts: res.workouts, nightlySkin: res.nightlySkinTempC,
                                 sessionMotion: res.sessionMotionByStart,
                                 sessionSleepState: res.sessionSleepStateByStart,
                                 hrvDiag: scan.hrvDiag,
                                 detectionFunnel: res.detectionFunnel))
        }

        markPostLoopPhase("dayReplay")

        let oldestDay = AnalyticsEngine.dayString(nowLocalMidnight - (maxDays - 1) * 86_400,
                                                  offsetSec: tzOffset)
        let newestDay = AnalyticsEngine.dayString(nowLocalMidnight, offsetSec: tzOffset)
        func importedNights(_ value: (DailyMetric) -> Double?) -> [(day: String, value: Double?)] {
            hist.map { (day: $0.day, value: value($0)) }
        }

        let priorOwnRows = ((try? await store.dailyMetrics(
            deviceId: computedId,
            from: ChargeBaselines.dayKey(oldestDay, plus: -ChargeBaselines.windowDays) ?? oldestDay,
            to: ChargeBaselines.dayKey(oldestDay, plus: -1) ?? oldestDay)) ?? [])
            .filter { $0.day < oldestDay }
        func ownNights(_ byDay: [String: Double?], stored: (DailyMetric) -> Double?) -> [(day: String, value: Double?)] {
            var merged: [String: Double?] = [:]
            for row in priorOwnRows where byDay[row.day] == nil { merged[row.day] = stored(row) }
            for (day, value) in byDay { merged[day] = value }
            return merged.map { (day: $0.key, value: $0.value) }
        }

        var respSourceByDay: [String: String] = [:]
        for (day, owner) in resolvedScoreOwnerByDay { respSourceByDay[day] = owner }
        let respCandidateDays = Set(hist.map(\.day)).union(nightlyRespByDay.keys).sorted()

        let recoveryEpoch = Baselines.recoveryBaselineEpoch()

        let hrvEpoch = Baselines.hrvBaselineEpoch()
        let chargeHrvCfg = ChargeBaselines.hrvCfg, chargeRhrCfg = ChargeBaselines.restingHRCfg
        let chargeRespCfg = ChargeBaselines.respCfg, chargeSkinCfg = ChargeBaselines.skinTempCfg
        let importedHrv = importedNights { $0.avgHrv }
        let importedRhr = importedNights { $0.restingHr.map(Double.init) }
        let importedResp = importedNights { $0.respRateBpm }
        let ownHrv = ownNights(nightlyHrvByDay) { $0.avgHrv }
        let ownRhr = ownNights(nightlyRhrByDay) { $0.restingHr.map(Double.init) }
        let ownResp = ownNights(nightlyRespByDay) { $0.respRateBpm }

        let ownSkin = ownNights(nightlySkinByDay) { $0.skinTempC }

        struct DayChargeBaselines {
            let profile: AnalyticsEngine.ProfileBaselines
            let anchorDay: String
            let hrv: ChargeBaselines.History, restingHR: ChargeBaselines.History
            let resp: ChargeBaselines.History, skin: ChargeBaselines.History
        }
        var chargeBaselinesByDay: [String: DayChargeBaselines] = [:]
        func chargeBaselines(forDay scoredDay: String) -> DayChargeBaselines {
            if let cached = chargeBaselinesByDay[scoredDay] { return cached }
            let anchor = ChargeBaselines.anchorDay(forScoredDay: scoredDay) ?? ""
            let respEraEpoch = Baselines.deviceEraEpoch(respCandidateDays.filter { $0 <= anchor }
                .map { (day: $0, sourceId: respSourceByDay[$0] ?? deviceId) })
            let respEpoch = max(recoveryEpoch, respEraEpoch)
            let hrvHistory = ChargeBaselines.history(imported: importedHrv, own: ownHrv, anchorDay: anchor,
                                                     cfg: chargeHrvCfg, baselineEpoch: hrvEpoch)
            let rhrHistory = ChargeBaselines.history(imported: importedRhr, own: ownRhr, anchorDay: anchor,
                                                     cfg: chargeRhrCfg, baselineEpoch: recoveryEpoch)
            let respHistory = ChargeBaselines.history(imported: importedResp, own: ownResp, anchorDay: anchor,
                                                      cfg: chargeRespCfg, baselineEpoch: respEpoch)
            let skinHistory = ChargeBaselines.history(imported: [], own: ownSkin, anchorDay: anchor,
                                                      cfg: chargeSkinCfg, baselineEpoch: recoveryEpoch)
            let respFold = Baselines.foldHistory(respHistory.values, dayKeys: respHistory.dayKeys,
                                                 cfg: chargeRespCfg, baselineEpoch: respEpoch)
            let skinFold = Baselines.foldHistory(skinHistory.values, dayKeys: skinHistory.dayKeys,
                                                 cfg: chargeSkinCfg, baselineEpoch: recoveryEpoch)
            let profile = AnalyticsEngine.ProfileBaselines(
                hrv: Baselines.foldHistory(hrvHistory.values, dayKeys: hrvHistory.dayKeys, cfg: chargeHrvCfg,
                                           baselineEpoch: hrvEpoch),
                restingHR: Baselines.foldHistory(rhrHistory.values, dayKeys: rhrHistory.dayKeys,
                                                 cfg: chargeRhrCfg, baselineEpoch: recoveryEpoch),
                resp: respFold.usable ? respFold : nil,
                skinTemp: skinFold.usable ? skinFold : nil)
            let built = DayChargeBaselines(profile: profile, anchorDay: anchor, hrv: hrvHistory,
                                           restingHR: rhrHistory, resp: respHistory, skin: skinHistory)
            chargeBaselinesByDay[scoredDay] = built
            return built
        }

        if TestCentre.active(.recovery) {
            let newest = chargeBaselines(forDay: newestDay)
            diagnosticSink?(ChargeBaselines.logLine(anchorDay: newest.anchorDay, hrv: newest.hrv,
                                                    restingHR: newest.restingHR, resp: newest.resp,
                                                    skin: newest.skin), .recovery)
            let traced = Baselines.foldHistoryTrace(newest.hrv.values, dayKeys: newest.hrv.dayKeys, cfg: chargeHrvCfg,
                                                    metric: "hrv",
                                                    baselineEpoch: hrvEpoch,
                                                    tail: 14)
            for line in traced.lines { diagnosticSink?(line, .recovery) }
        }

        let windowStart = now - maxDays * 86_400 - StreamReadCap.lookbackSeconds
        var realWorkouts = (try? await store.workouts(deviceId: deviceId, from: windowStart,
                                                       to: now, limit: 100_000)) ?? []
        realWorkouts += (try? await store.workouts(deviceId: "apple-health", from: windowStart,
                                                    to: now, limit: 100_000)) ?? []

        markPostLoopPhase("baselines")

        var out: [Computed] = []
        var dailies: [DailyMetric] = []
        var cachedSleep: [CachedSleepSession] = []

        var backfilledByDevice: [String: [WorkoutRow]] = [:]

        var restPoints: [MetricPoint] = []

        let editedRows = await repo.selfHealEditedStages(from: windowStart, to: now)
        var cycleCandidates: [(owner: String, priority: Int)] = regDevices
            .map { device in
                let priority: Int
                if device.id == regActiveId { priority = 0 }
                else if device.status == .archived { priority = 4 }
                else if device.sourceKind == .activityFile { priority = 3 }
                else if device.isImportSource { priority = 2 }
                else { priority = 1 }
                return (device.id, priority)
            }
        if !cycleCandidates.contains(where: { $0.owner == regActiveId }) {
            cycleCandidates.append((regActiveId, 0))
        }
        let physiologyOwners = ([regActiveId] + regDevices.filter {
            $0.brand.caseInsensitiveCompare("WHOOP") == .orderedSame
        }.map(\.id) + [Repository.whoopSource]).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        markPostLoopPhase("score2Heal")
        let cycleWorkouts = await repo.workoutsForDayEffort(await repo.workoutRows(days: maxDays + 2))
        let physiologicalSteps = await DayCycleIntelligenceIntegration.compute(
            nights: scoredNights.map { night in
                DayCycleIntelligenceIntegration.Night(
                    daily: night.daily,
                    sleeps: night.cachedSleep,
                    workouts: night.workouts,
                    owner: resolvedScoreOwnerByDay[night.daily.day] ?? regActiveId)
            },
            editedRows: editedRows,
            store: store,
            candidates: cycleCandidates,
            physiologyOwners: physiologyOwners,
            workouts: cycleWorkouts,
            windowStart: windowStart,
            now: now,
            offsetSec: tzOffset,
            habitualMidsleepSec: habitualMidsleepSec,
            ticksPerStep: up.stepTicksPerStep,
            mode: dayCycleMode,
            cache: dayCycleCache,
            profile: up,
            maxHROverride: maxHR ?? UserDefaults.standard.string(forKey: MaxHeartRate.measuredLevelKey)
                .flatMap { MaxHeartRate.Level(stored: $0) }
                .flatMap { MaxHeartRate.resolve(override: nil, age: Double(profile.age), measured: $0.bpm).bpm },
            effortMethod: effortMethodGlobal,
            trace: stepsTraceActive ? { self.diagnosticSink?($0, .steps) } : nil)

        let importedWhoopDays = Set(hist.map { $0.day })

        let appleRows = ((try? await store.dailyMetrics(deviceId: Repository.appleHealthSource,
                                                        from: "0000-01-01", to: "9999-12-31")) ?? [])
            .sorted { $0.day < $1.day }
        let appleHealthDays = Set(appleRows.map { $0.day })

        let recoveryTraceActive = TestCentre.active(.recovery)

        let universalTraceActive = TestCentre.active(.universal)

        let workoutsTraceActive = TestCentre.active(.workouts)
        let strictCanonicalAlias = (try? await store.isWhoop5RRSource(deviceId: regActiveId)) ?? true
        let legacySnapshots = await Self.legacyScoreSnapshots(
            store: store, computedId: computedId, from: oldestDay, to: newestDay,
            fresh: scoredNights.map { $0.daily }, ownerByDay: resolvedScoreOwnerByDay,
            nowLocalMidnight: nowLocalMidnight, now: now, offsetSec: tzOffset,
            maxDays: maxDays, strictCanonicalAlias: strictCanonicalAlias)
        var appliedLegacySnapshots: [String: LegacyScoreSnapshot] = [:]
        var paceMark = DispatchTime.now().uptimeNanoseconds
        markPostLoopPhase("score2Prep")

        var needRowsByDay = Dictionary(appleRows.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        var napMinByDay: [String: Double] = [:]
        for night in scoredNights {
            let edits = Self.editedRowsForDay(editedRows, day: night.daily.day,
                                                 tzOffsetSeconds: Self.utcOffset(forDayKey: night.daily.day))
            needRowsByDay[night.daily.day] = sleepEditedDaily(
                night.daily, detected: night.cachedSleep,
                editsByStart: Dictionary(edits.map { ($0.startTs, $0) }, uniquingKeysWith: { a, _ in a }),
                habitualMidsleepSec: habitualMidsleepSec)
            napMinByDay[night.daily.day] = SleepNightDecode.napSleepMinutes(night.cachedSleep,
                                                                     habitualMidsleepSec: habitualMidsleepSec)
        }
        let needRows = needRowsByDay.values.sorted { $0.day < $1.day }

        var nightConsistencyByDay: [String: Double] = [:]
        for night in scoredNights {
            if let end = SleepRegularity.dayEnd(night.daily.day, offsetSec: tzOffset),
               let consistency = SleepRegularity.observedConsistency(sessions: habitualSessions, through: end) {
                nightConsistencyByDay[night.daily.day] = consistency
            }
        }
        AnalyticsEngine.Rest.personal = .init(
            needHours: sleepNeedHours, consistency: sleepConsistency,
            nightNeedHoursByDay: SleepNeed.nightNeedHours(
                series: needRows.map { ($0.day, $0.totalSleepMin) },
                baseMinutes: sleepNeedHours * 60,
                adjustMinByDay: SleepNeed.nightAdjustments(
                    strainByDay: needRows.reduce(into: [:]) { $0[$1.day] = $1.strain },
                    napMinByDay: napMinByDay),

                baseMinutesByDay: Self.baseNeedMinutesByDay(days: needRows.map(\.day), nights: needNights,
                                                            age: profile.age,
                                                            manualMinutes: SleepNeedPrefs.userMinutes())),
            nightConsistencyByDay: nightConsistencyByDay)
        for night in scoredNights {
            await RescoreBackgroundScheduler.paceIfBackgrounded(since: &paceMark)

            let dayEditedRows = Self.editedRowsForDay(editedRows, day: night.daily.day,
                                                 tzOffsetSeconds: Self.utcOffset(forDayKey: night.daily.day))
            let editsByStart = Dictionary(dayEditedRows.map { ($0.startTs, $0) }, uniquingKeysWith: { a, _ in a })
            var daily = sleepEditedDaily(night.daily, detected: night.cachedSleep, editsByStart: editsByStart,
                                         habitualMidsleepSec: habitualMidsleepSec)
            daily = DayCycleIntelligenceIntegration.applying(physiologicalSteps, to: daily)

            if physiologicalSteps.firstWakeDay.map({ daily.day < $0 }) ?? true {
                daily = Self.heldUpByWorkouts(daily, workouts: cycleWorkouts,
                                              tzOffsetSeconds: tzOffset, method: effortMethodGlobal)
            }
            let baselines2 = chargeBaselines(forDay: daily.day).profile
            daily = Self.recomputeRecoveryDaily(daily, nightlySkinTempC: night.nightlySkin,
                                               baselines: baselines2)
            let recovery = daily.recovery
            let skinDev = daily.skinTempDevC

            if recoveryTraceActive {
                for line in recoveryTraceLines(daily, baselines2) { diagnosticSink?(line, .recovery) }
            }
            let source = DaySource.classify(day: daily.day, importedWhoopDays: importedWhoopDays,
                                            appleHealthDays: appleHealthDays)

            let drivers = recomputeChargeDrivers(daily, baselines2)
            let skinRel = RecoveryScorer.skinTempRelative(deviationC: skinDev)

            let chargeConf = ScoreConfidence.charge(recovery: recovery, hrvBaseline: baselines2.hrv)
            out.append(Computed(day: daily.day, recovery: recovery, strain: daily.strain,
                                sleepMin: daily.totalSleepMin, hrv: daily.avgHrv,
                                rhr: daily.restingHr, source: source, confidence: chargeConf,
                                drivers: drivers, skinTempRel: skinRel))

            let tsmLog = daily.totalSleepMin.map { String(Int($0.rounded())) } ?? "nil"

            let effLog = daily.efficiency.map { String(format: "%.2f", $0) } ?? "nil"
            diagnosticSink?("sleep day=\(daily.day) totalSleepMin=\(tsmLog) "
                            + "stages=\(Self.sleepStagesLogToken(deep: daily.deepMin, rem: daily.remMin, light: daily.lightMin)) "
                            + "eff=\(effLog) "
                            + "matched=\(night.cachedSleep.count) source=\(source.logToken)", nil)

            let dayImported = importedWhoopDays.contains(daily.day) || appleHealthDays.contains(daily.day)
            if !dayImported, let tsm = daily.totalSleepMin, night.cachedSleep.isEmpty {
                diagnosticSink?(Self.sleepDivergenceLogLine(day: daily.day,
                                                            totalSleepMin: Int(tsm.rounded()),
                                                            editFold: dayEditedRows.count), nil)
            }

            let hrvLog = daily.avgHrv.map { String(format: "%.1f", $0) } ?? "nil"
            diagnosticSink?("hrv day=\(daily.day) window=\(deepHrvWindow ? "deep" : "whole") avgHrv=\(hrvLog)", nil)

            if let hrvDiagLine = night.hrvDiag {
                for line in hrvDiagLine.split(separator: "\n", omittingEmptySubsequences: true) {
                    diagnosticSink?(String(line), nil)
                }
            }

            if universalTraceActive {
                let owned = readOwnerByDay[daily.day]
                diagnosticSink?(Self.dayOwnerLine(
                    day: daily.day, readId: owned?.owner ?? regActiveId, writeActiveId: regActiveId,
                    hrRows: owned?.hrRows ?? 0, importedWhoop: importedWhoopDays.contains(daily.day),
                    importedApple: appleHealthDays.contains(daily.day)), .universal)
            }

            dailies.append(daily)
            if TestCentre.active(.sleep), let line = AnalyticsEngine.Rest.shownLine(daily: daily) {
                diagnosticSink?(line, .sleep)
            }
            if let rest = AnalyticsEngine.Rest.shownComposite(daily: daily) {
                restPoints.append(MetricPoint(day: daily.day, key: "sleep_performance", value: rest))
            }

            let onCycle = physiologicalSteps.firstWakeDay.map { daily.day >= $0 } ?? false
            if daily.activeKcalEst != nil,
               let worn = onCycle ? physiologicalSteps.wornSecondsByWakeDay[daily.day] : strapWornByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: DayEnergy.wornSecondsKey, value: worn))
            }

            if let worn = strapWornByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: DayEnergy.dayWornSecondsKey, value: worn))
            }

            if let consistency = nightConsistencyByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: "sleep_consistency", value: consistency * 100))
            }
            if let onset = physiologicalSteps.onsetByWakeDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day,
                                              key: DayCycleIntelligenceIntegration.onsetKey,
                                              value: Double(onset)))
            }

            if let cand = spo2CandidateByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: "spo2_candidate", value: Double(cand)))
            }

            if let (a,n) = rhinoWindows[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: "rhino_valid", value: Double(a)))
                restPoints.append(MetricPoint(day: daily.day, key: "rhino_total", value: Double(n)))
            }
            if let oc = hrvOverCountByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: "hrv_rr_overcount", value: oc ? 1.0 : 0.0))
            }

            if let v = primarySessionRHRByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: "rhr_primary_session", value: v))
            }

            if let cov = primarySessionRHRCoverageByDay[daily.day] {
                restPoints.append(MetricPoint(day: daily.day, key: "rhr_primary_session_valid_samples", value: Double(cov.validSamples)))
                restPoints.append(MetricPoint(day: daily.day, key: "rhr_primary_session_duration_s", value: cov.durationSec))
            }
            cachedSleep.append(contentsOf: night.cachedSleep)

            if let f = night.detectionFunnel {
                diagnosticSink?(WorkoutDetector.detectionFunnelLine(day: daily.day, funnel: f), nil)
            }
            for s in night.workouts {
                let durMin = max(0, (s.end - s.start) / 60)
                let avgBpm = Int(s.avgHR)

                diagnosticSink?(WorkoutDetector.boutCalibrationLine(
                    day: daily.day, durMin: durMin, hrmax: s.hrmax, hrmaxSource: s.hrmaxSource,
                    avgHRRPct: s.avgHRRPct, hrCoveragePct: s.hrCoveragePct, strain: s.strain), nil)

                if let hit = realWorkouts.first(where: { s.start < $0.endTs && $0.startTs < s.end }) {

                    let backfilled = WorkoutDetector.backfillWorkout(
                        hit, avgBpm: avgBpm, peakHR: s.peakHR, caloriesKcal: s.caloriesKcal, strain: s.strain)
                    let didBackfill = backfilled != hit
                    if didBackfill {

                        let hitDeviceId = hit.source == "apple-health" ? "apple-health" : deviceId
                        backfilledByDevice[hitDeviceId, default: []].append(backfilled)
                    }
                    if workoutsTraceActive {
                        diagnosticSink?(WorkoutsTrace.detectedBoutLine(
                            verdict: didBackfill ? "droppedOverlapBackfilled" : "droppedOverlap",
                            durMin: durMin, avgBpm: avgBpm,
                            overlapSource: WorkoutSource.sourceLabel(hit)), .workouts)
                    }
                    continue
                }
                if workoutsTraceActive {
                    diagnosticSink?(WorkoutsTrace.detectedBoutLine(
                        verdict: "analyticsOnly", durMin: durMin, avgBpm: avgBpm), .workouts)
                }
            }
        }

        markPostLoopPhase("score2")

        let strapRecoveryDays = Set(out.map { $0.day }).union(importedWhoopDays)
        let watchScored = Self.watchRecoveries(appleRows: appleRows, strapRecoveryDays: strapRecoveryDays)

        var appleRecoveryRows: [DailyMetric] = []
        let appleByDay = Dictionary(appleRows.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        for w in watchScored {
            guard let recovery = w.recovery, let row = appleByDay[w.day] else { continue }
            appleRecoveryRows.append(row.with(recovery: recovery, skinTempDevC: row.skinTempDevC,
                                              skinTempC: row.skinTempC))

            out.append(Computed(day: w.day, recovery: recovery, strain: row.strain,
                                sleepMin: row.totalSleepMin, hrv: row.avgHrv, rhr: row.restingHr,
                                source: .appleHealth, confidence: w.confidence))
        }
        if !appleRecoveryRows.isEmpty {
            _ = try? await store.upsertDailyMetrics(appleRecoveryRows, deviceId: Repository.appleHealthSource)
        }

        markPostLoopPhase("watchFold")

        let strapOwnedDays = Set(dailies.map { $0.day }).union(importedWhoopDays).union(appleRecoveryRows.map(\.day))
        let effortMaxHR = maxHR ?? UserDefaults.standard.string(forKey: MaxHeartRate.measuredLevelKey)
            .flatMap { MaxHeartRate.Level(stored: $0) }
            .flatMap { MaxHeartRate.resolve(override: nil, age: Double(profile.age), measured: $0.bpm).bpm }
        let lookbackDay = ChargeBaselines.dayKey(oldestDay, plus: -ChargeBaselines.windowDays) ?? oldestDay
        for device in Repository.wearableDevices {
            var bySource: [String: [String: DailyMetric]] = [:]
            for source in device {
                let rows = (try? await store.dailyMetrics(deviceId: source, from: lookbackDay, to: newestDay)) ?? []
                if !rows.isEmpty { bySource[source] = Dictionary(rows.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a }) }
            }
            guard !bySource.isEmpty else { continue }
            let deviceDays = Repository.deviceDays(device, bySource)
            var changed: [String: [DailyMetric]] = [:]
            var worn: [String: [MetricPoint]] = [:]
            for w in Self.watchRecoveries(appleRows: deviceDays, allTerms: true) where w.day >= oldestDay {
                var shown: (strain: Double?, row: DailyMetric)?
                for source in device {
                    guard let row = bySource[source]?[w.day] else { continue }

                    var strain = row.strain
                    if source == Repository.fitbitHealthSource {
                        let read = await Self.importedDayEffort(store: store, deviceId: source, day: w.day,
                                                                restingHr: row.restingHr, maxHR: effortMaxHR,
                                                                sex: profile.sex, method: effortMethodGlobal)
                        strain = read?.effort
                        if let seconds = read?.wornSeconds {
                            worn[source, default: []].append(MetricPoint(day: w.day, key: DayEnergy.dayWornSecondsKey,
                                                                         value: seconds))
                        }
                    }
                    let scored = row.with(recovery: w.recovery, skinTempDevC: row.skinTempDevC,
                                          skinTempC: row.skinTempC).with(strain: strain)
                    if scored != row { changed[source, default: []].append(scored) }
                    if shown == nil { shown = (strain, scored) }
                }
                if let shown, !strapOwnedDays.contains(w.day), w.recovery != nil || shown.strain != nil {
                    out.append(Computed(day: w.day, recovery: w.recovery, strain: shown.strain,
                                        sleepMin: shown.row.totalSleepMin, hrv: shown.row.avgHrv, rhr: shown.row.restingHr,
                                        source: .computed, confidence: w.confidence))
                }
            }
            for (source, rows) in changed { _ = try? await store.upsertDailyMetrics(rows, deviceId: source) }
            for (source, points) in worn { try? await store.upsertMetricSeries(points, deviceId: source) }
        }

        var persistedDailies = dailies
        for index in persistedDailies.indices {
            let fresh = persistedDailies[index]
            guard rhinoWindows[fresh.day] == nil, let snapshot = legacySnapshots[fresh.day], fresh.avgHrv == nil,
                  (fresh.totalSleepMin ?? 0) > 0 else { continue }
            persistedDailies[index] = fresh.with(avgHrv: snapshot.avgHrv, recovery: snapshot.recovery,
                                                 respRateBpm: snapshot.respRateBpm,
                                                 avgSdnn: snapshot.avgSdnn)
            appliedLegacySnapshots[fresh.day] = snapshot
        }
        for index in out.indices {
            guard let snapshot = appliedLegacySnapshots[out[index].day] else { continue }
            out[index] = out[index].withLegacyScore(hrv: snapshot.avgHrv, recovery: snapshot.recovery)
        }

        let faPriorDaily = await repo.dailyMetrics(fromDay: oldestDay, toDay: newestDay)

        var provenanceByCell: [String: ScoreInputProvenanceRow] = [:]
        for daily in persistedDailies {
            guard let source = resolvedScoreOwnerByDay[daily.day] else { continue }
            if daily.recovery != nil {
                if let snapshot = appliedLegacySnapshots[daily.day] {
                    if let oldSource = snapshot.recoverySource {
                        provenanceByCell["\(daily.day)\u{1F}recovery"] =
                            ScoreInputProvenanceRow(day: daily.day, key: "recovery", sourceId: oldSource)
                    }
                } else {
                    provenanceByCell["\(daily.day)\u{1F}recovery"] =
                        ScoreInputProvenanceRow(day: daily.day, key: "recovery", sourceId: source)
                }
            }
            if daily.strain != nil {
                provenanceByCell["\(daily.day)\u{1F}strain"] =
                    ScoreInputProvenanceRow(day: daily.day, key: "strain", sourceId: source)
            }
        }
        for point in restPoints {
            guard let source = resolvedScoreOwnerByDay[point.day] else { continue }
            provenanceByCell["\(point.day)\u{1F}\(point.key)"] =
                ScoreInputProvenanceRow(day: point.day, key: point.key, sourceId: source)
        }
        let markerKeys: [String]
        let markerPoints: [SourcedMetricPoint]
        let markerSources: [String]
        switch physiologicalSteps.markerUpdate {
        case .preserve:
            markerKeys = []; markerPoints = []; markerSources = []
        case let .replace(points, sourceIds):
            markerKeys = [DayCycleIntelligenceIntegration.onsetKey]
            markerPoints = points.map {
                SourcedMetricPoint(deviceId: $0.deviceId, point: $0.point)
            }
            markerSources = sourceIds
        }
        do {

            let dailiesByDay = Dictionary(grouping: persistedDailies, by: \.day)
            let restPointsByDay = Dictionary(grouping: restPoints, by: \.day)
            let provenanceByDay = Dictionary(grouping: provenanceByCell.values, by: \.day)
            let markerPointsByDay = Dictionary(grouping: markerPoints, by: { $0.point.day })
            let windows = preserveUnscoredHistory
                ? dailiesByDay.keys.sorted().map { ($0, $0) }
                : [(oldestDay, newestDay)]
            for (from, to) in windows {
                try await store.persistComputedScores(
                    dailyMetrics: preserveUnscoredHistory
                        ? dailiesByDay[from, default: []] : persistedDailies,
                    metricPoints: preserveUnscoredHistory
                        ? restPointsByDay[from, default: []] : restPoints,
                    provenance: preserveUnscoredHistory
                        ? provenanceByDay[from, default: []] : Array(provenanceByCell.values),
                    deviceId: computedId, from: from, to: to,
                    replaceMetricKeys: markerKeys,
                    additionalMetricPoints: preserveUnscoredHistory
                        ? markerPointsByDay[from, default: []] : markerPoints,
                    replaceMetricSourceIds: markerSources)
            }
        } catch {
            diagnosticSink?("re-score: daily persistence failed; history repair remains pending", nil)
            return
        }

        if !preserveUnscoredHistory && !persistedDailies.isEmpty {
            let freshKeys = Set(persistedDailies.map { $0.day })
            let existingWindow = (try? await store.dailyMetrics(deviceId: computedId, from: oldestDay, to: newestDay)) ?? []
            for stale in existingWindow where !freshKeys.contains(stale.day) {
                guard let read = readOwnerByDay[stale.day], read.hrRows >= IntelligenceEngine.minHrSamples else {
                    diagnosticSink?("re-score: kept \(stale.day), this pass had no data for it", nil)
                    continue
                }
                _ = try? await store.deleteDailyMetrics(deviceId: computedId, from: stale.day, to: stale.day)
            }
        }
        markPostLoopPhase("persist")

        let fa7 = dailies.sorted { $0.day < $1.day }.suffix(7)
        let faRHRs = fa7.compactMap { $0.restingHr }.map(Double.init)

        var faGateByDay: [String: DailyMetric] = [:]
        for d in faPriorDaily { faGateByDay[d.day] = d }
        for d in dailies { faGateByDay[d.day] = d }
        let faGate7 = Array(faGateByDay.values.sorted { $0.day < $1.day }.suffix(7))
        let faPts = Self.fitnessAgeRows(
            gateDays: faGate7, age: profile.age, sex: profile.sex, waistCm: profile.waistCm,
            heightCm: profile.heightCm, weightKg: profile.weightKg, computedId: computedId,
            satKey: IntelligenceEngine.saturdayKey(onOrBefore: newestDay))
        if !faPts.isEmpty {
            try? await store.persistMetricSeriesWithProvenance(
                points: faPts,
                provenance: Self.vo2MaxProvenance(points: faPts, waistCm: profile.waistCm),
                deviceId: computedId
            )
        }

        let vNights = fa7.compactMap { $0.totalSleepMin }.map { Double($0) / 60.0 }.filter { $0 > 0 }
        let vHRVs = fa7.compactMap { $0.avgHrv }
        let vSteps = fa7.compactMap { $0.steps }.map(Double.init)
        let vInputs = VitalityEngine.Inputs(
            chronoAge: Double(profile.age),
            restingHR: faRHRs.isEmpty ? nil : IntelligenceEngine.medianOf(faRHRs),
            restingHRNorm: VitalityEngine.restingHRNorm(forAge: Double(profile.age), sex: profile.sex),
            sleepHours: vNights.isEmpty ? nil : vNights.reduce(0, +) / Double(vNights.count),
            sleepConsistency: SleepRegularity.observedConsistency(sessions: habitualSessions)
                ?? VitalityEngine.sleepConsistency(nightlyHours: vNights),
            rmssd: vHRVs.isEmpty ? nil : IntelligenceEngine.medianOf(vHRVs),
            rmssdNorm: VitalityEngine.rmssdNorm(forAge: Double(profile.age)),
            steps: vSteps.isEmpty ? nil : vSteps.reduce(0, +) / Double(vSteps.count),
            nightsObserved: vNights.count)

        var recordedNights = Set(await repo.dailyMetrics(fromDay: "0000-00-00", toDay: newestDay)
            .filter { ($0.totalSleepMin ?? 0) > 0 }.map(\.day))
        recordedNights.formUnion(dailies.filter { ($0.totalSleepMin ?? 0) > 0 }.map(\.day))
        if recordedNights.count >= VitalityEngine.calibrationNights, let vRes = VitalityEngine.compute(vInputs) {
            let satKey = IntelligenceEngine.saturdayKey(onOrBefore: newestDay)
            _ = try? await store.upsertMetricSeries([
                MetricPoint(day: satKey, key: "vitality", value: vRes.vitality),
                MetricPoint(day: satKey, key: "body_age", value: vRes.bodyAge),
            ], deviceId: computedId)
        }

        markPostLoopPhase("weekly")

        let stepsCalDays = 60
        let calOldest = AnalyticsEngine.dayString(
            nowLocalMidnight - (stepsCalDays - 1) * 86_400, offsetSec: tzOffset)

        let stepsFallbackId = deviceId

        if !stepsMotionCacheLoaded {
            stepsMotionCacheLoaded = true
            if let raw = UserDefaults.standard.string(forKey: Self.stepsMotionCacheDefaultsKey) {
                stepsMotionCache = StepsMotionCache.deserialize(raw)

                stepsMotionCachePersisted = raw
            }
        }
        let inStepsMotionCache = stepsMotionCache

        let gravityMark = UserDefaults.standard.object(forKey: Self.stepsGravityMarkKey) as? Int
        let gravityNow = try? await store.gravityMaxRowid()

        var gravityDirtyFrom = Int.min
        if let gravityMark, let gravityNow {
            if gravityNow == gravityMark {
                gravityDirtyFrom = Int.max
            } else if let earliest = try? await store.gravityEarliestTs(afterRowid: gravityMark) {
                gravityDirtyFrom = earliest
            }
        }
        let (refStepsByDay, motionByDay, updatedStepsMotionCache, stepsMotionLogLine):
            ([String: Double], [String: Double], [String: (key: String, motion: Double)], String) =
            await Task.detached(priority: passPriority) {

            let appleRows = (try? await store.appleDaily(deviceId: Repository.appleHealthSource,
                                                         from: calOldest, to: newestDay)) ?? []
            var refSteps: [String: Double] = [:]
            for r in appleRows { if let s = r.steps, s > 0 { refSteps[r.day] = Double(s) } }

            var motion: [String: Double] = [:]
            var motionCacheLocal = inStepsMotionCache
            var motionReused = 0
            var motionFolded = 0
            var motionWindow: Set<String> = []
            for off in 0..<stepsCalDays {
                let dayMid = Self.midnightLocal(nowLocalMidnight - off * 86_400, offsetSec: tzOffset)
                let dayEnd = dayMid + 86_400 - 1
                let dayKey = AnalyticsEngine.dayString(dayMid, offsetSec: tzOffset)
                motionWindow.insert(dayKey)
                let owner = await Self.resolveDayOwner(day: dayKey, from: dayMid, to: dayEnd, store: store,
                                                       devices: regDevices, activeId: regActiveId,
                                                       registry: registry, fallbackDeviceId: stepsFallbackId)

                if dayEnd < gravityDirtyFrom, let cached = motionCacheLocal[dayKey],
                   cached.key.hasPrefix(owner + "|") {
                    motionReused += 1
                    if cached.motion > 0 { motion[dayKey] = cached.motion }
                    continue
                }
                let fp = try? await store.gravityFingerprint(deviceId: owner, from: dayMid, to: dayEnd)
                let key = fp.map { StepsMotionCache.cacheKey(owner: owner, gravityCount: $0.count,
                                                             gravityMaxTs: $0.maxTs) }
                let m: Double
                if let key, let cached = motionCacheLocal[dayKey], cached.key == key {
                    m = cached.motion
                    motionReused += 1
                } else {

                    let gravRead = try? await store.gravitySamples(deviceId: owner, from: dayMid, to: dayEnd,
                                                                   limit: 200_000)
                    m = StepsEstimateEngine.dayMotionIntensity(gravRead ?? [])
                    motionFolded += 1

                    if let key, gravRead != nil { motionCacheLocal[dayKey] = (key: key, motion: m) }
                }

                if m > 0 { motion[dayKey] = m }
            }
            motionCacheLocal = motionCacheLocal.filter { motionWindow.contains($0.key) }
            let motionLog = StepsMotionCache.logLine(reused: motionReused, folded: motionFolded,
                                                     size: motionCacheLocal.count)
            return (refSteps, motion, motionCacheLocal, motionLog)
        }.value
        stepsMotionCache = updatedStepsMotionCache
        if let gravityNow { UserDefaults.standard.set(gravityNow, forKey: Self.stepsGravityMarkKey) }

        let stepsMotionPayload = StepsMotionCache.serialize(stepsMotionCache)
        if stepsMotionPayload != stepsMotionCachePersisted {
            stepsMotionCachePersisted = stepsMotionPayload
            UserDefaults.standard.set(stepsMotionPayload, forKey: Self.stepsMotionCacheDefaultsKey)
        }
        diagnosticSink?(stepsMotionLogLine, nil)

        let probeCounts = StoreProbeRecorder.take()
        diagnosticSink?(StoreProbeTally.logLine([
            (name: "dayOwner", calls: probeCounts.dayOwner.calls, seconds: probeCounts.dayOwner.seconds),
            (name: "ownerHr", calls: probeCounts.ownerHr.calls, seconds: probeCounts.ownerHr.seconds),
            (name: "gravityFp", calls: probeCounts.gravityFp.calls, seconds: probeCounts.gravityFp.seconds),
        ]), nil)

        func keep<T: Equatable>(_ key: ReferenceWritableKeyPath<ProfileStore, T>, _ value: T) {
            if profile[keyPath: key] != value { profile[keyPath: key] = value }
        }
        keep(\.stepsHasBankedMotion, !motionByDay.isEmpty)

        let calPoints = motionByDay.compactMap { (day, motion) -> StepsEstimateEngine.CalibrationPoint? in
            guard let s = refStepsByDay[day] else { return nil }
            return StepsEstimateEngine.CalibrationPoint(motion: motion, steps: s)
        }
        if let cal = StepsEstimateEngine.calibrate(calPoints, manualOverride: profile.stepsManualOverride) {

            var estPts: [MetricPoint] = []
            for dm in dailies where refStepsByDay[dm.day] == nil {
                guard let motion = motionByDay[dm.day],
                      let est = StepsEstimateEngine.estimate(motion: motion, calibration: cal) else { continue }
                estPts.append(MetricPoint(day: dm.day, key: "steps_est", value: Double(est)))
            }
            if !estPts.isEmpty { _ = try? await store.upsertMetricSeries(estPts, deviceId: computedId) }

            keep(\.stepsCalibrationCoefficient, cal.coefficient)
            keep(\.stepsCalibrationSampleDays, cal.sampleDays)
            keep(\.stepsCalibrationConfidence, cal.confidence)
            keep(\.stepsCalibrationManual, cal.manual)
        } else {

            let stepsStatus = StepsEstimateEngine.status(calPoints, manualOverride: profile.stepsManualOverride)
            if case let .needsMoreDays(have, _) = stepsStatus {
                keep(\.stepsCalibrationCoefficient, 0)
                keep(\.stepsCalibrationSampleDays, have)
                keep(\.stepsCalibrationConfidence, 0)
                keep(\.stepsCalibrationManual, false)
            }
        }

        if stepsTraceActive {
            for line in StepsEstimateEngine.calibrationTrace(points: calPoints,
                                                             manualOverride: profile.stepsManualOverride) {
                diagnosticSink?(line, .steps)
            }
            if let cal = StepsEstimateEngine.calibrate(calPoints, manualOverride: profile.stepsManualOverride) {
                for dm in dailies where refStepsByDay[dm.day] == nil {
                    guard let motion = motionByDay[dm.day],
                          let est = StepsEstimateEngine.estimate(motion: motion, calibration: cal) else { continue }
                    diagnosticSink?("stepsEst day=\(dm.day) steps=\(est) "
                        + "motion=\((motion * 100).rounded() / 100) (motion-volume estimate)", .steps)
                }
            }
        }

        markPostLoopPhase("steps")

        let editedWindows = editedRows.map { (start: $0.effectiveStartTs, end: $0.endTs) }

        let dismissedWindows = repo.sleepSkipWindows()
        let cachedSleepKept = cachedSleep.filter { s in
            !editedWindows.contains { s.startTs < $0.end && $0.start < s.endTs }
                && !DismissedSleepSpans.isSuppressed(sessionStart: s.startTs, sessionEnd: s.endTs,
                                                     windows: dismissedWindows)
        }
        do {
            if !cachedSleepKept.isEmpty {
                _ = try await store.upsertSleepSessions(cachedSleepKept, deviceId: computedId)
            }
        } catch {
            diagnosticSink?("re-score: sleep persistence failed; history repair remains pending", nil)
            return
        }

        let keptStarts = Set(cachedSleepKept.map { $0.startTs })
        var motionByStart: [Int: [Double]] = [:]
        for night in scoredNights {
            for (start, motion) in night.sessionMotion where keptStarts.contains(start) {
                motionByStart[start] = motion
            }
        }
        for (start, motion) in motionByStart {
            _ = try? await store.persistSessionMotion(deviceId: computedId, sessionStart: start, motionEpochs: motion)
        }

        var sleepStateByStart: [Int: [Int]] = [:]
        for night in scoredNights {
            for (start, states) in night.sessionSleepState where keptStarts.contains(start) {
                sleepStateByStart[start] = states
            }
        }
        for (start, states) in sleepStateByStart {
            _ = try? await store.persistSessionSleepState(deviceId: computedId, sessionStart: start, states: states)
        }
        markPostLoopPhase("sleepWrite")

        let healDeviceIds = Self.healDeviceIds(computedId: computedId, registeredIds: regDevices.map { $0.id })

        func sleepShape(_ s: CachedSleepSession) -> String {
            let json = s.stagesJSON ?? ""
            let segs = json.components(separatedBy: "\"stage\"").count - 1
            return "[\(s.startTs) -> \(s.endTs)] min=\((s.endTs - s.effectiveStartTs) / 60) segs=\(segs) json=\(json.utf8.count)"
        }

        let storedComputed = (try? await store.sleepSessions(deviceId: computedId, from: windowStart,
                                                             to: now, limit: 4000)) ?? []
        for stale in Self.supersededSleep(stored: storedComputed, fresh: cachedSleepKept,
                                          skipWindows: editedWindows + dismissedWindows, tzOffset: tzOffset) {
            _ = try? await store.deleteSleepSession(deviceId: computedId, startTs: stale.startTs)
            diagnosticSink?("Sleep: removed [\(stale.startTs) -> \(stale.endTs)], no longer detected", nil)
        }
        var healDropped: [CachedSleepSession] = []
        for healId in healDeviceIds {
            let storedSessions = (try? await store.sleepSessions(deviceId: healId, from: windowStart,
                                                                 to: now, limit: 4000)) ?? []
            let healable = storedSessions.filter {
                (oldestDay...newestDay).contains(AnalyticsEngine.dayString($0.endTs, offsetSec: tzOffset))
            }
            let witness = SleepSessionDedup.healWitness(for: healId, computedId: computedId, keptStarts: keptStarts)
            let sweep = SleepSessionDedup.dedupe(healable, freshStarts: witness)
            for stale in sweep.dropped {
                _ = try? await store.deleteSleepSession(deviceId: healId, startTs: stale.startTs)

                if let survivor = sweep.kept.first(where: { SleepSessionDedup.isDuplicate($0, stale) }) {
                    diagnosticSink?("Dedup(#1284): dropped \(sleepShape(stale)) kept \(sleepShape(survivor)) - heal", nil)
                }
            }
            healDropped.append(contentsOf: sweep.dropped)
        }

        diagnosticSink?("Dedup(#899): swept \(healDeviceIds.count) device id(s), removed "
            + "\(healDropped.count) overlapping duplicate session(s).", nil)
        if !healDropped.isEmpty {
            diagnosticSink?("Dedup(#899): removed \(healDropped.count) overlapping duplicate sleep "
                + "session(s) re-banked under a shifted strap timebase; re-scoring the affected days.", nil)

            if !healRearmedThisCycle {
                healRearmedThisCycle = true
                pendingForcedRescore = true
            }
        } else {
            healRearmedThisCycle = false
        }

        for (devId, rows) in backfilledByDevice {
            _ = try? await store.upsertWorkouts(rows, deviceId: devId)
        }

        markPostLoopPhase("sleepHeal")

        let measuredResting = out.first(where: { $0.rhr != nil })?.rhr.map(Double.init)
        await rescoreManualWorkouts(store: store, profile: up, restingHR: measuredResting,
                                    effortMethod: effortMethodGlobal)

        results = out
        note = out.isEmpty
            ? "No scored nights yet. Wear the strap with Noop connected overnight and the engine will score your charge, effort and rest itself, no WHOOP cloud required."
            : nil

        if !dailies.isEmpty || !healDropped.isEmpty { await repo.refresh() }

        markPostLoopPhase("workouts")

        if !wmKey.isEmpty { UserDefaults.standard.set(wmKey, forKey: Self.analyzeWatermarkKey) }
        markPostLoopPhase("tail")
        diagnosticSink?(AnalysisPhaseTally.logLine(scope: "postLoop", postLoopPhases), nil)

        let elapsed = Double(DispatchTime.now().uptimeNanoseconds &- reScoreStart) / 1_000_000_000
        let settled = RescoreBackgroundScheduler.markRescoreCompleted(seconds: elapsed, owedToken: owedToken)
        diagnosticSink?("re-score: done — scored \(scoredNights.count) night(s) in \(Int(elapsed * 1000)) ms (#1005)", nil)
        PhoneActivity.countRescore(cpuSeconds: RescoreBackgroundScheduler.processCPUSeconds().flatMap { end in reScoreCPUStart.map { end - $0 } })
        diagnosticSink?(RescoreBackgroundScheduler.passCostLogLine(
            cpuSeconds: RescoreBackgroundScheduler.processCPUSeconds().flatMap { end in reScoreCPUStart.map { end - $0 } },
            elapsedSeconds: elapsed,
            assertionExpiries: RescoreBackgroundScheduler.assertionExpiries - reScoreExpiriesAtStart,
            backgroundedAtEnd: RescoreBackgroundScheduler.isBackgrounded), nil)

        if !settled {
            diagnosticSink?("re-score: debt NOT settled — a newer re-score was recorded while this pass "
                            + "was running, so the mark stays and another pass will run (#1681)", nil)
        }

        if !Task.isCancelled { onPersisted?() }
    }

    nonisolated static func daySpans(_ spans: [Range<Int>], dayStart: Int) -> [Range<Int>] {
        spans.filter { $0.lowerBound < dayStart + 2 * 86_400 && dayStart - 86_400 < $0.upperBound }
    }

    nonisolated static func analysisWatermark(rawFingerprint: String, dailyStrainIdentity: String) -> String {
        guard !rawFingerprint.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: [
                "raw": rawFingerprint, "dailyStrain": dailyStrainIdentity,
              ], options: [.sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func rawAnalysisInputsChanged(rawFingerprint: String, storedWatermark: String?) -> Bool {
        guard !rawFingerprint.isEmpty, let storedWatermark else { return true }
        if storedWatermark == rawFingerprint { return false }
        guard let data = storedWatermark.data(using: .utf8),
              let values = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] else { return true }
        return values["raw"] != rawFingerprint
    }

    private static let analyzeWatermarkKey = "noop.analyzeWatermark"

    static func forgetAnalyzeWatermark() {
        UserDefaults.standard.removeObject(forKey: analyzeWatermarkKey)
    }

    nonisolated static func dayOwnerLine(day: String, readId: String, writeActiveId: String,
                                         hrRows: Int, importedWhoop: Bool, importedApple: Bool) -> String {
        let provenance: String
        if importedWhoop { provenance = "imported:whoop" }
        else if importedApple { provenance = "imported:apple" }
        else if hrRows > 0 { provenance = "measured" }
        else { provenance = "none" }
        return "dayOwner day=\(day) readId=\(readId) writeActiveId=\(writeActiveId) "
            + "hrRows=\(hrRows) provenance=\(provenance)"
    }

    nonisolated static func resolveDayOwner(day: String, from: Int, to: Int, store: WhoopStore,
                                            devices: [PairedDevice], activeId: String,
                                            registry: DeviceRegistryStore,
                                            fallbackDeviceId: String) async -> String {

        let lockedStarted = DispatchTime.now().uptimeNanoseconds
        let lockedOwner = (try? registry.dayOwner(day))?.deviceId
        StoreProbeRecorder.record(.dayOwner, nanos: DispatchTime.now().uptimeNanoseconds &- lockedStarted)
        if let lockedOwner {
            return lockedOwner
        }

        guard !devices.isEmpty else { return fallbackDeviceId }

        if devices.count == 1, devices[0].id == fallbackDeviceId {
            return fallbackDeviceId
        }

        let ranked: [(id: String, priority: Int)] = devices.map { d in
            let isImport = d.sourceKind == .cloudImport || d.sourceKind == .fileImport
            let priority: Int
            if d.id == activeId { priority = 0 }
            else if d.status == .archived { priority = 4 }
            else if d.sourceKind == .activityFile { priority = 3 }
            else if isImport { priority = 2 }
            else { priority = 1 }
            return (d.id, priority)
        }

        .enumerated().sorted { ($0.element.priority, $0.offset) < ($1.element.priority, $1.offset) }
        .map(\.element)
        for c in ranked {
            guard (try? await store.hasHrInWindow(deviceId: c.id, from: from, to: to)) == true else { continue }
            guard c.id == activeId else { return c.id }

            let peripheral = devices.first { $0.id == activeId }?.peripheralId
            let siblings = devices.filter {
                $0.status == .archived && peripheral?.isEmpty == false && $0.peripheralId == peripheral
            }
            if siblings.isEmpty { return activeId }
            func hrRows(_ id: String) async -> Int {
                (try? await store.hrFingerprint(deviceId: id, from: from, to: to).count) ?? 0
            }
            var counted: [(id: String, hrRows: Int)] = []
            for d in siblings { counted.append((d.id, await hrRows(d.id))) }
            return DayOwnerResolver.sameStrapOwner(activeId: activeId, activeHrRows: await hrRows(activeId),
                                                   siblings: counted)
        }
        return fallbackDeviceId
    }

    nonisolated static func skinTempFamily(forOwner owner: String, devices: [PairedDevice]) -> DeviceFamily {
        let d = devices.first(where: { $0.id == owner })

        return DeviceFamily.forRegistryDevice(model: d?.model, brand: d?.brand) ?? .whoop5
    }

    nonisolated static func skinTempWornToleranceSec(forOwner owner: String, devices: [PairedDevice]) -> Int {
        devices.first(where: { $0.id == owner })?.brand == "Oura"
            ? AnalyticsEngine.defaultOuraWornToleranceSec : 0
    }

    private func rescoreManualWorkouts(store: WhoopStore, profile up: UserProfile,
                                       restingHR: Double? = nil,

                                       effortMethod: StrainScorer.Method = .edwards) async {
        let now = Int(Date().timeIntervalSince1970)
        let since = now - 14 * 86_400
        guard let rows = try? await store.workouts(deviceId: deviceId, from: since, to: now, limit: 200)
        else { return }
        let hrMax = Double(profile.hrMax)
        var updated: [WorkoutRow] = []

        for row in rows where row.source == "manual"
            && (ManualWorkoutRescore.looksUnderScored(currentKcal: row.energyKcal) || row.strain == nil) {
            guard let samples = try? await store.hrSamples(deviceId: deviceId, from: row.startTs,
                                                           to: row.endTs, limit: 20_000),
                  let s = ManualWorkoutRescore.scored(windowSamples: samples, profile: up, hrMax: hrMax,
                                                      restingHR: restingHR,
                                                      effortMethod: effortMethod),
                  ManualWorkoutRescore.improves(s, over: row.energyKcal, currentStrain: row.strain,
                                                allowStrainOnlyFill: true)
            else { continue }

            let kcalBeatsStored = (s.kcal ?? 0) > (row.energyKcal ?? 0) + ManualWorkoutRescore.improvementMarginKcal
            let energyKcal = kcalBeatsStored ? s.kcal : row.energyKcal
            updated.append(WorkoutRow(
                startTs: row.startTs, endTs: row.endTs, sport: row.sport, source: row.source,
                durationS: row.durationS, energyKcal: energyKcal, avgHr: s.avgHr, maxHr: s.maxHr,
                strain: s.strain, distanceM: row.distanceM, zonesJSON: row.zonesJSON, notes: row.notes,
                steps: row.steps))
        }
        if !updated.isEmpty { _ = try? await store.upsertWorkouts(updated, deviceId: deviceId) }
    }

    static func recomputeRecoveryDaily(_ daily: DailyMetric, nightlySkinTempC: Double?,
                                       baselines: AnalyticsEngine.ProfileBaselines) -> DailyMetric {
        let skinDev = recomputeSkinTempDev(nightlySkinTempC, baselines.skinTemp)
        let input = daily.with(recovery: daily.recovery, skinTempDevC: skinDev, skinTempC: nightlySkinTempC)
        return input.with(recovery: recomputeRecovery(input, baselines), skinTempDevC: skinDev,
                          skinTempC: nightlySkinTempC)
    }

    private static func legacyScoreSnapshots(
        store: WhoopStore, computedId: String, from: String, to: String,
        fresh: [DailyMetric], ownerByDay: [String: String],
        nowLocalMidnight: Int, now: Int, offsetSec: Int, maxDays: Int,
        strictCanonicalAlias: Bool
    ) async -> [String: LegacyScoreSnapshot] {
        let existing = (try? await store.dailyMetrics(deviceId: computedId, from: from, to: to)) ?? []
        let existingByDay = Dictionary(existing.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        var snapshots: [String: LegacyScoreSnapshot] = [:]
        for day in fresh {
            guard day.avgHrv == nil, let old = existingByDay[day.day], let oldHrv = old.avgHrv,
                  let owner = ownerByDay[day.day] else { continue }
            var dayStart: Int?
            for offset in 0..<maxDays {
                let candidate = nowLocalMidnight - offset * 86_400
                if AnalyticsEngine.dayString(candidate, offsetSec: offsetSec) == day.day {
                    dayStart = candidate
                    break
                }
            }
            guard let dayStart else { continue }
            let readFrom = dayStart - StreamReadCap.lookbackSeconds
            let readTo = sleepReadWindowEnd(dayStart: dayStart, nowLocalMidnight: nowLocalMidnight, now: now)
            let alias = strictCanonicalAlias && owner == Repository.whoopSource
            guard (try? await store.legacyWhoop5RRWithheld(
                deviceId: owner, from: readFrom, to: readTo,
                unlabelledAliasOfWhoop5: alias)) == true else { continue }
            snapshots[day.day] = LegacyScoreSnapshot(
                avgHrv: oldHrv, recovery: old.recovery,
                respRateBpm: old.respRateBpm, avgSdnn: old.avgSdnn,
                recoverySource: try? await store.scoreInputSource(
                    deviceId: computedId, day: day.day, key: "recovery"))
        }
        return snapshots
    }

    private static func recomputeRecovery(_ daily: DailyMetric, _ baselines: AnalyticsEngine.ProfileBaselines) -> Double? {
        guard let hrvVal = daily.avgHrv, let rhrVal = daily.restingHr, let hrvBase = baselines.hrv else { return nil }

        let restQuality = AnalyticsEngine.Rest.shownComposite(daily: daily).map { $0 / 100.0 } ?? daily.efficiency
        return RecoveryScorer.recovery(hrv: hrvVal, rhr: Double(rhrVal), resp: daily.respRateBpm,
                                       hrvBaseline: hrvBase, rhrBaseline: baselines.restingHR,
                                       respBaseline: baselines.resp, sleepPerf: restQuality,
                                       skinTempDev: daily.skinTempDevC)
    }

    private func recomputeChargeDrivers(_ daily: DailyMetric,
                                        _ baselines: AnalyticsEngine.ProfileBaselines) -> [ChargeDriver] {
        guard let hrvVal = daily.avgHrv, let rhrVal = daily.restingHr, let hrvBase = baselines.hrv else {
            return []
        }
        let restQuality = AnalyticsEngine.Rest.shownComposite(daily: daily).map { $0 / 100.0 } ?? daily.efficiency
        return RecoveryScorer.chargeDrivers(hrv: hrvVal, rhr: Double(rhrVal), resp: daily.respRateBpm,
                                            hrvBaseline: hrvBase, rhrBaseline: baselines.restingHR,
                                            respBaseline: baselines.resp, sleepPerf: restQuality,
                                            skinTempDev: daily.skinTempDevC)
    }

    private func recoveryTraceLines(_ daily: DailyMetric, _ baselines: AnalyticsEngine.ProfileBaselines) -> [String] {
        guard let hrvVal = daily.avgHrv, let rhrVal = daily.restingHr, let hrvBase = baselines.hrv else {
            return ["charge day=\(daily.day) nilScore reason=missingInput "
                + "(hrv/rhr/hrvBaseline required)"]
        }
        let restQuality = AnalyticsEngine.Rest.shownComposite(daily: daily).map { $0 / 100.0 } ?? daily.efficiency
        let (_, trace) = RecoveryScorer.recoveryTrace(
            hrv: hrvVal, rhr: Double(rhrVal), resp: daily.respRateBpm,
            hrvBaseline: hrvBase, rhrBaseline: baselines.restingHR,
            respBaseline: baselines.resp, sleepPerf: restQuality,
            skinTempDev: daily.skinTempDevC)

        return trace.map { line in
            let body = line.hasPrefix("charge ") ? String(line.dropFirst("charge ".count)) : line
            return "charge day=\(daily.day) " + body
        }
    }

    struct WatchScoredDay: Equatable {
        let day: String
        let recovery: Double?
        let confidence: ScoreConfidence
    }

    nonisolated static func watchRecoveries(appleRows: [DailyMetric],
                                strapRecoveryDays: Set<String> = [],
                                allTerms: Bool = false) -> [WatchScoredDay] {
        let rows = appleRows.sorted { $0.day < $1.day }
        var out: [WatchScoredDay] = []
        for (i, row) in rows.enumerated() where !strapRecoveryDays.contains(row.day) {

            let prior = rows[..<i]
            let sdnnHistory = prior.compactMap { $0.avgHrv }
            let rhrHistory = prior.compactMap { $0.restingHr.map(Double.init) }

            let res = allTerms
                ? WatchRecovery.compute(todaySDNN: row.avgHrv, todayRHR: row.restingHr,
                                        sdnnHistory: sdnnHistory, rhrHistory: rhrHistory,
                                        todayResp: row.respRateBpm, respHistory: prior.compactMap { $0.respRateBpm },
                                        sleepPerf: AnalyticsEngine.Rest.shownComposite(daily: row).map { $0 / 100 }
                                            ?? row.efficiency,
                                        skinTempDev: row.skinTempDevC)
                : WatchRecovery.compute(todaySDNN: row.avgHrv,
                                        todayRHR: row.restingHr,
                                        sdnnHistory: sdnnHistory,
                                        rhrHistory: rhrHistory)
            out.append(WatchScoredDay(day: row.day, recovery: res.recovery, confidence: res.confidence))
        }
        return out
    }

    static func editedRowsForDay(_ editedRows: [CachedSleepSession], day: String,
                                 tzOffsetSeconds: Int) -> [CachedSleepSession] {
        editedRows.filter { AnalyticsEngine.dayString($0.endTs, offsetSec: tzOffsetSeconds) == day }
    }

    private func sleepEditedDaily(_ daily: DailyMetric, detected: [CachedSleepSession],
                                 editsByStart: [Int: CachedSleepSession],
                                 habitualMidsleepSec: Int?) -> DailyMetric {
        guard !editsByStart.isEmpty else { return daily }
        let detectedTuples = detected.map { (startTs: $0.startTs, stagesJSON: $0.stagesJSON) }
        let editedStages = editsByStart.mapValues { $0.stagesJSON }

        let detectedStarts = Set(detected.map { $0.startTs })
        let manualTuples = editsByStart
            .filter { !detectedStarts.contains($0.key) }
            .map { (startTs: $0.key, stagesJSON: $0.value.stagesJSON) }

        var onsetByStart: [Int: Int] = [:]
        for d in detected {
            onsetByStart[d.startTs] = editsByStart[d.startTs]?.effectiveStartTs ?? d.effectiveStartTs
        }
        for (start, edit) in editsByStart where !detectedStarts.contains(start) {
            onsetByStart[start] = edit.effectiveStartTs
        }
        guard let r = SleepStageTotals.dailyAggregateHonoringEdits(detected: detectedTuples,
                                                                   edited: editedStages,
                                                                   manual: manualTuples,
                                                                   onsetByStart: onsetByStart,
                                                                   offsetSec: TimeZone.current.secondsFromGMT(),
                                                                   habitualMidsleepSec: habitualMidsleepSec),
              r.editApplied else { return daily }
        let agg = r.sleep
        return daily.with(totalSleepMin: agg.totalSleepMin, efficiency: agg.efficiency,
                          deepMin: agg.deepMin, remMin: agg.remMin, lightMin: agg.lightMin)
    }

    private static func recomputeSkinTempDev(_ nightly: Double?, _ base: BaselineState?) -> Double? {
        guard let v = nightly, let b = base, b.usable else { return nil }
        return (Baselines.deviation(v, state: b).delta * 100.0).rounded() / 100.0
    }

    nonisolated static func bandSleepStateSamples(computedId: String, from: Int, to: Int,
                                                  store: WhoopStore) async -> [(ts: Int, state: Int)] {
        let epochS = 30

        let sessions = SleepSessionDedup.dedupe(
            (try? await store.sleepSessions(deviceId: computedId, from: from, to: to,
                                            limit: 4000)) ?? []).kept

        let stateByStart = (try? await store.sessionSleepStates(deviceId: computedId,
                                                                from: from, to: to)) ?? [:]
        var samples: [(ts: Int, state: Int)] = []
        for s in sessions {
            guard let states = stateByStart[s.startTs], !states.isEmpty else { continue }
            for (i, st) in states.enumerated() {
                samples.append((ts: s.startTs + i * epochS, state: st))
            }
        }
        return samples
    }

    static func computeHabitualSleep(
        store: WhoopStore, importedId: String, computedId: String,
        windowStart: Int, windowEnd: Int, finishedBefore: Int, offsetSec: Int, nightsLookbackDays: Int = 0
    ) async -> (midsleepSec: Int?, nightlyHours: [Double], sessions: [(start: Int, end: Int)],
                nights: [(day: String, hours: Double)]) {
        let readStart = windowStart - max(0, nightsLookbackDays) * 86_400
        let importedAll = (try? await store.sleepSessions(deviceId: importedId, from: readStart,
                                                          to: windowEnd, limit: 8000)) ?? []
        let computedAll = (try? await store.sleepSessions(deviceId: computedId, from: readStart,
                                                          to: windowEnd, limit: 8000)) ?? []
        let nights = Self.longestNights(SleepSessionDedup.dedupe(importedAll + computedAll).kept
            .filter { $0.endTs < finishedBefore }, offsetSec: offsetSec)
        let imported = importedAll.filter { $0.startTs >= windowStart }
        let computed = computedAll.filter { $0.startTs >= windowStart }

        let merged = SleepSessionDedup.dedupe(imported + computed).kept.filter { $0.endTs < finishedBefore }

        var longestByDay: [String: (span: Int, tstHours: Double)] = [:]
        let blocks = merged.compactMap { s -> SleepStageTotals.HistoryBlock? in
            let start = s.effectiveStartTs, end = s.endTs
            guard end > start else { return nil }
            let mid = start + (end - start) / 2
            let dayKey = AnalyticsEngine.dayString(mid, offsetSec: offsetSec)
            let span = end - start
            if span > (longestByDay[dayKey]?.span ?? 0) {
                let eff = s.efficiency.flatMap { (0.0 < $0 && $0 <= 1.0) ? $0 : nil } ?? 0.9
                longestByDay[dayKey] = (span, Double(span) / 3600.0 * eff)
            }
            return SleepStageTotals.HistoryBlock(start: start, end: end, dayKey: dayKey)
        }
        let midsleep = SleepStageTotals.habitualMidsleepSec(blocks, offsetSec: offsetSec)

        let nightlyHours = longestByDay.keys.sorted().compactMap { longestByDay[$0]?.tstHours }
        return (midsleep, nightlyHours, blocks.map { (start: $0.start, end: $0.end) }, nights)
    }

    nonisolated static func longestNights(_ sessions: [CachedSleepSession], offsetSec: Int) -> [(day: String, hours: Double)] {
        var longest: [String: (span: Int, hours: Double)] = [:]
        for s in sessions {
            let start = s.effectiveStartTs, end = s.endTs
            guard end > start else { continue }
            let day = AnalyticsEngine.dayString(start + (end - start) / 2, offsetSec: offsetSec)
            if end - start > (longest[day]?.span ?? 0) {
                let eff = s.efficiency.flatMap { (0.0 < $0 && $0 <= 1.0) ? $0 : nil } ?? 0.9
                longest[day] = (end - start, Double(end - start) / 3600.0 * eff)
            }
        }
        return longest.keys.sorted().compactMap { day in longest[day].map { (day: day, hours: $0.hours) } }
    }

    nonisolated static func baseNeedMinutesByDay(days: [String], nights: [(day: String, hours: Double)], age: Int?,
                                     manualMinutes: Double?) -> [String: Double] {
        guard manualMinutes == nil else { return [:] }
        var out: [String: Double] = [:]
        for day in days {
            guard let from = ChargeBaselines.dayKey(day, plus: -90) else { continue }
            let before = nights.filter { $0.day >= from && $0.day < day }.map(\.hours)
            out[day] = AnalyticsEngine.Rest.personalizedNeedHours(nightlyHours: before, age: age) * 60
        }
        return out
    }

    nonisolated static func midnightUtc(_ ts: Int) -> Int { ts - floorMod(ts, 86_400) }

    nonisolated static func midnightLocal(_ ts: Int, offsetSec: Int) -> Int {
        ts - floorMod(ts + offsetSec, 86_400)
    }

    nonisolated static func localDay(daysBefore: Int, nowLocalMidnight: Int, nowOffset: Int,
                                     offsetAt: (Int) -> Int = IntelligenceEngine.deviceOffset(at:)) -> (start: Int, offsetSec: Int) {
        let naive = nowLocalMidnight - daysBefore * 86_400
        let dayOffset = offsetAt(naive + 43_200)
        return (naive - (dayOffset - nowOffset), dayOffset)
    }

    nonisolated static func deviceOffset(at ts: Int) -> Int {
        TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(ts)))
    }

    nonisolated static func importedDayEffort(store: WhoopStore, deviceId: String, day: String,
                                              restingHr: Int?, maxHR: Double?, sex: String,
                                              method: StrainScorer.Method) async -> (effort: Double?, wornSeconds: Double)? {
        let offset = utcOffset(forDayKey: day)
        let parts = day.split(separator: "-").compactMap { Int($0) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard parts.count == 3,
              let midnight = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return nil
        }
        let start = Int(midnight.timeIntervalSince1970) - offset
        let end = start + 86_400
        guard let hr = try? await store.hrSamples(deviceId: deviceId, from: start, to: end - 1, limit: 200_000),
              !hr.isEmpty else { return nil }
        let effort = DayStrainScorer.score(hr, maxHR: maxHR,
                                           restingHR: restingHr.map(Double.init) ?? StrainScorer.defaultRestingHR,
                                           method: method, sex: sex, day: day, endTimestamp: Double(end))
        return (effort, Calories.wornSeconds(hr))
    }

    nonisolated static func utcOffset(forDayKey day: String,
                                      offsetAt: (Int) -> Int = IntelligenceEngine.deviceOffset(at:)) -> Int {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard parts.count == 3,
              let start = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
            return offsetAt(Int(Date().timeIntervalSince1970))
        }
        return offsetAt(Int(start.timeIntervalSince1970) + 43_200)
    }

    nonisolated private static func floorMod(_ a: Int, _ b: Int) -> Int {
        let r = a % b
        return (r != 0 && (r < 0) != (b < 0)) ? r + b : r
    }
}

extension DailyMetric {

    func with(avgHrv hrv: Double, recovery r: Double?, respRateBpm resp: Double?,
              avgSdnn sdnn: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin,
                    remMin: remMin, lightMin: lightMin, disturbances: disturbances, restingHr: restingHr,
                    avgHrv: hrv, recovery: r, strain: strain, exerciseCount: exerciseCount,
                    spo2Pct: spo2Pct, skinTempDevC: skinTempDevC, respRateBpm: resp,
                    steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: sdnn, skinTempC: skinTempC,
                    sleepHrOnly: sleepHrOnly)
    }

    func with(recovery r: Double?, skinTempDevC sd: Double?, skinTempC sa: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin,
                    remMin: remMin, lightMin: lightMin, disturbances: disturbances, restingHr: restingHr,
                    avgHrv: avgHrv, recovery: r, strain: strain, exerciseCount: exerciseCount,
                    spo2Pct: spo2Pct, skinTempDevC: sd, respRateBpm: respRateBpm,
                    steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, skinTempC: sa,
                    sleepHrOnly: sleepHrOnly)
    }

    func with(strain s: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin,
                    remMin: remMin, lightMin: lightMin, disturbances: disturbances, restingHr: restingHr,
                    avgHrv: avgHrv, recovery: recovery, strain: s, exerciseCount: exerciseCount,
                    spo2Pct: spo2Pct, skinTempDevC: skinTempDevC, respRateBpm: respRateBpm,
                    steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, skinTempC: skinTempC,
                    sleepHrOnly: sleepHrOnly)
    }

    func with(totalSleepMin tsm: Double?, efficiency eff: Double?,
              deepMin dm: Double?, remMin rm: Double?, lightMin lm: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: tsm, efficiency: eff, deepMin: dm, remMin: rm, lightMin: lm,
                    disturbances: disturbances, restingHr: restingHr, avgHrv: avgHrv, recovery: recovery,
                    strain: strain, exerciseCount: exerciseCount, spo2Pct: spo2Pct,
                    skinTempDevC: skinTempDevC, respRateBpm: respRateBpm, steps: steps,
                    activeKcalEst: activeKcalEst, spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn,
                    skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }
}

extension IntelligenceEngine {

    nonisolated static func supersededSleep(stored: [CachedSleepSession], fresh: [CachedSleepSession],
                                skipWindows: [(start: Int, end: Int)], tzOffset: Int) -> [CachedSleepSession] {
        let freshStarts = Set(fresh.map { $0.startTs })
        let freshDays = Set(fresh.map { AnalyticsEngine.dayString($0.endTs, offsetSec: tzOffset) })
        return stored.filter { s in
            !s.userEdited && !freshStarts.contains(s.startTs)
                && freshDays.contains(AnalyticsEngine.dayString(s.endTs, offsetSec: tzOffset))
                && !fresh.contains { $0.startTs < s.endTs && s.startTs < $0.endTs }
                && !skipWindows.contains { $0.start < s.endTs && s.startTs < $0.end }
        }
    }
}
