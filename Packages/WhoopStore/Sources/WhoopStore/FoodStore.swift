import Foundation
import GRDB

public enum Nutrient: String, CaseIterable, Codable, Sendable {
    case energy, protein, carbs, fat, fiber, sugar, addedSugar
    case saturatedFat, transFat, monoFat, polyFat, cholesterol
    case sodium, potassium, calcium, iron, magnesium, zinc, phosphorus, chloride
    case copper, manganese, selenium, iodine, chromium, molybdenum
    case vitaminA, vitaminC, vitaminD, vitaminE, vitaminK
    case thiamin, riboflavin, niacin, pantothenicAcid, vitaminB6, biotin, folate, vitaminB12
    case caffeine, alcohol, water

    public enum Unit: String, Sendable { case kcal, g, mg, mcg, ml }
    public enum Group: String, CaseIterable, Sendable { case core, fats, minerals, vitamins, other }

    public var unit: Unit {
        switch self {
        case .energy: return .kcal
        case .protein, .carbs, .fat, .fiber, .sugar, .addedSugar, .saturatedFat, .transFat, .monoFat, .polyFat, .alcohol:
            return .g
        case .water: return .ml
        case .vitaminA, .vitaminD, .vitaminK, .biotin, .folate, .vitaminB12, .selenium, .iodine, .chromium, .molybdenum:
            return .mcg
        default: return .mg
        }
    }

    public var group: Group {
        switch self {
        case .energy, .protein, .carbs, .fiber, .sugar, .addedSugar: return .core
        case .fat, .saturatedFat, .transFat, .monoFat, .polyFat, .cholesterol: return .fats
        case .sodium, .potassium, .calcium, .iron, .magnesium, .zinc, .phosphorus, .chloride,
             .copper, .manganese, .selenium, .iodine, .chromium, .molybdenum: return .minerals
        case .vitaminA, .vitaminC, .vitaminD, .vitaminE, .vitaminK, .thiamin, .riboflavin, .niacin,
             .pantothenicAcid, .vitaminB6, .biotin, .folate, .vitaminB12: return .vitamins
        case .caffeine, .alcohol, .water: return .other
        }
    }

    public static let macros: [Nutrient] = [.protein, .carbs, .fat]
}

public struct Nutrients: Equatable, Codable, Sendable {
    public var values: [Nutrient: Double]

    public init(_ values: [Nutrient: Double] = [:]) {
        self.values = values.filter { $0.value.isFinite && $0.value >= 0 }
    }

    public subscript(_ n: Nutrient) -> Double? {
        get { values[n] }
        set { values[n] = newValue.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
    }

    public var kcal: Double { values[.energy] ?? 0 }
    public var isEmpty: Bool { values.isEmpty }

    public func scaled(by factor: Double) -> Nutrients {
        guard factor.isFinite, factor >= 0 else { return Nutrients() }
        return Nutrients(values.mapValues { $0 * factor })
    }

    public static func total(_ list: [Nutrients]) -> Nutrients {
        var out: [Nutrient: Double] = [:]
        for n in list { for (k, v) in n.values { out[k, default: 0] += v } }
        return Nutrients(out)
    }

    public var energyFromMacros: Double {
        (values[.protein] ?? 0) * 4 + (values[.carbs] ?? 0) * 4 + (values[.fat] ?? 0) * 9 + (values[.alcohol] ?? 0) * 7
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: Double].self)
        var out: [Nutrient: Double] = [:]
        for (k, v) in raw { if let n = Nutrient(rawValue: k) { out[n] = v } }
        self.init(out)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }))
    }

    public var json: String {
        let data = (try? JSONEncoder.sorted.encode(self)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    public init(json: String?) {
        guard let json, let data = json.data(using: .utf8),
              let n = try? JSONDecoder().decode(Nutrients.self, from: data) else { self.init(); return }
        self = n
    }
}

private extension JSONEncoder {
    static let sorted: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()
}

public struct FoodServing: Equatable, Codable, Sendable, Hashable {
    public var label: String
    public var grams: Double?
    public init(label: String, grams: Double? = nil) {
        self.label = label
        self.grams = grams
    }
}

public struct NutrientEstimate: Equatable, Codable, Sendable {
    public var from: String
    public var nutrients: [Nutrient]

    public init(from: String, nutrients: [Nutrient]) {
        self.from = from
        self.nutrients = nutrients
    }

    var json: String { String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self) }

    init?(json: String?) {
        guard let data = json?.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(NutrientEstimate.self, from: data) else { return nil }
        self = decoded
    }
}

