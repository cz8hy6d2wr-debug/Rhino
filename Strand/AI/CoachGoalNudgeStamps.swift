import Foundation

@MainActor
enum CoachGoalNudgeStamps {

    static func deadlineKey(goalId: UUID, important: Bool) -> String {
        "coach.goalDeadlineNudged.\(goalId.uuidString).\(important ? "7" : "14")"
    }

    static func reviewKey(goalId: UUID) -> String {
        "coach.goalReviewed.\(goalId.uuidString)"
    }

    static func stampValue(for goal: CoachGoal) -> String? {
        goal.targetDate.map { Repository.localDayKey($0) }
    }

    static func alreadyFired(_ key: String, for goal: CoachGoal,
                             defaults: UserDefaults = .standard) -> Bool {
        guard let value = stampValue(for: goal) else { return false }
        return defaults.string(forKey: key) == value
    }

    static func stamp(_ key: String, for goal: CoachGoal, defaults: UserDefaults = .standard) {
        guard let value = stampValue(for: goal) else { return }
        defaults.set(value, forKey: key)
    }

    static func clear(goalId: UUID, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: deadlineKey(goalId: goalId, important: true))
        defaults.removeObject(forKey: deadlineKey(goalId: goalId, important: false))
        defaults.removeObject(forKey: reviewKey(goalId: goalId))
    }
}
