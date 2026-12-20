import Foundation
import WhoopStore

struct FoodDraft: Equatable {
    var name: String
    var brand: String?
    var serving: String?
    var servings: Double = 1
    var grams: Double?

    var nutrients: Nutrients
    var source: String = "manual"
    var barcode: String?
    var foodId: String?

    var estimate: NutrientEstimate?

    var kcal: Double { nutrients[.energy] ?? nutrients.energyFromMacros }
}

enum FoodLog {
    static let item = "food"

    static let memorySource = "svea"
    static let idPrefix = "m-food-"

    struct Day: Equatable {
        var foods: [(entry: LogEntryRow, food: FoodLogRow)]
        static func == (a: Day, b: Day) -> Bool { a.foods.map(\.food) == b.foods.map(\.food) && a.foods.map(\.entry) == b.foods.map(\.entry) }
        var total: Nutrients { Nutrients.total(foods.map(\.food.nutrients)) }
        var kcal: Double { foods.reduce(0) { $0 + ($1.food.nutrients[.energy] ?? $1.food.nutrients.energyFromMacros) } }
        var isEmpty: Bool { foods.isEmpty }
    }

    static func mealName(at date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 4..<11: return "Breakfast"
        case 11..<15: return "Lunch"
        case 17..<22: return "Dinner"
        default: return "Snack"
        }
    }
}

extension Repository {

    @discardableResult
    func addFood(_ draft: FoodDraft, day: String, start: Int?, source: LogBook.Source = .sheet) async -> LogEntryRow? {
        guard let store = await storeHandle() else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let id = FoodLog.idPrefix + UUID().uuidString
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = LogEntryRow(id: id, deviceId: LogBook.deviceId, item: FoodLog.item, day: day, start: start,
                                amount: draft.kcal.rounded(), unit: "kcal", source: source.rawValue,
                                note: name.isEmpty ? "Food" : name, createdAt: now)
        var nutrients = draft.nutrients
        if nutrients[.energy] == nil, draft.kcal > 0 { nutrients[.energy] = draft.kcal }
        let food = FoodLogRow(id: id, deviceId: LogBook.deviceId, name: entry.note ?? "Food", brand: draft.brand,
                              serving: draft.serving, servings: draft.servings, grams: draft.grams, source: draft.source,
                              barcode: draft.barcode, foodId: draft.foodId, nutrients: nutrients, createdAt: now,
                              estimate: draft.estimate)
        do {
            try await store.upsertLogEntries([entry])
            try await store.upsertFoodLogs([food])
        } catch {
            _ = try? await store.deleteLogEntries(ids: [id])
            return nil
        }
        if let foodId = draft.foodId { await markFoodUsed(foodId, at: now) }
        FoodLog.changed()
        return entry
    }

    func updateFood(_ entry: LogEntryRow, food: FoodLogRow) async {
        guard let store = await storeHandle() else { return }
        var e = entry
        e.amount = (food.nutrients[.energy] ?? food.nutrients.energyFromMacros).rounded()
        e.note = food.name
        e.editedAt = Int(Date().timeIntervalSince1970)
        _ = try? await store.upsertLogEntries([e])
        _ = try? await store.upsertFoodLogs([food])
        FoodLog.changed()
    }

    func foodDay(_ day: String) async -> FoodLog.Day {
        await foodDays(from: day, to: day)[day] ?? FoodLog.Day(foods: [])
    }

    func foodDays(from: String, to: String) async -> [String: FoodLog.Day] {
        guard let store = await storeHandle() else { return [:] }
        let logged = (try? await store.foodLogs(deviceId: LogBook.deviceId, from: from, to: to)) ?? []
        let entries = (try? await store.logEntries(deviceId: LogBook.deviceId, ids: logged.map(\.food.id))) ?? []
        let byId = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String: FoodLog.Day] = [:]
        for row in logged {
            guard let entry = byId[row.food.id] else { continue }
            out[row.day, default: FoodLog.Day(foods: [])].foods.append((entry, row.food))
        }
        return out
    }

    func food(for entry: LogEntryRow) async -> FoodLogRow? {
        guard entry.item == FoodLog.item, let store = await storeHandle() else { return nil }
        return try? await store.foodLogs(deviceId: LogBook.deviceId, ids: [entry.id]).first
    }

    func deleteFoodDetails(id: String) async {
        guard let store = await storeHandle() else { return }
        _ = try? await store.deleteFoodLogs(ids: [id])
        FoodLog.changed()
    }

    func foodLibrary() async -> [FoodItemRow] {
        guard let store = await storeHandle() else { return [] }
        return (try? await store.foodItems(deviceId: LogBook.deviceId)) ?? []
    }

    func saveFoodItem(_ item: FoodItemRow) async {
        guard let store = await storeHandle() else { return }
        _ = try? await store.upsertFoodItems([item])
    }

    func rememberFoods(_ items: [FoodAI.Item]) async {
        guard let store = await storeHandle(), !items.isEmpty else { return }
        let known = Set(((try? await store.foodItems(deviceId: LogBook.deviceId)) ?? []).map { $0.name.lowercased() })
        let now = Int(Date().timeIntervalSince1970)
        var seen = known
        let rows: [FoodItemRow] = items.compactMap { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !seen.contains(name.lowercased()) else { return nil }
            seen.insert(name.lowercased())
            return FoodItemRow(id: "memory-" + UUID().uuidString, deviceId: LogBook.deviceId, name: name,
                               source: FoodLog.memorySource,
                               servings: [FoodServing(label: item.serving, grams: item.grams)],
                               nutrients: item.nutrients, lastUsed: now, useCount: 1, createdAt: now)
        }
        guard !rows.isEmpty else { return }
        _ = try? await store.upsertFoodItems(rows)
    }

    func deleteFoodItem(id: String) async {
        guard let store = await storeHandle() else { return }
        _ = try? await store.deleteFoodItems(ids: [id])
    }

    private func markFoodUsed(_ id: String, at now: Int) async {
        guard let store = await storeHandle(),
              var item = (try? await store.foodItems(deviceId: LogBook.deviceId))?.first(where: { $0.id == id }) else { return }
        item.lastUsed = now
        item.useCount += 1
        _ = try? await store.upsertFoodItems([item])
    }
}

extension FoodLog {

    static let didChange = Notification.Name("noop.food.didChange")
    static func changed() {
        FastLog.invalidate()
        Task { @MainActor in NotificationCenter.default.post(name: didChange, object: nil) }
    }
}
