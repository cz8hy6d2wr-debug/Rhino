#if os(iOS)
import Foundation
import os
import StrandAnalytics
import SwiftUI
import WhoopStore

enum NoopCycleDay {
    static func key(latest night: NoopRestRecord.Night?, now: Date) -> String {
        let today = Repository.localDayKey(now)
        #if DEBUG

        if CommandLine.arguments.contains("--aura-cycle-lag"),
           let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) {
            return Repository.localDayKey(yesterday)
        }
        #endif
        guard let night else { return today }
        let onset = night.bed?.inBed ?? night.span?.lowerBound ?? night.endDate.addingTimeInterval(-night.asleepMin * 60)
        return key(nightDay: night.dayKey, end: night.endDate, onset: onset, at: now)
    }

    static func key(nightDay: String, end: Date, onset: Date, at moment: Date) -> String {
        let calendarDay = Repository.localDayKey(moment)
        guard DayCycleMode.persisted(UserDefaults.standard.string(forKey: DayCycleMode.storageKey)) == .sleepOnset,
              nightDay < calendarDay, end <= moment,
              moment.timeIntervalSince(onset) < Double(DayCycleResolver.absoluteMaxOpenSeconds) else { return calendarDay }
        return nightDay
    }

    struct Nights: Sendable {
        private let nights: [(day: String, onset: Date, end: Date)]

        let usualWake: Int?

        init(_ sleeps: [CachedSleepSession], seedWake: Int? = nil) {
            let groups = Dictionary(grouping: sleeps) { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.endTs))) }
            nights = groups.map { day, group in
                (day, Date(timeIntervalSince1970: TimeInterval(group.map(\.effectiveStartTs).min() ?? 0)),
                 Date(timeIntervalSince1970: TimeInterval(group.map(\.endTs).max() ?? 0)))
            }.sorted { $0.end < $1.end }
            let newest = nights.last?.end ?? .distantPast
            let wakes = nights.filter { newest.timeIntervalSince($0.end) <= 21 * 86_400 && $0.end.timeIntervalSince($0.onset) >= 3 * 3600 }
                .map { Calendar.current.dateComponents([.hour, .minute], from: $0.end) }
                .map { ($0.hour ?? 0) * 60 + ($0.minute ?? 0) }
            usualWake = wakes.count >= 3 ? LogTimeline.usualMinute(wakes) : seedWake
        }

        func expectedWake(after end: Date) -> Date? {
            guard let usualWake else { return nil }
            var wake = Calendar.current.startOfDay(for: end).addingTimeInterval(TimeInterval(usualWake * 60))
            while wake < end.addingTimeInterval(16 * 3600) { wake = wake.addingTimeInterval(86_400) }
            return wake
        }

        func day(for moment: Date) -> String {
            #if DEBUG
            if CommandLine.arguments.contains("--aura-cycle-lag"), Calendar.current.isDateInToday(moment),
               let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: moment) {
                return Repository.localDayKey(yesterday)
            }
            #endif
            guard let night = nights.last(where: { $0.end <= moment }) else { return Repository.localDayKey(moment) }
            let open = NoopCycleDay.key(nightDay: night.day, end: night.end, onset: night.onset, at: moment)

            if open == night.day,
               DayCycleMode.persisted(UserDefaults.standard.string(forKey: DayCycleMode.storageKey)) == .sleepOnset,
               let wake = expectedWake(after: night.end), moment >= wake {
                return max(open, Repository.localDayKey(wake))
            }
            return open
        }

        func dayStart(for moment: Date) -> Date { NoopCycleDay.date(day(for: moment)) ?? Calendar.current.startOfDay(for: moment) }
    }

    @MainActor static func today(_ repo: Repository, now: Date = Date()) -> String {
        Nights(repo.sleeps, seedWake: scheduleWake).day(for: now)
    }

    static var scheduleWake: Int? {
        let d = UserDefaults.standard
        guard ["mostly-nights", "permanent-nights"].contains(d.string(forKey: "noop.schedule.kind") ?? ""),
              let hour = d.object(forKey: SleepSchedulePrefs.awakeStartKey) as? Int else { return nil }
        return hour * 60
    }

    private static let held = OSAllocatedUnfairLock(initialState: Nights([]))
    static func hold(_ sleeps: [CachedSleepSession]) {
        let nights = Nights(sleeps, seedWake: scheduleWake)
        held.withLock { $0 = nights }
    }

    static func day(for moment: Date = Date()) -> String { held.withLock { $0 }.day(for: moment) }

    static func logMoment(onDay day: String, now: Date = Date()) -> Int {
        guard day != self.day(for: now), let start = date(day) else { return Int(now.timeIntervalSince1970) }
        return Int(start.addingTimeInterval(12 * 3600).timeIntervalSince1970)
    }

    static func dayStart(for moment: Date = Date()) -> Date { held.withLock { $0 }.dayStart(for: moment) }

    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let date = calendar.date(from: DateComponents(year: y, month: m, day: d)),
              calendar.component(.month, from: date) == m, calendar.component(.day, from: date) == d else { return nil }
        return Calendar.current.startOfDay(for: date)
    }

    static func shift(key: String, now: Date) -> Int {
        guard let day = date(key) else { return 0 }
        let calendar = Calendar.current
        return max(0, calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day ?? 0)
    }

    static func energy(days: [DailyMetric], key: String, profile: UserProfile, now: Date, isPast: Bool = false,
                       sources: DayEnergy.Sources, calendar: Calendar = .current) -> DailyEnergySummary {
        let today = Repository.localDayKey(now)
        let start = date(key) ?? calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let lastDay = isPast ? key : today

        let byDay = Dictionary(days.filter { $0.day >= key && $0.day <= lastDay }.map { ($0.day, $0) },
                               uniquingKeysWith: { _, later in later })
        let strapRows = byDay.values.filter { !sources.activeKcalDays.contains($0.day) && $0.activeKcalEst != nil }
        let strapKcal = strapRows.compactMap(\.activeKcalEst)

        let worn = strapRows.map { sources.wornSecondsByDay[$0.day] }
        let strapWorn = worn.isEmpty || worn.contains(nil) ? nil : Int(worn.compactMap { $0 }.reduce(0, +).rounded())
        let activeKcal = byDay.values.filter { sources.activeKcalDays.contains($0.day) }.compactMap(\.activeKcalEst)
        let steps = byDay.values.compactMap(\.steps)
        let lagging = !isPast && key < today
        return EnergyEngine.summarize(
            .init(day: key, appleActiveKcal: activeKcal.isEmpty ? nil : activeKcal.reduce(0, +),
                  strapTotalKcal: strapKcal.isEmpty ? nil : strapKcal.reduce(0, +), strapCoverageSeconds: strapWorn,
                  steps: steps.isEmpty ? nil : steps.reduce(0, +)),
            profile: profile,
            context: lagging
                ? .init(isToday: false, dayDurationSeconds: now.timeIntervalSince(start), elapsedSeconds: 0)
                : .init(isToday: !isPast, dayDurationSeconds: end.timeIntervalSince(start),
                        elapsedSeconds: now.timeIntervalSince(start))
        )
    }

    static func stepping(_ offset: Binding<Int>, shift: Int) -> Binding<Int> {
        Binding(get: { offset.wrappedValue }, set: { new in
            let old = offset.wrappedValue
            guard shift > 0, abs(new - old) == 1 else { offset.wrappedValue = new; return }
            if old == 0, new == 1 { offset.wrappedValue = shift + 1 }
            else if new <= shift { offset.wrappedValue = 0 }
            else { offset.wrappedValue = new }
        })
    }
}

