#if os(iOS)
import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore

struct NoopRestRecord: Equatable {
    enum Phase: Equatable { case loading, empty, ready }

    struct StageMinutes: Equatable, Codable {
        let deep: Double
        let rem: Double
        let light: Double
        let awake: Double
        var asleep: Double { deep + rem + light }
    }

    struct Night: Equatable, Codable {
        let dayKey: String
        let weekdayLetter: String

        let longDate: String

        let shortDate: String
        let endDate: Date
        let asleepMin: Double

        let window: String
        let stages: StageMinutes

        let slices: [Int]?

        let axis: [String]?

        var source: String? = nil

        var runs: [StageRun]? = nil

        var span: ClosedRange<Date>? = nil

        var bed: Bed? = nil

        var score: Double? = nil

        var edit: EditTarget? = nil

        var asleepWindow: String {
            guard let bed else { return window }
            let f = AppClock.hourMinuteFormatter()
            return "\(f.string(from: bed.fellAsleep)) \u{2013} \(f.string(from: bed.finalWake))"
        }
    }

    struct EditTarget: Equatable, Codable {
        let detectedStartTs: Int
        let bedTs: Int
        let wakeTs: Int
        let stagesJSON: String?
        let userEdited: Bool
    }

    struct StageRun: Equatable, Codable {

        let stage: Int
        let from: Double
        let to: Double
    }

    struct Bed: Equatable, Codable {
        let inBedMin: Double
        let asleepMin: Double
        let awakeMin: Double

        let latencyMin: Double
        let afterWakeMin: Double
        let inBed: Date, fellAsleep: Date, finalWake: Date, outOfBed: Date
        var efficiency: Double { inBedMin > 0 ? asleepMin / inBedMin : 0 }

        var interruptionsMin: Double { max(0, awakeMin - latencyMin - afterWakeMin) }

        init?(segments: [SleepInterval], start: Date, end: Date) {
            let sleep = segments.filter { $0.stage != .awake }
            guard let first = sleep.map(\.start).min(), let last = sleep.map(\.end).max(),
                  end > start else { return nil }
            let total = end.timeIntervalSince(start) / 60
            let asleep = sleep.reduce(0) { $0 + ($1.end - $1.start) } / 60
            inBedMin = total
            asleepMin = asleep
            awakeMin = max(0, total - asleep)
            inBed = start
            outOfBed = end
            fellAsleep = start.addingTimeInterval(max(0, first))
            finalWake = min(end, start.addingTimeInterval(last))
            latencyMin = max(0, fellAsleep.timeIntervalSince(start) / 60)
            afterWakeMin = max(0, end.timeIntervalSince(finalWake) / 60)
        }
    }

    let phase: Phase

    let slots: [Night?]

    let latest: Night?

    var older: [String: Night] = [:]
    static let olderDays = 90

    var nightNeedMinByDay: [String: Double] = [:]

    func needMin(of night: Night) -> Double { nightNeedMinByDay[night.dayKey] ?? needMin }

    var napMinByDay: [String: Double] = [:]

    let needMin: Double

    let needNights: Int

    var debt: [(day: String, minutes: Double)] = []

    var nightDeltas: [(day: String, minutes: Double)] = []

    var strainByDay: [String: Double] = [:]

    var latencyMin: Double?

    static let needSolidNights = 90

    static let sliceCount = 34

    static let loading = NoopRestRecord(phase: .loading, slots: Array(repeating: nil, count: 7),
                                        latest: nil, needMin: 0, needNights: 0)

    static func == (a: Self, b: Self) -> Bool {
        a.phase == b.phase && a.slots == b.slots && a.latest == b.latest && a.needMin == b.needMin
            && a.older.keys.sorted() == b.older.keys.sorted()
            && a.nightNeedMinByDay == b.nightNeedMinByDay
            && a.needNights == b.needNights && a.debt.map(\.minutes) == b.debt.map(\.minutes)
    }

    enum Confidence: Equatable { case calibrating, building, solid }

    var confidence: Confidence {
        if needNights < AnalyticsEngine.Rest.minNeedNights { return .calibrating }
        return needNights < Self.needSolidNights ? .building : .solid
    }

    var newestIndex: Int? { slots.lastIndex { $0 != nil } }

