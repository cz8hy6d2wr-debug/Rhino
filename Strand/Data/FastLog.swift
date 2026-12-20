import Foundation
import WhoopStore

enum FastLog {
    static let item = "fast"
    static let idPrefix = "fast-"

    static let cleanKcal = 20.0

    static let maxHours = 72

    static let checkHours = 24

    static let lookbackDays = 4

    static let loggerWindow = 48 * 3600
    static let safetySeenKey = "noop.fasting.safetySeen"

    enum Rule: String, Codable, CaseIterable {
        case clean, strict
    }

    struct State: Equatable {

        var start: Int

        var started: Bool

        var row: LogEntryRow?

        var app: String? = nil

        func hours(now: Int) -> Double { Double(max(0, now - start)) / 3600 }
    }

    struct Past: Equatable, Identifiable {
        var start: Int
        var end: Int

        var started: Bool
        var id: Int { start }
        var hours: Double { Double(end - start) / 3600 }
    }

    static let historyMinHours = 10

    static func history(entries: [LogEntryRow], foods: [String: FoodLogRow], rule: Rule, now: Int, days: Int) -> [Past] {
        let since = now - days * 86_400
        let breaks = entries.filter { ($0.start ?? .max) <= now && Self.breaks($0, food: foods[$0.id], rule: rule) }
            .compactMap(\.start).sorted()
        var raw: [Past] = []
        for f in entries where f.item == item && f.answer != false {
            guard let s = f.start, s <= now else { continue }
            let e = f.end ?? breaks.first { $0 > s } ?? now
            if e > s { raw.append(Past(start: s, end: e, started: true)) }
        }
        let logsFood = entries.contains { $0.item == FoodLog.item || eatingItems.contains($0.item) }
        if logsFood {
            for (a, b) in zip(breaks, breaks.dropFirst()) where b - a >= historyMinHours * 3600 {
                raw.append(Past(start: a, end: b, started: false))
            }
        }
        var merged: [Past] = []
        for p in raw.sorted(by: { $0.start < $1.start }) {
            if var last = merged.last, p.start <= last.end {
                last.end = max(last.end, p.end)
                last.started = last.started || p.started
                merged[merged.count - 1] = last
            } else {
                merged.append(p)
            }
        }
        return merged.filter { $0.end >= since && $0.end - $0.start <= maxHours * 3600 }
    }

    static func nights(history: [Past], days: [DailyMetric], goalHours: Int) -> DetoxLog.Comparison {
        let long = Set(history.filter { $0.hours >= Double(goalHours) }
            .map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.end))) })
        let first = history.map(\.start).min().map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0))) } ?? ""
        let window = days.filter { $0.day >= first }
        return DetoxLog.compare(with: window.filter { long.contains($0.day) }, without: window.filter { !long.contains($0.day) })
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cached: (rule: Rule, at: Date, state: State?)?
    static let cacheSeconds: TimeInterval = 60

    static func invalidate() {
        cacheLock.lock(); cached = nil; cacheLock.unlock()
    }

    fileprivate static func cachedState(rule: Rule, now: Date) -> State?? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let c = cached, c.rule == rule, now.timeIntervalSince(c.at) < cacheSeconds, now >= c.at else { return nil }
        return .some(c.state)
    }

    fileprivate static func store(_ state: State?, rule: Rule, at: Date) {
        cacheLock.lock(); cached = (rule, at, state); cacheLock.unlock()
    }

    static let eatingItems: Set<String> = ["meal", "lateMeal", "addedSugar", "dairy"]

    static func breaks(_ entry: LogEntryRow, food: FoodLogRow?, rule: Rule) -> Bool {
        guard entry.answer != false, entry.start != nil else { return false }
        switch entry.item {
        case FoodLog.item:
            let kcal = food.map { $0.nutrients[.energy] ?? $0.nutrients.energyFromMacros } ?? entry.amount ?? 0
            return rule == .strict ? kcal > 0 : kcal > cleanKcal
        case "alcohol": return true
        case "energyDrink": return rule == .strict
        default: return eatingItems.contains(entry.item)
        }
    }

    static func current(entries: [LogEntryRow], foods: [String: FoodLogRow], rule: Rule, now: Int) -> State? {
        let past = entries.filter { ($0.start ?? .max) <= now }
        let lastFood = past.filter { breaks($0, food: foods[$0.id], rule: rule) }.max { ($0.start ?? 0) < ($1.start ?? 0) }
        let lastBreak = lastFood?.start
        let fasts = past.filter { $0.item == item && $0.answer != false }
        if let open = fasts.filter({ $0.end == nil }).max(by: { ($0.start ?? 0) < ($1.start ?? 0) }),
           let start = open.start, (lastBreak ?? 0) < start, now - start < maxHours * 3600 {
            return State(start: start, started: true, row: open)
        }
        let logsFood = past.contains { ($0.item == FoodLog.item || eatingItems.contains($0.item)) && now - ($0.start ?? 0) < loggerWindow }
        guard logsFood else { return nil }
        let endedFast = fasts.compactMap(\.end).filter { $0 <= now }.max()
        guard let since = [lastBreak, endedFast].compactMap({ $0 }).max(), now - since < maxHours * 3600 else { return nil }

        let app = since == lastBreak ? lastFood.flatMap { OtherAppMeals.isImported($0.id) ? foods[$0.id]?.brand : nil } : nil
        return State(start: since, started: false, row: nil, app: app)
    }
}

