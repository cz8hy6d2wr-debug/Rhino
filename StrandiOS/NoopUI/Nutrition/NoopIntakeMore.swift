import SwiftUI
import WhoopStore
import StrandAnalytics

enum NoopDailyValue {
    enum Basis: Equatable { case efsa, fda }

    static let nutrients: [Nutrient] = [.potassium, .magnesium, .calcium, .iron, .zinc, .vitaminC, .vitaminA, .vitaminD,
                                        .vitaminE, .vitaminK, .vitaminB12, .vitaminB6, .folate, .selenium]

    static let fda: [Nutrient: Double] = [
        .potassium: 4700, .magnesium: 420, .calcium: 1300, .iron: 18, .zinc: 11, .vitaminC: 90, .vitaminA: 900,
        .vitaminD: 20, .vitaminE: 15, .vitaminK: 120, .vitaminB12: 2.4, .vitaminB6: 1.7, .folate: 400, .selenium: 55]

    static func efsa(sex: String, age: Int) -> [Nutrient: Double] {
        let male: [Nutrient: Double] = [
            .potassium: 3500, .magnesium: 350, .calcium: age < 25 ? 1000 : 950, .iron: 11, .zinc: 11.7, .vitaminC: 110,
            .vitaminA: 750, .vitaminD: 15, .vitaminE: 13, .vitaminK: 70, .vitaminB12: 4.0, .vitaminB6: 1.7,
            .folate: 330, .selenium: 70]
        let female: [Nutrient: Double] = [
            .potassium: 3500, .magnesium: 300, .calcium: age < 25 ? 1000 : 950, .iron: age >= 51 ? 11 : 16, .zinc: 9.3,
            .vitaminC: 95, .vitaminA: 650, .vitaminD: 15, .vitaminE: 11, .vitaminK: 70, .vitaminB12: 4.0,
            .vitaminB6: 1.6, .folate: 330, .selenium: 70]
        switch sex.lowercased() {
        case "male": return male
        case "female": return female
        default: return male.merging(female) { max($0, $1) }
        }
    }

    static let europe: Set<String> = ["AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IE",
                                      "IT", "LV", "LT", "LU", "MT", "NL", "PL", "PT", "RO", "SK", "SI", "ES", "SE",
                                      "IS", "LI", "NO"]

    static func basis(region: String?) -> Basis { europe.contains(region?.uppercased() ?? "") ? .efsa : .fda }

    static var basis: Basis { basis(region: Locale.current.region?.identifier) }

    static var table: [(Nutrient, Double)] {
        let values: [Nutrient: Double]
        if basis == .efsa {
            let profile = ProfileStore.persistedUserProfile
            values = efsa(sex: profile.sex, age: Int(profile.age))
        } else {
            values = fda
        }
        return nutrients.compactMap { n in values[n].map { (n, $0) } }
    }

    static func of(_ n: Nutrient) -> Double? { table.first { $0.0 == n }?.1 }

    static var sourceNote: String {
        basis == .efsa ? String(localized: "Targets: EFSA dietary reference values (EU).")
                       : String(localized: "Targets: U.S. FDA daily values.")
    }
}

private func clock(_ ts: Int) -> String {
    Date(timeIntervalSince1970: TimeInterval(ts)).formatted(date: .omitted, time: .shortened)
}

private func clockMinute(_ minute: Int) -> String {
    var d = DateComponents(); d.hour = ((minute / 60) % 24 + 24) % 24; d.minute = (minute % 60 + 60) % 60
    return (Calendar.current.date(from: d) ?? Date()).formatted(date: .omitted, time: .shortened)
}

private func minuteOfDay(_ ts: Int) -> Int {
    let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ts)))
    return (c.hour ?? 0) * 60 + (c.minute ?? 0)
}

private struct NoopIntakeBar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule().fill(tint).frame(width: max(fraction > 0 ? height : 0, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: height)
        .animation(NoopMotion.driftLong, value: fraction)
    }
}

