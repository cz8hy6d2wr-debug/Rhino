import Foundation

enum JourneyMilestones {

    struct Milestone: Equatable, Identifiable {
        let id: String
        let title: String
        let detail: String
    }

    struct Inputs: Equatable {
        var daysSinceGoalCreated: Int = 0

        var completedSessionCount: Int = 0
        var longestRunKm: Double?

        var recentAvgCharge: Double?
        var priorAvgCharge: Double?

        var hasRecentCautionSkip: Bool = false

        init(daysSinceGoalCreated: Int = 0, completedSessionCount: Int = 0, longestRunKm: Double? = nil,
             recentAvgCharge: Double? = nil, priorAvgCharge: Double? = nil,
             hasRecentCautionSkip: Bool = false) {
            self.daysSinceGoalCreated = daysSinceGoalCreated
            self.completedSessionCount = completedSessionCount
            self.longestRunKm = longestRunKm
            self.recentAvgCharge = recentAvgCharge
            self.priorAvgCharge = priorAvgCharge
            self.hasRecentCautionSkip = hasRecentCautionSkip
        }
    }

    static let recoveryTrendThreshold: Double = 3.0

    static func achieved(_ inputs: Inputs) -> [Milestone] {
        var out: [Milestone] = []

        if inputs.daysSinceGoalCreated >= 7 && inputs.completedSessionCount >= 1 {
            out.append(Milestone(id: "first_week", title: "First week in",
                                 detail: "You've stuck with it for a week."))
        }
        if inputs.completedSessionCount >= 1 {
            let n = inputs.completedSessionCount
            out.append(Milestone(id: "sessions",
                                 title: "\(n) session\(n == 1 ? "" : "s") completed",
                                 detail: "Since you set this goal."))
        }
        if let longest = inputs.longestRunKm, longest > 0 {
            out.append(Milestone(id: "longest_run",
                                 title: String(format: "Longest run: %.1f km", longest),
                                 detail: "Your furthest since setting this goal."))
        }
        if !inputs.hasRecentCautionSkip && inputs.completedSessionCount >= 3 {
            out.append(Milestone(id: "pain_free", title: "Training pain-free",
                                 detail: "No pain or illness skips in the last week."))
        }
        if let recent = inputs.recentAvgCharge, let prior = inputs.priorAvgCharge,
           recent > prior + recoveryTrendThreshold {
            out.append(Milestone(id: "recovery_up", title: "Recovery trending up",
                                 detail: "This week's Charge is running higher than last week's."))
        }
        return out
    }

    static func nextSuggestion(_ inputs: Inputs) -> String {
        if inputs.completedSessionCount == 0 {
            return "Complete your first session to get this started."
        }
        if inputs.daysSinceGoalCreated < 7 {
            return "Keep going — a full first week is next."
        }
        if let longest = inputs.longestRunKm, longest > 0 {
            return String(format: "See if you can beat %.1f km next time out.", longest)
        }
        return "Keep showing up — consistency is what moves everything else."
    }
}