extension Repository {

    func currentFast(now: Date = Date(), rule: FastLog.Rule) async -> FastLog.State? {
        if let hit = FastLog.cachedState(rule: rule, now: now) { return hit }
        let to = Repository.localDayKey(now.addingTimeInterval(86_400))
        let from = Repository.localDayKey(now.addingTimeInterval(-Double(FastLog.lookbackDays) * 86_400))
        let entries = await logEntries(from: from, to: to)
        let foodIds = entries.filter { $0.item == FoodLog.item }.map(\.id)
        var foods: [String: FoodLogRow] = [:]
        if !foodIds.isEmpty, let store = await storeHandle() {
            for row in (try? await store.foodLogs(deviceId: LogBook.deviceId, ids: foodIds)) ?? [] { foods[row.id] = row }
        }
        let rule = rule

        for open in entries where open.item == FastLog.item && open.end == nil && open.answer != false {
            guard let start = open.start,
                  let broke = entries.filter({ ($0.start ?? 0) > start && FastLog.breaks($0, food: foods[$0.id], rule: rule) })
                    .compactMap(\.start).min() else { continue }
            await updateLogEntry(open, start: start, end: broke, amount: open.amount, note: open.note)
        }
        let state = FastLog.current(entries: await logEntries(from: from, to: to), foods: foods, rule: rule,
                                    now: Int(now.timeIntervalSince1970))
        FastLog.store(state, rule: rule, at: now)
        return state
    }

    func fastHistory(days: Int, rule: FastLog.Rule, now: Date = Date()) async -> [FastLog.Past] {
        let to = Repository.localDayKey(now.addingTimeInterval(86_400))
        let from = Repository.localDayKey(now.addingTimeInterval(-Double(days + 1) * 86_400))
        let entries = await logEntries(from: from, to: to)
        let foodIds = entries.filter { $0.item == FoodLog.item }.map(\.id)
        var foods: [String: FoodLogRow] = [:]
        if !foodIds.isEmpty, let store = await storeHandle() {
            for row in (try? await store.foodLogs(deviceId: LogBook.deviceId, ids: foodIds)) ?? [] { foods[row.id] = row }
        }
        return FastLog.history(entries: entries, foods: foods, rule: rule, now: Int(now.timeIntervalSince1970), days: days)
    }

    @discardableResult
    func startFast(day: String, start: Date = Date(), source: LogBook.Source = .sheet) async -> LogEntryRow? {

        guard let store = await storeHandle() else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let row = LogEntryRow(id: FastLog.idPrefix + UUID().uuidString, deviceId: LogBook.deviceId, item: FastLog.item, day: day,
                              start: Int(start.timeIntervalSince1970), answer: true, source: source.rawValue, createdAt: now)
        guard (try? await store.upsertLogEntries([row])) != nil else { return nil }
        FastLog.invalidate()
        NotificationCenter.default.post(name: .noopFastChanged, object: nil)
        return row
    }

    func endFast(_ row: LogEntryRow, at end: Date = Date()) async {
        await updateLogEntry(row, start: row.start, end: Int(end.timeIntervalSince1970), amount: row.amount, note: row.note)
        FastLog.invalidate()
        NotificationCenter.default.post(name: .noopFastChanged, object: nil)
    }
}

extension Notification.Name {
    static let noopFastChanged = Notification.Name("noop.fast.changed")
}