    static func build(days: [DailyMetric],
                      sessions: [CachedSleepSession],
                      habitualMidsleepSec: Int?,
                      importedDebtMin: [String: Double] = [:],
                      sleepScores: [String: Double] = [:],
                      keepsOlder: Bool = false,
                      now: Date = Date(),
                      calendar: Calendar = .current) -> NoopRestRecord {
        let dayGroups = SleepModel.navDays(navSessions: sessions)
        var byDay: [String: Night] = [:]
        var latest: Night?
        let today = calendar.startOfDay(for: now)
        let windowStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today

        let olderStart = keepsOlder ? calendar.date(byAdding: .day, value: -olderDays, to: today) ?? windowStart : windowStart
        var older: [String: Night] = [:]
        for offset in dayGroups.indices {
            guard let night = SleepModel.decodedNight(at: offset, navDays: dayGroups,
                                                      habitualMidsleepSec: habitualMidsleepSec,
                                                      motionByStart: [:]) else { continue }
            let end = Date(timeIntervalSince1970: TimeInterval(night.session.endTs))
            let endDay = calendar.startOfDay(for: end)

            if endDay < olderStart && latest != nil { break }
            let stages = StageMinutes(deep: night.stages.deep, rem: night.stages.rem,
                                      light: night.stages.light, awake: night.stages.awake)
            guard stages.asleep > 0 else { continue }
            let key = Repository.localDayKey(end)
            let real = (night.realSegments?.count ?? 0) >= 2 ? night.realSegments : nil
            var built = Night(
                dayKey: key,
                weekdayLetter: weekdayLetter(end, calendar: calendar),
                longDate: longDateFormatter.string(from: end),
                shortDate: shortDateFormatter.string(from: end),
                endDate: end,
                asleepMin: stages.asleep,
                window: "\(night.onsetText) \u{2013} \(night.wakeText)",
                stages: stages,
                slices: real.map { slices(of: $0) },
                axis: real.map { _ in axis(onset: night.onsetDate, wake: end, calendar: calendar) },
                runs: real.map { runs(of: $0) },
                span: real.flatMap { span(of: $0, onset: night.onsetDate) },
                bed: real.flatMap { Bed(segments: $0, start: night.onsetDate, end: end) }
            )
            built.score = sleepScores[key]
            built.source = night.session.deviceId.flatMap(Repository.nightSourceName)
            built.edit = night.editTarget.map {
                EditTarget(detectedStartTs: $0.startTs, bedTs: $0.effectiveStartTs, wakeTs: $0.endTs,
                           stagesJSON: $0.stagesJSON, userEdited: $0.userEdited)
            }
            if latest == nil { latest = built }
            if endDay >= windowStart { byDay[key] = built } else if endDay >= olderStart { older[key] = built }
        }

        let slots: [Night?] = (0..<7).map { index in
            guard let day = calendar.date(byAdding: .day, value: index - 6, to: today) else { return nil }
            return byDay[Repository.localDayKey(day)]
        }
        let needNights = days.filter { ($0.totalSleepMin ?? 0) > 0 }.count
        let needMin = SleepModel.debtNeedMin(days: days)
        var record = NoopRestRecord(
            phase: latest == nil ? .empty : .ready,
            slots: slots,
            latest: latest,
            needMin: needMin,
            needNights: needNights
        )
        record.older = older
        let series = days.map { (day: $0.day, totalSleepMin: SleepDebt.creditedSleepMin(mainSleepMin: $0.totalSleepMin)) }
        let napSleepMinByDay = SleepModel.napSleepMinutesByDay(navDays: dayGroups, habitualMidsleepSec: habitualMidsleepSec)
        record.napMinByDay = napSleepMinByDay
        record.nightNeedMinByDay = (AnalyticsEngine.Rest.personal?.nightNeedHoursByDay ?? [:]).mapValues { $0 * 60 }
        record.debt = SleepDebt.debtSeries(series: series, needHours: needMin / 60, importedDebtMin: importedDebtMin,
                                           adjustMinByDay: SleepModel.nightAdjustments(days: days, napSleepMinByDay: napSleepMinByDay))
            .suffix(90).map { (day: $0.day, minutes: max(0, $0.value)) }
        record.nightDeltas = series.compactMap { row in row.totalSleepMin.map { (day: row.day, minutes: $0 - needMin) } }
            .suffix(90).map { $0 }
        record.strainByDay = Dictionary(days.compactMap { d in d.strain.map { (d.day, $0) } }.suffix(14),
                                        uniquingKeysWith: { _, new in new })
        return record
    }

    static func slices(of intervals: [SleepInterval]) -> [Int] {
        guard let first = intervals.map(\.start).min(),
              let last = intervals.map(\.end).max(), last > first else { return [] }
        let width = (last - first) / Double(sliceCount)
        return (0..<sliceCount).map { index in
            let lo = first + Double(index) * width, hi = lo + width
            var seconds: [Int: Double] = [:]
            for interval in intervals {
                let overlap = min(hi, interval.end) - max(lo, interval.start)
                if overlap > 0 { seconds[stageIndex(interval.stage), default: 0] += overlap }
            }
            return seconds.max { $0.value < $1.value }?.key ?? 0
        }
    }

    static func runs(of intervals: [SleepInterval]) -> [StageRun] {
        guard let first = intervals.map(\.start).min(),
              let last = intervals.map(\.end).max(), last > first else { return [] }
        let total = last - first
        return intervals.sorted { $0.start < $1.start }.map {
            StageRun(stage: stageIndex($0.stage), from: ($0.start - first) / total, to: ($0.end - first) / total)
        }
    }

