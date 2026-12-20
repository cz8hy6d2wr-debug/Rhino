import Foundation
import WhoopStore
import StrandAnalytics

struct NutritionGoals: Codable, Equatable {

    enum Aim: String, Codable, CaseIterable { case lose, keep, gain, recomp }

    var aim: Aim = .keep

    var pace: Double = 400

    var paceFraction: Double?

    var goalWeightKg: Double?

    enum Eating: String, Codable, CaseIterable {
        case balanced, lowFat, lowCarb, keto
    }

    enum Fasting: String, Codable, CaseIterable {
        case none, window16, fiveTwo
    }
    var eating: Eating?
    var fasting: Fasting?

    var windowEndMinute: Int?

    var fastHours: Int?

    var fastBreak: FastLog.Rule?

    var lowDays: [Int]?

    enum Breaks: String, Codable, CaseIterable {
        case off, threeOne, twoTwo

        var pattern: (on: Int, off: Int)? {
            switch self {
            case .off: nil
            case .threeOne: (21, 7)
            case .twoTwo: (14, 14)
            }
        }
    }
    var breaks: Breaks?

    var planStart: String?

    var calorieAdjustment: Double?

    var adjustedWeek: String?

    func isBreak(day: String) -> Bool {
        guard aim == .lose, let pattern = (breaks ?? .off).pattern, let start = planStart,
              let n = Self.days(from: start, to: day) else { return false }
        return WeightPlanForecast.isBreak(day: n, on: pattern.on, off: pattern.off)
    }

    static func days(from a: String, to b: String) -> Int? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC")
        guard let x = f.date(from: a), let y = f.date(from: b) else { return nil }
        return Int((y.timeIntervalSince(x) / 86_400).rounded())
    }

    var eatingStyle: Eating { eating ?? .balanced }
    var fastingStyle: Fasting { fasting ?? .none }

    static let lowDayKcal = 650.0

    var fastGoalHours: Int { fastingStyle == .window16 ? (fastHours ?? 16) : 16 }

    var windowMinutes: Int { (24 - fastGoalHours) * 60 }
    var fastRule: FastLog.Rule { fastBreak ?? .clean }

    var windowName: String { "\(fastGoalHours):\(24 - fastGoalHours)" }

    static let fastingPlans: [(style: Fasting, hours: Int?, title: String)] =
        [(.none, nil, "None")] + [12, 14, 16, 18, 20].map { (.window16, $0, "\($0):\(24 - $0)") } + [(.fiveTwo, nil, "5:2")]

    static let ketoCarbGrams = 30.0

    static let lowCarbShare = 0.35

    var proteinPerKg: Double = 1.6
    var fiberGrams: Double = 30

    var sodiumMg: Double = 2300
    var addedSugarGrams: Double = 50

    var calorieOverride: Double?

    var followsTraining: Bool?
    var addsTraining: Bool { followsTraining ?? true }

    static let key = "noop.nutrition.goals"

    static func load(_ d: UserDefaults = .standard) -> NutritionGoals {
        guard let data = d.data(forKey: key), let g = try? JSONDecoder().decode(NutritionGoals.self, from: data) else {
            return NutritionGoals()
        }
        return g
    }

    func save(_ d: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Self.key) }
    }
}

struct NutritionTargets: Equatable {
    struct Maintenance: Equatable {
        var kcal: Double

        var measured: Bool
        var days: Int

        var model: MaintenanceModel.Estimate?
    }

    var maintenance: Maintenance

    var training: Double = 0

    var isLowDay = false

    var isBreak = false
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double
    var sodium: Double
    var addedSugar: Double

    var water: Double

    static let limits: Set<Nutrient> = [.sodium, .addedSugar, .saturatedFat, .sugar]

    func target(_ n: Nutrient) -> Double? {
        switch n {
        case .energy: calories
        case .protein: protein
        case .carbs: carbs
        case .fat: fat
        case .fiber: fiber
        case .sodium: sodium
        case .addedSugar: addedSugar
        case .water: water
        default: nil
        }
    }

    static let minMeasuredDays = 5

    static let maxTraining = 1500.0

    static func trainingBonus(activeToday: Double?, activeHistory: [Double?]) -> Double {
        let usual = activeHistory.compactMap { $0 }.filter { $0 >= 0 && $0 < 6000 }.suffix(14)
        guard let today = activeToday, usual.count >= minMeasuredDays else { return 0 }
        let typical = usual.reduce(0, +) / Double(usual.count)
        return (min(maxTraining, max(0, today - typical)) / 10).rounded() * 10
    }

    static func shift(goals: NutritionGoals, weightKg: Double, allowsDeficit: Bool) -> Double {
        let size = goals.paceFraction.map { WeightPlanForecast.dailyShift(fractionPerWeek: $0, weightKg: weightKg) } ?? goals.pace
        switch goals.aim {
        case .keep, .recomp: return 0
        case .lose:
            guard allowsDeficit else { return 0 }
            if let goal = goals.goalWeightKg, weightKg <= goal { return 0 }
            return -size.rounded()
        case .gain:
            if let goal = goals.goalWeightKg, weightKg >= goal { return 0 }
            return size.rounded()
        }
    }

