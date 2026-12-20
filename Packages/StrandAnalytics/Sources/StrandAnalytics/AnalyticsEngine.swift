import Foundation
import WhoopProtocol
import WhoopStore
@preconcurrency import WhoopStore

public enum AnalyticsEngine {

    public static func offWristIntervals(events: [WhoopEvent], windowEnd: Int,
                                         hr: [HRSample] = []) -> [(start: Int, end: Int)] {
        let wear = events
            .filter { $0.kind.hasPrefix("WRIST_OFF") || $0.kind.hasPrefix("WRIST_ON") }
            .sorted { $0.ts < $1.ts }
        var intervals: [(start: Int, end: Int)] = []
        var offStart: Int? = nil
        var lastOff: Int? = nil
        for e in wear where e.ts <= windowEnd {
            if e.kind.hasPrefix("WRIST_OFF") {
                if offStart == nil { offStart = e.ts }
                lastOff = e.ts
            } else {
                if let s = offStart, e.ts > s { intervals.append((start: s, end: e.ts)) }
                offStart = nil
            }
        }
        if let s = offStart, windowEnd > s {
            let end = WristWearRecovery.firstSustainedHR(hr, after: lastOff ?? s, before: windowEnd)
                ?? windowEnd
            if end > s { intervals.append((start: s, end: end)) }
        }
        return intervals
    }

    public struct ProfileBaselines: Sendable {
        public let hrv: BaselineState?
        public let restingHR: BaselineState?
        public let resp: BaselineState?
        public let skinTemp: BaselineState?
        public init(hrv: BaselineState? = nil, restingHR: BaselineState? = nil,
                    resp: BaselineState? = nil, skinTemp: BaselineState? = nil) {
            self.hrv = hrv; self.restingHR = restingHR; self.resp = resp
            self.skinTemp = skinTemp
        }
    }

    public struct DayResult: Codable {

        public var rhinoAccepted: Int? = nil
        public var rhinoTotal: Int? = nil
        public let daily: DailyMetric

        public let sleepSessions: [SleepSession]

        public let cachedSleep: [CachedSleepSession]

        public let workouts: [ExerciseSession]

        public let detectionFunnel: WorkoutDetector.DetectionFunnel?

        public let recovery: Double?

        public let chargeDrivers: [ChargeDriver]

        public let skinTempRelative: SkinTempRelative?

        public let strain: Double?

        public let restScore: Double?

        public let chargeConfidence: ScoreConfidence
        public let effortConfidence: ScoreConfidence
        public let restConfidence: ScoreConfidence

        public let nightlySkinTempC: Double?

        public let strapWornSeconds: Double?

        public let sessionMotionByStart: [Int: [Double]]

        public let sessionSleepStateByStart: [Int: [Int]]

        public let mainNightBlocks: [SleepStageTotals.NightBlock]

        public init(daily: DailyMetric, sleepSessions: [SleepSession],
                    cachedSleep: [CachedSleepSession], workouts: [ExerciseSession],
                    recovery: Double?, strain: Double?, nightlySkinTempC: Double? = nil,
                    restScore: Double? = nil,
                    chargeConfidence: ScoreConfidence = .calibrating,
                    effortConfidence: ScoreConfidence = .calibrating,
                    restConfidence: ScoreConfidence = .calibrating,
                    sessionMotionByStart: [Int: [Double]] = [:],
                    sessionSleepStateByStart: [Int: [Int]] = [:],
                    chargeDrivers: [ChargeDriver] = [],
                    skinTempRelative: SkinTempRelative? = nil,
                    detectionFunnel: WorkoutDetector.DetectionFunnel? = nil,
                    mainNightBlocks: [SleepStageTotals.NightBlock] = [],
                    strapWornSeconds: Double? = nil) {
            self.daily = daily; self.sleepSessions = sleepSessions
            self.strapWornSeconds = strapWornSeconds
            self.mainNightBlocks = mainNightBlocks
            self.cachedSleep = cachedSleep; self.workouts = workouts
            self.detectionFunnel = detectionFunnel
            self.recovery = recovery; self.strain = strain
            self.chargeDrivers = chargeDrivers
            self.skinTempRelative = skinTempRelative
            self.nightlySkinTempC = nightlySkinTempC
            self.restScore = restScore
            self.chargeConfidence = chargeConfidence
            self.effortConfidence = effortConfidence
            self.restConfidence = restConfidence
            self.sessionMotionByStart = sessionMotionByStart
            self.sessionSleepStateByStart = sessionSleepStateByStart
        }
    }

