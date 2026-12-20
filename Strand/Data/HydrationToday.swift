import Foundation
import WhoopStore
import StrandAnalytics

struct HydrationDay: Equatable {
    var entries: [HydrationEntry]
    var importedMl: Double
    var foodMl: Double
    var need: HydrationEngine.Need
    var window: HydrationEngine.Window
    var shape: [Double]

    var glassMl: Int

    var usuals: [Usual]

    var arcOrder: [HydrationDrink] = HydrationDrink.allCases

    var foodDrinks: [FoodDrink] = []

    struct FoodDrink: Equatable, Identifiable {
        var id: String
        var name: String
        var kind: HydrationDrink
        var ml: Double
        var at: Date?
    }

    var eatenMl: Double { max(0, foodMl - foodDrinks.reduce(0) { $0 + $1.ml }) }

    struct Usual: Equatable, Identifiable {
        var drink: HydrationDrink
        var ml: Int
        var id: String { "\(drink.rawValue)-\(ml)" }
    }

    var drankMl: Double { HydrationEntries.total(entries) + importedMl }
    var totalMl: Double { drankMl + foodMl }

    func status(at date: Date) -> HydrationEngine.Status {
        HydrationEngine.status(totalML: totalMl, needML: need.totalML, hour: Self.hour(date),
                               window: window, shape: shape, glassML: Double(glassMl))
    }

    static func hour(_ date: Date) -> Double {
        date.timeIntervalSince(NoopCycleDay.dayStart(for: date)) / 3600
    }

    static func glass(from entries: [HydrationEntry]) -> Int {
        let sizes = entries.filter { $0.kind == .water }.map(\.amountMl).sorted()
        guard !sizes.isEmpty else { return 250 }
        return sizes[sizes.count / 2]
    }

    static func arcOrder(usuals: [Usual], entries: [HydrationEntry]) -> [HydrationDrink] {
        let all = HydrationDrink.allCases
        let counts = Dictionary(entries.map { ($0.kind, 1) }, uniquingKeysWith: +)
        let byCount = all.sorted { (counts[$0] ?? 0, -all.firstIndex(of: $0)!) > (counts[$1] ?? 0, -all.firstIndex(of: $1)!) }
        var ranked: [HydrationDrink] = []
        for d in usuals.map(\.drink) + byCount where !ranked.contains(d) { ranked.append(d) }
        var out = Array(repeating: HydrationDrink.water, count: ranked.count)
        let mid = ranked.count / 2
        for (k, d) in ranked.enumerated() {
            out[k == 0 ? mid : k % 2 == 1 ? mid - (k + 1) / 2 : mid + k / 2] = d
        }
        return out
    }

    static func usuals(from entries: [HydrationEntry], hour: Double, glassMl: Int) -> [Usual] {
        func ranked(_ list: [HydrationEntry]) -> [Usual] {
            var counts: [Usual: Int] = [:]
            for e in list {
                let u = Usual(drink: e.kind, ml: e.amountMl)
                if u.drink == .water && u.ml == glassMl { continue }
                counts[u, default: 0] += 1
            }
            return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.id < $1.key.id }.map(\.key)
        }
        var out = ranked(entries.filter { abs(Self.hour($0.loggedAt) - hour) <= 2 })
        for u in ranked(entries) where out.count < 3 && !out.contains(u) { out.append(u) }
        for d in [HydrationDrink.coffee, .sparkling, .tea] where out.count < 3 && !out.contains(where: { $0.drink == d }) {
            out.append(Usual(drink: d, ml: d.usualSize))
        }
        return Array(out.prefix(3))
    }
}

extension HydrationDay.Usual: Hashable {}

struct HydrationHistoryDay: Equatable {
    var date: Date
    var totalMl: Double
    var needMl: Int

    var logged: Bool
    var perfect: Bool

    var share: Double { needMl > 0 ? totalMl / Double(needMl) : 0 }
    var hit: Bool { HydrationEngine.dayHit(totalML: totalMl, needML: needMl) }
}

enum HydrationGoal {
    static let ownBaseKey = "water.ownBaseML"

