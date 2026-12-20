import Foundation

enum GoalVolumeGate {

    enum Verdict: Equatable {

        case ok

        case volumeConcern
    }

    struct Assessment: Equatable {
        let verdict: Verdict

        let combinedSessionsPerWeek: Double

        let warning: String?
    }

    static let volumeConcernSessionsPerWeek = 10.0

    static let assumedRunSessionsPerWeek = 3.0

    static let assumedStrengthSessionsPerWeek = 2.0

    static func assess(draft: CoachGoal, against activeGoals: [CoachGoal],
                       excludingId: UUID? = nil) -> Assessment {
        let others = activeGoals.filter { $0.id != excludingId }
        let total = (others + [draft]).reduce(0.0) { sum, goal in
            sum + impliedSessionsPerWeek(goal)
        }
        guard total > volumeConcernSessionsPerWeek else {
            return Assessment(verdict: .ok, combinedSessionsPerWeek: total, warning: nil)
        }
        let n = others.filter { impliedSessionsPerWeek($0) > 0 }.count
        let combined = String(format: "%.0f", total.rounded())
        let warning = n > 0
            ? "Across this and your \(n) other active goal\(n == 1 ? "" : "s"), that's roughly "
                + "\(combined) sessions/week combined — more than most weeks can comfortably hold "
                + "alongside recovery. Doable if you're managing it, but worth keeping an eye on."
            : "That's roughly \(combined) sessions/week — more than most weeks can comfortably hold "
                + "alongside recovery. Doable if you're managing it, but worth keeping an eye on."
        return Assessment(verdict: .volumeConcern, combinedSessionsPerWeek: total, warning: warning)
    }

    private static func impliedSessionsPerWeek(_ goal: CoachGoal) -> Double {
        guard goal.status == .active || goal.status == .paused else { return 0 }
        switch goal.kind {
        case .consistency: return goal.target ?? 0
        case .run:         return assumedRunSessionsPerWeek
        case .strength:    return assumedStrengthSessionsPerWeek
        case .sleep, .weight, .stress, .recovery, .custom: return 0
        }
    }
}
