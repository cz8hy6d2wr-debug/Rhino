import Foundation
import StrandAnalytics

enum WeeklyCheckIn {

    struct Day: Equatable {
        var day: String

        var eaten: Double?
        var protein: Double?
        var carbs: Double?
        var fat: Double?

        var goal: Double
        var isBreak = false
    }

    struct Input: Equatable {
        var aim: NutritionGoals.Aim

        var paceFraction: Double?
        var weightKg: Double

        var trendKgPerWeek: Double?
        var weighIns: Int
        var days: [Day]

        var planDays: Int?

        var logCheckActive: Bool

        var goalKcal: Double
        var proteinTarget: Double
        var carbTarget: Double
        var fatTarget: Double
        var eating: NutritionGoals.Eating
    }

    enum Verdict: Equatable { case onPace, slower, faster, holding, losing, gaining, unknown }

    enum Nudge: Equatable {
        case overGoal(avg: Int, days: Int)
        case underGoal(avg: Int, days: Int)
        case weighIns(count: Int)
        case logging(days: Int)
        case protein(avg: Int, target: Int, days: Int)
        case carbs(avg: Int, target: Int, days: Int)
        case fat(avg: Int, target: Int, days: Int)

        enum Action { case addFood, logWeight }
        var action: Action {
            if case .weighIns = self { return .logWeight }
            return .addFood
        }
    }

    struct Result: Equatable {
        var verdict: Verdict
        var plannedKgPerWeek: Double?
        var trendKgPerWeek: Double?

        var offer: Double?

        var heldBecause: String?
        var nudges: [Nudge]
    }

    static let paceTolerance = 0.1
    static let maxStep = 150.0
    static let minStep = 50.0
    static let minWeighIns = 3
    static let minLoggedDays = 5
    static let settleDays = 14

    static let adherenceBand = 100.0

    static func review(_ x: Input) -> Result {
        let logged = x.days.filter { $0.eaten != nil }
        let planned: Double? = {
            guard let pace = x.paceFraction else { return nil }
            switch x.aim {
            case .lose: return -pace * x.weightKg
            case .gain: return pace * x.weightKg
            case .keep, .recomp: return 0
            }
        }()

        var verdict = Verdict.unknown
        if let trend = x.trendKgPerWeek, let planned {
            if x.aim == .keep || x.aim == .recomp {
                verdict = abs(trend) <= paceTolerance ? .holding : (trend < 0 ? .losing : .gaining)
            } else {
                let toward = x.aim == .lose ? -1.0 : 1.0
                let gap = (trend - planned) * toward
                verdict = abs(gap) <= paceTolerance ? .onPace : (gap > 0 ? .faster : .slower)
            }
        }

        let diffs = logged.compactMap { d in d.eaten.map { $0 - d.goal } }
        let meanDiff = diffs.isEmpty ? 0 : diffs.reduce(0, +) / Double(diffs.count)
        let overDays = diffs.filter { $0 > adherenceBand }.count
        let underDays = diffs.filter { $0 < -adherenceBand }.count
        let followed = !diffs.isEmpty && abs(meanDiff) <= adherenceBand

        var nudges: [Nudge] = []
        if meanDiff > adherenceBand { nudges.append(.overGoal(avg: Int(meanDiff.rounded()), days: overDays)) }
        if meanDiff < -adherenceBand { nudges.append(.underGoal(avg: Int((-meanDiff).rounded()), days: underDays)) }
        if x.weighIns < minWeighIns { nudges.append(.weighIns(count: x.weighIns)) }
        if logged.count < minLoggedDays { nudges.append(.logging(days: logged.count)) }
        let proteins = logged.compactMap(\.protein)
        let shortProtein = proteins.filter { $0 < x.proteinTarget * 0.9 }.count
        if x.proteinTarget > 0, shortProtein >= 4 {
            nudges.append(.protein(avg: Int((proteins.reduce(0, +) / Double(proteins.count)).rounded()),
                                   target: Int(x.proteinTarget), days: shortProtein))
        }
        switch x.eating {
        case .lowCarb, .keto:
            let carbs = logged.compactMap(\.carbs)
            let over = carbs.filter { $0 > x.carbTarget * 1.2 }.count
            if x.carbTarget > 0, over >= 4 {
                nudges.append(.carbs(avg: Int((carbs.reduce(0, +) / Double(carbs.count)).rounded()), target: Int(x.carbTarget), days: over))
            }
        case .lowFat:
            let fats = logged.compactMap(\.fat)
            let over = fats.filter { $0 > x.fatTarget * 1.2 }.count
            if x.fatTarget > 0, over >= 4 {
                nudges.append(.fat(avg: Int((fats.reduce(0, +) / Double(fats.count)).rounded()), target: Int(x.fatTarget), days: over))
            }
        case .balanced: break
        }

        var offer: Double?
        var held: String?
        if (verdict == .slower || verdict == .faster), x.aim == .lose || x.aim == .gain, let trend = x.trendKgPerWeek, let planned {
            if (x.planDays ?? 0) < settleDays {
                held = String(localized: "The first two weeks are mostly water, so the goal stays.")
            } else if x.days.contains(where: \.isBreak) {
                held = String(localized: "Last week had a diet break, so the goal stays.")
            } else if x.weighIns < minWeighIns || logged.count < minLoggedDays {
                held = String(localized: "Too few weigh-ins or logged days to tell why, so the goal stays.")
            } else if !followed {
                held = meanDiff > 0 ? String(localized: "You ate above your goal, so the goal stays.")
                                    : String(localized: "You ate below your goal, so the goal stays.")
            } else if x.logCheckActive {
                held = String(localized: "Your food log and weight are already correcting the goal.")
            } else {

                let need = (planned - trend) * WeightPlanForecast.kcalPerKg / 7
                var step = max(-maxStep, min(maxStep, need))
                step = (step / 10).rounded() * 10
                if step < 0, x.goalKcal + step < WeightPlanForecast.minimumIntake {
                    step = min(0, WeightPlanForecast.minimumIntake - x.goalKcal)
                }
                if abs(step) >= minStep { offer = step }
                else if step < 0 { held = String(localized: "Your goal is at the 1,200 kcal floor, so it stays.") }
            }
        }
        return Result(verdict: verdict, plannedKgPerWeek: planned, trendKgPerWeek: x.trendKgPerWeek,
                      offer: offer, heldBecause: held, nudges: Array(nudges.prefix(3)))
    }
}