    static var ownBaseML: Int? {
        get { (UserDefaults.standard.object(forKey: ownBaseKey) as? Int).flatMap { $0 > 0 ? $0 : nil } }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: ownBaseKey) }
            else { UserDefaults.standard.removeObject(forKey: ownBaseKey) }
        }
    }
}

extension Repository {

    func hydrationDay(sex: String, now: Date = Date()) async -> HydrationDay {
        let cal = Calendar.current
        let day = NoopCycleDay.day(for: now)
        let todayStart = NoopCycleDay.dayStart(for: now)

        let routine = await usualRoutine()
        let nowTs = Int(now.timeIntervalSince1970)
        let lastNight = await allSleepSessions(days: 2)
            .filter { $0.startTs >= nowTs - 20 * 3600 && $0.endTs <= nowTs && $0.endTs - $0.startTs >= 3 * 3600 }
            .max { $0.endTs < $1.endTs }
        let wake = lastNight.map { Date(timeIntervalSince1970: TimeInterval($0.endTs)) }
            .flatMap { $0 >= todayStart ? HydrationDay.hour($0) : nil }
        let bedHour = Double(routine.bedtime) / 60
        let window = HydrationEngine.window(todayWake: wake, recentWakes: [Double(routine.wake) / 60],
                                            recentBeds: [bedHour < 12 ? bedHour + 24 : bedHour])

        let need = await hydrationNeedParts(day: day, sex: sex)

        var past: [HydrationEntry] = []
        var days: [[Double]] = []
        for k in 1...28 {
            guard let d = cal.date(byAdding: .day, value: -k, to: todayStart) else { continue }
            let list = hydrationEntries(day: Repository.localDayKey(d))
            past += list
            days.append(list.map { (HydrationDay.hour($0.loggedAt) - window.start) / max(1, window.length) })
        }
        let glass = HydrationDay.glass(from: past)
        let usuals = HydrationDay.usuals(from: past, hour: HydrationDay.hour(now), glassMl: glass)

        let foodDay = NoopFood.on ? await foodDay(day) : FoodLog.Day(foods: [])
        let food = Repository.foodWater(foodDay)

        return HydrationDay(entries: hydrationEntries(day: day), importedMl: await hydrationImportedTotal(day: day),
                            foodMl: food, need: need, window: window, shape: HydrationEngine.learnedShape(days: days),
                            glassMl: glass, usuals: usuals, arcOrder: HydrationDay.arcOrder(usuals: usuals, entries: past),
                            foodDrinks: Repository.foodDrinks(foodDay))
    }

    func hydrationHistory(days n: Int, sex: String, now: Date = Date()) async -> [HydrationHistoryDay] {
        let cal = Calendar.current
        let today = NoopCycleDay.dayStart(for: now)
        let dates = (0..<n).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        guard let first = dates.first else { return [] }
        let from = Repository.localDayKey(first), to = Repository.localDayKey(today)
        var manual: [String: Double] = [:], imported: [String: Double] = [:]
        if let store = await storeHandle() {
            for p in (try? await store.metricSeries(deviceId: HydrationStore.sourceId, key: HydrationStore.key, from: from, to: to)) ?? [] {
                manual[p.day] = p.value
            }
            for p in (try? await store.metricSeries(deviceId: HydrationStore.sourceId, key: HydrationStore.importedKey, from: from, to: to)) ?? [] {
                imported[p.day] = p.value
            }
        }
        let food = await foodDays(from: Repository.localDayKey(cal.date(byAdding: .day, value: -6, to: first) ?? first), to: to)
        let body = await hydrationBody(sex: sex)
        let routine = await usualRoutine()
        let bed = Double(routine.bedtime) / 60
        let window = HydrationEngine.window(todayWake: nil, recentWakes: [Double(routine.wake) / 60],
                                            recentBeds: [bed < 12 ? bed + 24 : bed])
        let glass = Double(usualGlassMl(now: now))
        return dates.enumerated().map { i, date in
            let key = Repository.localDayKey(date)
            let entries = hydrationEntries(day: key)
            let base = (imported[key] ?? 0) + (NoopFood.on ? food[key].map(Repository.foodWater) ?? 0 : 0)
            let total = (manual[key] ?? 0) + base
            let need = HydrationEngine.need(body: body, pal: hydrationPAL(before: key), weather: DayWeather.conditions(day: key),
                                            ownBaseML: HydrationGoal.ownBaseML,
                                            foodLogged: NoopFood.on && Self.logsFood(food, upTo: key)).totalML
            let isToday = i == dates.count - 1
            let perfect = i >= dates.count - 7 && HydrationEngine.perfectDay(
                drinks: entries.map { (HydrationDay.hour($0.loggedAt), $0.creditedMl) }, baseML: base, needML: need,
                window: window, glassML: glass, untilHour: isToday ? HydrationDay.hour(now) : window.end)
            return HydrationHistoryDay(date: date, totalMl: total, needMl: need,
                                       logged: !entries.isEmpty || manual[key] != nil || imported[key] != nil,
                                       perfect: perfect)
        }
    }