    private static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public static func dayString(_ ts: Int) -> String {
        isoDay.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    public static func dayString(_ ts: Int, offsetSec: Int) -> String {
        dayString(ts + offsetSec)
    }

    static func dayStartUtcSeconds(_ day: String) -> Int {
        Int(isoDay.date(from: day)?.timeIntervalSince1970 ?? 0)
    }

    public static func daySliceFromNight<T>(_ night: [T],
                                            nightLo: Int, nightHi: Int,
                                            dayLo: Int, dayHi: Int,
                                            limit: Int = Int.max,
                                            ts: (T) -> Int) -> [T]? {
        guard dayLo >= nightLo, dayHi <= nightHi, night.count < limit else { return nil }
        return night.filter { ts($0) >= dayLo && ts($0) <= dayHi }
    }

    public static func encodeStages(_ stages: [StageSegment]) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(stages) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decodeStages(_ json: String?) -> [StageSegment] {
        guard let json, let data = json.data(using: .utf8),
              let stages = try? JSONDecoder().decode([StageSegment].self, from: data) else { return [] }
        return stages
    }

    public static func sleepSession(fromProvided c: CachedSleepSession) -> SleepSession? {
        let stages = decodeStages(c.stagesJSON)
        guard !stages.isEmpty else { return nil }
        let efficiency: Double
        if let e = c.efficiency {
            efficiency = e
        } else if let m = SleepStageTotals.minutes(fromStagesJSON: c.stagesJSON), m.inBed > 0 {
            efficiency = m.asleep / m.inBed
        } else {
            efficiency = 0
        }
        return SleepSession(start: c.effectiveStartTs, end: c.endTs, efficiency: efficiency,
                            stages: stages, restingHR: c.restingHr, avgHRV: c.avgHrv)
    }

    public static func vendorRespRateBpm(_ rows: [RespSample],
                                         sessions: [(start: Int, end: Int)]) -> Double? {
        guard !rows.isEmpty, !sessions.isEmpty else { return nil }
        let inSession = rows.filter { r in sessions.contains { r.ts >= $0.start && r.ts <= $0.end } }
        guard let first = inSession.map(\.ts).min(), let last = inSession.map(\.ts).max(),
              last - first >= vendorRespMinSpanS else { return nil }
        let median = HRVAnalyzer.median(inSession.map { OuraRespScale.breathsPerMin(raw: $0.raw) })
        return SleepStager.respPlausibleRangeBpm.contains(median) ? median : nil
    }

    public static let vendorRespMinSpanS = 3_600

    public static func analyzeDay(day: String,

                                  strainDiag: ((String) -> Void)? = nil,
                                  hr: [HRSample] = [],
                                  rr: [RRInterval] = [],
                                  resp: [RespSample] = [],

                                  vendorResp: [RespSample] = [],
                                  gravity: [GravitySample] = [],
                                  steps: [StepSample] = [],

                                  dayHr: [HRSample]? = nil,

                                  dayHrEndTimestamp: Double? = nil,
                                  daySteps: [StepSample]? = nil,

                                  stepExclusions: [Range<Int>] = [],
                                  dayGravity: [GravitySample]? = nil,

                                  skinTemp: [SkinTempSample] = [],

                                  skinTempFamily: DeviceFamily = .whoop5,

                                  skinTempAnchorRaw: Double? = nil,

                                  skinTempWornToleranceSec: Int = 0,

                                  spo2: [SpO2Sample] = [],
                                  profile: UserProfile,
                                  baselines: ProfileBaselines = ProfileBaselines(),
                                  maxHROverride: Double? = nil,

                                  tzOffsetSeconds: Int = 0,

                                  wristOff: [(start: Int, end: Int)] = [],

                                  sleepNeedHours: Double = Rest.defaultNeedHours,
                                  sleepConsistency: Double? = nil,

                                  habitualMidsleepSec: Int? = nil,

                                  bandSleepState: [(ts: Int, state: Int)] = [],

                                  alarmRings: [Int] = [],

                                  useSleepStagerV2: Bool = false,

                                  useMotionAwareWake: Bool = false,

                                  mixNightTimes: Bool = false,
                                  phoneUse: [(start: Int, end: Int)] = [],

                                  providedSleep: [SleepSession] = [],

                                  sleepProvenance: SleepProvenance = .measured,

                                  traceSink: ((String) -> Void)? = nil,

                                  hrvTraceSink: ((String) -> Void)? = nil,

                                  hrvWindowDetail: Bool = false,

                                  deepHrvWindow: Bool = false,

                                  effortMethod: StrainScorer.Method = .edwards) -> DayResult {

        let dayStartUtc = dayStartUtcSeconds(day)
        let dayEndUtc = dayStartUtc + 86_400
        func tsInDay(_ ts: Int) -> Bool { (ts + tzOffsetSeconds) >= dayStartUtc && (ts + tzOffsetSeconds) < dayEndUtc }

        let detectedSessions = SleepStager.detectSleep(hr: hr, rr: rr, resp: resp, gravity: gravity,
                                                  tzOffsetSeconds: tzOffsetSeconds, wristOff: wristOff,
                                                  bandSleepState: bandSleepState,
                                                  useSleepStagerV2: useSleepStagerV2,
                                                  alarmRings: alarmRings,
                                                  traceSink: traceSink)

        let wakeRefinedSessions = useMotionAwareWake
            ? detectedSessions.map { WakeMotionRefinement.refine($0, grav: gravity, steps: steps) }
            : detectedSessions
        let refinedSessions = mixNightTimes
            ? wakeRefinedSessions.map {
                NightTimesMix.apply($0, hr: hr, rr: rr, gravity: gravity, band: bandSleepState, steps: steps,
                                    skinTemp: skinTemp, phone: phoneUse)
            }
            : wakeRefinedSessions

        let allSessions: [SleepSession]
        if providedSleep.isEmpty {
            allSessions = refinedSessions
        } else {
            let rrSorted = rr.sortedByTsStable()
            let enrichedProvided: [SleepSession] = providedSleep.map { s in

                guard s.restingHR == nil || s.avgHRV == nil else { return s }
                let rhr = s.restingHR ?? SleepStager.sessionRestingHR(start: s.start, end: s.end, hr: hr)
                let hrv = s.avgHRV ?? SleepStager.sessionAvgHRV(start: s.start, end: s.end, rr: rrSorted)

                return SleepSession(start: s.start, end: s.end, efficiency: s.efficiency,
                                    stages: s.stages, restingHR: rhr, avgHRV: hrv, hrOnly: s.hrOnly)
            }
            let keptDetected = refinedSessions.filter { d in
                !enrichedProvided.contains { $0.start < d.end && d.start < $0.end }
            }
            allSessions = keptDetected + enrichedProvided
        }

        let matched = allSessions.filter { tsInDay($0.end) }

        let mainGroupIdx = SleepStageTotals.mainNightGroupIndices(
            matched.map { SleepStageTotals.NightBlock(start: $0.start, end: $0.end) },
            offsetSec: tzOffsetSeconds, habitualMidsleepSec: habitualMidsleepSec) ?? []
        let mainGroup: [SleepSession] = mainGroupIdx.map { matched[$0] }

        var deepS = 0.0, remS = 0.0, lightS = 0.0, tstS = 0.0
        var inBedS = 0.0, effWeighted = 0.0
        var disturbances = 0

        var coveredS = 0.0, spanS = 0.0
        for s in mainGroup {
            let m = SleepStager.hypnogramMetrics(s)
            let inBed = Double(s.end - s.start)
            inBedS += inBed
            effWeighted += s.efficiency * inBed
            spanS += inBed
            for seg in s.stages where seg.end > seg.start { coveredS += Double(seg.end - seg.start) }
            deepS += m.deepMin * 60.0
            remS += m.remMin * 60.0
            lightS += m.lightMin * 60.0
            tstS += m.tstS
            disturbances += m.disturbances
        }
        let stageCoverage = HypnogramCoverage.fraction(coveredSeconds: coveredS, spanSeconds: spanS)

        let gapAwakeS = SleepStageTotals.interFragmentAwakeSeconds(mainGroup.map { (start: $0.start, end: $0.end) })
        if gapAwakeS > 0 {
            inBedS += gapAwakeS
            disturbances += 1
        }
        let efficiency = inBedS > 0 ? effWeighted / inBedS : 0.0

        let hasStagedSleep = (deepS + remS) > 0
        let restScore: Double? = tstS <= 0 ? nil : Rest.composite(
            tstSeconds: tstS,
            inBedSeconds: inBedS,
            efficiency: efficiency,
            restorativeSeconds: deepS + remS,
            needHours: sleepNeedHours,
            consistency: sleepConsistency,
            deepSeconds: deepS)

        let gravitySparse = SleepStager.isGravitySparse(gravity, hr: hr)

        if let traceSink, !matched.isEmpty {
            if restScore != nil {
                traceSink(Rest.subScoreLine(
                    tstSeconds: tstS, inBedSeconds: inBedS, efficiency: efficiency,
                    restorativeSeconds: deepS + remS, needHours: sleepNeedHours,
                    consistency: sleepConsistency, deepSeconds: deepS,
                    groupFragments: mainGroup.count, groupInBedSeconds: inBedS))
            }

            traceSink(AnalyticsEngine.sleepMotionLine(
                day: day, grav: gravity.count, hr: hr.count,
                sparse: gravitySparse,
                useSleepStagerV2: useSleepStagerV2, family: skinTempFamily))

            let mainStart = mainGroup.map { $0.start }.min() ?? matched.map { $0.start }.min() ?? 0
            traceSink(sleepProvenanceLine(provenance: sleepProvenance,
                                          hoursAsleepMin: tstS / 60.0,
                                          sourceRowId: String(mainStart)))

            let onsetHr = dayHr ?? hr
            if mainStart > 0,
               let baselineHr = AnalyticsEngine.medianBpm(onsetHr.map { $0.bpm }),
               let hrAtOnset = AnalyticsEngine.medianBpm(
                   onsetHr.filter { $0.ts >= mainStart && $0.ts < mainStart + AnalyticsEngine.onsetTraceWindowSec }
                     .map { $0.bpm }) {
                traceSink(AnalyticsEngine.sleepOnsetLine(onsetTs: mainStart,
                                                         hrAtOnsetBpm: hrAtOnset,
                                                         baselineHrBpm: baselineHr))
            }
        }

        let physiologyOnly = matched.filter { !$0.hrOnly }
        let physiologySessions = physiologyOnly.isEmpty ? matched : physiologyOnly

        let primarySession = physiologySessions.max(by: { ($0.end - $0.start) < ($1.end - $1.start) })
        let providedPrimaryRHR = primarySession
            .flatMap { p in providedSleep.first(where: { $0.start == p.start && $0.end == p.end })?.restingHR }
        let restingHRDaily: Int? = providedPrimaryRHR ?? primarySession?.restingHR

        // Preserve vendor-only nights without raw intervals.
        let rhino: RhinoNight.Result? = {
            guard !physiologySessions.isEmpty,
                  !rr.isEmpty || providedSleep.isEmpty else { return nil }
            let spans = physiologySessions.map { ($0.start, $0.end) }
            let deep = physiologySessions.flatMap { $0.stages }.filter { $0.stage == "deep" }
            return RhinoNight.analyze(rr.sortedByTsStable(), spans: spans) { center in
                !deepHrvWindow || deep.contains { center >= $0.start && center < $0.end }
            }
        }()
        let avgHRVDaily: Double? = {
            if let rhino { return rhino.value }
            if deepHrvWindow {

                let rrSorted = rr.sortedByTsStable()
                let deep = physiologySessions.flatMap { s in
                    SleepStager.sessionHrvWindows(start: s.start, end: s.end, rr: rrSorted, stages: s.stages)
                        .filter { $0.stage == "deep" }.compactMap { $0.rmssd }
                }
                return deep.isEmpty ? nil : deep.reduce(0, +) / Double(deep.count)
            }

            let mainNightRefused = mainGroup.contains { s in
                s.avgHRV == nil && SleepStager.sessionHrvOverCounted(start: s.start, end: s.end, rr: rr)
            }
            let hrvPool = mainNightRefused
                ? physiologySessions.filter { p in mainGroup.contains { $0.start == p.start && $0.end == p.end } }
                : physiologySessions
            let pairs = hrvPool.compactMap { s -> (Double, Double)? in
                s.avgHRV.map { ($0, Double(s.end - s.start)) }
            }
            guard !pairs.isEmpty else { return nil }
            let total = pairs.reduce(0.0) { $0 + $1.0 * $1.1 }
            let weight = pairs.reduce(0.0) { $0 + $1.1 }
            return weight > 0 ? total / weight : nil
        }()

        let avgSDNNDaily: Double? = {
            let inBed = rr.filter { r in physiologySessions.contains { r.ts >= $0.start && r.ts < $0.end } }
            return inBed.isEmpty ? nil : HRVAnalyzer.sdnnIndex(inBed, segmentSec: 300)
        }()

        if let hrvTraceSink {
            func r2(_ x: Double) -> Double { (x * 100).rounded() / 100 }

            let rrSorted = rr.sortedByTsStable()
            var allWin: [SleepStager.HrvWindow] = []
            for s in matched {
                let wins = SleepStager.sessionHrvWindows(start: s.start, end: s.end, rr: rrSorted, stages: s.stages)
                if hrvWindowDetail {
                    for w in wins {
                        let rm = w.rmssd.map { "\(r2($0))ms" } ?? "nil"
                        hrvTraceSink("hrv window t=\((w.startTs - s.start) / 60)min stage=\(w.stage) beats=\(w.cleanBeats) rmssd=\(rm)")
                    }
                }
                allWin.append(contentsOf: wins)
            }
            func meanMs(_ ws: [SleepStager.HrvWindow]) -> String {
                let v = ws.compactMap { $0.rmssd }
                return v.isEmpty ? "nil" : "\(r2(v.reduce(0, +) / Double(v.count)))ms"
            }
            let withR = allWin.filter { $0.rmssd != nil }
            let deepW = withR.filter { $0.stage == "deep" }
            let lastSws = SleepStager.lastDeepRun(allWin).filter { $0.rmssd != nil }

            let reported = avgHRVDaily.map { "\(r2($0))ms" } ?? "nil"

            let refused = !deepHrvWindow && avgHRVDaily == nil && !withR.isEmpty
                && physiologySessions.contains { s in
                    SleepStager.sessionHrvWindows(start: s.start, end: s.end, rr: rrSorted, stages: [])
                        .contains { $0.rmssd != nil }
                        && SleepStager.sessionAvgHRV(start: s.start, end: s.end, rr: rrSorted) == nil
                }
            hrvTraceSink("hrv nightSummary reported=\(reported) \(refused ? "refused=overCount " : "")wholeNight=\(meanMs(withR)) deepOnly=\(meanMs(deepW)) lastSWS=\(meanMs(lastSws)) nWin=\(withR.count) nDeep=\(deepW.count)")
        }

        let respRateDaily: Double? = {
            if let vendor = Self.vendorRespRateBpm(vendorResp,
                                                   sessions: matched.map { (start: $0.start, end: $0.end) }) {
                return vendor
            }
            let perSession = matched
                .map { SleepStager.respRateFromRR(rr, start: $0.start, end: $0.end) }
                .filter { $0.isFinite }
            return perSession.isEmpty ? nil : HRVAnalyzer.median(perSession)
        }()

        let sleepStart = matched.map { $0.start }.min()
        let sleepEnd = matched.map { $0.end }.max()

        let nightlySkinTempC = wornNightlySkinTempC(matched, hr: hr, skinTemp: skinTemp,
                                                    family: skinTempFamily, anchorRaw: skinTempAnchorRaw,
                                                    wornToleranceSec: skinTempWornToleranceSec)
        let skinTempDevC: Double? = nightlySkinTempC.flatMap { (v: Double) -> Double? in
            guard let b = baselines.skinTemp, b.usable else { return nil }
            return round2(Baselines.deviation(v, state: b).delta)
        }

        let nightlySpo2Raw = nightlySpo2RawMeans(matched, spo2: spo2)

        var recovery: Double? = nil

        var chargeDrivers: [ChargeDriver] = []
        if let hrvVal = avgHRVDaily, let rhrVal = restingHRDaily, let hrvBase = baselines.hrv {

            let sleepPerf = restScore.map { $0 / 100.0 }
            recovery = RecoveryScorer.recovery(
                hrv: hrvVal,
                rhr: Double(rhrVal),
                resp: respRateDaily,
                hrvBaseline: hrvBase,
                rhrBaseline: baselines.restingHR,
                respBaseline: baselines.resp,
                sleepPerf: sleepPerf,
                skinTempDev: skinTempDevC)

            chargeDrivers = RecoveryScorer.chargeDrivers(
                hrv: hrvVal,
                rhr: Double(rhrVal),
                resp: respRateDaily,
                hrvBaseline: hrvBase,
                rhrBaseline: baselines.restingHR,
                respBaseline: baselines.resp,
                sleepPerf: sleepPerf,
                skinTempDev: skinTempDevC)
        }

        let skinTempRelative = RecoveryScorer.skinTempRelative(deviationC: skinTempDevC)

        let effMaxHR: Double? = maxHROverride ?? MaxHeartRate.gellish(age: profile.age)
        let restForStrain = restingHRDaily.map(Double.init) ?? StrainScorer.defaultRestingHR

        let dayStrain = DayStrainScorer.score(dayHr ?? hr, maxHR: effMaxHR, restingHR: restForStrain,
                                           method: effortMethod, sex: profile.sex,
                                           diag: strainDiag, day: day,
                                           endTimestamp: dayHrEndTimestamp)

        if let strainDiag {
            let hrForPeak = dayHr ?? hr
            strainDiag(StrainScorer.dayCalibrationLine(

                day: day, hrmax: effMaxHR ?? Double(StrainScorer.defaultMaxHR()),
                hrmaxSource: maxHROverride != nil ? "override" : (profile.age > 0 ? "gellish" : "default"),
                tanaka: profile.age > 0 ? StrainScorer.tanakaHRmax(age: profile.age) : nil,
                observedPeak: hrForPeak.max(by: { $0.bpm < $1.bpm }).map { Double($0.bpm) },
                restingHR: restForStrain)

                + StrainScorer.sustainedPeakField(StrainScorer.sustainedPeak(hrForPeak))
                + StrainScorer.sustainedPeakSpanField(StrainScorer.sustainedPeakSpan(hrForPeak)))
        }

        var detectionFunnel: WorkoutDetector.DetectionFunnel? = nil
        let workouts = WorkoutDetector.detect(
            hr: dayHr ?? hr, gravity: dayGravity ?? gravity,
            restingHR: restingHRDaily.map(Double.init),

            maxHR: effMaxHR,
            age: profile.age > 0 ? profile.age : nil,
            profile: profile,

            effortMethod: effortMethod,
            funnel: { detectionFunnel = $0 })

        let strain = dayStrain

        let stepsTotal: Int? = {

            let inDay = (daySteps ?? steps).filter { tsInDay($0.ts) }
            guard let ticks = StepsCounter.stepsInWindow(inDay, excluding: stepExclusions) else { return nil }

            let scaled = Int((Double(ticks) / max(profile.stepTicksPerStep, 0.5)).rounded())
            return scaled > 0 ? scaled : nil
        }()

        let dayHrFiltered = (dayHr ?? hr).filter { tsInDay($0.ts) }
        let dayEnergy: Calories.DayEnergyEstimate? = dayHrFiltered.isEmpty ? nil : Calories.estimateDayEnergy(
            dayHrFiltered, profile: profile, hrmax: effMaxHR,
            restingHR: restingHRDaily.map(Double.init))
        let activeKcalEst: Double? = dayEnergy?.totalKcal

        let daily = DailyMetric(
            day: day,
            totalSleepMin: matched.isEmpty ? nil : tstS / 60.0,
            efficiency: matched.isEmpty ? nil : efficiency,
            deepMin: matched.isEmpty ? nil : deepS / 60.0,
            remMin: matched.isEmpty ? nil : remS / 60.0,
            lightMin: matched.isEmpty ? nil : lightS / 60.0,
            disturbances: matched.isEmpty ? nil : disturbances,
            restingHr: restingHRDaily,
            avgHrv: avgHRVDaily,
            recovery: recovery,
            strain: strain,
            exerciseCount: workouts.count,
            spo2Pct: nil,
            skinTempDevC: skinTempDevC,
            respRateBpm: respRateDaily,
            steps: stepsTotal,
            activeKcalEst: activeKcalEst,
            spo2Red: nightlySpo2Raw?.red,
            spo2Ir: nightlySpo2Raw?.ir,
            avgSdnn: avgSDNNDaily,

            skinTempC: nightlySkinTempC,

            sleepHrOnly: matched.isEmpty ? nil : matched.allSatisfy { $0.hrOnly })
        _ = sleepStart; _ = sleepEnd

        let cachedSleep = matched.map { s in
            CachedSleepSession(
                startTs: s.start, endTs: s.end,
                efficiency: s.efficiency,
                restingHr: s.restingHR,
                avgHrv: s.avgHRV,
                stagesJSON: encodeStages(s.stages),

                stagingSparse: gravitySparse)
        }

        var sessionMotionByStart: [Int: [Double]] = [:]
        for s in matched {
            let motion = SleepStager.sessionEpochMotion(start: s.start, end: s.end, grav: gravity)
            if !motion.isEmpty { sessionMotionByStart[s.start] = motion }
        }

        var sessionSleepStateByStart: [Int: [Int]] = [:]
        if !bandSleepState.isEmpty {
            for s in matched {
                let states = SleepStager.sessionEpochSleepState(start: s.start, end: s.end,
                                                                sleepState: bandSleepState)
                if !states.isEmpty { sessionSleepStateByStart[s.start] = states }
            }
        }

        let chargeConfidence = ScoreConfidence.charge(recovery: recovery, hrvBaseline: baselines.hrv)
        let effortConfidence = ScoreConfidence.effort(strain: strain, hrSampleCount: hr.count)

        let restConfidence = ScoreConfidence.rest(hasSession: !matched.isEmpty,
                                                  hasStagedSleep: hasStagedSleep,
                                                  asleepSeconds: tstS, restorativeSeconds: deepS + remS,
                                                  efficiency: efficiency, gravitySparse: gravitySparse,
                                                  stageCoverage: stageCoverage)

        var report = DayResult(daily: daily, sleepSessions: matched, cachedSleep: cachedSleep,
                         workouts: workouts, recovery: recovery, strain: strain,
                         nightlySkinTempC: nightlySkinTempC,
                         restScore: restScore,
                         chargeConfidence: chargeConfidence,
                         effortConfidence: effortConfidence,
                         restConfidence: restConfidence,
                         sessionMotionByStart: sessionMotionByStart,
                         sessionSleepStateByStart: sessionSleepStateByStart,
                         chargeDrivers: chargeDrivers,
                         skinTempRelative: skinTempRelative,
                         detectionFunnel: detectionFunnel,
                         mainNightBlocks: mainGroup.map { SleepStageTotals.NightBlock(start: $0.start, end: $0.end) },
                         strapWornSeconds: dayEnergy?.observedSeconds)
        report.rhinoAccepted = rhino?.accepted
        report.rhinoTotal = rhino?.eligible
        return report
    }

    public static func hrvDiagnosticRows(_ rr: [RRInterval], mainNight: [SleepStageTotals.NightBlock],
                                         fallback: [SleepStageTotals.NightBlock]) -> [RRInterval] {
        if mainNight.isEmpty {
            return rr.filter { r in fallback.contains { r.ts >= $0.start && r.ts < $0.end } }
        }
        return rr.filter { r in mainNight.contains { r.ts >= $0.start && r.ts <= $0.end } }
    }

    public enum Rest {

        public struct Personal: Sendable, Equatable {
            public let needHours: Double
            public let consistency: Double?

            public let nightNeedHoursByDay: [String: Double]

            public let nightConsistencyByDay: [String: Double]
            public init(needHours: Double, consistency: Double?, nightNeedHoursByDay: [String: Double] = [:],
                        nightConsistencyByDay: [String: Double] = [:]) {
                self.needHours = needHours; self.consistency = consistency
                self.nightNeedHoursByDay = nightNeedHoursByDay
                self.nightConsistencyByDay = nightConsistencyByDay
            }
        }
        private final class PersonalBox: @unchecked Sendable {
            let lock = NSLock(); var value: Personal?
        }
        private static let personalBox = PersonalBox()
        public static var personal: Personal? {
            get { personalBox.lock.lock(); defer { personalBox.lock.unlock() }; return personalBox.value }
            set { personalBox.lock.lock(); defer { personalBox.lock.unlock() }; personalBox.value = newValue }
        }

        public static func shownComposite(daily d: DailyMetric) -> Double? {
            let p = personal
            return composite(daily: d, needHours: p?.nightNeedHoursByDay[d.day] ?? p?.needHours ?? defaultNeedHours,
                             consistency: p?.nightConsistencyByDay[d.day] ?? p?.consistency)
        }

        public static let defaultNeedHours: Double = 8.0

        public static let restorativeTarget: Double = 0.50

        public static let deepShareTarget: Double = 0.13

        public static let deepFloorFactor: Double = 0.5

        public static let neutralConsistency: Double = 0.5

        public static let wDuration: Double = 0.50
        public static let wEfficiency: Double = 0.20
        public static let wRestorative: Double = 0.20
        public static let wConsistency: Double = 0.10

        public static let minNeedNights: Int = 7

        public static let maxNeedHours: Double = 9.5

        public static func populationNeedFloorHours(age: Int?) -> Double {
            guard let age, age > 0 else { return 8.0 }
            switch age {
            case ..<18: return 9.0
            default: return 8.0
            }
        }

        public static func personalizedNeedHours(nightlyHours: [Double], age: Int?) -> Double {
            let floor = populationNeedFloorHours(age: age)
            let xs = nightlyHours.filter { $0 > 0 }.sorted()
            guard xs.count >= minNeedNights else {
                return min(max(defaultNeedHours, floor), maxNeedHours)
            }

            let pos = 0.75 * Double(xs.count - 1)
            let lo = Int(pos), hi = min(lo + 1, xs.count - 1)
            let q = xs[lo] + (pos - Double(lo)) * (xs[hi] - xs[lo])
            return min(max(q, floor), maxNeedHours)
        }

        public static func composite(tstSeconds: Double,
                                     inBedSeconds: Double,
                                     efficiency: Double,
                                     restorativeSeconds: Double,
                                     needHours: Double,
                                     consistency: Double?,
                                     deepSeconds: Double? = nil) -> Double {
            func clamp01(_ x: Double) -> Double { max(0.0, min(1.0, x)) }

            let needSeconds = max(needHours, 0.1) * 3600.0
            let durationScore = clamp01(tstSeconds / needSeconds)
            let efficiencyScore = clamp01(efficiency)

            let deepFactor: Double = {
                guard let deep = deepSeconds, tstSeconds > 0, deepShareTarget > 0 else { return 1.0 }
                let adequacy = clamp01((deep / tstSeconds) / deepShareTarget)
                return deepFloorFactor + (1.0 - deepFloorFactor) * adequacy
            }()
            let restorativeScore = tstSeconds > 0
                ? clamp01((restorativeSeconds / tstSeconds) / restorativeTarget) * deepFactor
                : 0.0
            let consistencyScore = clamp01(consistency ?? neutralConsistency)

            let weighted = wDuration * durationScore
                + wEfficiency * efficiencyScore
                + wRestorative * restorativeScore
                + wConsistency * consistencyScore

            return (weighted * 10000.0).rounded() / 100.0
        }

        public static func composite(daily d: DailyMetric, needHours: Double = defaultNeedHours,
                                     consistency: Double? = nil) -> Double? {
            guard let tstMin = d.totalSleepMin, tstMin > 0, let eff = d.efficiency else { return nil }
            let tstSec = tstMin * 60.0
            let deepSec = (d.deepMin ?? 0) * 60.0
            let restorativeSec = (d.deepMin ?? 0) * 60.0 + (d.remMin ?? 0) * 60.0
            return composite(tstSeconds: tstSec, inBedSeconds: tstSec / max(eff, 0.01),
                             efficiency: eff, restorativeSeconds: restorativeSec,
                             needHours: needHours, consistency: consistency,
                             deepSeconds: deepSec)
        }
    }

    static func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }

    public static let minSkinTempSamples = 300

    static let skinTempMinC = 28.0
    static let skinTempMaxC = 42.0

    static func wornNightlySkinTempC(_ sessions: [SleepSession],
                                     hr: [HRSample],
                                     skinTemp: [SkinTempSample],
                                     family: DeviceFamily = .whoop5,

                                     anchorRaw: Double? = nil,
                                     minSamples: Int = minSkinTempSamples,

                                     wornToleranceSec: Int = 0) -> Double? {
        skinTempFunnel(sessions, hr: hr, skinTemp: skinTemp, family: family,
                       anchorRaw: anchorRaw, minSamples: minSamples,
                       wornToleranceSec: wornToleranceSec).mean
    }

    static func nightlySpo2RawMeans(_ sessions: [SleepSession], spo2: [SpO2Sample]) -> (red: Int, ir: Int)? {
        guard !sessions.isEmpty, !spo2.isEmpty else { return nil }
        var redSum = 0, irSum = 0, kept = 0
        for s in spo2 where sessions.contains(where: { $0.start <= s.ts && s.ts <= $0.end }) {
            redSum += s.red; irSum += s.ir; kept += 1
        }
        guard kept > 0 else { return nil }
        return (red: redSum / kept, ir: irSum / kept)
    }

