import Foundation
import WhoopStore

enum Recipe {
    static let source = "recipe"

    static func total(_ ingredients: [RecipeIngredient]) -> Nutrients {
        Nutrients.total(ingredients.map(\.nutrients))
    }

    static func grams(_ ingredients: [RecipeIngredient]) -> Double? {
        let known = ingredients.compactMap(\.grams)
        return !ingredients.isEmpty && known.count == ingredients.count ? known.reduce(0, +) : nil
    }

    static func item(id: String, name: String, ingredients: [RecipeIngredient], makes: Int, createdAt: Int,
                     favorite: Bool = true, totalGrams: Double? = nil) -> FoodItemRow {
        let n = max(1, makes)
        let label = n == 1 ? String(localized: "1 recipe") : String(localized: "1 serving")
        let whole = totalGrams.flatMap { $0 > 0 ? $0 : nil } ?? grams(ingredients)
        return FoodItemRow(id: id, deviceId: LogBook.deviceId, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                           source: source, servings: [FoodServing(label: label, grams: whole.map { $0 / Double(n) })],
                           nutrients: total(ingredients).scaled(by: 1 / Double(n)), favorite: favorite,
                           createdAt: createdAt, ingredients: ingredients)
    }

    static func summedGrams(_ ingredients: [RecipeIngredient]) -> (grams: Double, complete: Bool) {
        (ingredients.compactMap(\.grams).reduce(0, +), ingredients.allSatisfy { $0.grams != nil })
    }

    static func setWeight(_ item: FoodItemRow) -> Double? {
        guard let list = item.ingredients, let one = item.servings.first?.grams else { return nil }
        let whole = one * Double(makes(item))
        let summed = summedGrams(list)
        return summed.complete && abs(summed.grams - whole) < 1 ? nil : whole
    }

    static func makes(_ item: FoodItemRow) -> Int {
        guard let list = item.ingredients, !list.isEmpty else { return 1 }
        func kcal(_ n: Nutrients) -> Double { n[.energy] ?? n.energyFromMacros }
        let whole = kcal(total(list)), one = kcal(item.nutrients)
        guard whole > 0, one > 0 else { return 1 }
        return max(1, Int((whole / one).rounded()))
    }

    static func amount(serving: String?, count: Double) -> String {
        let one = serving ?? String(localized: "1 serving")
        return count == 1 ? one : "\(count.formatted(.number.precision(.fractionLength(0...2)))) × \(one)"
    }

    static func ingredient(_ d: FoodDraft) -> RecipeIngredient {
        let amount = Self.amount(serving: d.serving, count: d.servings)
        return RecipeIngredient(name: d.name, brand: d.brand, amount: amount, grams: d.grams, nutrients: d.nutrients,
                                source: d.source, barcode: d.barcode, serving: d.serving, count: d.servings)
    }

    static func ingredient(_ i: FoodAI.Item) -> RecipeIngredient {
        RecipeIngredient(name: i.name, amount: i.serving, grams: i.grams ?? grams(in: i.serving), nutrients: i.nutrients,
                         source: i.source, serving: i.serving, count: 1)
    }

    static func grams(in serving: String) -> Double? {
        let t = serving.lowercased().replacingOccurrences(of: ",", with: ".")
        guard let r = t.range(of: #"(\d+(\.\d+)?)\s*(g|gr|grams?|ml)\b"#, options: .regularExpression) else { return nil }
        let num = t[r].prefix { $0.isNumber || $0 == "." }
        return Double(num).flatMap { $0 > 0 ? $0 : nil }
    }

    static func ingredient(_ f: FoodLogRow) -> RecipeIngredient {
        RecipeIngredient(name: f.name, brand: f.brand, amount: amount(serving: f.serving, count: f.servings), grams: f.grams,
                         nutrients: f.nutrients, source: f.source, barcode: f.barcode, serving: f.serving, count: f.servings)
    }

    static func scaled(_ ing: RecipeIngredient, to count: Double) -> RecipeIngredient {
        let was = max(ing.count ?? 1, 0.0001)
        let factor = max(0, count) / was
        var out = ing
        out.nutrients = ing.nutrients.scaled(by: factor)
        out.grams = ing.grams.map { $0 * factor }
        out.count = count
        out.amount = amount(serving: ing.serving ?? ing.amount, count: count)
        return out
    }

    static func ingredient(_ c: FoodCandidate) -> RecipeIngredient {
        let index = c.usualServing
        let serving = c.servings.indices.contains(index) ? c.servings[index] : FoodServing(label: String(localized: "1 serving"))
        var factor = 1.0
        if index > 0, let ref = c.servings.first?.grams, ref > 0, let g = serving.grams { factor = g / ref }
        return RecipeIngredient(name: c.name, brand: c.brand, amount: serving.label, grams: serving.grams,
                                nutrients: c.nutrients.scaled(by: factor),
                                source: c.id.hasPrefix("food-") ? "library" : c.source, barcode: c.barcode,
                                serving: serving.label, count: 1)
    }
}
