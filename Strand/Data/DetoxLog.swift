import Foundation
import WhoopStore

enum DetoxLog {
    static let item = "detox"
    static let idPrefix = "detox-"

    static let slipItem = "detoxSlip"
    static let goals = [7, 14, 30, 60, 90]
    static let lookbackDays = 120

    enum Kind: String, CaseIterable, Codable, Identifiable {
        case sugar, caffeine, alcohol
        var id: String { rawValue }

        var title: String {
            switch self {
            case .sugar: "Sugar"
            case .caffeine: "Caffeine"
            case .alcohol: "Alcohol"
            }
        }

        var symbol: String {
            switch self {
            case .sugar: "cube.fill"
            case .caffeine: "cup.and.saucer.fill"
            case .alcohol: "wineglass.fill"
            }
        }

        var counts: String {
            switch self {
            case .sugar: "Food with \(Int(DetoxLog.sugarGrams)) g or more of added sugar, and Added sugar in your log."
            case .caffeine: "Coffee, tea and energy drinks, and food with caffeine. Decaf does not count."
            case .alcohol: "Any drink you log, and food with alcohol in it."
            }
        }
    }

    enum Target: Hashable, Identifiable {
        case kind(Kind)

        case item(String)

        case own(String)

        var id: String { key }

        var key: String {
            switch self {
            case .kind(let k): k.rawValue
            case .item(let id): "item:" + id
            case .own(let name): "own:" + name
            }
        }

        init?(key: String) {
            if let k = Kind(rawValue: key) { self = .kind(k); return }
            if key.hasPrefix("item:") { self = .item(String(key.dropFirst(5))); return }
            if key.hasPrefix("own:"), key.count > 4 { self = .own(String(key.dropFirst(4))); return }
            return nil
        }

        static func named(_ name: String) -> Target? {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            if let k = Kind.allCases.first(where: { $0.title.lowercased() == clean.lowercased() }) { return .kind(k) }
            if let item = LogCatalog.resolve(clean), item.id != FoodLog.item, item.id != "water" { return .item(item.id) }
            return .own(clean)
        }

        var title: String {
            switch self {
            case .kind(let k): k.title
            case .item(let id): LogCatalog.item(id: id)?.name ?? (id.hasPrefix("q:") ? String(id.dropFirst(2)) : id)
            case .own(let name): name
            }
        }

        var symbol: String {
            switch self {
            case .kind(let k): k.symbol
            case .item(let id): LogCatalog.item(id: id)?.symbol ?? "nosign"
            case .own(let name): LogCatalog.match(forName: name)?.symbol ?? "nosign"
            }
        }
    }

    static let sugarGrams = 5.0

    static let decafMg = 5.0

    static func slips(_ entry: LogEntryRow, food: FoodLogRow?, target: Target) -> Bool {
        guard entry.answer != false, entry.start != nil else { return false }
        if entry.item == slipItem { return entry.note == target.key }
        switch target {
        case .kind(.sugar):
            if entry.item == "addedSugar" { return true }
            return entry.item == FoodLog.item && (food?.nutrients[.addedSugar] ?? 0) >= sugarGrams
        case .kind(.caffeine):
            if entry.item == "coffee" { return (entry.amount ?? 100) > decafMg }
            if entry.item == "tea" || entry.item == "energyDrink" || entry.item == "lateCaffeine" { return true }
            return entry.item == FoodLog.item && (food?.nutrients[.caffeine] ?? 0) > decafMg
        case .kind(.alcohol):
            if entry.item == "alcohol" { return true }
            return entry.item == FoodLog.item && (food?.nutrients[.alcohol] ?? 0) > 0
        case .item(let id):
            return entry.item == id
        case .own:
            return false
        }
    }

    struct State: Equatable, Identifiable {
        var row: LogEntryRow
        var target: Target
        var goalDays: Int

        var started: Int

        var lastSlip: Int?

        var slips: Int

        var longest: Int

        var id: String { row.id }

        var since: Int { lastSlip ?? started }
        func days(now: Int) -> Int { max(0, now - since) / 86_400 }
        func done(now: Int) -> Bool { days(now: now) >= goalDays }
    }

    static func running(entries: [LogEntryRow], foods: [String: FoodLogRow], now: Int) -> [State] {
        let open = entries.filter { $0.item == item && $0.end == nil && $0.answer != false && ($0.start ?? .max) <= now }
        var out: [State] = []
        for row in open.sorted(by: { ($0.start ?? 0) < ($1.start ?? 0) }) {
            guard let target = Target(key: row.note ?? ""), let start = row.start,
                  !out.contains(where: { $0.target == target }) else { continue }
            let slipTimes = entries.filter { ($0.start ?? 0) >= start && ($0.start ?? .max) <= now && slips($0, food: foods[$0.id], target: target) }
                .compactMap(\.start).sorted()
            var longest = 0
            var from = start
            for t in slipTimes { longest = max(longest, t - from); from = t }
            longest = max(longest, now - from)
            out.append(State(row: row, target: target, goalDays: Int(row.amount ?? 30), started: start,
                             lastSlip: slipTimes.last, slips: slipTimes.count, longest: longest))
        }
        return out
    }

    enum Metric: String, CaseIterable, Identifiable {
        case hrv, restingHR, sleep, recovery
        var id: String { rawValue }

        var title: String {
            switch self {
            case .hrv: "HRV"
            case .restingHR: "Resting heart rate"
            case .sleep: "Time asleep"
            case .recovery: "Recovery"
            }
        }