    public static func nightlySpo2CandidateMean(_ sessions: [SleepSession],
                                         aux: [V18AuxSample]) -> (mean: Int, samples: Int)? {
        guard !sessions.isEmpty, !aux.isEmpty else { return nil }
        var sum = 0, kept = 0
        for a in aux {
            guard let v = a.auxByte82, (70...100).contains(v) else { continue }
            guard sessions.contains(where: { $0.start <= a.ts && a.ts <= $0.end }) else { continue }
            sum += v; kept += 1
        }
        guard kept > 0 else { return nil }
        return (mean: Int((Double(sum) / Double(kept)).rounded()), samples: kept)
    }

    public static let spo2SingleChannelPlausible = 50...110

    public static func nightlySpo2CeilingMean(_ sessions: [SleepSession],
                                        spo2: [SpO2Sample]) -> (mean: Int, samples: Int)? {
        guard !sessions.isEmpty, !spo2.isEmpty else { return nil }
        var sum = 0, kept = 0
        for s in spo2 {
            guard spo2SingleChannelPlausible.contains(s.red) else { continue }
            guard sessions.contains(where: { $0.start <= s.ts && s.ts <= $0.end }) else { continue }
            sum += min(s.red, 100); kept += 1
        }
        guard kept > 0 else { return nil }
        return (mean: Int((Double(sum) / Double(kept)).rounded()), samples: kept)
    }

