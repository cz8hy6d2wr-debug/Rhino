import Foundation
import WhoopStore

enum FoodGroup: String, CaseIterable, Codable, Identifiable {
    case vegetables, fruit, wholeGrains, nutsLegumes, fish, healthyOils
    case redMeat, processedMeat, addedSugar, sodium, alcohol

    var id: String { rawValue }
    var isLimit: Bool { [.redMeat, .processedMeat, .addedSugar, .sodium, .alcohol].contains(self) }

    var name: String {
        switch self {
        case .vegetables: String(localized: "Vegetables")
        case .fruit: String(localized: "Fruit")
        case .wholeGrains: String(localized: "Whole grains")
        case .nutsLegumes: String(localized: "Nuts and legumes")
        case .fish: String(localized: "Fish")
        case .healthyOils: String(localized: "Healthy oils")
        case .redMeat: String(localized: "Red meat")
        case .processedMeat: String(localized: "Processed meat")
        case .addedSugar: String(localized: "Added sugar")
        case .sodium: String(localized: "Sodium")
        case .alcohol: String(localized: "Alcohol")
        }
    }

    var rule: String {
        switch self {
        case .vegetables: String(localized: "+10 at 400 g a day (about 5 portions).")
        case .fruit: String(localized: "+10 at 200 g a day (about 2 portions).")
        case .wholeGrains: String(localized: "+10 at 75 g a day of whole grains.")
        case .nutsLegumes: String(localized: "+10 at a handful of nuts (30 g) or a bowl of beans or lentils (100 g).")
        case .fish: String(localized: "+10 at a portion of fish (100 g); oily fish counts best.")
        case .healthyOils: String(localized: "+10 at a tablespoon of olive oil, or an avocado.")
        case .redMeat: String(localized: "−5 from the first portion (120 g), down to −10 at two.")
        case .processedMeat: String(localized: "−10 at one portion (50 g) of ham, bacon, sausage or salami.")
        case .addedSugar: String(localized: "Free under your limit; then down to −10 at twice the limit.")
        case .sodium: String(localized: "Free under your limit; then down to −10 at one and a half times the limit.")
        case .alcohol: String(localized: "−5 per drink past the first (a drink is 14 g of alcohol), down to −10.")
        }
    }

    var fullGrams: Double {
        switch self {
        case .vegetables: 400
        case .fruit: 200
        case .wholeGrains: 75
        case .nutsLegumes: 60
        case .fish: 100
        case .healthyOils: 14
        case .redMeat: 120
        case .processedMeat: 50
        default: 0
        }
    }

    var usualPortion: Double {
        switch self {
        case .vegetables: 80
        case .fruit: 120
        case .wholeGrains: 40
        case .nutsLegumes: 60
        case .fish: 120
        case .healthyOils: 10
        case .redMeat: 120
        case .processedMeat: 50
        default: 0
        }
    }

    var words: [String] {
        switch self {
        case .processedMeat: ["bacon", "ham", "sausage", "salami", "pepperoni", "hot dog", "chorizo", "prosciutto",
                              "jerky", "deli", "bologna", "frankfurter", "pastrami", "corned beef", "loukaniko"]
        case .redMeat: ["beef", "steak", "burger", "lamb", "pork", "veal", "mince", "gyro", "souvlaki", "meatball",
                        "kebab", "brisket", "ribs", "moussaka", "bolognese"]
        case .fish: ["salmon", "tuna", "sardine", "mackerel", "cod", "trout", "anchov", "herring", "fish", "shrimp",
                     "prawn", "seabass", "sea bass", "sea bream", "octopus", "squid", "mussel"]
        case .nutsLegumes: ["almond", "walnut", "cashew", "pistachio", "peanut", "hazelnut", "nut", "lentil", "bean",
                            "chickpea", "hummus", "fava", "edamame", "tofu", "tempeh", "pea soup", "seed"]
        case .wholeGrains: ["oat", "porridge", "whole grain", "wholegrain", "whole wheat", "wholemeal", "brown rice",
                            "quinoa", "barley", "buckwheat", "rye", "bulgur", "muesli", "granola", "spelt"]
        case .healthyOils: ["olive oil", "avocado", "rapeseed oil", "canola oil", "flaxseed", "olives"]
        case .fruit: ["apple", "banana", "orange", "berry", "berries", "blueberr", "strawberr", "raspberr", "blackberr",
                      "cranberr", "watermelon", "grape", "pear", "peach", "plum", "kiwi",
                      "mango", "pineapple", "melon", "cherry", "cherries", "apricot", "fig", "pomegranate", "fruit",
                      "mandarin", "clementine", "nectarine", "dates"]
        case .vegetables: ["salad", "spinach", "broccoli", "carrot", "tomato", "cucumber", "pepper", "lettuce", "kale",
                           "cabbage", "zucchini", "courgette", "aubergine", "eggplant", "onion", "mushroom", "cauliflower",
                           "asparagus", "green bean", "vegetable", "veggie", "beetroot", "horta", "greek salad", "soup"]
        default: []
        }
    }