    func usualGlassMl(now: Date = Date()) -> Int {
        let cal = Calendar.current
        let today = NoopCycleDay.dayStart(for: now)
        let past = (1...28).flatMap { k -> [HydrationEntry] in
            guard let d = cal.date(byAdding: .day, value: -k, to: today) else { return [] }
            return hydrationEntries(day: Repository.localDayKey(d))
        }
        return HydrationDay.glass(from: past)
    }

    func hydrationNeedParts(day: String, sex: String) async -> HydrationEngine.Need {
        let date = HistoryDateWindow.date(dayKey: day) ?? Calendar.current.startOfDay(for: Date())
        let weekStart = Repository.localDayKey(Calendar.current.date(byAdding: .day, value: -6, to: date) ?? date)
        let food = await foodDays(from: weekStart, to: day)
        return HydrationEngine.need(body: await hydrationBody(sex: sex), pal: hydrationPAL(before: day),
                                    weather: DayWeather.conditions(day: day), ownBaseML: HydrationGoal.ownBaseML,
                                    foodLogged: NoopFood.on && Self.logsFood(food, upTo: day))
    }

    func hydrationBody(sex: String) async -> HydrationEngine.Body {
        let profile = ProfileStore.persistedUserProfile
        let lean = await NoopBodySeries.daily(.leanMass, repo: self).last
        let recent = lean.flatMap { HistoryDateWindow.date(dayKey: $0.day) }.map { Date().timeIntervalSince($0) < 60 * 86_400 } ?? false
        return HydrationEngine.Body(age: profile.age, sex: sex, weightKg: profile.weightKg,
                                    fatFreeKg: recent ? lean?.value : nil)
    }

    func hydrationPAL(before day: String) -> Double? {
        let profile = ProfileStore.persistedUserProfile
        guard let bmr = Calories.bmrKcalPerDay(profile: profile), bmr > 0,
              let end = HistoryDateWindow.date(dayKey: day),
              let start = Calendar.current.date(byAdding: .day, value: -7, to: end) else { return nil }
        let from = Repository.localDayKey(start)
        let sources = energySources
        let pals = days.filter { $0.day >= from && $0.day < day }
            .compactMap { DayEnergy.totalKcal($0, sources: sources, profile: profile) }
            .map { $0 / bmr }
        guard pals.count >= 3 else { return nil }
        return pals.reduce(0, +) / Double(pals.count)
    }

    nonisolated static func logsFood(_ days: [String: FoodLog.Day], upTo day: String) -> Bool {
        guard let end = HistoryDateWindow.date(dayKey: day),
              let start = Calendar.current.date(byAdding: .day, value: -6, to: end) else { return false }
        let from = Repository.localDayKey(start)
        return days.contains { $0.key >= from && $0.key <= day && !$0.value.foods.isEmpty }
    }

    func hydrationNeed(day: String, sex: String) async -> Double {
        Double(await hydrationNeedParts(day: day, sex: sex).totalML)
    }

    func hydrationCountedTotal(day: String) async -> Double {
        await hydrationTotal(day: day) + (NoopFood.on ? Repository.foodWater(await foodDay(day)) : 0)
    }

    static func foodWater(_ day: FoodLog.Day) -> Double {
        day.foods.reduce(0) { $0 + foodWater($1.food) }
    }