    public static func primarySessionRestingHR(
        sessions: [SleepSession], hr: [HRSample],
        validBpm: ClosedRange<Int> = PrimarySessionRestingHR.defaultValidBpm,
        minValidSamples: Int = PrimarySessionRestingHR.defaultMinValidSamples) -> Double? {
        PrimarySessionRestingHR.meanHR(sessions: primarySessions(sessions: sessions, hr: hr),
                                       validBpm: validBpm, minValidSamples: minValidSamples)
    }

    public static func primarySessionRestingHRCoverage(
        sessions: [SleepSession], hr: [HRSample],
        validBpm: ClosedRange<Int> = PrimarySessionRestingHR.defaultValidBpm,
        minValidSamples: Int = PrimarySessionRestingHR.defaultMinValidSamples) -> PrimarySessionRestingHR.Coverage? {
        PrimarySessionRestingHR.coverage(sessions: primarySessions(sessions: sessions, hr: hr),
                                         validBpm: validBpm, minValidSamples: minValidSamples)
    }

    private static func primarySessions(sessions: [SleepSession], hr: [HRSample]) -> [PrimarySessionRestingHR.Session] {
        sessions.map { s in
            var low = 0, high = hr.count
            while low < high {
                let mid = (low + high) / 2
                if hr[mid].ts < s.start { low = mid + 1 } else { high = mid }
            }
            let first = low
            high = hr.count
            while low < high {
                let mid = (low + high) / 2
                if hr[mid].ts < s.end { low = mid + 1 } else { high = mid }
            }
            return PrimarySessionRestingHR.Session(
                durationSec: Double(s.end - s.start),
                bpm: hr[first..<low].map { $0.bpm })
        }
    }

