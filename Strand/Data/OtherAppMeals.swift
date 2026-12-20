import Foundation
import WhoopStore

struct OtherAppMeal: Codable, Equatable, Sendable {

    var start: Int

    var app: String

    var id: String

    var name: String?
    var nutrients: Nutrients

    var kcal: Double { nutrients[.energy] ?? nutrients.energyFromMacros }
}

enum OtherAppMeals {
    static let idPrefix = "h-food-"

    static let bevelMealKey = "BevelFoodLogId"

    static let joinSeconds = 10 * 60

    struct Sample: Equatable {
        var start: Int
        var nutrient: Nutrient
        var value: Double
        var app: String
        var meal: String?
        var name: String?
        var id: String
    }

    static func group(_ samples: [Sample]) -> [OtherAppMeal] {
        func add(_ s: Sample, to m: inout OtherAppMeal) {
            m.nutrients[s.nutrient] = (m.nutrients[s.nutrient] ?? 0) + s.value
            m.start = min(m.start, s.start)
            if m.name == nil { m.name = s.name }
        }
        func new(_ s: Sample, id: String) -> OtherAppMeal {
            var m = OtherAppMeal(start: s.start, app: s.app, id: id, name: s.name, nutrients: Nutrients())
            m.nutrients[s.nutrient] = s.value
            return m
        }
        var byMeal: [String: OtherAppMeal] = [:]
        var loose: [Sample] = []
        for s in samples where s.value.isFinite && s.value >= 0 {
            guard let meal = s.meal else { loose.append(s); continue }
            let key = s.app + "|" + meal
            if var m = byMeal[key] { add(s, to: &m); byMeal[key] = m } else { byMeal[key] = new(s, id: meal) }
        }
        var out = Array(byMeal.values)
        var open: [String: OtherAppMeal] = [:]
        for s in loose.sorted(by: { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }) {
            if var m = open[s.app], s.start - m.start <= joinSeconds {
                add(s, to: &m); open[s.app] = m
            } else {
                if let done = open[s.app] { out.append(done) }
                open[s.app] = new(s, id: s.id)
            }
        }
        out += open.values
        return out.filter { $0.kcal > 0 || !$0.nutrients.values.isEmpty }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
    }

    static func isImported(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    static func rows(_ m: OtherAppMeal) -> (entry: LogEntryRow, food: FoodLogRow) {
        let id = idPrefix + m.id
        let name = m.name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval(m.start)))
        let entry = LogEntryRow(id: id, deviceId: LogBook.deviceId, item: FoodLog.item,
                                day: Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(m.start))),
                                start: m.start, amount: m.kcal.rounded(), unit: "kcal",
                                source: LogBook.Source.health.rawValue, note: name, createdAt: m.start)
        var nutrients = m.nutrients
        if nutrients[.energy] == nil, m.kcal > 0 { nutrients[.energy] = m.kcal }
        let food = FoodLogRow(id: id, deviceId: LogBook.deviceId, name: name, brand: m.app, source: "health",
                              nutrients: nutrients, createdAt: m.start)
        return (entry, food)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension Repository {

    func replaceOtherAppMeals(_ meals: [OtherAppMeal], from: String, to: String) async {
        guard let store = await storeHandle() else { return }
        let have = ((try? await store.logEntries(deviceId: LogBook.deviceId, from: from, to: to)) ?? [])
            .filter { OtherAppMeals.isImported($0.id) }
        let wanted = meals.map(OtherAppMeals.rows).filter { $0.entry.day >= from && $0.entry.day <= to }
        let haveFoods = (try? await store.foodLogs(deviceId: LogBook.deviceId, ids: have.map(\.id))) ?? []
        let same = Set(have.map(\.id)) == Set(wanted.map(\.entry.id))
            && wanted.allSatisfy { w in
                have.contains { $0.id == w.entry.id && $0.start == w.entry.start && $0.amount == w.entry.amount && $0.note == w.entry.note }
                    && haveFoods.contains { $0.id == w.food.id && $0.nutrients == w.food.nutrients }
            }
        guard !same else { return }
        let gone = have.map(\.id)
        _ = try? await store.deleteLogEntries(ids: gone)
        _ = try? await store.deleteFoodLogs(ids: gone)
        if !wanted.isEmpty {
            _ = try? await store.upsertLogEntries(wanted.map(\.entry))
            _ = try? await store.upsertFoodLogs(wanted.map(\.food))
        }
        FastLog.invalidate()
        FoodLog.changed()
    }
}