    static func foodWater(_ f: FoodLogRow) -> Double {
        let n = f.nutrients
        let solids = (n[.protein] ?? 0) + (n[.carbs] ?? 0) + (n[.fat] ?? 0)
        if let water = n[.water], water > 0 {
            return HydrationEngine.creditedFoodWaterML(waterG: water, alcoholG: n[.alcohol] ?? 0, solidsG: solids)
        }
        guard let kind = drinkKind(f) else { return 0 }
        let grams = f.grams ?? Double(kind.usualSize) * max(f.servings, 1)
        let water = HydrationEngine.foodWaterML(.init(grams: grams, proteinG: n[.protein] ?? 0, carbsG: n[.carbs] ?? 0,
                                                      fatG: n[.fat] ?? 0, fiberG: n[.fiber], alcoholG: n[.alcohol],
                                                      isDrink: true)) ?? 0

        return n[.alcohol] == nil ? water * kind.factor : water
    }

    static func drinkKind(_ f: FoodLogRow) -> HydrationDrink? {
        guard MealReader.isDrink(name: f.name, portions: [f.serving].compactMap { $0 }) else { return nil }
        let name = f.name.lowercased()
        let kinds: [(HydrationDrink, [String])] = [
            (.coffee, ["coffee", "latte", "cappuccino", "espresso", "freddo", "frappe"]), (.tea, ["tea"]),
            (.beer, ["beer"]), (.wine, ["wine"]), (.milk, ["milk", "kefir", "ayran"]),
            (.juice, ["juice", "smoothie", "lemonade"]), (.sparkling, ["soda", "cola", "sparkling"])]
        return kinds.first { $0.1.contains { name.contains($0) } }?.0 ?? .water
    }

    static func foodDrinks(_ day: FoodLog.Day) -> [HydrationDay.FoodDrink] {
        day.foods.compactMap { f in
            guard let kind = drinkKind(f.food) else { return nil }
            let ml = foodWater(f.food)
            guard ml >= 1 else { return nil }
            return .init(id: f.food.id, name: f.food.name, kind: kind, ml: ml,
                         at: f.entry.start.map { Date(timeIntervalSince1970: TimeInterval($0)) })
        }
    }

    func logDrink(_ drink: HydrationDrink, ml: Int, at: Date = Date(), id: UUID = UUID()) async -> (entry: HydrationEntry?, side: [LogEntryRow]) {
        let day = NoopCycleDay.day(for: at)
        await logHydration(amountMl: ml, day: day, at: at, drink: drink, id: id)
        let entries = hydrationEntries(day: day)
        let entry = entries.first { $0.id == id } ?? entries.last
        var side: [LogEntryRow] = []
        if let item = drink.sideItem {
            let start = Int(at.timeIntervalSince1970)
            switch drink {
            case .coffee:
                side = await addLogEntry(item: item, day: day, start: start,
                                         amount: drink.caffeineMgPerMl.map { (Double(ml) * $0).rounded() }, unit: "mg", source: .tap,
                                         creditWater: false)
            case .beer, .wine:
                side = await addLogEntry(item: item, day: day, start: start, note: drink.name, source: .tap, creditWater: false)
            default:
                side = await addLogEntry(item: item, day: day, start: start, source: .tap, creditWater: false)
            }
        }
        return (entry, side)
    }

    func deleteDrink(_ e: HydrationEntry) async {
        let day = hydrationDayHolding(e)
        if let item = e.kind.sideItem {
            let at = e.loggedAt.timeIntervalSince1970
            if let row = await logEntries(day: day).first(where: { r in
                r.item == item && r.start.map { abs(Double($0) - at) < 2 } == true
            }) {
                _ = await deleteLogEntry(row)
                return
            }
        }
        await deleteHydrationEntry(id: e.id, day: day)
    }

    func undoDrink(_ logged: (entry: HydrationEntry?, side: [LogEntryRow])) async {
        if let e = logged.entry { await deleteHydrationEntry(id: e.id, day: hydrationDayHolding(e)) }
        for row in logged.side { _ = await deleteLogEntry(row) }
    }

    func hydrationDayHolding(_ e: HydrationEntry) -> String {
        let ruled = NoopCycleDay.day(for: e.loggedAt)
        if hydrationEntries(day: ruled).contains(where: { $0.id == e.id }) { return ruled }
        return Repository.localDayKey(e.loggedAt)
    }
}