    public static func primarySessionRestingHRWithCoverage(
        sessions: [SleepSession], hr: [HRSample],
        validBpm: ClosedRange<Int> = PrimarySessionRestingHR.defaultValidBpm,
        minValidSamples: Int = PrimarySessionRestingHR.defaultMinValidSamples)
        -> (mean: Double?, coverage: PrimarySessionRestingHR.Coverage?) {
        let built = primarySessions(sessions: sessions, hr: hr)
        return (PrimarySessionRestingHR.meanHR(sessions: built, validBpm: validBpm, minValidSamples: minValidSamples),
                PrimarySessionRestingHR.coverage(sessions: built, validBpm: validBpm, minValidSamples: minValidSamples))
    }

    public struct SkinTempFunnelDiagnostic: Equatable, Sendable {

        public let totalSamples: Int

        public let droppedNotWorn: Int

        public let droppedOutOfWindow: Int

        public let droppedOutOfRange: Int

        public let kept: Int

        public let minSamples: Int

        public let mean: Double?

        public let rawMin: Int?
        public let rawMedian: Int?
        public let rawMax: Int?

        public let inBandCount: Int

        public let resolvedAnchorRaw: Double?

        public let medianMappedC: Double?

        public init(totalSamples: Int, droppedNotWorn: Int, droppedOutOfWindow: Int,
                    droppedOutOfRange: Int, kept: Int, minSamples: Int, mean: Double?,
                    rawMin: Int? = nil, rawMedian: Int? = nil, rawMax: Int? = nil,
                    inBandCount: Int = 0, resolvedAnchorRaw: Double? = nil, medianMappedC: Double? = nil) {
            self.totalSamples = totalSamples; self.droppedNotWorn = droppedNotWorn
            self.droppedOutOfWindow = droppedOutOfWindow; self.droppedOutOfRange = droppedOutOfRange
            self.kept = kept; self.minSamples = minSamples; self.mean = mean
            self.rawMin = rawMin; self.rawMedian = rawMedian; self.rawMax = rawMax
            self.inBandCount = inBandCount; self.resolvedAnchorRaw = resolvedAnchorRaw
            self.medianMappedC = medianMappedC
        }

