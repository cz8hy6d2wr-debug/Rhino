import Foundation
import WhoopStore
import StrandAnalytics

enum HydrationStore {

    static let sourceId = "hydration"

    static let key = "hydration"

    static let enabledKey = "noop.hydrationTracking"

    static let entriesKeyPrefix = "noop.hydrationEntries."

    static let customSizeKey = "noop.hydrationCustomSizeML"

    static let importedKey = "hydrationImported"

    static func entriesKey(forDay dayKey: String) -> String { entriesKeyPrefix + dayKey }
}

struct HydrationEntry: Identifiable, Equatable, Codable {
    let id: UUID
    var amountMl: Int
    var loggedAt: Date

    var drink: String?

    init(id: UUID = UUID(), amountMl: Int, loggedAt: Date = Date(), drink: String? = nil) {
        self.id = id
        self.amountMl = amountMl
        self.loggedAt = loggedAt
        self.drink = drink == HydrationDrink.water.rawValue ? nil : drink
    }

    var kind: HydrationDrink { drink.flatMap(HydrationDrink.init(rawValue:)) ?? .water }

    var creditedMl: Double { Double(max(0, amountMl)) * kind.factor }
}

enum HydrationDrink: String, CaseIterable, Identifiable {
    case water, sparkling, electrolyte, tea, coffee, milk, juice, beer, wine

    var id: String { rawValue }

    var name: String {
        switch self {
        case .water: String(localized: "Water")
        case .sparkling: String(localized: "Sparkling")
        case .electrolyte: String(localized: "Electrolyte")
        case .tea: String(localized: "Tea")
        case .coffee: String(localized: "Coffee")
        case .milk: String(localized: "Milk")
        case .juice: String(localized: "Juice")
        case .beer: String(localized: "Beer")
        case .wine: String(localized: "Wine")
        }
    }

    var factor: Double {
        switch self {
        case .juice: 0.9
        case .beer: 0.5
        case .wine: 0
        default: 1
        }
    }

    var sizes: [Int] {
        switch self {
        case .water, .electrolyte: [150, 250, 330, 500, 750]
        case .sparkling: [250, 330, 500, 750, 1000]
        case .tea: [150, 250, 300, 400, 500]
        case .coffee: [60, 120, 240, 350, 470]
        case .milk, .juice: [150, 200, 250, 330, 500]
        case .beer: [250, 330, 440, 500, 568]
        case .wine: [100, 125, 150, 175, 250]
        }
    }

    var usualSize: Int { sizes[2] }

    var sideItem: String? {
        switch self {
        case .coffee: "coffee"
        case .tea: "tea"
        case .electrolyte: "electrolytes"
        case .beer, .wine: "alcohol"
        default: nil
        }
    }

    var caffeineMgPerMl: Double? { self == .coffee ? 0.4 : nil }
}

enum HydrationEntries {

    static func adding(_ entries: [HydrationEntry], amountMl: Int, at date: Date = Date(), drink: String? = nil,
                       id: UUID = UUID()) -> [HydrationEntry] {
        guard amountMl > 0 else { return entries }
        return entries + [HydrationEntry(id: id, amountMl: amountMl, loggedAt: date, drink: drink)]
    }

    static func removing(_ entries: [HydrationEntry], id: UUID) -> [HydrationEntry] {
        entries.filter { $0.id != id }
    }

    static func updating(_ entries: [HydrationEntry], id: UUID, amountMl: Int) -> [HydrationEntry] {
        guard amountMl > 0 else { return removing(entries, id: id) }
        return entries.map { $0.id == id ? HydrationEntry(id: $0.id, amountMl: amountMl, loggedAt: $0.loggedAt, drink: $0.drink) : $0 }
    }

    static func total(_ entries: [HydrationEntry]) -> Double {
        entries.reduce(0) { $0 + $1.creditedMl }
    }
}

extension Repository {

