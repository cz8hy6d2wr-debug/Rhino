import Foundation
import WhoopStore

enum NutrientFill {

    static let never: Set<Nutrient> = [.energy, .protein, .carbs, .fat]

    static let maxMacroGap = 10.0

    static let maxEnergyGap = 0.20

    static func per100g(_ c: FoodCandidate) -> Nutrients? {
        guard let grams = c.servings.first?.grams, grams > 0 else { return nil }
        return c.nutrients.scaled(by: 100 / grams)
    }

    static func gap(_ p: Nutrients, _ f: Nutrients) -> Double? {
        guard let pe = p[.energy], pe > 0, let fe = f[.energy], abs(fe - pe) / pe <= maxEnergyGap else { return nil }
        var total = 0.0
        for n in [Nutrient.protein, .fat, .carbs] {
            guard let a = p[n], let b = f[n] else { return nil }
            total += abs(a - b)
        }
        if let a = p[.sugar], let b = f[.sugar] { total += abs(a - b) }
        return total
    }

    static func closest(name: String, per100g p: Nutrients, in foods: [FoodDatabase.Food]) -> FoodDatabase.Food? {
        let terms = Set(FoodDatabase.terms(name))
        guard !terms.isEmpty else { return nil }
        var best: (gap: Double, food: FoodDatabase.Food)?
        for f in foods where !terms.isDisjoint(with: f.words) {
            guard let g = gap(p, f.per100g), g <= maxMacroGap else { continue }
            if best == nil || g < best!.gap { best = (g, f) }
        }
        return best?.food
    }

    static func filled(_ c: FoodCandidate, foods: [FoodDatabase.Food]) -> FoodCandidate {
        guard c.estimate == nil, let p = per100g(c), let grams = c.servings.first?.grams,
              let donor = closest(name: c.name, per100g: p, in: foods) else { return c }
        var out = c
        var added: [Nutrient] = []
        for (n, v) in donor.per100g.values where c.nutrients[n] == nil && !never.contains(n) {
            out.nutrients[n] = v * grams / 100
            added.append(n)
        }
        guard !added.isEmpty else { return c }
        out.estimate = NutrientEstimate(from: donor.name,
                                        nutrients: added.sorted { $0.rawValue < $1.rawValue })
        return out
    }
}