struct NoopDayRecord {

    var rest: NoopRestRecord = .loading

    var dayHR: [Double] = []

    var dayStart: Date?

    var dayEnd: Date?

    var dayHRPoints: [(ts: Int, bpm: Double, maxBpm: Double)] = []

    var ribbonStart: Date?
    var ribbonSleep: (start: Date, end: Date)?
    var ribbonPoints: [(time: Date, bpm: Double)] = []
    var ribbonSessions: [(start: Date, end: Date, sport: String)] = []

    var ribbonCharging: [(start: Date, end: Date)] = []

    var stressLevel: Double?

    var stressHours: [(start: Date, step: Int?)] = []

    var stressTimeline: [(time: Date, level: Double?, masked: Bool)] = []
    var stressScoredHours: [(start: Date, level: Double?, masked: Bool)] = []
    var stressPersonal = false

    var vitalsBanded: Int = 0
    var vitalsOut: Int = 0
    var energy: DailyEnergySummary?
    var energyConfirmed = false

    var briefWrittenAt: Date?

    var vitals: [NoopVital] = []

    var fitnessAge: (value: Double, chrono: Int)?

    var rings = NoopRingValues()

    var cycleShift = 0
    var loaded = false

    static var stressNames: [String] { [String(localized: "Low"), String(localized: "Medium"), String(localized: "High")] }

    static func stressStep(_ level: Double) -> Int { level >= DaytimeStress.highBandFloor ? 2 : level >= 1 ? 1 : 0 }
}

@MainActor
final class NoopDayStore: ObservableObject {
    @Published private(set) var record = NoopDayStore.savedToday() ?? NoopDayRecord()

    @Published private(set) var past: NoopDayRecord?
    private var pastDaysBack = 0

    private struct SavedToday: Codable {
        let dayKey: String
        let recovery: Double?
        let strain: Double?
        let sleep: Double?
        let sleepMinutes: Double?
        let sleepRuns: [NoopRestRecord.StageRun]?
        let night: NoopRestRecord.Night?
        let needMin: Double
    }

    static let savedTodayKey = "noop.today.saved"

    private static func savedToday(now: Date = Date()) -> NoopDayRecord? {
        guard let data = UserDefaults.standard.data(forKey: savedTodayKey),
              let saved = try? JSONDecoder().decode(SavedToday.self, from: data),
              saved.dayKey == Repository.localDayKey(now) else { return nil }
        var record = NoopDayRecord()
        record.rings = NoopRingValues(recovery: saved.recovery, strain: saved.strain, sleep: saved.sleep,
                                      sleepMinutes: saved.sleepMinutes, sleepRuns: saved.sleepRuns)
        if let night = saved.night {
            record.rest = NoopRestRecord(phase: .ready, slots: Array(repeating: nil, count: 7), latest: night,
                                         needMin: saved.needMin, needNights: 0)
        }
        return record
    }