func noopEstimatedFoodCount(_ foods: [FoodLogRow], for nutrients: Set<Nutrient>) -> Int {
    foods.filter { food in food.estimate.map { !nutrients.isDisjoint(with: $0.nutrients) } ?? false }.count
}

func noopEstimateNote(_ count: Int) -> String? {
    guard count > 0 else { return nil }
    return count == 1
        ? String(localized: "Includes estimates for 1 food whose label leaves these out.")
        : String(localized: "Includes estimates for \(count) foods whose labels leave these out.")
}

private struct NoopIntakeNote: View {
    let text: String
    var body: some View {
        Text(text).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct NoopIntakeWindowSlot: View {

    @Environment(\.noopVisits) private var visits
    let day: String
    let foods: [(entry: LogEntryRow, food: FoodLogRow)]
    let bedtime: Int
    let wake: Int
    @Environment(Repository.self) private var repo
    @State private var lastYesterday: Int?

    private var times: [Int] { foods.compactMap(\.entry.start).sorted() }

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.food) {
            NoopIntakeHeader(symbol: "clock.fill", tint: NoopIntakeTone.food, title: "Eating window", chevron: false)
            if let first = times.first, let last = times.last, last > first {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(hours(last - first)).font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    Text("\(clock(first)) – \(clock(last))").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                }
                track(first: minuteOfDay(first), last: minuteOfDay(last)).frame(height: 30)
                HStack {
                    Text(clockMinute(wake)); Spacer(); Text("Bed \(clockMinute(bedtime))")
                }
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)

                if let y = lastYesterday, first - y < 20 * 3600 {
                    NoopIntakeNote(text: String(localized: "Overnight you went \(hours(first - y)) without food."))
                }
                let gap = bedtime - minuteOfDay(last)
                if gap > 0, gap < 180 {
                    NoopIntakeNote(text: String(localized: "Your last food was \(hours(gap * 60)) before your usual bedtime. Three hours or more suits most sleep."))
                }
            } else if let only = times.first {
                NoopIntakeNote(text: String(localized: "One meal so far, at \(clock(only)). The window opens with your next one."))
            } else {
                NoopIntakeNote(text: String(localized: "Your first and last food of the day show here once you log a meal."))
            }
        }
        .task(id: "\(day)-\(visits)") {
            guard let d = NoopCycleDay.date(day), let y = Calendar.current.date(byAdding: .day, value: -1, to: d) else { return }
            let food = await repo.foodDay(Repository.localDayKey(y))
            lastYesterday = food.foods.compactMap(\.entry.start).max()
        }
    }

    private func track(first: Int, last: Int) -> some View {
        GeometryReader { geo in
            let bed = bedtime < wake ? bedtime + 1440 : bedtime
            let span = Double(max(60, bed - wake))
            let x = { (m: Int) in CGFloat(Double(min(max(m, wake), bed) - wake) / span) * geo.size.width }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06)).frame(height: 10)
                Rectangle().fill(NoopIntakeTone.nights.opacity(0.22))
                    .frame(width: max(0, x(bed) - x(bed - 180)), height: 10).offset(x: x(bed - 180))
                Capsule().fill(LinearGradient(colors: [NoopIntakeTone.food.opacity(0.7), NoopIntakeTone.food], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(10, x(last) - x(first)), height: 10).offset(x: x(first))
                    .shadow(color: NoopIntakeTone.food.opacity(0.5), radius: 6)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func hours(_ seconds: Int) -> String {
        let m = max(0, seconds / 60)
        return NoopDurationText.short(minutes: m)
    }
}

struct NoopIntakeProteinMealsSlot: View {
    let foods: [(entry: LogEntryRow, food: FoodLogRow)]