public struct FoodLogRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var deviceId: String
    public var name: String
    public var brand: String?

    public var serving: String?

    public var servings: Double

    public var grams: Double?

    public var source: String
    public var barcode: String?

    public var foodId: String?

    public var nutrients: Nutrients
    public var createdAt: Int

    public var estimate: NutrientEstimate?

    public init(id: String, deviceId: String, name: String, brand: String? = nil, serving: String? = nil,
                servings: Double = 1, grams: Double? = nil, source: String, barcode: String? = nil,
                foodId: String? = nil, nutrients: Nutrients, createdAt: Int, estimate: NutrientEstimate? = nil) {
        self.estimate = estimate
        self.id = id
        self.deviceId = deviceId
        self.name = name
        self.brand = brand
        self.serving = serving
        self.servings = servings
        self.grams = grams
        self.source = source
        self.barcode = barcode
        self.foodId = foodId
        self.nutrients = nutrients
        self.createdAt = createdAt
    }

    static func decode(_ row: Row) -> FoodLogRow {
        FoodLogRow(id: row["id"], deviceId: row["deviceId"], name: row["name"], brand: row["brand"],
                   serving: row["serving"], servings: row["servings"], grams: row["grams"], source: row["source"],
                   barcode: row["barcode"], foodId: row["foodId"], nutrients: Nutrients(json: row["nutrients"]),
                   createdAt: row["createdAt"], estimate: NutrientEstimate(json: row["estimate"]))
    }
}