    func hydrationTotal(day: String) async -> Double {
        await hydrationManualTotal(day: day) + hydrationImportedTotal(day: day)
    }

    func hydrationManualTotal(day: String) async -> Double {
        await metricSeriesValue(key: HydrationStore.key, day: day)
    }

    func hydrationImportedTotal(day: String) async -> Double {
        await metricSeriesValue(key: HydrationStore.importedKey, day: day)
    }

    private func metricSeriesValue(key: String, day: String) async -> Double {
        guard let store = await storeHandle() else { return 0 }
        let pts = (try? await store.metricSeries(deviceId: HydrationStore.sourceId,
                                                 key: key, from: day, to: day)) ?? []
        return pts.first?.value ?? 0
    }

    func setImportedHydration(_ mlByDay: [String: Double]) async {
        guard !mlByDay.isEmpty, let store = await storeHandle() else { return }
        let days = mlByDay.keys.sorted()
        guard let from = days.first, let to = days.last else { return }

        guard let existing = try? await store.metricSeries(deviceId: HydrationStore.sourceId,
                                                           key: HydrationStore.importedKey,
                                                           from: from, to: to) else { return }
        var stored: [String: Double] = [:]
        for p in existing { stored[p.day] = p.value }

        let changed: [MetricPoint] = mlByDay.compactMap { (day, ml) -> MetricPoint? in
            let value = max(0, ml)
            guard let current = stored[day] else {

                return value == 0 ? nil : MetricPoint(day: day, key: HydrationStore.importedKey, value: value)
            }

            guard abs(current - value) > 1e-9 else { return nil }
            return MetricPoint(day: day, key: HydrationStore.importedKey, value: value)
        }
        guard !changed.isEmpty else { return }

        _ = try? await store.upsertMetricSeries(changed, deviceId: HydrationStore.sourceId)
        await mirrorImportedWater(Dictionary(uniqueKeysWithValues: changed.map { ($0.day, $0.value) }))

        noteHydrationChanged()
    }

    @discardableResult
    func logHydration(amountMl: Int, day: String? = nil, at: Date = Date(), drink: HydrationDrink = .water,
                      id: UUID = UUID()) async -> Double {

        let previous = Self.hydrationLogTail
        let task = Task { @MainActor [weak self] () -> Double in
            _ = await previous?.value
            return await self?.logHydrationNow(amountMl: amountMl, day: day, at: at, drink: drink, id: id) ?? 0
        }
        Self.hydrationLogTail = Task { _ = await task.value }
        return await task.value
    }

    private static var hydrationLogTail: Task<Void, Never>?

    func hydrationLogsSettled() async { await Self.hydrationLogTail?.value }

    private func logHydrationNow(amountMl: Int, day: String?, at: Date, drink: HydrationDrink, id: UUID) async -> Double {
        let dayKey = day ?? NoopCycleDay.day()
        guard amountMl > 0, let store = await storeHandle() else { return await hydrationTotal(day: dayKey) }

        let current = await hydrationManualTotal(day: dayKey)
        let next = current + Double(amountMl) * drink.factor
        _ = try? await store.upsertMetricSeries(
            [MetricPoint(day: dayKey, key: HydrationStore.key, value: next)],
            deviceId: HydrationStore.sourceId)

        let entries = HydrationEntries.adding(Self.hydrationEntries(day: dayKey), amountMl: amountMl, at: at, drink: drink.rawValue, id: id)
        Self.writeHydrationEntries(entries, day: dayKey)
        if let added = entries.last { await mirrorWater(added, day: dayKey) }

        noteHydrationChanged()

        return next + (await hydrationImportedTotal(day: dayKey))
    }

    func hydrationEntries(day: String? = nil) -> [HydrationEntry] {
        Self.hydrationEntries(day: day ?? NoopCycleDay.day())
    }