    private var meals: [(name: String, grams: Double)] {
        var order: [String] = []
        var grams: [String: Double] = [:]
        for item in foods.sorted(by: { ($0.entry.start ?? 0) < ($1.entry.start ?? 0) }) {
            let name = FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval(item.entry.start ?? item.entry.createdAt)))
            if grams[name] == nil { order.append(name) }
            grams[name, default: 0] += item.food.nutrients[.protein] ?? 0
        }
        return order.map { ($0, grams[$0] ?? 0) }
    }

    var body: some View {
        let tone = NoopMacroTone.color(.protein)
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "bolt.fill", tint: tone, title: "Protein per meal", chevron: false)
            if meals.isEmpty {
                NoopIntakeNote(text: String(localized: "Each meal's protein shows here. 25 to 40 g a meal, spread through the day, builds the most muscle."))
            } else {
                ForEach(meals, id: \.name) { meal in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(meal.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Spacer()
                            Text("\(Int(meal.grams.rounded())) g").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(meal.grams >= 25 ? tone : NoopHTMLColor.copy).monospacedDigit()
                        }
                        ZStack(alignment: .leading) {
                            NoopIntakeBar(fraction: meal.grams / 50, tint: tone)

                            GeometryReader { geo in
                                Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: 10)
                                    .offset(x: geo.size.width * 0.5, y: -2)
                                Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1, height: 10)
                                    .offset(x: geo.size.width * 0.8, y: -2)
                            }
                        }
                        .frame(height: 6)
                    }
                }
                let hit = meals.filter { $0.grams >= 25 }.count
                NoopIntakeNote(text: meals.count == 1 ? (hit == 1 ? String(localized: "This meal reached 25 g.") : String(localized: "Not at 25 g yet."))
                                                      : String(localized: "\(hit) of \(meals.count) meals reached 25 g."))
            }
        }
    }
}

struct NoopIntakeElectrolytesSlot: View {
    let eaten: Nutrients
    let targets: NutritionTargets
    let foods: [(entry: LogEntryRow, food: FoodLogRow)]

    var body: some View {
        let tone = NoopIntakeTone.water
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "bolt.heart.fill", tint: tone, title: "Electrolytes", chevron: false)
            row("Sodium", .sodium, targets.target(.sodium) ?? 2300, limit: true)
            row("Potassium", .potassium, NoopDailyValue.of(.potassium) ?? 4700, limit: false)
            row("Magnesium", .magnesium, NoopDailyValue.of(.magnesium) ?? 420, limit: false)
            let listed = foods.filter { $0.food.nutrients[.potassium] != nil }.count
            if !foods.isEmpty, listed == 0 {
                NoopIntakeNote(text: String(localized: "Today's foods don't list potassium or magnesium, so those read zero."))
            } else if !foods.isEmpty, listed < foods.count {
                NoopIntakeNote(text: String(localized: "\(listed) of \(foods.count) foods list potassium and magnesium, so these read low."))
            }
            if let note = noopEstimateNote(noopEstimatedFoodCount(foods.map(\.food), for: [.potassium, .magnesium])) {
                NoopIntakeNote(text: note)
            }
            NoopIntakeNote(text: NoopDailyValue.sourceNote)
        }
    }

    private func row(_ name: String, _ n: Nutrient, _ goal: Double, limit: Bool) -> some View {
        let v = eaten[n] ?? 0
        let tint: Color = limit ? (v > goal ? NoopHTMLColor.red : NoopHTMLColor.green) : NoopIntakeTone.water
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text("\(Int(v.rounded()).formatted()) of \(Int(goal).formatted()) mg").font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
            }
            NoopIntakeBar(fraction: v / goal, tint: tint)
        }
    }
}

struct NoopIntakeLimitsSlot: View {
    let eaten: Nutrients
    let targets: NutritionTargets

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.supplements) {
            NoopIntakeHeader(symbol: "leaf.fill", tint: NoopIntakeTone.supplements, title: "Fibre and limits", chevron: false)
            ForEach([Nutrient.fiber, .sodium, .addedSugar], id: \.self) { n in
                if let p = targets.progress(n, eaten: eaten) {
                    let unit = NoopMacroTone.unit(n)
                    let tint: Color = p.isLimit ? (p.over ? NoopHTMLColor.red : p.fraction > 0.8 ? NoopHTMLColor.warm : NoopHTMLColor.green)
                        : p.fraction >= 1 ? NoopHTMLColor.green : NoopIntakeTone.supplements
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(NoopMacroTone.name(n).noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Spacer()
                            Text(p.isLimit ? (p.over ? String(localized: "\(Int((-p.left).rounded()).formatted()) \(unit) over") : String(localized: "\(Int(p.left.rounded()).formatted()) \(unit) under"))
                                           : (p.left > 0 ? String(localized: "\(Int(p.left.rounded()).formatted()) \(unit) to go") : String(localized: "Reached")))
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(p.isLimit && p.over ? NoopHTMLColor.red : NoopHTMLColor.copy)
                                .monospacedDigit()
                        }
                        NoopIntakeBar(fraction: p.fraction, tint: tint)
                    }
                }
            }
        }
    }
}