    static func fiveTwo(dailyKcal: Double, goals: NutritionGoals, weekday: Int?) -> Double? {
        guard goals.fastingStyle == .fiveTwo, let weekday, let low = goals.lowDays, Set(low).count == 2 else { return nil }
        if low.contains(weekday) { return NutritionGoals.lowDayKcal }
        return ((dailyKcal * 7 - 2 * NutritionGoals.lowDayKcal) / 5).rounded()
    }

    static func split(calories: Double, protein: Double, eating: NutritionGoals.Eating) -> (carbs: Double, fat: Double) {
        let left = max(0, calories - protein * 4)
        switch eating {
        case .balanced, .lowFat:

            let fat = (min(left, calories * (eating == .lowFat ? 0.20 : 0.30)) / 9).rounded()
            return (max(0, (left - fat * 9) / 4).rounded(), fat)
        case .lowCarb, .keto:
            let carbs = min(left / 4, eating == .keto ? NutritionGoals.ketoCarbGrams : calories * NutritionGoals.lowCarbShare / 4)
            return (carbs.rounded(), max(0, (left - carbs * 4) / 9).rounded())
        }
    }

    static func make(goals: NutritionGoals, burned: [Double?], bmr24h: Double?, weightKg: Double,
                     activeToday: Double? = nil, activeHistory: [Double?] = [],
                     model: MaintenanceModel.Estimate? = nil, allowsDeficit: Bool = true,
                     weekday: Int? = nil, day: String? = nil) -> NutritionTargets {
        let measured = burned.compactMap { $0 }.filter { $0 > 800 && $0 < 8000 }.suffix(14)
        let maintenance: Maintenance

        if let model {
            maintenance = Maintenance(kcal: model.kcal.rounded(), measured: model.start == .strap || model.stage != .starting,
                                      days: model.intakeDays, model: model)
        } else if measured.count >= minMeasuredDays {
            maintenance = Maintenance(kcal: (measured.reduce(0, +) / Double(measured.count)).rounded(),
                                      measured: true, days: measured.count)
        } else {
            maintenance = Maintenance(kcal: ((bmr24h ?? 1700) * 1.4).rounded(), measured: false, days: measured.count)
        }

        let onBreak = day.map(goals.isBreak(day:)) ?? false
        let shift = onBreak ? 0 : shift(goals: goals, weightKg: weightKg, allowsDeficit: allowsDeficit)

        let training = goals.addsTraining ? trainingBonus(activeToday: activeToday, activeHistory: activeHistory) : 0

        let adjustment = shift != 0 ? (goals.calorieAdjustment ?? 0) : 0
        let day = (goals.calorieOverride ?? max(1200, maintenance.kcal + shift + adjustment)).rounded()

        let fasted = allowsDeficit ? fiveTwo(dailyKcal: day, goals: goals, weekday: weekday) : nil
        let lowDay = fasted == NutritionGoals.lowDayKcal
        let calories = (fasted ?? day) + (lowDay ? 0 : training)

        let protein = min((max(40, weightKg) * goals.proteinPerKg).rounded(), (calories * 0.8 / 4).rounded())
        let (carbs, fat) = split(calories: calories, protein: protein, eating: goals.eatingStyle)
        return NutritionTargets(maintenance: maintenance, training: lowDay ? 0 : training, isLowDay: lowDay, isBreak: onBreak,
                                calories: calories, protein: protein, carbs: carbs,
                                fat: fat, fiber: goals.fiberGrams, sodium: goals.sodiumMg,
                                addedSugar: goals.addedSugarGrams, water: 0)
    }
}

struct NutrientProgress: Equatable {
    var nutrient: Nutrient
    var eaten: Double
    var goal: Double
    var isLimit: Bool

    var fraction: Double { goal > 0 ? eaten / goal : 0 }

    var left: Double { goal - eaten }
    var over: Bool { eaten > goal + 0.5 }
}

extension NutritionTargets {
    func progress(_ n: Nutrient, eaten: Nutrients) -> NutrientProgress? {
        guard let goal = target(n) else { return nil }
        let value = n == .energy ? (eaten[.energy] ?? eaten.energyFromMacros) : (eaten[n] ?? 0)
        return NutrientProgress(nutrient: n, eaten: value, goal: goal, isLimit: Self.limits.contains(n))
    }
}

struct NetEnergy: Equatable {
    var eaten: Double
    var burned: Double
    var net: Double { eaten - burned }

    enum Status: Equatable { case deficit, balance, surplus }

    var status: Status { net < -100 ? .deficit : net > 100 ? .surplus : .balance }
}

enum AfterTraining {
    static let window = 2 * 3600
    static let minSession = 20 * 60

    static func dose(weightKg: Double) -> Double {
        min(40, max(20, (weightKg * 0.3 / 5).rounded() * 5))
    }

    static func session(_ workouts: [(start: Int, end: Int, sport: String)], now: Int) -> (end: Int, sport: String)? {
        workouts.filter { $0.end - $0.start >= minSession && $0.end <= now && now - $0.end < window }
            .max { $0.end < $1.end }
            .map { ($0.end, $0.sport) }
    }
}
