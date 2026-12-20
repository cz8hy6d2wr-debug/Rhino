import Foundation

enum GoalSafetyGate {

    enum Verdict: String, Codable, Equatable {

        case ok

        case aggressive

        case veryAggressive

        case notApplicable
    }

    struct Assessment: Equatable {
        let verdict: Verdict

        let ratePerWeek: Double?

        let rateDescription: String?

        let warning: String?

        var requiresReason: Bool { verdict == .veryAggressive }
    }

    static let weightAggressiveFraction = 0.0075

    static let weightVeryAggressiveFraction = 0.015

    static let runVolumeAggressiveFraction = 0.10
    static let runVolumeVeryAggressiveFraction = 0.20

    static func assess(goal: CoachGoal, bodyWeightKg: Double, now: Date = Date()) -> Assessment {
        let none = Assessment(verdict: .notApplicable, ratePerWeek: nil,
                              rateDescription: nil, warning: nil)
        guard goal.kind.isQuantified,
              let baseline = goal.baseline,
              let target = goal.target,
              let weeks = goal.weeksRemaining(from: now), weeks > 0
        else { return none }

        let change = target - baseline
        let ratePerWeek = change / weeks
        guard abs(change) > 0 else { return none }

        switch goal.kind {
        case .weight:
            return assessWeight(ratePerWeek: ratePerWeek, bodyWeightKg: bodyWeightKg)
        case .run:
            return assessRunVolume(ratePerWeek: ratePerWeek, baseline: baseline)
        case .consistency, .sleep, .strength, .stress, .recovery, .custom:

            return Assessment(verdict: .ok, ratePerWeek: ratePerWeek, rateDescription: nil, warning: nil)
        }
    }

    private static func assessWeight(ratePerWeek: Double, bodyWeightKg: Double) -> Assessment {

        guard bodyWeightKg > 0 else {
            return Assessment(verdict: .notApplicable,
                              ratePerWeek: ratePerWeek,
                              rateDescription: String(format: "%.2f kg/week", abs(ratePerWeek)),
                              warning: "Add your body weight in your profile and I can sense-check this rate.")
        }
        let fraction = abs(ratePerWeek) / bodyWeightKg
        let desc = String(format: "%.2f kg/week (%.1f%% of body weight per week)",
                          abs(ratePerWeek), fraction * 100)
        let direction = ratePerWeek < 0 ? "lose" : "gain"

        if fraction > weightVeryAggressiveFraction {
            return Assessment(
                verdict: .veryAggressive,
                ratePerWeek: ratePerWeek,
                rateDescription: desc,
                warning: "That works out to \(desc) — well beyond the pace usually considered "
                    + "sustainable. There are real reasons to \(direction) faster than usual (a "
                    + "deliberate cut, a high starting weight, medical supervision), so this is your "
                    + "call — but tell me why and I'll note it. Either way: I plan your training, not "
                    + "your nutrition, which is where most of this is actually decided.")
        }
        if fraction > weightAggressiveFraction {
            return Assessment(
                verdict: .aggressive,
                ratePerWeek: ratePerWeek,
                rateDescription: desc,
                warning: "That's \(desc) — on the brisk side. Doable, but keep an eye on recovery, and "
                    + "remember I plan your training, not your nutrition.")
        }
        return Assessment(verdict: .ok, ratePerWeek: ratePerWeek, rateDescription: desc, warning: nil)
    }

    private static func assessRunVolume(ratePerWeek: Double, baseline: Double) -> Assessment {
        let desc = String(format: "%.1f km/week", abs(ratePerWeek))

        guard ratePerWeek > 0 else {
            return Assessment(verdict: .ok, ratePerWeek: ratePerWeek, rateDescription: desc, warning: nil)
        }

        guard baseline > 0 else {
            return Assessment(verdict: .ok, ratePerWeek: ratePerWeek, rateDescription: desc, warning: nil)
        }
        let fraction = ratePerWeek / baseline
        let pct = String(format: "%.0f%%", fraction * 100)
        if fraction > runVolumeVeryAggressiveFraction {
            return Assessment(
                verdict: .veryAggressive,
                ratePerWeek: ratePerWeek,
                rateDescription: desc,
                warning: "That needs about +\(pct) volume per week (\(desc)) — a steep ramp, and ramping "
                    + "is where running injuries usually come from. If you have a reason to push it "
                    + "anyway, tell me and I'll note it; otherwise a later date would buy a lot of safety.")
        }
        if fraction > runVolumeAggressiveFraction {
            return Assessment(
                verdict: .aggressive,
                ratePerWeek: ratePerWeek,
                rateDescription: desc,
                warning: "That's about +\(pct) volume per week (\(desc)) — a touch above the ~10%/week "
                    + "convention. Workable if you're feeling good; I'll watch your load ratio.")
        }
        return Assessment(verdict: .ok, ratePerWeek: ratePerWeek, rateDescription: desc, warning: nil)
    }
}
