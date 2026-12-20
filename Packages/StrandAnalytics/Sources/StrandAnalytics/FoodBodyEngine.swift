import Foundation

public struct FoodDayFacts: Equatable, Sendable {
    public let day: String
    public let kcal: Double
    public let protein: Double
    public let fiber: Double
    public let alcohol: Double

    public let lateCaffeineMg: Double

    public let lastMealTs: Int?

    public let bedTs: Int?

    public let entries: Int

    public let lateSugarG: Double

    public let waterMl: Double?

    public let waterGoalMl: Double

    public init(day: String, kcal: Double, protein: Double, fiber: Double, alcohol: Double, lateCaffeineMg: Double,
                lastMealTs: Int?, bedTs: Int?, entries: Int, lateSugarG: Double = 0, waterMl: Double? = nil,
                waterGoalMl: Double = 2500) {
        self.day = day
        self.kcal = kcal
        self.protein = protein
        self.fiber = fiber
        self.alcohol = alcohol
        self.lateCaffeineMg = lateCaffeineMg
        self.lastMealTs = lastMealTs
        self.bedTs = bedTs
        self.entries = entries
        self.lateSugarG = lateSugarG
        self.waterMl = waterMl
        self.waterGoalMl = waterGoalMl
    }
}

public enum FoodHabit: String, CaseIterable, Sendable {
    case lateMeal, lateCaffeine, alcohol, highProtein, overGoal, highFiber, lateSugar, waterGoal

    public var title: String {
        switch self {
        case .lateMeal: return "Eating within 3 h of bed"
        case .lateCaffeine: return "Caffeine after 2 pm"
        case .alcohol: return "Alcohol"
        case .highProtein: return "High-protein days"
        case .overGoal: return "Eating over your goal"
        case .highFiber: return "High-fibre days"
        case .lateSugar: return "Sweet food after 6 pm"
        case .waterGoal: return "Reaching your water goal"
        }
    }

    func answer(_ d: FoodDayFacts, kcalGoal: Double, weightKg: Double) -> Bool? {
        switch self {
        case .lateMeal:
            guard let last = d.lastMealTs, let bed = d.bedTs, bed > last else { return nil }
            return bed - last < 3 * 3600
        case .lateCaffeine: return d.lateCaffeineMg >= 50
        case .alcohol: return d.alcohol >= 14
        case .highProtein: return d.protein >= 1.6 * weightKg
        case .overGoal: return d.kcal > kcalGoal * 1.15
        case .highFiber: return d.fiber >= 30

        case .lateSugar: return d.lateSugarG >= 15
        case .waterGoal:
            guard let water = d.waterMl else { return nil }
            return water >= d.waterGoalMl
        }
    }
}

public enum FoodBodyOutcome: String, CaseIterable, Sendable {
    case sleep, hrv, recovery

    public var title: String {
        switch self {
        case .sleep: return "Sleep"
        case .hrv: return "HRV"
        case .recovery: return "Recovery"
        }
    }
}

public struct FoodBodyFinding: Equatable, Sendable {
    public let habit: FoodHabit
    public let outcome: FoodBodyOutcome
    public let effect: BehaviorEffect
    public let adjustedP: Double

    public init(habit: FoodHabit, outcome: FoodBodyOutcome, effect: BehaviorEffect, adjustedP: Double) {
        self.habit = habit
        self.outcome = outcome
        self.effect = effect
        self.adjustedP = adjustedP
    }

    public var change: String {
        let up = effect.delta > 0
        switch outcome {
        case .sleep:
            return "\(Int(abs(effect.delta).rounded())) min \(up ? "more" : "less") sleep"
        case .hrv:
            let pct = Int(abs(effect.pctChange ?? 0).rounded())
            return "HRV \(pct)% \(up ? "higher" : "lower")"
        case .recovery:
            return "Recovery \(Int(abs(effect.delta).rounded())) points \(up ? "higher" : "lower")"
        }
    }

    public var isGood: Bool { effect.delta > 0 }
}

public struct FoodBodyReport: Equatable, Sendable {

    public let loggedDays: Int

    public let pairedDays: Int
    public let findings: [FoodBodyFinding]

    public init(loggedDays: Int, pairedDays: Int, findings: [FoodBodyFinding]) {
        self.loggedDays = loggedDays
        self.pairedDays = pairedDays
        self.findings = findings
    }

    public var isLearning: Bool { pairedDays < FoodBodyEngine.daysNeeded }

    public static let empty = FoodBodyReport(loggedDays: 0, pairedDays: 0, findings: [])
}

public enum FoodBodyEngine {

    public static let daysNeeded = 14

    public static let minEffect = 0.3

    public static func isLogged(_ d: FoodDayFacts, kcalGoal: Double) -> Bool {
        d.entries >= 2 && d.kcal >= max(800, kcalGoal * 0.5)
    }

    public static func report(days: [FoodDayFacts], outcomes: [FoodBodyOutcome: [String: Double]],
                              kcalGoal: Double, weightKg: Double) -> FoodBodyReport {
        let logged = days.filter { isLogged($0, kcalGoal: kcalGoal) }

        var shifted: [FoodBodyOutcome: [String: Double]] = [:]
        for (outcome, byWake) in outcomes {
            var map: [String: Double] = [:]
            for d in logged {
                if let next = CorrelationEngine.shiftDay(d.day, by: 1), let v = byWake[next] { map[d.day] = v }
            }
            shifted[outcome] = map
        }
        let paired = logged.filter { d in shifted.values.contains { $0[d.day] != nil } }.count
        guard paired >= daysNeeded else {
            return FoodBodyReport(loggedDays: logged.count, pairedDays: paired, findings: [])
        }

        var tests: [(FoodHabit, FoodBodyOutcome, BehaviorEffect)] = []
        for habit in FoodHabit.allCases {
            var yes = Set<String>(), no = Set<String>()
            for d in logged {
                switch habit.answer(d, kcalGoal: kcalGoal, weightKg: weightKg) {
                case true?: yes.insert(d.day)
                case false?: no.insert(d.day)
                case nil: break
                }
            }
            for outcome in FoodBodyOutcome.allCases {
                guard let effect = BehaviorInsights.effect(behaviorDays: yes, controlDays: no,
                                                           outcomeByDay: shifted[outcome] ?? [:],
                                                           behavior: habit.rawValue, outcome: outcome.rawValue),
                      min(effect.nWith, effect.nWithout) >= BehaviorInsights.minGroupForSignificance else { continue }
                tests.append((habit, outcome, effect))
            }
        }
        let adjusted = EffectRanker.benjaminiHochbergAdjusted(tests.map(\.2.pApprox))
        let findings = zip(tests, adjusted)
            .filter { $1 < EffectRanker.fdrQ && abs($0.2.cohensD) >= minEffect }
            .map { FoodBodyFinding(habit: $0.0, outcome: $0.1, effect: $0.2, adjustedP: $1) }

            .sorted { abs($0.effect.cohensD) > abs($1.effect.cohensD) }
        var seen = Set<FoodHabit>()
        let best = findings.filter { seen.insert($0.habit).inserted }
        return FoodBodyReport(loggedDays: logged.count, pairedDays: paired, findings: best)
    }
}