public struct RecipeIngredient: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var brand: String?

    public var amount: String
    public var grams: Double?

    public var nutrients: Nutrients

    public var source: String
    public var barcode: String?

    public var serving: String?
    public var count: Double?

    public init(id: String = UUID().uuidString, name: String, brand: String? = nil, amount: String, grams: Double? = nil,
                nutrients: Nutrients, source: String, barcode: String? = nil, serving: String? = nil, count: Double? = nil) {
        self.id = id; self.name = name; self.brand = brand; self.amount = amount; self.grams = grams
        self.nutrients = nutrients; self.source = source; self.barcode = barcode
        self.serving = serving; self.count = count
    }

    static func decodeList(_ json: String?) -> [RecipeIngredient]? {
        guard let data = json?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([RecipeIngredient].self, from: data)
    }

    static func encodeList(_ list: [RecipeIngredient]?) -> String? {
        guard let list, let data = try? JSONEncoder().encode(list) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

public struct FoodItemRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var deviceId: String
    public var name: String
    public var brand: String?
    public var barcode: String?

    public var source: String

    public var servings: [FoodServing]
    public var nutrients: Nutrients
    public var favorite: Bool
    public var lastUsed: Int?
    public var useCount: Int
    public var createdAt: Int

    public var estimate: NutrientEstimate?

    public var ingredients: [RecipeIngredient]?

    public init(id: String, deviceId: String, name: String, brand: String? = nil, barcode: String? = nil,
                source: String, servings: [FoodServing], nutrients: Nutrients, favorite: Bool = false,
                lastUsed: Int? = nil, useCount: Int = 0, createdAt: Int, estimate: NutrientEstimate? = nil,
                ingredients: [RecipeIngredient]? = nil) {
        self.estimate = estimate
        self.ingredients = ingredients
        self.id = id
        self.deviceId = deviceId
        self.name = name
        self.brand = brand
        self.barcode = barcode
        self.source = source
        self.servings = servings.isEmpty ? [FoodServing(label: "1 serving")] : servings
        self.nutrients = nutrients
        self.favorite = favorite
        self.lastUsed = lastUsed
        self.useCount = useCount
        self.createdAt = createdAt
    }

    static func decode(_ row: Row) -> FoodItemRow {
        let servingsJSON: String? = row["servings"]
        let servings = servingsJSON.flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([FoodServing].self, from: $0) } ?? []
        return FoodItemRow(id: row["id"], deviceId: row["deviceId"], name: row["name"], brand: row["brand"],
                           barcode: row["barcode"], source: row["source"], servings: servings,
                           nutrients: Nutrients(json: row["nutrients"]), favorite: (row["favorite"] as Int) == 1,
                           lastUsed: row["lastUsed"], useCount: row["useCount"], createdAt: row["createdAt"],
                           estimate: NutrientEstimate(json: row["estimate"]),
                           ingredients: RecipeIngredient.decodeList(row["ingredients"]))
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertFoodLogs(_ rows: [FoodLogRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO foodLog (id, deviceId, name, brand, serving, servings, grams, source, barcode,
                                         foodId, nutrients, createdAt, estimate)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET name = excluded.name, brand = excluded.brand,
                        serving = excluded.serving, servings = excluded.servings, grams = excluded.grams,
                        source = excluded.source, barcode = excluded.barcode, foodId = excluded.foodId,
                        nutrients = excluded.nutrients, estimate = excluded.estimate
                    """, arguments: [r.id, r.deviceId, r.name, r.brand, r.serving, r.servings, r.grams, r.source,
                                     r.barcode, r.foodId, r.nutrients.json, r.createdAt, r.estimate?.json])
            }
            return rows.count
        }
    }

    public func foodLogs(deviceId: String, ids: [String]) async throws -> [FoodLogRow] {
        guard !ids.isEmpty else { return [] }
        return try syncRead { db in
            let marks = Array(repeating: "?", count: ids.count).joined(separator: ",")
            var args: [DatabaseValueConvertible] = [deviceId]
            args += ids
            return try Row.fetchAll(db, sql: "SELECT * FROM foodLog WHERE deviceId = ? AND id IN (\(marks))",
                                    arguments: StatementArguments(args)).map(FoodLogRow.decode)
        }
    }

    public func foodLogs(deviceId: String, from: String, to: String) async throws -> [(day: String, start: Int?, food: FoodLogRow)] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT f.*, e.day AS entryDay, e.start AS entryStart FROM foodLog f
                JOIN logEntry e ON e.id = f.id AND e.deviceId = f.deviceId
                WHERE f.deviceId = ? AND e.day >= ? AND e.day <= ?
                ORDER BY e.day ASC, e.start IS NULL, e.start ASC, f.createdAt ASC
                """, arguments: [deviceId, from, to]).map { row in
                    (day: row["entryDay"], start: row["entryStart"], food: FoodLogRow.decode(row))
                }
        }
    }

    @discardableResult
    public func deleteFoodLogs(ids: [String]) async throws -> Int {
        guard !ids.isEmpty else { return 0 }
        return try syncWrite { db in
            var removed = 0
            for id in ids {
                try db.execute(sql: "DELETE FROM foodLog WHERE id = ?", arguments: [id])
                removed += db.changesCount
            }
            return removed
        }
    }

    @discardableResult
    public func upsertFoodItems(_ rows: [FoodItemRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            for r in rows {
                let servings = String(decoding: (try? JSONEncoder().encode(r.servings)) ?? Data("[]".utf8), as: UTF8.self)
                try db.execute(sql: """
                    INSERT INTO foodItem (id, deviceId, name, brand, barcode, source, servings, nutrients, favorite,
                                          lastUsed, useCount, createdAt, estimate, ingredients)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET name = excluded.name, brand = excluded.brand,
                        barcode = excluded.barcode, source = excluded.source, servings = excluded.servings,
                        nutrients = excluded.nutrients, favorite = excluded.favorite, lastUsed = excluded.lastUsed,
                        useCount = excluded.useCount, estimate = excluded.estimate, ingredients = excluded.ingredients
                    """, arguments: [r.id, r.deviceId, r.name, r.brand, r.barcode, r.source, servings,
                                     r.nutrients.json, r.favorite ? 1 : 0, r.lastUsed, r.useCount, r.createdAt,
                                     r.estimate?.json, RecipeIngredient.encodeList(r.ingredients)])
            }
            return rows.count
        }
    }

    public func foodItems(deviceId: String) async throws -> [FoodItemRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM foodItem WHERE deviceId = ?
                ORDER BY favorite DESC, lastUsed IS NULL, lastUsed DESC, name COLLATE NOCASE ASC
                """, arguments: [deviceId]).map(FoodItemRow.decode)
        }
    }

    public func foodItem(deviceId: String, barcode: String) async throws -> FoodItemRow? {
        try syncRead { db in
            try Row.fetchOne(db, sql: "SELECT * FROM foodItem WHERE deviceId = ? AND barcode = ? LIMIT 1",
                             arguments: [deviceId, barcode]).map(FoodItemRow.decode)
        }
    }

    @discardableResult
    public func deleteFoodItems(ids: [String]) async throws -> Int {
        guard !ids.isEmpty else { return 0 }
        return try syncWrite { db in
            var removed = 0
            for id in ids {
                try db.execute(sql: "DELETE FROM foodItem WHERE id = ?", arguments: [id])
                removed += db.changesCount
            }
            return removed
        }
    }

    public func setFoodDayComplete(deviceId: String, day: String, complete: Bool?) async throws {
        try syncWrite { db in
            if let complete {
                try db.execute(sql: """
                    INSERT INTO foodDayMark (deviceId, day, complete) VALUES (?, ?, ?)
                    ON CONFLICT(deviceId, day) DO UPDATE SET complete = excluded.complete
                    """, arguments: [deviceId, day, complete ? 1 : 0])
            } else {
                try db.execute(sql: "DELETE FROM foodDayMark WHERE deviceId = ? AND day = ?", arguments: [deviceId, day])
            }
        }
    }

    public func foodDayMarks(deviceId: String, from: String, to: String) async throws -> [String: Bool] {
        try syncRead { db in
            let rows = try Row.fetchAll(db, sql: "SELECT day, complete FROM foodDayMark WHERE deviceId = ? AND day >= ? AND day <= ?",
                                        arguments: [deviceId, from, to])
            return Dictionary(rows.map { (($0["day"] as String), ($0["complete"] as Int) != 0) }, uniquingKeysWith: { _, b in b })
        }
    }
}
