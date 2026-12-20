import Foundation
import WhoopStore

enum MealReader {
    struct Part: Equatable {

        var food: String
        var count: Double?
        var grams: Double?

        var unit: String?
    }

    struct Reading: Equatable {
        var items: [FoodAI.Item]

        var unknown: [String]

        var remembered: Int = 0
        var kcal: Double { items.reduce(0) { $0 + $1.kcal } }
    }

    private static let lead = try! NSRegularExpression(pattern:
        #"^(i\s+(had|ate|drank|just had)|had|ate|drank|for\s+(breakfast|lunch|dinner|a snack)|(breakfast|lunch|dinner|snack)\s*:?)\s+"#)
    private static let trail = try! NSRegularExpression(pattern:
        #"\s+(for\s+(breakfast|lunch|dinner|a snack)|at\s+\d{1,2}([:.]\d{2})?\s*(am|pm)?|this\s+(morning|evening)|today|tonight)$"#)
    private static let unitWords: [String: String] = [
        "cup": "cup", "cups": "cup", "slice": "slice", "slices": "slice", "tbsp": "tbsp", "tablespoon": "tbsp",
        "tablespoons": "tbsp", "tsp": "tsp", "teaspoon": "tsp", "teaspoons": "tsp", "piece": "piece", "pieces": "piece",
        "bowl": "cup", "bowls": "cup", "glass": "cup", "glasses": "cup", "can": "can", "cans": "can", "bottle": "bottle",
        "scoop": "scoop", "scoops": "scoop", "handful": "handful", "pinch": "pinch",
    ]
    private static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "half": 0.5, "couple": 2,
    ]

    static func parts(_ text: String) -> [Part] {
        var t = text.lowercased().replacingOccurrences(of: "&", with: ",").replacingOccurrences(of: "+", with: ",")
        for re in [lead, trail] {
            for _ in 0..<2 {
                t = re.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "")
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        let pieces = t.replacingOccurrences(of: " and ", with: ",").replacingOccurrences(of: " with ", with: ",")
            .replacingOccurrences(of: " plus ", with: ",").replacingOccurrences(of: ";", with: ",")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return pieces.compactMap(part)
    }

    static func part(_ raw: String) -> Part? {
        var words = raw.split(separator: " ").map(String.init)
        var count: Double?
        var grams: Double?
        var unit: String?

        if let first = words.first {
            let num = first.replacingOccurrences(of: ",", with: ".")
            if let m = num.range(of: #"^(\d+(\.\d+)?)(g|gr|ml|kg|l)$"#, options: .regularExpression),
               let v = Double(num[m].prefix { $0.isNumber || $0 == "." }) {
                let u = num[m].drop { $0.isNumber || $0 == "." }
                grams = u == "kg" || u == "l" ? v * 1000 : v
                words.removeFirst()
            } else if let v = Double(num) {
                count = v
                words.removeFirst()
            } else if num.contains("/"), let a = Double(num.split(separator: "/").first ?? ""),
                      let b = Double(num.split(separator: "/").last ?? ""), b > 0 {
                count = a / b
                words.removeFirst()
            } else if let v = numberWords[num] {
                count = v
                words.removeFirst()
                if words.first == "a" || words.first == "an" { words.removeFirst() }
            }
        }
        if grams == nil, let next = words.first, ["g", "gr", "grams", "ml", "kg"].contains(next), let c = count {
            grams = next == "kg" ? c * 1000 : c
            count = nil
            words.removeFirst()
        }
        if let next = words.first, let u = unitWords[next] {
            unit = u
            words.removeFirst()
            if words.first == "of" { words.removeFirst() }
        }
        let food = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let connectors: Set<String> = ["and", "with", "plus", "or", "some", "also", "then", "the"]
        guard food.count >= 2, food.contains(where: \.isLetter), !connectors.contains(food) else { return nil }
        return Part(food: food, count: count, grams: grams, unit: unit)
    }

    static func read(_ text: String, library: [FoodItemRow], database: FoodDatabase = .shared) async -> Reading {
        var items: [FoodAI.Item] = []
        var unknown: [String] = []
        var remembered = 0
        for typed in parts(text) {
            if let own = match(typed, in: library) {
                items.append(item(for: typed, candidate: FoodCandidate(own)))
                if own.source == FoodLog.memorySource { remembered += 1 }
                continue
            }

            var p = typed
            p.food = await database.corrected(typed.food)
            if p.food != typed.food, let own = match(p, in: library) {
                items.append(item(for: p, candidate: FoodCandidate(own)))
                if own.source == FoodLog.memorySource { remembered += 1 }
                continue
            }
            if let found = await confident(p, database: database) {
                items.append(found)
                continue
            }

            let words = FoodDatabase.terms(p.food)
            if words.count > 1 {
                var made: [FoodAI.Item] = []
                for word in words {
                    var one = p
                    one.food = word
                    one.grams = nil
                    if word != words.first { one.count = nil }
                    guard let found = await confident(one, database: database) else { made = []; break }
                    made.append(found)
                }
                if !made.isEmpty {
                    items += made
                    continue
                }
            }
            unknown.append(p.food)
        }
        return Reading(items: items, unknown: unknown, remembered: remembered)
    }

    private static func confident(_ p: Part, database: FoodDatabase) async -> FoodAI.Item? {
        let terms = FoodDatabase.terms(p.food)
        guard let main = terms.first,
              let best = await database.search(p.food, limit: 1).first,
              best.head.contains(main) || best.head.contains(where: { $0.hasPrefix(main) })
                || FoodDatabase.everyday[terms.joined(separator: " ")] != nil else { return nil }
        return item(for: p, candidate: best.candidate)
    }

    static func choices(_ text: String, library: [FoodItemRow], database: FoodDatabase = .shared) async -> [FoodAI.Item] {
        let out = await kinds(text, library: library, database: database, closeness: closeness, most: 5)
        return out.count > 1 ? out : []
    }

    static func allKinds(_ text: String, library: [FoodItemRow], database: FoodDatabase = .shared) async -> [FoodAI.Item] {
        await kinds(text, library: library, database: database, closeness: .infinity, most: 25)
    }

    private static func kinds(_ text: String, library: [FoodItemRow], database: FoodDatabase,
                              closeness: Double, most: Int) async -> [FoodAI.Item] {
        let all = parts(text)
        guard all.count == 1, var p = all.first, match(p, in: library) == nil else { return [] }
        p.food = await database.corrected(p.food)
        guard match(p, in: library) == nil else { return [] }
        var terms = FoodDatabase.terms(p.food)
        guard !terms.isEmpty else { return [] }

        if let completed = await database.completion(of: terms), completed != terms {
            terms = completed
            p.food = completed.joined(separator: " ")
        }

        let found = await database.scored(p.food, limit: max(30, most * 2)).filter { hit in
            let lead = hit.food.name.components(separatedBy: ",").prefix(2)
                .flatMap { FoodDatabase.terms($0) }
            return lead.contains { w in terms.contains { w == $0 || w.hasPrefix($0) } }
        }
        guard let best = found.first?.score else { return [] }
        let close = found.filter { $0.score >= best - closeness }
        let labels = kinds(close.map(\.food.name), typed: terms)
        var seen: Set<String> = []
        var out: [FoodAI.Item] = []
        for (hit, label) in zip(close, labels) {
            guard seen.insert(label.lowercased()).inserted else { continue }
            var item = item(for: p, candidate: hit.food.candidate)
            item.kind = label

            if !out.isEmpty || (label != plainLabel && label != String(localized: "Raw")) {
                item.name = name(variant: label, of: item.name)
            }
            out.append(item)
            if out.count == most { break }
        }
        return out
    }

    static let closeness = 30.0

    static let plainLabel = String(localized: "Plain")

    static func kinds(_ names: [String], typed: [String]) -> [String] {
        let details = names.map { name in
            name.components(separatedBy: ",").dropFirst().map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
        }

        var count: [String: Int] = [:]
        for d in details { for seg in Set(d) { count[seg, default: 0] += 1 } }
        let quiet: Set<String> = ["whole", "cooked", "fresh", "regular", "plain", "meat only", "all commercial varieties",
                                  "year round average", "commercially prepared", "enriched", "without salt", "with salt",
                                  "prepared", "ns as to type", "prepared with tap water", "prepared with water",
                                  "made with water", "from concentrate", "ready-to-drink"]
        let said = Set(typed)
        return details.map { segments in
            let useful = segments.filter { !quiet.contains($0) && !Set(FoodDatabase.terms($0)).isSubset(of: said) }

            let own = useful.filter { (count[$0] ?? 0) < 2 || details.count == 1 }
            guard var first = own.first ?? useful.min(by: { (count[$0] ?? 0) < (count[$1] ?? 0) }) else { return plainLabel }
            for tail in [" topping", " toppings", " filling", " flavor", " flavored"] where first.hasSuffix(tail) {
                first = String(first.dropLast(tail.count))
            }
            return first.prefix(1).uppercased() + first.dropFirst()
        }
    }

    static func variant(of tableName: String) -> String { kinds([tableName], typed: []).first ?? plainLabel }

    static func name(variant: String, of food: String) -> String {
        let way = (variant.components(separatedBy: ",").first ?? variant).trimmingCharacters(in: .whitespaces)
        let w = way.lowercased()

        let meats: Set<String> = ["chicken", "beef", "pork", "turkey", "lamb", "veal", "duck", "goose", "salmon", "tuna",
                                  "fish", "cod", "ham", "rabbit", "goat"]
        let describing: Set<String> = ["raw", "whole", "plain", "lean", "fresh", "frozen", "dried", "ground", "minced",
                                       "smoked", "cured", "canned", "light", "dark", "organic", "grass-fed", "wild", "farmed"]
        let first = w.split(separator: " ").first.map(String.init) ?? w
        let said = w.hasSuffix("ed") || describing.contains(first)
        let base = food.lowercased()
        if meats.contains(FoodDatabase.stem(base)), !said {
            return food.prefix(1).uppercased() + food.dropFirst() + " " + w
        }
        return way + " " + base
    }

    private static func match(_ p: Part, in library: [FoodItemRow]) -> FoodItemRow? {
        let said = Set(FoodDatabase.terms(p.food))
        guard !said.isEmpty else { return nil }
        return library.first { item in
            let own = Set(FoodDatabase.terms(item.name))
            return !own.isEmpty && own == said
        }
    }

    static func name(said: String, matched: String) -> String {
        let head = (matched.components(separatedBy: ",").first ?? matched).trimmingCharacters(in: .whitespaces)
        let headTerms = Set(FoodDatabase.terms(head))
        let saidTerms = FoodDatabase.terms(said)

        let known = FoodDatabase.everyday[saidTerms.joined(separator: " ")] != nil
        let chosen = known || headTerms.isEmpty || headTerms.isSubset(of: Set(saidTerms)) ? said : head
        return chosen.prefix(1).uppercased() + chosen.dropFirst()
    }

    static func isDrink(name: String, portions: [String]) -> Bool {
        let joined = portions.joined(separator: " ").lowercased()
        if joined.contains("ml") || joined.contains("fl oz") { return true }
        let words = ["lemonade", "limonad", "juice", "soda", "cola", "water", "beer", "wine", "milk", "coffee", "tea", "latte",
                     "cappuccino", "espresso", "drink", "smoothie", "kefir", "ayran", "kvass", "shake", "freddo", "frappe",
                     "natakhtari", "borjomi", "ლიმონათი", "сок", "лимонад", "квас", "кефир", "пиво", "вино", "молоко", "beverage"]

        let tokens = name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        return words.contains { w in tokens.contains { $0 == w || $0 == w + "s" || (w.count >= 6 && $0.hasPrefix(w)) } }
    }

    static func item(for p: Part, candidate c: FoodCandidate) -> FoodAI.Item {

        if p.unit == nil, p.grams == nil, isDrink(name: c.name, portions: c.servings.map(\.label)),
           let glass = ["cup", "glass", "bottle", "can"].first(where: { u in c.servings.contains { $0.label.lowercased().contains(u) } }) {
            var q = p
            q.unit = glass
            return item(for: q, candidate: c)
        }
        let ref = c.servings[0].grams
        let name = Self.name(said: p.food, matched: c.name)
        if let g = p.grams, let ref, ref > 0 {
            return FoodAI.Item(name: name, serving: "\(Int(g.rounded())) g · \(c.name)", grams: g,
                               nutrients: c.nutrients.scaled(by: g / ref), source: c.source)
        }
        let index: Int = {
            if let u = p.unit, let i = c.servings.indices.dropFirst().first(where: { c.servings[$0].label.lowercased().contains(u) }) {
                return i
            }
            return c.usualServing
        }()
        let serving = c.servings[index]
        let factor = (index == 0 || ref == nil || serving.grams == nil) ? 1 : (serving.grams! / ref!)
        let n = max(0.25, p.count ?? 1)
        let label = (n == 1 ? serving.label : "\(n.formatted(.number.precision(.fractionLength(0...2)))) × \(serving.label)")
        return FoodAI.Item(name: name, serving: "\(label) · \(c.name)", grams: serving.grams.map { $0 * n },
                           nutrients: c.nutrients.scaled(by: factor * n), source: c.source,
                           servings: n, unit: "\(serving.label) · \(c.name)")
    }
}