    @discardableResult
    func deleteHydrationEntry(id: UUID, day: String? = nil) async -> Double {
        let dayKey = day ?? NoopCycleDay.day()
        let next = HydrationEntries.removing(Self.hydrationEntries(day: dayKey), id: id)
        Self.writeHydrationEntries(next, day: dayKey)
        await mirrorWaterRemoved(id: id)
        return await rebankHydrationTotal(entries: next, day: dayKey)
    }

    @discardableResult
    func updateHydrationEntry(id: UUID, amountMl: Int, day: String? = nil) async -> Double {
        let dayKey = day ?? NoopCycleDay.day()
        let next = HydrationEntries.updating(Self.hydrationEntries(day: dayKey), id: id, amountMl: amountMl)
        Self.writeHydrationEntries(next, day: dayKey)
        await mirrorWaterEdited(id: id, amountMl: amountMl)
        return await rebankHydrationTotal(entries: next, day: dayKey)
    }

    func retimeHydrationEntry(id: UUID, at: Date, day: String) {
        let next = Self.hydrationEntries(day: day).map {
            $0.id == id ? HydrationEntry(id: $0.id, amountMl: $0.amountMl, loggedAt: at, drink: $0.drink) : $0
        }
        Self.writeHydrationEntries(next, day: day)
    }

    func moveHydrationEntries(_ moving: [HydrationEntry], from: String, to: String) async {
        let ids = Set(moving.map(\.id))
        let left = Self.hydrationEntries(day: from).filter { !ids.contains($0.id) }
        let joined = (Self.hydrationEntries(day: to) + moving).sorted { $0.loggedAt < $1.loggedAt }
        Self.writeHydrationEntries(left, day: from)
        Self.writeHydrationEntries(joined, day: to)
        _ = await rebankHydrationTotal(entries: left, day: from)
        _ = await rebankHydrationTotal(entries: joined, day: to)
    }

    @discardableResult
    private func rebankHydrationTotal(entries: [HydrationEntry], day dayKey: String) async -> Double {
        let total = HydrationEntries.total(entries)
        if let store = await storeHandle() {
            _ = try? await store.upsertMetricSeries(
                [MetricPoint(day: dayKey, key: HydrationStore.key, value: total)],
                deviceId: HydrationStore.sourceId)
        }

        noteHydrationChanged()

        return total + (await hydrationImportedTotal(day: dayKey))
    }

    fileprivate static func hydrationEntries(day dayKey: String) -> [HydrationEntry] {
        guard let data = UserDefaults.standard.data(forKey: HydrationStore.entriesKey(forDay: dayKey)),
              let decoded = try? JSONDecoder().decode([HydrationEntry].self, from: data) else { return [] }
        return decoded.sorted { $0.loggedAt < $1.loggedAt }
    }

    fileprivate static func writeHydrationEntries(_ entries: [HydrationEntry], day dayKey: String) {
        let key = HydrationStore.entriesKey(forDay: dayKey)
        if entries.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func hydrationHistory(days: Int = 7, now: Date = Date()) async -> [(day: String, value: Double)] {
        let n = max(1, days)

        let calendar = Calendar.current
        let today = NoopCycleDay.dayStart(for: now)
        func dayBack(_ k: Int) -> Date { calendar.date(byAdding: .day, value: -k, to: today) ?? today }
        let from = dayBack(n - 1)
        let fromKey = Repository.localDayKey(from)
        let toKey = Repository.localDayKey(today)
        var byDay: [String: Double] = [:]
        if let store = await storeHandle() {

            for key in [HydrationStore.key, HydrationStore.importedKey] {
                let pts = (try? await store.metricSeries(deviceId: HydrationStore.sourceId,
                                                         key: key,
                                                         from: fromKey, to: toKey)) ?? []
                for p in pts { byDay[p.day, default: 0] += p.value }
            }
        }
        return (0..<n).map { i in
            let key = Repository.localDayKey(dayBack(n - 1 - i))
            return (key, byDay[key] ?? 0)
        }
    }
}