struct NoopIntakeMicrosSlot: View {

    @Environment(\.noopVisits) private var visits
    let day: String
    @Environment(Repository.self) private var repo
    @State private var gaps: [(nutrient: Nutrient, share: Double)] = []
    @State private var days = 0
    @State private var loaded = false

    @State private var estimated = 0

    var body: some View {
        let tone = Color(hex: 0xC9A2FF)
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "sparkles", tint: tone, title: String(localized: "Vitamins and minerals"), detail: days > 0 ? String(localized: "\(days) days") : nil,
                             chevron: false)
            if !loaded {
                Color.clear.frame(height: 40)
            } else if days < 3 {
                NoopIntakeNote(text: String(localized: "After three days of logged food, the vitamins and minerals you get least of show here."))
            } else if gaps.isEmpty {
                NoopIntakeNote(text: String(localized: "Nothing runs low across your last \(days) days, from the foods that list them."))
            } else {
                ForEach(gaps, id: \.nutrient) { g in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(NoopMacroTone.name(g.nutrient).noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Spacer()
                            Text("\(Int((g.share * 100).rounded())) % of daily value").font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                        }
                        NoopIntakeBar(fraction: g.share, tint: tone)
                    }
                }
                NoopIntakeNote(text: String(localized: "A daily average, counting only nutrients most of your food lists."))
                if let note = noopEstimateNote(estimated) { NoopIntakeNote(text: note) }
                NoopIntakeNote(text: NoopDailyValue.sourceNote)
            }
        }
        .task(id: "\(day)-\(visits)") { await load() }
    }

    private func load() async {
        guard let end = NoopCycleDay.date(day), let start = Calendar.current.date(byAdding: .day, value: -6, to: end) else { return }
        let food = await repo.foodDays(from: Repository.localDayKey(start), to: day).filter { $0.value.foods.count >= 2 }
        var found: [(Nutrient, Double)] = []
        let kcal = food.values.reduce(0) { $0 + $1.kcal }
        for (n, dv) in NoopDailyValue.table where kcal > 0 {

            let covered = food.values.flatMap(\.foods).filter { $0.food.nutrients[n] != nil }
                .reduce(0) { $0 + ($1.food.nutrients[.energy] ?? $1.food.nutrients.energyFromMacros) }
            guard covered / kcal >= 0.7 else { continue }
            let total = food.values.flatMap(\.foods).reduce(0) { $0 + ($1.food.nutrients[n] ?? 0) }
            let share = total / Double(food.count) / dv
            if share < 0.7 { found.append((n, share)) }
        }
        do {
            days = food.count
            gaps = Array(found.sorted { $0.1 < $1.1 }.prefix(3)).map { (nutrient: $0.0, share: $0.1) }
            estimated = noopEstimatedFoodCount(food.values.flatMap(\.foods).map(\.food), for: Set(gaps.map(\.nutrient)))
            loaded = true
        }
    }
}

struct NoopIntakeHabitSlot: View {
    let habit: FoodHabit
    let report: FoodBodyReport
    let symbol: String
    let tint: Color
    let title: String
    let today: String