    private static func saveToday(_ record: NoopDayRecord, now: Date) {
        let saved = SavedToday(dayKey: Repository.localDayKey(now), recovery: record.rings.recovery,
                               strain: record.rings.strain, sleep: record.rings.sleep,
                               sleepMinutes: record.rings.sleepMinutes, sleepRuns: record.rings.sleepRuns,
                               night: record.rest.latest, needMin: record.rest.needMin)
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.setIfChanged(data, forKey: savedTodayKey) }
    }

    func load(from repo: Repository, profile: ProfileStore, now: Date = Date()) async {
        guard repo.loaded else { return }
        let next = await NoopPerf.time("today.load") { await build(from: repo, profile: profile, now: now, isPast: false) }
        record = next
        Self.saveToday(next, now: now)
    }

    private var pastKept: [String: (stamp: String, record: NoopDayRecord)] = [:]

    private var history: (seq: Int, sessions: [CachedSleepSession], habitual: Int?, scores: [String: Double])?

    func loadPast(daysBack: Int, from repo: Repository, profile: ProfileStore, stamp: String) async {
        guard repo.loaded, daysBack > 0 else { return }
        let key = Self.pastKey(daysBack)
        let kept = pastKept[key]
        if daysBack != pastDaysBack || past == nil { past = kept?.record }
        pastDaysBack = daysBack
        if kept?.stamp != stamp {
            let next = await NoopPerf.time("today.past") { await buildPast(daysBack, from: repo, profile: profile, stamp: stamp) }
            guard !Task.isCancelled else { return }
            if daysBack == pastDaysBack, let next { past = next }
        }

        let before = daysBack + 1
        if !Task.isCancelled, pastKept[Self.pastKey(before)]?.stamp != stamp {
            _ = await buildPast(before, from: repo, profile: profile, stamp: stamp)
        }
    }

    func loadAhead(from repo: Repository, profile: ProfileStore, stamp: String) async {
        guard repo.loaded, pastKept[Self.pastKey(1)]?.stamp != stamp else { return }
        _ = await buildPast(1, from: repo, profile: profile, stamp: stamp)
    }

    private static func pastKey(_ daysBack: Int) -> String {
        Repository.localDayKey(Calendar.current.date(byAdding: .day, value: -daysBack, to: Date()) ?? Date())
    }

    private var building: [String: Task<NoopDayRecord?, Never>] = [:]

    private func buildPast(_ daysBack: Int, from repo: Repository, profile: ProfileStore, stamp: String) async -> NoopDayRecord? {
        let key = Self.pastKey(daysBack), id = key + "|" + stamp
        if let running = building[id] { return await running.value }
        let task = Task { @MainActor () -> NoopDayRecord? in
            let calendar = Calendar.current
            let midnight = calendar.startOfDay(for: Date())
            guard let nextMidnight = calendar.date(byAdding: .day, value: 1 - daysBack, to: midnight) else { return nil }
            let next = await build(from: repo, profile: profile, now: nextMidnight.addingTimeInterval(-1), isPast: true)
            if pastKept.count >= 40 { pastKept.removeAll() }
            pastKept[key] = (stamp, next)
            return next
        }
        building[id] = task
        let next = await task.value
        building[id] = nil
        return next
    }

    private func build(from repo: Repository, profile: ProfileStore, now: Date, isPast: Bool) async -> NoopDayRecord {
        var next = NoopDayRecord()
        let calendar = Calendar.current

        let seq = repo.refreshSeq
        let allSessions: [CachedSleepSession], habitual: Int?, sleepScores: [String: Double]
        if isPast, let history, history.seq == seq {
            (allSessions, habitual, sleepScores) = (history.sessions, history.habitual, history.scores)
        } else {
            allSessions = await repo.allSleepSessions()
            habitual = await repo.habitualMidsleepSec()
            sleepScores = await NoopRestRecord.sleepScores(repo)
            history = (seq, allSessions, habitual, sleepScores)
        }

        let sessions = isPast ? allSessions.filter { $0.endTs <= Int(now.timeIntervalSince1970) } : allSessions
        let shownDays = isPast ? repo.days.filter { $0.day <= Repository.localDayKey(now) } : repo.days
        next.rest = NoopRestRecord.build(days: shownDays,
                                         sessions: sessions.isEmpty && !isPast ? repo.sleeps : sessions,
                                         habitualMidsleepSec: habitual,
                                         sleepScores: sleepScores,
                                         now: now, calendar: calendar)

        let midnight = calendar.startOfDay(for: now)

        let cycleKey = isPast ? Repository.localDayKey(now) : NoopCycleDay.key(latest: next.rest.latest, now: now)
        let inLaggingCycle = cycleKey != Repository.localDayKey(now)
        next.cycleShift = inLaggingCycle ? NoopCycleDay.shift(key: cycleKey, now: now) : 0

        let start: Date = {
            guard let woke = next.rest.latest?.endDate, woke >= midnight || inLaggingCycle, woke < now else { return midnight }
            return woke
        }()
        next.dayStart = start
        let buckets = await repo.wornHrBuckets(from: Int(start.timeIntervalSince1970),
                                               to: Int(now.timeIntervalSince1970), bucketSeconds: 300)
        let clean = buckets.filter { $0.bpm.isFinite && $0.bpm > 0 }
        next.dayHR = clean.map(\.bpm)
        next.dayHRPoints = clean.map { ($0.ts, $0.bpm, $0.maxBpm) }

        let ribbonStart: Date
        if let night = next.rest.latest, now.timeIntervalSince(night.endDate) < (isPast ? 24 : 20) * 3600 {
            let sleepStart = night.bed?.inBed
                ?? night.endDate.addingTimeInterval(-(night.asleepMin + night.stages.awake) * 60)
            next.ribbonSleep = (sleepStart, night.bed?.outOfBed ?? night.endDate)
            ribbonStart = sleepStart
        } else {
            ribbonStart = midnight
        }
        next.ribbonStart = ribbonStart
        let ribbonBuckets = await repo.wornHrBuckets(from: Int(ribbonStart.timeIntervalSince1970),
                                                     to: Int(now.timeIntervalSince1970), bucketSeconds: 300)
        next.ribbonPoints = ribbonBuckets.filter { $0.bpm.isFinite && $0.bpm > 0 }
            .map { (Date(timeIntervalSince1970: TimeInterval($0.ts)), $0.bpm) }
        #if DEBUG

        if CommandLine.arguments.contains("--noop-ribbon-demo"), next.ribbonPoints.count < 2 {
            let wake = next.ribbonSleep?.end ?? ribbonStart.addingTimeInterval(7 * 3600)
            next.ribbonPoints = stride(from: ribbonStart, to: now, by: 300).map { t in
                let asleep = t < wake
                let x = t.timeIntervalSince(ribbonStart) / 3600
                let workout = abs(t.timeIntervalSince(wake.addingTimeInterval(3 * 3600))) < 1500
                let base = asleep ? 54 + 3 * sin(x * 1.3) : 68 + 6 * sin(x * 0.9) + 4 * sin(x * 3.1)
                return (t, workout ? base + 70 : base)
            }
            next.ribbonSessions = [(wake.addingTimeInterval(3 * 3600 - 1500), wake.addingTimeInterval(3 * 3600 + 1500), "Running")]
        }
        #endif

        let fromTs = Int(ribbonStart.timeIntervalSince1970), toTs = Int(now.timeIntervalSince1970)
        let rows = (await repo.workoutRows(days: isPast ? Calendar.current.dateComponents([.day], from: midnight, to: Date()).day.map { $0 + 2 } ?? 2 : 2)).filter { $0.endTs > fromTs && $0.startTs < toTs }
        if !rows.isEmpty {
            next.ribbonSessions = (next.ribbonSessions + rows.map {
                (Date(timeIntervalSince1970: TimeInterval($0.startTs)), Date(timeIntervalSince1970: TimeInterval($0.endTs)), $0.sport)
            }).sorted { $0.start < $1.start }
        }

        next.ribbonCharging = NoopChargeSpans.offWrist(
            edges: await repo.chargeAndWristEdges(from: fromTs - 6 * 3600, to: toTs), until: toTs)
        #if DEBUG

        if CommandLine.arguments.contains("--noop-ribbon-gaps") {
            let t0 = now.addingTimeInterval(-12 * 3600)
            let charge = (t0.addingTimeInterval(3 * 3600), t0.addingTimeInterval(4.5 * 3600))
            let plain = (t0.addingTimeInterval(7 * 3600), t0.addingTimeInterval(8 * 3600))
            next.ribbonPoints = stride(from: t0, to: now, by: 300).compactMap { t in
                if (t > charge.0 && t < charge.1) || (t > plain.0 && t < plain.1) { return nil }
                let x = t.timeIntervalSince(t0) / 3600
                return (t, 70 + 6 * sin(x * 0.9) + 4 * sin(x * 3.1))
            }
            next.ribbonSleep = nil
            next.ribbonSessions = []
            next.ribbonCharging = [(charge.0.addingTimeInterval(60), charge.1.addingTimeInterval(-1800))]
        }
        #endif

        let stressDayStart = inLaggingCycle ? calendar.date(byAdding: .day, value: -next.cycleShift, to: midnight) : nil
        if isPast {

            if let stress = await NoopStressDays.refresh(midnight, repo: repo).day {
                next.stressPersonal = stress.personal
                next.stressTimeline = stress.timeline
                next.stressScoredHours = stress.hours
                next.stressLevel = stress.timeline.last(where: { $0.level != nil })?.level
                next.stressHours = stress.hours.map { ($0.start, $0.level.map(NoopDayRecord.stressStep)) }
            }
        } else {
            let stressMode = await DaytimeStressMode.selected(repo: repo, startOfToday: stressDayStart ?? midnight,
                                                              calendar: calendar, personalBaseline: true)
            if case .baselineRelative = stressMode { next.stressPersonal = true }
            let asleep = next.ribbonSleep.map { Int($0.start.timeIntervalSince1970)...Int($0.end.timeIntervalSince1970) }
            if let stress = await StressDayCurve.today(repo: repo, now: now, calendar: calendar, personalBaseline: true,
                                                       asleep: asleep, dayStart: stressDayStart) {
                next.stressTimeline = stress.result.timeline.map {
                    (Date(timeIntervalSince1970: TimeInterval($0.startTs + DaytimeStress.bucketSeconds / 2)), $0.level, $0.maskedForActivity)
                }
                next.stressScoredHours = stress.result.hours.map {
                    (Date(timeIntervalSince1970: TimeInterval($0.startTs)), $0.level, $0.maskedForActivity)
                }
                next.stressLevel = stress.result.timeline.last(where: { $0.level != nil })?.level
                next.stressHours = stress.result.hours.map {
                    (Date(timeIntervalSince1970: TimeInterval($0.startTs)), $0.level.map(NoopDayRecord.stressStep))
                }
            }
        }
        #if DEBUG
        if CommandLine.arguments.contains("--noop-ribbon-demo"), next.stressTimeline.allSatisfy({ $0.level == nil }) {
            let from = max(midnight.addingTimeInterval(6 * 3600), next.ribbonSleep?.end ?? midnight)
            next.stressTimeline = stride(from: from, to: now, by: 1800).enumerated().map { i, t in
                let workout = next.ribbonSessions.contains { t >= $0.start && t <= $0.end }
                return (t, workout ? nil : min(3, max(0, 0.6 + 0.9 * sin(Double(i) * 0.7) + Double(i) * 0.05)), workout)
            }
            next.stressScoredHours = next.stressTimeline.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element }
            next.stressPersonal = true
        }
        #endif

        let readings = BodyVitalSigns.readings(sourceRows: repo.vitalMetricRows,
                                               temperatureUnit: .celsius, now: now)
            .filter { Self.todayVitalKeys.contains($0.key) }
        let banded = readings.filter { $0.banding.band != .noData }
        next.vitalsBanded = banded.count
        next.vitalsOut = banded.filter { $0.banding.band == .outOfRange }.count
        next.vitals = NoopVital.designOrder.compactMap { key in
            readings.first { $0.key == key }.flatMap { NoopVital(reading: $0) }
        }

        if UserDefaults.standard.bool(forKey: "noop.energy.profileConfirmed"), profile.age > 0,
           let latest = await repo.exploreSeries(key: "fitness_age", source: "my-whoop", days: 60).last {
            next.fitnessAge = (latest.value, profile.age)
        }

        next.energyConfirmed = UserDefaults.standard.bool(forKey: "noop.energy.profileConfirmed")
        let dayKey = cycleKey
        let day = repo.days.last { $0.day == dayKey }

        next.rings.recovery = isPast ? day?.recovery : day?.recovery ?? repo.days.last { $0.recovery != nil && $0.day >= Repository.localDayKey(midnight.addingTimeInterval(-86_400)) }?.recovery
        next.rings.strain = day?.strain
        if !isPast, next.rings.recovery == nil, let n = repo.chargeBaselines?.hrv.nValid, n < Baselines.minNightsSeed {
            next.rings.recoveryCalibrationNights = n
        }
        if let night = next.rest.latest, next.rest.needMin > 0 {
            next.rings.sleep = night.score.map { $0 / 100 } ?? night.asleepMin / next.rest.needMin
            next.rings.sleepMinutes = night.asleepMin
            next.rings.sleepRuns = night.runs
        }

        next.energy = NoopCycleDay.energy(
            days: repo.days, key: dayKey,
            profile: UserProfile(weightKg: profile.weightKg, heightCm: profile.heightCm,
                                 age: Double(profile.age), sex: profile.sex,
                                 stepTicksPerStep: profile.stepTicksPerStep),
            now: now, isPast: isPast, sources: repo.energySources, calendar: calendar)

        if let written = UserDefaults(suiteName: WidgetSnapshot.suiteName)?
            .object(forKey: "coachBrief.widgetDate") as? Date,
           calendar.isDate(written, inSameDayAs: now) {
            next.briefWrittenAt = written
        }
        if isPast { next.dayEnd = now }
        next.loaded = true
        return next
    }

    static let todayVitalKeys: Set<String> = ["rhr", "hrv", "resp", "spo2", "skin"]
}