    static let foodGroups: [FoodGroup] = [.processedMeat, .redMeat, .fish, .nutsLegumes, .wholeGrains, .healthyOils, .fruit, .vegetables]
}

struct FoodQuality: Equatable {
    struct Contribution: Equatable, Identifiable {
        var group: FoodGroup

        var points: Double

        var amount: Double
        var foods: [String]
        var id: String { group.rawValue }
    }

    enum Band: Equatable { case low, fair, optimal }

    var contributions: [Contribution]

    var balance: Double

    var score: Int?

    var toUnlock: Double

    var band: Band? {
        guard let score else { return nil }
        return score < 34 ? .low : score <= 67 ? .fair : .optimal
    }

    static func unlockAt(goal: Double) -> Double { min(800, max(400, goal * 0.4)) }

    static func group(of name: String) -> FoodGroup? {

        let n = " " + String(name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }) + " "
        func has(_ word: String) -> Bool { n.contains(" " + word) }

        let poultry = ["chicken", "turkey", "poultry", "κοτόπουλο"].contains(where: has)
        return FoodGroup.foodGroups.first { g in
            if g == .redMeat && poultry { return false }
            return g.words.contains(where: has)
        }
    }

    static func score(foods: [FoodLogRow], targets: NutritionTargets) -> FoodQuality {
        var grams: [FoodGroup: Double] = [:]
        var names: [FoodGroup: [String]] = [:]
        for f in foods {
            guard let g = group(of: f.name) else { continue }
            grams[g, default: 0] += f.grams ?? g.usualPortion * max(0.25, f.servings)
            names[g, default: []].append(f.name)
        }
        let total = Nutrients.total(foods.map(\.nutrients))
        let eaten = total[.energy] ?? total.energyFromMacros

        var out: [Contribution] = []
        for g in [FoodGroup.vegetables, .fruit, .wholeGrains, .nutsLegumes, .fish, .healthyOils] {
            let have = grams[g] ?? 0
            out.append(Contribution(group: g, points: min(10, 10 * have / g.fullGrams), amount: have, foods: names[g] ?? []))
        }
        let red = grams[.redMeat] ?? 0
        out.append(Contribution(group: .redMeat, points: red <= 0 ? 0 : -min(10, 5 + 5 * max(0, red - 120) / 120),
                                amount: red, foods: names[.redMeat] ?? []))
        let processed = grams[.processedMeat] ?? 0
        out.append(Contribution(group: .processedMeat, points: -min(10, 10 * processed / 50), amount: processed,
                                foods: names[.processedMeat] ?? []))
        let sugar = total[.addedSugar] ?? 0
        out.append(Contribution(group: .addedSugar, points: over(sugar, limit: targets.addedSugar, fullAt: 2),
                                amount: sugar, foods: []))
        let sodium = total[.sodium] ?? 0
        out.append(Contribution(group: .sodium, points: over(sodium, limit: targets.sodium, fullAt: 1.5),
                                amount: sodium, foods: []))
        let drinks = (total[.alcohol] ?? 0) / 14
        out.append(Contribution(group: .alcohol, points: -min(10, 5 * max(0, drinks - 1)), amount: drinks, foods: []))

        let ratio = targets.calories > 0 ? eaten / targets.calories : 0
        let balance: Double
        if ratio >= 0.85 && ratio <= 1.10 { balance = 20 }
        else if ratio < 0.85 { balance = max(0, 20 * (ratio - 0.5) / 0.35) }
        else { balance = max(0, 20 * (1.5 - ratio) / 0.40) }

        let need = unlockAt(goal: targets.calories)
        let quality = out.reduce(0) { $0 + $1.points }
        let raw = 40 + quality * 0.6 + balance
        let score = eaten >= need ? Int(min(100, max(1, raw.rounded()))) : nil
        return FoodQuality(contributions: out, balance: balance, score: score, toUnlock: max(0, need - eaten))
    }

    private static func over(_ value: Double, limit: Double, fullAt: Double) -> Double {
        guard limit > 0, value > limit else { return 0 }
        return -min(10, 10 * (value - limit) / (limit * (fullAt - 1)))
    }
}