    var body: some View {
        NoopIntakeCard(tint: tint) {
            NoopIntakeHeader(symbol: symbol, tint: tint, title: title, chevron: false)
            Text(today).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            let found = report.findings.filter { $0.habit == habit }
            if report.isLearning {
                HStack(spacing: NoopSpace.s) {
                    NoopIntakeBar(fraction: Double(report.pairedDays) / Double(FoodBodyEngine.daysNeeded), tint: tint)
                    Text("\(report.pairedDays) of \(FoodBodyEngine.daysNeeded) nights").font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.muted).monospacedDigit().fixedSize()
                }
                NoopIntakeNote(text: String(localized: "Once there are enough nights, this shows what it does to your sleep, HRV and recovery."))
            } else if found.isEmpty {
                NoopIntakeNote(text: String(localized: "No clear effect on your nights so far."))
            } else {
                ForEach(Array(found.enumerated()), id: \.offset) { _, f in
                    HStack {
                        Text(f.outcome.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                        Text(f.change.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(f.effect.delta > 0 ? NoopIntakeTone.supplements : NoopIntakeTone.caffeine)
                    }
                }
            }
        }
    }
}

struct NoopIntakeScoreSlot: View {
    let quality: FoodQuality
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            NoopIntakeCard(tint: NoopIntakeTone.supplements) {
                NoopIntakeHeader(symbol: "chart.bar.fill", tint: NoopIntakeTone.supplements, title: "Food score",
                                 detail: quality.score.map { "\($0)" })
                if quality.score == nil {
                    NoopIntakeNote(text: String(localized: "Log \(Int(quality.toUnlock.rounded()).formatted()) kcal more to see what moves today's score."))
                } else {
                    let rows = quality.contributions.filter { $0.points != 0 }.sorted { abs($0.points) > abs($1.points) }.prefix(5)
                    ForEach(Array(rows), id: \.id) { c in
                        HStack(spacing: NoopSpace.s) {
                            Image("food-\(c.group.rawValue)").resizable().interpolation(.high).frame(width: 26, height: 26)
                            Text(c.group.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                            Spacer()
                            Text((c.points > 0 ? "+" : "−") + "\(Int(abs(c.points).rounded()))")
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(c.points > 0 ? NoopHTMLColor.green : NoopHTMLColor.red)
                        }
                    }
                }
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopIntakeWeekSlot: View {

    @Environment(\.noopVisits) private var visits
    let day: String
    let week: [(day: String, kcal: Double)]
    let kcalGoal: Double
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile

    @State private var water: [String: Double] = [:]

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.food) {
            NoopIntakeHeader(symbol: "calendar", tint: NoopIntakeTone.food, title: "This week", chevron: false)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(week, id: \.day) { d in
                    VStack(spacing: 6) {
                        HStack(alignment: .bottom, spacing: 3) {
                            column(d.kcal / max(1, kcalGoal), NoopIntakeTone.food)
                            column(water[d.day] ?? 0, NoopIntakeTone.water)
                        }
                        .frame(height: 84)
                        Text(NoopNutritionWeekCard.weekday(d.day)).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: d.day == day ? .bold : .regular))
                            .foregroundStyle(d.day == day ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: NoopSpace.m) {
                legend("Calories", NoopIntakeTone.food)
                legend("Water", NoopIntakeTone.water)
                Spacer()
                Text("Line = goal").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .task(id: "\(day)-\(visits)") {
            let h = await repo.hydrationHistory(days: 7, sex: profile.sex, now: NoopCycleDay.date(day) ?? Date())
            water = Dictionary(h.map { (Repository.localDayKey($0.date), $0.share) }, uniquingKeysWith: max)
        }
    }

    private func column(_ f: Double, _ tint: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.white.opacity(0.05))
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(tint.opacity(f > 0 ? 1 : 0))
                    .frame(height: max(f > 0 ? 3 : 0, geo.size.height * min(1.2, f) / 1.2))

                Rectangle().fill(Color.white.opacity(0.4)).frame(height: 1).offset(y: -geo.size.height / 1.2)
            }
        }
    }

    private func legend(_ name: String, _ tint: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(name.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy)
        }
    }
}