struct NoopVital: Equatable {
    let key: String
    let name: String
    let window: String
    let unit: String
    let decimals: Int
    let value: Double

    let baseline: Double?
    let low: Double
    let high: Double
    let outside: Bool

    let direction: Int

    static let designOrder = ["rhr", "hrv", "resp", "spo2", "skin"]

    init?(reading: BodyVitalReading,
          fahrenheit: Bool = UnitPrefs.resolveTemperature(
              system: UnitSystem(rawValue: UserDefaults.standard.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric,
              override: UserDefaults.standard.string(forKey: UnitPrefs.temperatureKey) ?? "") == .fahrenheit) {
        guard let value = reading.value, reading.banding.band != .noData else { return nil }
        let absoluteSkin = reading.key == "skin" && VitalBands.isAbsoluteSkinTemp(value)
        switch reading.key {
        case "rhr": (name, window, unit, decimals, direction) = ("Resting heart rate", "overnight average", "bpm", 0, -1)
        case "hrv": (name, window, unit, decimals, direction) = ("HRV", "overnight variability", "ms", 0, 1)
        case "resp": (name, window, unit, decimals, direction) = ("Breathing rate", "overnight average", "/min", 1, 0)
        case "spo2": (name, window, unit, decimals, direction) = ("Blood oxygen", "overnight average", "%", 0, 0)
        case "skin":
            (name, unit, decimals, direction) = ("Skin temperature", fahrenheit ? "\u{00B0}F" : "\u{00B0}C", 1, 0)
            window = absoluteSkin ? "overnight average" : "deviation from your normal"
        default: return nil
        }

        let toShown: (Double) -> Double = reading.key == "skin" && fahrenheit
            ? (absoluteSkin ? UnitFormatter.celsiusToFahrenheit : UnitFormatter.celsiusDeltaToFahrenheit)
            : { $0 }
        key = reading.key
        self.value = toShown(value)
        outside = reading.banding.band == .outOfRange
        if reading.banding.basis == .personal, let state = reading.personal, state.trusted {
            let reach = VitalBands.sigmaK * Baselines.sigma(state)
            baseline = toShown(state.baseline)
            low = toShown(state.baseline - reach)
            high = toShown(state.baseline + reach)
        } else {
            baseline = nil
            let population: ClosedRange<Double> = switch reading.key {
            case "rhr": 40...60
            case "hrv": 40...120
            case "resp": 12...20
            case "spo2": 95...100
            default: absoluteSkin ? 33...36 : (-0.6)...0.6
            }
            low = toShown(population.lowerBound)
            high = toShown(population.upperBound)
        }
    }

    var scale: ClosedRange<Double> {
        let width = max(high - low, 1e-6)
        var lo = low - width * 0.8, hi = high + width * 0.8
        lo = min(lo, value - width * 0.15)
        hi = max(hi, value + width * 0.15)
        if key == "spo2" { hi = min(hi, 100) }
        return lo...max(hi, lo + 1e-6)
    }

    func fraction(_ x: Double) -> Double {
        let s = scale
        return min(1, max(0, (x - s.lowerBound) / (s.upperBound - s.lowerBound)))
    }

    func format(_ x: Double) -> String {
        let text = String(format: "%.\(decimals)f", locale: AppLanguage.activeLocale, abs(x))
        return (x < 0 && text.contains(where: { $0 != "0" && $0 != "." }) ? "\u{2212}" : "") + text
    }

    var delta: String? {
        guard let baseline else { return nil }
        let diff = value - baseline
        if abs(diff) < (high - low) * 0.12 { return String(localized: "at your baseline") }
        let sign = diff > 0 ? "+" : "\u{2212}"
        return String(localized: "\(sign)\(format(abs(diff))) \(unit) vs baseline")
    }

    var deltaIsGood: Bool {
        guard let baseline, !outside else { return false }
        let diff = value - baseline
        return direction == 0 || (direction > 0 ? diff >= 0 : diff <= 0)
    }

    static func summary(_ vitals: [NoopVital]) -> String? {
        guard !vitals.isEmpty else { return nil }
        let words = ["none", "one", "two", "three", "four", "five"]
        let out = vitals.filter(\.outside).count, inZone = vitals.count - out
        let lead = inZone.noopSpelled(words), outWord = out.noopSpelled(words)
        let capped = lead.prefix(1).uppercased() + lead.dropFirst()
        return String(localized: "\(capped) in your normal zone, \(outWord) outside it")
    }
}
#endif

#if os(iOS)

struct NoopEnergyReading: Equatable {
    enum Case: Equatable { case measured, learning, partial, steps, cold }
    struct Segment: Equatable { let fraction: Double; let kind: Kind }
    enum Kind: Equatable { case basal, active, basalSoft, activeSoft, hairline }

