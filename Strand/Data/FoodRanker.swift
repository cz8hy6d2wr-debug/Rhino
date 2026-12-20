import Foundation
import WhoopStore

enum FoodRanker {
    struct Logged: Equatable {
        var name: String
        var ts: Int
        var day: String
    }

    struct Ranked: Equatable {
        var key: String
        var score: Double

        var timely: Bool
    }

    static let halfLifeDays = 14.0
    static let timeSigmaMinutes = 75.0

    static func key(_ name: String) -> String {
        name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func rank(_ logged: [Logged], now: Date, context: Set<String> = [], hidden: Set<String> = [],
                     passes: [String: Int] = [:], calendar: Calendar = .current) -> [Ranked] {
        let nowTs = now.timeIntervalSince1970
        let nowMinute = minuteOfDay(now, calendar)
        let weekend = calendar.isDateInWeekend(now)
        var base: [String: Double] = [:]
        var timed: [String: Double] = [:]
        for l in logged {
            let k = key(l.name)
            guard !hidden.contains(k) else { continue }
            let date = Date(timeIntervalSince1970: TimeInterval(l.ts))
            let age = max(0, (nowTs - date.timeIntervalSince1970) / 86_400)
            let recency = pow(0.5, age / halfLifeDays)
            let gap = Double(abs(minuteOfDay(date, calendar) - nowMinute))
            let d = min(gap, 1440 - gap)
            let time = exp(-(d * d) / (2 * timeSigmaMinutes * timeSigmaMinutes))
            let day = calendar.isDateInWeekend(date) == weekend ? 1.0 : 0.6
            base[k, default: 0] += 0.25 * recency * day
            timed[k, default: 0] += recency * time * day
        }
        let pairs = pairBoost(logged, context: context, calendar: calendar)
        return base.keys.map { k in
            let skip = 1 / (1 + 0.2 * Double(passes[k] ?? 0))
            let score = (base[k]! + timed[k, default: 0]) * skip + (pairs[k] ?? 0)
            return Ranked(key: k, score: score, timely: timed[k, default: 0] >= base[k]!)
        }
        .filter { !context.contains($0.key) }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.key < $1.key }
    }

    private static func pairBoost(_ logged: [Logged], context: Set<String>, calendar: Calendar) -> [String: Double] {
        guard !context.isEmpty else { return [:] }
        var out: [String: Double] = [:]
        for meal in meals(logged, calendar: calendar).values where !meal.isDisjoint(with: context) {
            for k in meal where !context.contains(k) { out[k, default: 0] += 0.6 }
        }
        return out
    }

    static func meals(_ logged: [Logged], calendar: Calendar = .current) -> [String: Set<String>] {
        var out: [String: Set<String>] = [:]
        for l in logged {
            let slot = FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval(l.ts)), calendar: calendar)
            out["\(l.day)|\(slot)", default: []].insert(key(l.name))
        }
        return out
    }

    struct Template: Equatable {
        var meal: String
        var keys: [String]
        var days: Int
    }

    static let minTemplateDays = 3
    static let maxTemplateFoods = 5

    static func template(_ logged: [Logged], meal: String, now: Date, calendar: Calendar = .current) -> Template? {
        let since = now.timeIntervalSince1970 - 35 * 86_400
        let recent = logged.filter { TimeInterval($0.ts) >= since }
        let sets = meals(recent, calendar: calendar).filter { $0.key.hasSuffix("|\(meal)") }.map(\.value)
        var support: [Set<String>: Int] = [:]
        for set in sets where set.count >= 2 {
            let foods = Array(set).sorted()
            for subset in subsets(foods, maxSize: maxTemplateFoods) where subset.count >= 2 {
                support[Set(subset), default: 0] += 1
            }
        }
        guard let best = support.filter({ $0.value >= minTemplateDays })
            .max(by: { ($0.key.count, $0.value, $1.key.sorted().joined()) < ($1.key.count, $1.value, $0.key.sorted().joined()) })
        else { return nil }
        return Template(meal: meal, keys: best.key.sorted(), days: best.value)
    }

    private static func subsets(_ items: [String], maxSize: Int) -> [[String]] {
        let pool = Array(items.prefix(8))
        var out: [[String]] = [[]]
        for item in pool {
            out += out.filter { $0.count < maxSize }.map { $0 + [item] }
        }
        return out
    }

    private static func minuteOfDay(_ d: Date, _ cal: Calendar) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

enum FoodRankerMemory {
    private static let hiddenKey = "noop.food.ranker.hidden"
    private static let passesKey = "noop.food.ranker.passes"

    static var hidden: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
    }

    static func hide(_ name: String) {
        var h = hidden
        h.insert(FoodRanker.key(name))
        UserDefaults.standard.set(Array(h), forKey: hiddenKey)
    }

    static var passes: [String: Int] {
        (UserDefaults.standard.dictionary(forKey: passesKey) as? [String: Int]) ?? [:]
    }

    static func record(offered: [String], picked: String?) {
        var p = passes
        let chosen = picked.map(FoodRanker.key)
        for k in offered.map(FoodRanker.key) where k != chosen { p[k, default: 0] += 1 }
        if let chosen { p[chosen] = nil }

        if p.count > 200 { p = Dictionary(uniqueKeysWithValues: p.sorted { $0.value > $1.value }.prefix(200).map { ($0.key, $0.value) }) }
        UserDefaults.standard.set(p, forKey: passesKey)
    }
}