struct NoopIntakeWeightSlot: View {
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @State private var maintenance: NoopMaintenance?
    @State private var aim = NutritionGoals.load().aim

    private let tone = Color(hex: 0xF5A97A)

    static let openGoal = Notification.Name("noop.maintenance.openGoal")

    var body: some View {
        card.task(id: repo.refreshSeq) {
            maintenance = await NoopMaintenance.today(repo: repo, profile: NutritionNow.person(profile))
            aim = NutritionGoals.load().aim
        }
        .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in aim = NutritionGoals.load().aim }
    }

    private var card: some View {
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "scalemass.fill", tint: tone, title: "Maintenance", chevron: false)
            if let m = maintenance, let e = m.estimate {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(Int(e.kcal.rounded()).formatted()).font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                            .contentTransition(.numericText(value: e.kcal))
                        Text("kcal/day").font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.muted)
                    }
                    HStack(spacing: 6) {
                        Text(stage(e).noopLocalized).foregroundStyle(tone).fontWeight(.semibold)
                        Text("\(tens(e.low))–\(tens(e.high))").foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                        if let ratio = e.wearableRatio, abs(ratio - 1) >= 0.03 {
                            Text(ratio > 1 ? String(localized: "· strap \(Int(((ratio - 1) * 100).rounded()))% low")
                                           : String(localized: "· strap \(Int(((1 - ratio) * 100).rounded()))% high"))
                                .foregroundStyle(NoopHTMLColor.muted)
                        }
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption))
                }
                .accessibilityElement(children: .combine)
                if m.chart.count >= 2 { NoopMaintenanceChart(points: m.chart, tone: tone) }
                if e.stage != .measured {
                    HStack(spacing: NoopSpace.m) {
                        meter("Food days", e.intakeDays, MaintenanceModel.minIntakeDays)
                        meter("Weigh-ins", e.weighIns, MaintenanceModel.minWeighIns)
                    }
                }
                HStack(spacing: 8) {
                    tile("Lose", NoopMaintenance.target(e.kcal, kgPerWeek: -0.5, kcalPerKg: e.kcalPerKg), "−0.5 kg/wk", aim: .lose)
                    tile("Keep", e.kcal, String(localized: "steady"), aim: .keep)
                    tile("Gain", NoopMaintenance.target(e.kcal, kgPerWeek: 0.25, kcalPerKg: e.kcalPerKg), "+0.25 kg/wk", aim: .gain)
                }
            } else {
                NoopIntakeNote(text: String(localized: "Add your age, height and weight in your profile, or wear your strap for a few days, to see a first figure."))
            }
        }
    }

    private func stage(_ e: MaintenanceModel.Estimate) -> String {
        switch e.stage {
        case .starting: "Estimate"
        case .learning: "Learning"
        case .measured: "Measured"
        }
    }

    private func tens(_ v: Double) -> String { Int((v / 10).rounded() * 10).formatted() }

    private func meter(_ title: String, _ have: Int, _ need: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title.noopLocalized).foregroundStyle(NoopHTMLColor.copy)
                Spacer(minLength: 4)
                Text("\(min(have, need))/\(need)").foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(tone.opacity(0.15))
                    Capsule().fill(tone).frame(width: max(4, geo.size.width * min(1, Double(have) / Double(need))))
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func tile(_ title: String, _ kcal: Double, _ pace: String, aim tileAim: NutritionGoals.Aim) -> some View {
        let lit = aim == tileAim || (tileAim == .keep && aim == .recomp)
        return Button {
            NoopHaptics.play(.tick)
            NotificationCenter.default.post(name: Self.openGoal, object: tileAim.rawValue)
        } label: {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                .foregroundStyle(lit ? tone : NoopHTMLColor.muted)
            Text(tens(kcal)).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
            Text(pace.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(lit ? tone.opacity(0.12) : Color.white.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
        .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(lit ? .isSelected : [])
        .accessibilityHint("Opens your goal with this aim")
    }
}

struct NoopIntakeQuickSlot: View {

    @Environment(\.noopVisits) private var visits
    let day: String
    @Environment(Repository.self) private var repo
    @State private var rows: [FoodLogRow] = []
    @State private var logged: String?

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.food) {
            NoopIntakeHeader(symbol: "bolt.fill", tint: NoopIntakeTone.food, title: "Your usuals now", chevron: false)
            if rows.isEmpty {
                NoopIntakeNote(text: String(localized: "Foods you often eat at this time of day show here, one tap to log."))
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(rows, id: \.id) { row in
                        Button { log(row) } label: {
                            HStack(spacing: 8) {
                                NoopFoodGroupTile(name: row.name, size: 30)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.name).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                        .lineLimit(1)
                                    Text(logged == row.id ? String(localized: "Logged") : String(localized: "\(Int((row.nutrients[.energy] ?? row.nutrients.energyFromMacros).rounded())) kcal"))
                                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(logged == row.id ? NoopIntakeTone.food : NoopHTMLColor.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .sensoryFeedback(.success, trigger: logged == row.id)
                    }
                }
            }
        }
        .task(id: "\(day)-\(visits)") { await load() }
    }

    private func load() async {
        let s = await repo.foodSuggestions(day: day, at: Date())
        guard let today = NoopCycleDay.date(day), let from = Calendar.current.date(byAdding: .day, value: -56, to: today) else { return }
        let days = await repo.foodDays(from: Repository.localDayKey(from), to: day)
        var latest: [String: (ts: Int, row: FoodLogRow)] = [:]
        for (_, food) in days {
            for (entry, row) in food.foods {
                let key = FoodRanker.key(row.name), ts = entry.start ?? entry.createdAt
                if ts > latest[key]?.ts ?? 0 { latest[key] = (ts, row) }
            }
        }
        let picked = s.ranked.filter(\.timely).prefix(4).compactMap { latest[$0.key]?.row }
        rows = Array(picked)
    }

    private func log(_ row: FoodLogRow) {
        NoopHaptics.play(.save)
        noopWithAnimation(NoopMotion.pop) { logged = row.id }
        Task {
            _ = await repo.addFood(FoodDraft(again: row), day: day, start: NoopCycleDay.logMoment(onDay: day), source: .copy)
            try? await Task.sleep(for: .seconds(1.6))
            if logged == row.id { noopWithAnimation(NoopMotion.fade) { logged = nil } }
        }
    }
}

struct NoopIntakePreTrainingSlot: View {

    @Environment(\.noopVisits) private var visits
    @Environment(Repository.self) private var repo
    @State private var usual: Int?
    @State private var sessions = 0

    var body: some View {
        let tone = NoopHTMLColor.amber
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "figure.run", tint: tone, title: "Before you train", chevron: false)
            if let usual {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(clockMinute(usual)).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    Text("your usual start").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                }
                step("A meal with carbs and some protein", String(localized: "by \(clockMinute(usual - 120))"))
                step("Or a small carb snack", String(localized: "by \(clockMinute(usual - 45))"))
                NoopIntakeNote(text: String(localized: "From your last \(sessions) sessions. Keep fat and fibre light in the hour before."))
            } else {
                NoopIntakeNote(text: sessions >= 4 ? String(localized: "Your sessions start at different times, so there's no usual time to plan for yet.")
                                                   : String(localized: "After four sessions at a similar time, this tells you when to eat before training."))
            }
        }
        .task(id: visits) {
            let rows = await repo.workoutRows(days: 28)
            let minutes = rows.map { minuteOfDay($0.startTs) }
            sessions = rows.count

            let angles = minutes.map { Double($0) / 1440 * 2 * .pi }
            let r = angles.isEmpty ? 0 : hypot(angles.map(sin).reduce(0, +), angles.map(cos).reduce(0, +)) / Double(angles.count)
            usual = rows.count >= 4 && r >= 0.6 ? LogTimeline.usualMinute(minutes) : nil
        }
    }

    private func step(_ what: String, _ when: String) -> some View {
        HStack {
            Text(what.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
            Spacer()
            Text(when).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.amber).monospacedDigit()
        }
    }
}