    let kind: Case
    let hero: String
    let heroNote: String
    let segments: [Segment]
    let legend: [(label: String, kind: Kind)]
    let projection: String
    let projectionIsLive: Bool
    let coverage: String

    let chip: String?
    let chipCalibrating: Bool

    var lead: String? = nil

    var rows: [(k: String, v: String, note: String)] = []

    static func == (a: Self, b: Self) -> Bool {
        a.kind == b.kind && a.hero == b.hero && a.heroNote == b.heroNote && a.projection == b.projection
            && a.coverage == b.coverage && a.chip == b.chip
    }

    static func make(_ summary: DailyEnergySummary?, confirmed: Bool, past: Bool = false, since: Date? = nil,
                     now: Date = Date(), calendar: Calendar = .current) -> NoopEnergyReading? {
        guard confirmed, let s = summary else { return nil }
        let midnight = calendar.startOfDay(for: now)
        let start = min(since ?? midnight, midnight)
        let lagging = !past && start < midnight
        let sinceMidnight = lagging
            ? String(localized: "since \(start.formatted(.dateTime.weekday(.wide))) midnight") : String(localized: "since midnight")
        let elapsedH = past ? 24 : now.timeIntervalSince(start) / 3600
        switch s.source {
        case .profileOnly:
            guard let bmr = s.estimatedBMR24h, bmr > 0 else { return nil }
            if past {
                return .init(kind: .cold, hero: String(localized: "about \(grouped(tens(bmr)))"),
                             heroNote: "modelled for a full day at rest, from your profile",
                             segments: [.init(fraction: 1, kind: .hairline)],
                             legend: [("modelled basal, nothing measured", .hairline)],
                             projection: "No projection for a day that is over.",
                             projectionIsLive: false,
                             coverage: "Nothing was recorded on this day, so the figure is a model from your profile.",
                             chip: "not measured", chipCalibrating: true,
                             lead: "Nothing measured this day. What is here is what a body your height, weight, age and sex spends doing nothing at all.",
                             rows: [("Read from", "Your profile only", "height, weight, age, sex. Nothing else is read"),
                                    ("How much of the day it saw", "None of it", "which is why the figure is a model and says so"),
                                    ("Unattributed heart rate", "\u{2014}", "no heart rate was recorded this day")])
            }
            return .init(kind: .cold, hero: String(localized: "about \(grouped(tens(bmr)))"),
                         heroNote: "modelled for a full day at rest, from your profile",
                         segments: [.init(fraction: 1, kind: .hairline)],
                         legend: [("modelled basal, nothing measured", .hairline)],
                         projection: "No projection. There is nothing measured to project from, and Noop would rather say so than draw a line through one number.",
                         projectionIsLive: false,
                         coverage: "Wear the strap for a day and this becomes a reading rather than a model. Nothing here is waiting on a setting.",
                         chip: "no measured day yet", chipCalibrating: true,
                         lead: "Nothing has measured today yet. What is here is the one figure Noop can always stand behind: what a body your height, weight, age and sex spends doing nothing at all.",
                         rows: [("Read from", "Your profile only", "height, weight, age, sex. Nothing else is read"),
                                ("How much of the day it saw", "None of it", "which is why the figure is a model and says so"),
                                ("Unattributed heart rate", "\u{2014}", "there is no heart rate recorded today"),
                                ("The forecast\u{2019}s width", "\u{2014}", "no forecast is offered at all, rather than one with a width nobody could use")])
        case .stepsEstimate:
            guard let total = s.totalBurnedSoFar, total > 0 else { return nil }
            let band = (s.uncertaintyFraction ?? 0.30)
            let basal = s.basalBurnedSoFar ?? 0, active = s.activeBurnedSoFar ?? 0
            let projection = s.projectedRangeKcal.map {
                String(localized: "Heading for \(fifties($0.lowerBound)) to \(fifties($0.upperBound)) by midnight, on the same steps.")
            }
            return .init(kind: .steps,
                         hero: "\(fifties(total * (1 - band)))\u{2013}\(fifties(total * (1 + band)))",
                         heroNote: "a range, because steps are all it had to go on",
                         segments: split(basal, active, soft: true),
                         legend: [("basal, modelled", .basalSoft), ("active, from steps", .activeSoft)],
                         projection: projection ?? "",
                         projectionIsLive: projection != nil,
                         coverage: "Your phone counted the walking. Noop will not show you that count, and it is not a target \u{2014} it is only an input to this estimate.",
                         chip: "steps only", chipCalibrating: true,
                         lead: "No strap today, so the day is modelled from your phone\u{2019}s step data. That is a shape of a day rather than a measurement of one, and it is stated as a range.",
                         rows: [("Read from", "Your phone\u{2019}s step data", "named as a source. The count itself is never displayed"),
                                ("Unattributed heart rate", "\u{2014}", "no heart rate was recorded today, so there is none to attribute"),
                                ("The forecast\u{2019}s width", "\u{00B1}\(Int((band * 100).rounded()))%", "the widest band Noop will publish; below this it stops being a reading")])
        case .appleSplit, .strapWornTime, .mixed:
            guard let total = s.totalBurnedSoFar, total > 0 else { return nil }
            let measuredH = (s.coverage.overall ?? 1) * elapsedH
            var basal = s.basalBurnedSoFar ?? 0, active = s.activeBurnedSoFar ?? 0
            var hasSplit = s.basalBurnedSoFar != nil && s.activeBurnedSoFar != nil && basal + active > 0

            var modelledSplit = false
            if !hasSplit, let bmr = s.estimatedBMR24h, bmr > 0, measuredH > 0 {
                basal = min(total, bmr * measuredH / 24)
                active = max(0, total - basal)
                hasSplit = true
                modelledSplit = true
            }
            let missed = Int((elapsedH - measuredH).rounded())
            let seen = hoursWord(measuredH), all = hoursWord(elapsedH)
            let partial = missed >= 2
            let projection: String?
            if let r = s.projectedRangeKcal {
                projection = partial
                    ? String(localized: "Heading for \(fifties(r.lowerBound)) to \(fifties(r.upperBound)) by midnight \u{2014} a wider range than usual, because it saw less of today.")
                    : String(localized: "Heading for \(fifties(r.lowerBound)) to \(fifties(r.upperBound)) by midnight, if the rest of the evening looks like the rest of your week.")
            } else { projection = lagging ? String(localized: "No forecast tonight: this day runs until you sleep.") : nil }
            let coverage: String
            switch missed {
            case ..<1: coverage = String(localized: "\(capitalized(seen)) of the \(all) hours \(sinceMidnight) were measured.")
            case 1: coverage = String(localized: "\(capitalized(seen)) of the \(all) hours \(sinceMidnight) were measured. The one it missed is drawn, and counted as nothing.")
            default: coverage = String(localized: "\(capitalized(seen)) of the \(all) hours \(sinceMidnight) were measured. The \(hoursWord(Double(missed))) it missed are left out of the figure rather than filled in.")
            }
            let covPct = String(localized: "\(Int(((s.coverage.overall ?? 1) * 100).rounded()))%")
            let width = s.uncertaintyFraction.map { "\u{00B1}\(Int(($0 * 100).rounded()))%" }
            let unattributed = Self.minutes(s.unresolvedElevatedHRSeconds)
            let source: (String, String) = s.source == .appleSplit
                ? ("Apple Health", "") : ("The strap", partial ? "" : "by worn time, with Apple Health as the fallback")
            let rows: [(k: String, v: String, note: String)] = partial
                ? [("Read from", source.0, source.1),
                   ("How much of the day it saw", covPct, "and the band widens as it falls"),
                   ("Unattributed heart rate", unattributed, ""),
                   (String(localized: "The forecast\u{2019}s width"), width ?? "\u{2014}", width == nil ? "" : String(localized: "wider today than on a full day, by the coverage term"))]
                : [("Read from", source.0, source.1),
                   ("How much of the day it saw", covPct, "stated in hours on the card; the percentage lives here"),
                   ("Unattributed heart rate", unattributed, "elevated and not matched to a session, so it is counted as active and named here"),
                   projection != nil && width != nil
                    ? ("The forecast\u{2019}s width", width!, "widens as coverage falls")
                    : ("The forecast\u{2019}s width", "\u{2014}", "no forecast yet, so there is no width to state")]
            return .init(kind: partial ? .partial : (s.projectedRangeKcal == nil ? .learning : .measured),
                         hero: grouped(tens(total)),
                         heroNote: partial
                            ? String(localized: "spent in the \(seen) hours it saw \u{2014} the gap is not in this figure")
                            : modelledSplit
                                ? (active < 25
                                   ? String(localized: "\(sinceMidnight), sleep included. Almost all of it is your body at rest, about \(grouped(tens(basal / max(measuredH, 1)))) an hour")
                                   : String(localized: "\(sinceMidnight), sleep included. About \(grouped(tens(active))) of it is movement; the rest is your body at rest"))
                                : String(localized: "\(sinceMidnight), sleep included: resting and active together"),
                         segments: hasSplit ? split(basal, active, soft: modelledSplit) : [],
                         legend: hasSplit
                            ? (modelledSplit
                               ? [(String(localized: "resting \u{2248}\(grouped(tens(basal)))"), .basalSoft), (String(localized: "moving \u{2248}\(grouped(tens(active)))"), .activeSoft)]
                               : [(String(localized: "resting \(grouped(tens(basal)))"), .basal), (String(localized: "moving \(grouped(tens(active)))"), .active)])
                            : [],
                         projection: projection ?? "",
                         projectionIsLive: s.projectedRangeKcal != nil,
                         coverage: coverage,
                         chip: partial ? String(localized: "\(seen) of \(all) hours") : nil,
                         chipCalibrating: false,
                         lead: !partial && missed == 1
                            ? String(localized: "Measured from the strap, which you have worn for all but one hour of the day so far.") : nil,
                         rows: rows)
        }
    }