    static func span(of intervals: [SleepInterval], onset: Date) -> ClosedRange<Date>? {
        guard let first = intervals.map(\.start).min(),
              let last = intervals.map(\.end).max(), last > first else { return nil }
        return onset.addingTimeInterval(first)...onset.addingTimeInterval(last)
    }

    static func stageIndex(_ stage: SleepStage) -> Int {
        switch stage {
        case .awake: 0
        case .light: 1
        case .rem: 2
        case .deep: 3
        }
    }

    static func axis(onset: Date, wake: Date, calendar: Calendar) -> [String] {
        let span = wake.timeIntervalSince(onset)
        func rounded(_ date: Date) -> Date {
            let half: TimeInterval = 30 * 60
            return Date(timeIntervalSince1970: (date.timeIntervalSince1970 / half).rounded() * half)
        }
        let fmt = AppClock.hourMinuteFormatter()
        return [onset, rounded(onset.addingTimeInterval(span / 3)),
                rounded(onset.addingTimeInterval(span * 2 / 3)), wake].map { fmt.string(from: $0) }
    }

    private static func weekdayLetter(_ date: Date, calendar: Calendar) -> String {
        let symbols = calendar.veryShortWeekdaySymbols
        return symbols[calendar.component(.weekday, from: date) - 1]
    }

    private static let longDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE d MMM"); return f
    }()
    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("d MMM"); return f
    }()

    static func sleepScores(_ repo: Repository) async -> [String: Double] {
        let series = await repo.exploreSeries(key: "sleep_performance", source: "my-whoop", days: 120)
        return Dictionary(series.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    static func duration(_ minutes: Double) -> String {
        NoopDurationText.short(minutes: max(0, Int(minutes.rounded())), padMinutes: true)
    }

    static func delta(asleepMin: Double, needMin: Double) -> (text: String, closes: Bool) {
        let diff = (asleepMin - needMin).rounded()
        if diff >= 0 { return (String(localized: "\(duration(diff)) over"), true) }
        let short = String(localized: "\(duration(-diff)) short")
        return -diff <= 5 ? (String(localized: "\(short) \u{2014} even"), true) : (short, false)
    }
}

@MainActor
final class NoopRestStore: ObservableObject {
    @Published private(set) var record: NoopRestRecord = .loading

    func load(from repo: Repository) async {
        guard repo.loaded else { record = .loading; return }
        let sessions = await repo.allSleepSessions()
        let habitual = await repo.habitualMidsleepSec()
        record = NoopRestRecord.build(days: repo.days,
                                      sessions: sessions.isEmpty ? repo.sleeps : sessions,
                                      habitualMidsleepSec: habitual,
                                      importedDebtMin: repo.importedSleep.compactMapValues(\.debtMin),
                                      sleepScores: await NoopRestRecord.sleepScores(repo),
                                      keepsOlder: true)
    }
}
extension NoopRestRecord {

    @MainActor
    static func current(_ repo: Repository) async -> NoopRestRecord {
        let store = NoopRestStore()
        await store.load(from: repo)
        return store.record
    }

    func debtFigures(in window: ClosedRange<Date>) -> [(label: String, value: String)] {
        let parser = DateFormatter(); parser.locale = Locale(identifier: "en_US_POSIX"); parser.dateFormat = "yyyy-MM-dd"
        let deltas = nightDeltas.filter { parser.date(from: $0.day).map(window.contains) ?? false }.map(\.minutes)
        let clear = deltas.filter { $0 >= 0 }.count
        let paid = deltas.filter { $0 > 0 }.reduce(0, +)
        let worst = -(deltas.min() ?? 0)
        return [(String(localized: "Your need"), Self.duration(needMin)),
                (String(localized: "Nights without a shortfall"), deltas.isEmpty ? "\u{2014}" : String(localized: "\(clear) of \(deltas.count)")),
                (String(localized: "Paid back"), deltas.isEmpty ? "\u{2014}" : Self.duration(paid)),
                (String(localized: "Worst night"), worst > 0 ? Self.duration(worst) : "\u{2014}")]
    }

    @MainActor
    static func derivedPoints(key: String, repo: Repository) async -> [NoopMetricPoint]? {
        guard key == "sleep_debt_min" || key == "in_bed_min" else { return nil }
        let record = await current(repo)
        let rows: [(day: String, value: Double)]
        if key == "sleep_debt_min" {
            rows = record.debt.map { ($0.day, $0.minutes) }
        } else {
            var byDay: [String: Double] = [:]
            for night in record.slots.compactMap({ $0 }) + Array(record.older.values) + [record.latest].compactMap({ $0 }) {
                if let bed = night.bed { byDay[night.dayKey] = bed.inBedMin }
            }
            rows = byDay.map { ($0.key, $0.value) }
        }
        return rows.compactMap { r in NoopMetricSheet.dayFormatter.date(from: r.day).map { NoopMetricPoint(date: $0, value: r.value) } }
            .sorted { $0.date < $1.date }
    }
}
#endif