        var symbol: String {
            switch self {
            case .hrv: "waveform.path.ecg"
            case .restingHR: "heart.fill"
            case .sleep: "bed.double.fill"
            case .recovery: "bolt.heart.fill"
            }
        }

        var higherIsBetter: Bool { self != .restingHR }

        func value(_ d: DailyMetric) -> Double? {
            switch self {
            case .hrv: d.avgHrv
            case .restingHR: d.restingHr.map(Double.init)
            case .sleep: d.totalSleepMin
            case .recovery: d.recovery
            }
        }

        func visible(before: Double, during: Double) -> Bool {
            switch self {
            case .hrv: before > 0 && abs(during - before) / before >= 0.05
            case .restingHR: abs(during - before) >= 2
            case .sleep: abs(during - before) >= 15
            case .recovery: abs(during - before) >= 5
            }
        }
    }

    struct Change: Equatable, Identifiable {
        var metric: Metric
        var before: Double
        var during: Double
        var id: String { metric.rawValue }
        var delta: Double { during - before }
        var visible: Bool { metric.visible(before: before, during: during) }

        var better: Bool? { visible ? (delta > 0) == metric.higherIsBetter : nil }
    }

    struct Comparison: Equatable {

        var duringNights: Int
        var beforeNights: Int
        var changes: [Change]

        var ready: Bool { duringNights >= minNights && beforeNights >= minNights }
        var visible: [Change] { ready ? changes.filter(\.visible) : [] }
    }

    static let minNights = 7
    static let beforeDays = 30

    static func compare(days: [DailyMetric], start: Date, now: Date = Date()) -> Comparison {
        let startKey = Repository.localDayKey(start)
        let firstBefore = Repository.localDayKey(start.addingTimeInterval(-Double(beforeDays) * 86_400))
        let nowKey = Repository.localDayKey(now)
        let during = days.filter { $0.day > startKey && $0.day <= nowKey }
        let before = days.filter { $0.day > firstBefore && $0.day <= startKey }
        return compare(with: during, without: before)
    }

    static func compare(with during: [DailyMetric], without before: [DailyMetric]) -> Comparison {
        func mean(_ rows: [DailyMetric], _ m: Metric) -> (Double, Int)? {
            let v = rows.compactMap { m.value($0) }.filter { $0 > 0 }
            return v.isEmpty ? nil : (v.reduce(0, +) / Double(v.count), v.count)
        }
        var changes: [Change] = []
        for m in Metric.allCases {
            guard let b = mean(before, m), let d = mean(during, m) else { continue }
            changes.append(Change(metric: m, before: b.0, during: d.0))
        }
        let nights = { (rows: [DailyMetric]) in rows.filter { $0.totalSleepMin != nil || $0.avgHrv != nil }.count }
        return Comparison(duringNights: nights(during), beforeNights: nights(before), changes: changes)
    }
}

extension Repository {

    func runningDetoxes(now: Date = Date()) async -> [DetoxLog.State] {
        let to = Repository.localDayKey(now.addingTimeInterval(86_400))
        let from = Repository.localDayKey(now.addingTimeInterval(-Double(DetoxLog.lookbackDays) * 86_400))
        let entries = await logEntries(from: from, to: to)
        let foodIds = entries.filter { $0.item == FoodLog.item }.map(\.id)
        var foods: [String: FoodLogRow] = [:]
        if !foodIds.isEmpty, let store = await storeHandle() {
            for row in (try? await store.foodLogs(deviceId: LogBook.deviceId, ids: foodIds)) ?? [] { foods[row.id] = row }
        }
        return DetoxLog.running(entries: entries, foods: foods, now: Int(now.timeIntervalSince1970))
    }

    @discardableResult
    func startDetox(_ target: DetoxLog.Target, goalDays: Int, day: String, start: Date = Date()) async -> LogEntryRow? {
        await writeDetoxRow(item: DetoxLog.item, note: target.key, amount: Double(goalDays), unit: "days", day: day, at: start)
    }

    @discardableResult
    func logDetoxSlip(_ target: DetoxLog.Target, day: String, at: Date = Date()) async -> LogEntryRow? {
        await writeDetoxRow(item: DetoxLog.slipItem, note: target.key, amount: nil, unit: nil, day: day, at: at)
    }

    private func writeDetoxRow(item: String, note: String, amount: Double?, unit: String?, day: String, at: Date) async -> LogEntryRow? {
        guard let store = await storeHandle() else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let row = LogEntryRow(id: DetoxLog.idPrefix + UUID().uuidString, deviceId: LogBook.deviceId, item: item, day: day,
                              start: Int(at.timeIntervalSince1970), amount: amount, unit: unit, answer: true,
                              source: LogBook.Source.sheet.rawValue, note: note, createdAt: now)
        guard (try? await store.upsertLogEntries([row])) != nil else { return nil }
        NotificationCenter.default.post(name: .noopDetoxChanged, object: nil)
        return row
    }

    func stopDetox(_ row: LogEntryRow, at end: Date = Date()) async {
        await updateLogEntry(row, start: row.start, end: Int(end.timeIntervalSince1970), amount: row.amount, note: row.note)
        NotificationCenter.default.post(name: .noopDetoxChanged, object: nil)
    }
}

extension Notification.Name {
    static let noopDetoxChanged = Notification.Name("noop.detox.changed")
}