    private static func split(_ basal: Double, _ active: Double, soft: Bool) -> [Segment] {
        let total = max(1, basal + active)
        return [.init(fraction: basal / total, kind: soft ? .basalSoft : .basal),
                .init(fraction: active / total, kind: soft ? .activeSoft : .active)]
    }

    static func minutes(_ seconds: Int) -> String {
        let m = max(0, seconds) / 60
        return m >= 60 ? "\(m / 60) h \(m % 60) m" : "\(m) m"
    }

    static func tens(_ v: Double) -> Int { Int((v / 10).rounded()) * 10 }
    static func grouped(_ v: Int) -> String { v.formatted(.number.grouping(.automatic)) }
    static func fifties(_ v: Double) -> String { grouped(Int((v / 50).rounded()) * 50) }

    private static let words = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
        "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
        "eighteen", "nineteen", "twenty", "twenty-one", "twenty-two", "twenty-three", "twenty-four"]
    static func hoursWord(_ h: Double) -> String {
        Int(h.rounded()).noopSpelled(words)
    }
    private static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}

private struct AuraDayStoreKey: EnvironmentKey { static let defaultValue: NoopDayStore? = nil }

extension EnvironmentValues {

    var auraDayStore: NoopDayStore? {
        get { self[AuraDayStoreKey.self] }
        set { self[AuraDayStoreKey.self] = newValue }
    }
}
#endif
