import Foundation
import WhoopStore

enum FoodRoutine {

    static func sameMeal(_ yesterday: FoodLog.Day, now: Date, calendar: Calendar = .current) -> [FoodLogRow] {
        let meal = FoodLog.mealName(at: now, calendar: calendar)
        return yesterday.foods.compactMap { entry, food in
            guard let ts = entry.start,
                  FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval(ts)), calendar: calendar) == meal else { return nil }
            return food
        }
    }

    static func usualMeal(in text: String, now: Date, calendar: Calendar = .current) -> String? {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
        guard let r = t.range(of: #"^(i had |log )?(my |the )?usual( (breakfast|lunch|dinner|snack))?$"#,
                              options: .regularExpression), r == t.startIndex..<t.endIndex else { return nil }
        for meal in ["breakfast", "lunch", "dinner", "snack"] where t.hasSuffix(meal) { return meal.capitalized }
        return FoodLog.mealName(at: now, calendar: calendar)
    }
}

struct FoodSuggestions {
    var ranked: [FoodRanker.Ranked] = []
    var usual: (meal: String, foods: [FoodLogRow], days: Int)?
    var yesterday: [FoodLogRow] = []

    var score: [String: Double] { Dictionary(ranked.map { ($0.key, $0.score) }, uniquingKeysWith: max) }
    var timely: Bool { ranked.first?.timely ?? false }
}

extension Repository {

    func foodSuggestions(day: String, at: Date, meal: String? = nil) async -> FoodSuggestions {
        let cal = Calendar.current
        guard let today = Self.dayDate(day), let from = cal.date(byAdding: .day, value: -56, to: today) else { return .init() }
        let days = await foodDays(from: Self.localDayKey(from), to: day)
        let slot = meal ?? FoodLog.mealName(at: at, calendar: cal)
        var past: [FoodRanker.Logged] = []
        var context = Set<String>()
        var latest: [String: (ts: Int, row: FoodLogRow)] = [:]
        for (d, food) in days {
            for (entry, row) in food.foods {
                guard let ts = entry.start else { continue }
                let key = FoodRanker.key(row.name)
                if d == day {
                    if FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval(ts)), calendar: cal) == slot { context.insert(key) }
                    continue
                }
                past.append(.init(name: row.name, ts: ts, day: d))
                if ts > latest[key]?.ts ?? 0 { latest[key] = (ts, row) }
            }
        }
        let hidden = FoodRankerMemory.hidden, passes = FoodRankerMemory.passes
        let made = await Task.detached(priority: .userInitiated) {
            (FoodRanker.rank(past, now: at, context: context, hidden: hidden, passes: passes),
             FoodRanker.template(past, meal: slot, now: at))
        }.value
        var out = FoodSuggestions(ranked: made.0)
        if let t = made.1, !Set(t.keys).isSubset(of: context) {
            let order = Dictionary(made.0.enumerated().map { ($1.key, $0) }, uniquingKeysWith: min)
            let rows = t.keys.sorted { order[$0] ?? .max < order[$1] ?? .max }.compactMap { latest[$0]?.row }
            if rows.count == t.keys.count { out.usual = (slot, rows, t.days) }
        }
        if let y = cal.date(byAdding: .day, value: -1, to: today), let yd = days[Self.localDayKey(y)] {
            out.yesterday = FoodRoutine.sameMeal(yd, now: at, calendar: cal)
        }
        return out
    }

    private static func dayDate(_ key: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: key)
    }
}

extension FoodDraft {

    init(again row: FoodLogRow) {
        self.init(name: row.name, brand: row.brand, serving: row.serving, servings: row.servings, grams: row.grams,
                  nutrients: row.nutrients, source: "copy", barcode: row.barcode, foodId: row.foodId)
    }
}