        public var isAbsent: Bool { mean == nil }

        public var summary: String {
            var s = "skin-temp-funnel: \(totalSamples) samples → kept \(kept)/\(minSamples) "
                + "(mean=\(mean.map { String(format: "%.2f°C", $0) } ?? "absent")); "
                + "dropped[notWorn=\(droppedNotWorn), outOfWindow=\(droppedOutOfWindow), "
                + "outOfRange=\(droppedOutOfRange)]"
            if let lo = rawMin, let mid = rawMedian, let hi = rawMax {
                s += "\nskin-temp-raw: raw[min=\(lo) p50=\(mid) max=\(hi)] inBand=\(inBandCount)/\(totalSamples)"
                if let a = resolvedAnchorRaw, let mapped = medianMappedC {
                    s += String(format: "; anchor=%.0f → p50 maps %.1f°C (worn gate 28–42°C, ADC band 550–2040)",
                                a, mapped)
                }
            }
            return s
        }
    }

    public static let defaultOuraWornToleranceSec = 5

    public static func skinTempFunnel(_ sessions: [SleepSession],
                                      hr: [HRSample],
                                      skinTemp: [SkinTempSample],
                                      family: DeviceFamily = .whoop5,

                                      anchorRaw: Double? = nil,
                                      minSamples: Int = minSkinTempSamples,

                                      wornToleranceSec: Int = 0) -> SkinTempFunnelDiagnostic {
        let total = skinTemp.count

        let sortedRaws = skinTemp.map { $0.raw }.sorted()
        let rawMin = sortedRaws.first
        let rawMax = sortedRaws.last
        let rawMedian = sortedRaws.isEmpty ? nil : sortedRaws[sortedRaws.count / 2]
        let inBandCount = family == .whoop4
            ? sortedRaws.filter { $0 >= Whoop4SkinTemp.wornMinRaw && $0 <= Whoop4SkinTemp.wornMaxRaw }.count
            : total
        let usedAnchor: Double? = family == .whoop4 ? (anchorRaw ?? Whoop4SkinTemp.anchorRaw) : nil
        let medianMappedC: Double? = (usedAnchor != nil && rawMedian != nil)
            ? skinTempCelsius(raw: rawMedian!, family: family, anchorRaw: usedAnchor!) : nil

        if sessions.isEmpty || skinTemp.isEmpty {
            return SkinTempFunnelDiagnostic(totalSamples: total, droppedNotWorn: 0,
                                            droppedOutOfWindow: sessions.isEmpty ? total : 0,
                                            droppedOutOfRange: 0, kept: 0, minSamples: minSamples, mean: nil,
                                            rawMin: rawMin, rawMedian: rawMedian, rawMax: rawMax,
                                            inBandCount: inBandCount, resolvedAnchorRaw: usedAnchor,
                                            medianMappedC: medianMappedC)
        }

        let wornSeconds: Set<Int>?
        let sortedValidHrTs: [Int]?
        if wornToleranceSec <= 0 {
            var s = Set<Int>(minimumCapacity: hr.count)
            for h in hr where (30...220).contains(h.bpm) { s.insert(h.ts) }
            wornSeconds = s
            sortedValidHrTs = nil
        } else {
            wornSeconds = nil
            sortedValidHrTs = hr.filter { (30...220).contains($0.bpm) }.map { $0.ts }.sorted()
        }

        func isWorn(_ ts: Int) -> Bool {
            if let wornSeconds { return wornSeconds.contains(ts) }
            guard let sortedValidHrTs, !sortedValidHrTs.isEmpty else { return false }
            var lo = 0, hi = sortedValidHrTs.count - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                let d = sortedValidHrTs[mid] - ts
                if abs(d) <= wornToleranceSec { return true }
                if d < 0 { lo = mid + 1 } else { hi = mid - 1 }
            }
            return false
        }
        var sum = 0.0
        var kept = 0
        var notWorn = 0, outOfWindow = 0, outOfRange = 0
        for t in skinTemp {
            if !isWorn(t.ts) { notWorn += 1; continue }
            if !sessions.contains(where: { t.ts >= $0.start && t.ts <= $0.end }) { outOfWindow += 1; continue }

            if family == .whoop4,
               t.raw < Whoop4SkinTemp.wornMinRaw || t.raw > Whoop4SkinTemp.wornMaxRaw {
                outOfRange += 1; continue
            }

            let c = skinTempCelsius(raw: t.raw, family: family, anchorRaw: anchorRaw ?? Whoop4SkinTemp.anchorRaw)
            if c < skinTempMinC || c > skinTempMaxC { outOfRange += 1; continue }
            sum += c
            kept += 1
        }
        let mean = kept >= minSamples ? sum / Double(kept) : nil
        return SkinTempFunnelDiagnostic(totalSamples: total, droppedNotWorn: notWorn,
                                        droppedOutOfWindow: outOfWindow, droppedOutOfRange: outOfRange,
                                        kept: kept, minSamples: minSamples, mean: mean,
                                        rawMin: rawMin, rawMedian: rawMedian, rawMax: rawMax,
                                        inBandCount: inBandCount, resolvedAnchorRaw: usedAnchor,
                                        medianMappedC: medianMappedC)
    }
}
