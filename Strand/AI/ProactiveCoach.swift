import Foundation
import WhoopStore

enum ProactiveLevel: String, CaseIterable, Identifiable, Codable {
    case off, important, normal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off:       return "Off"
        case .important: return "Only important"
        case .normal:    return "Normal"
        }
    }

    var blurb: String {
        switch self {
        case .off:       return "The coach never messages you first."
        case .important: return "Only setbacks and big milestones — the things worth a nudge."
        case .normal:    return "Also small wins and a light weekly review."
        }
    }

    static let storageKey = "ai.proactiveLevel"
}

struct ProactiveSignal: Equatable {

    enum Category: String, Equatable { case milestone, setback, bodyConcern, bodyPositive, goalDeadline }
    let category: Category
    let important: Bool

    let seed: String

    let goalId: UUID?

    init(category: Category, important: Bool, seed: String, goalId: UUID? = nil) {
        self.category = category
        self.important = important
        self.seed = seed
        self.goalId = goalId
    }
}

enum ProactiveCoach {

    static let milestoneStreak = 3

    static let bigMilestoneStreak = 5

    static let strongWeekCompletions = 4

    static let setbackSkips = 3

    static let windowDays = 7

    static let trailingNights = 5

    static let trailingNightsShort = 3

    static let baselineNights = 14

    static let hrvDownRatio = 0.85

    static let hrvUpRatio = 1.15

    static let rhrUpRatio = 1.08

    static let sleepDownRatio = 0.85

    static let recoveryFloor = 33.0

    static func daysPastTarget(_ goal: CoachGoal, now: Date = Date()) -> Int? {
        guard let target = goal.targetDate else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day],
                                  from: cal.startOfDay(for: target),
                                  to: cal.startOfDay(for: now)).day
    }

    static func expiredGoalNeedingReview(_ goals: [CoachGoal],
                                         now: Date = Date(),
                                         graceDays: Int = 1) -> CoachGoal? {
        let overdue = goals.enumerated().compactMap { idx, goal -> (Int, Int, CoachGoal)? in
            guard goal.status == .active, let daysPast = daysPastTarget(goal, now: now) else { return nil }
            guard daysPast >= graceDays else { return nil }
            return (daysPast, idx, goal)
        }
        return overdue.max { a, b in a.0 != b.0 ? a.0 < b.0 : a.1 > b.1 }?.2
    }

    static func detectGoalDeadline(goals: [CoachGoal], now: Date = Date()) -> ProactiveSignal? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let candidates = goals.compactMap { goal -> (goal: CoachGoal, daysLeft: Int)? in
            guard goal.status == .active, let target = goal.targetDate else { return nil }
            let daysLeft = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: target)).day ?? -1
            guard (0...14).contains(daysLeft) else { return nil }
            return (goal, daysLeft)
        }
        guard let nearest = candidates.min(by: { $0.daysLeft < $1.daysLeft }) else { return nil }

        let dayWord = nearest.daysLeft == 1 ? "day" : "days"
        var seed = "\(nearest.goal.title) target date is in \(nearest.daysLeft) \(dayWord)"
        if let phase = nearest.goal.phase(from: now) {
            seed += " (\(phase) phase)"
        }
        return ProactiveSignal(category: .goalDeadline, important: nearest.daysLeft <= 7,
                               seed: seed, goalId: nearest.goal.id)
    }

    static func detect(proposals: [PlanProposal], goals: [CoachGoal], days: [DailyMetric],
                       level: ProactiveLevel, now: Date = Date()) -> ProactiveSignal? {
        guard level != .off else { return nil }

        let biometric = detectBiometricSignal(days: days, now: now)
        if let biometric, biometric.category == .bodyConcern {
            return biometric
        }

        let goalDeadline = detectGoalDeadline(goals: goals, now: now)
        if let goalDeadline, goalDeadline.important {
            return goalDeadline
        }

        if let setback = detectSetback(proposals: proposals, now: now) {
            return setback
        }

        if let goalDeadline {

            if level == .important { return nil }
            return goalDeadline
        }

        if let milestone = detectMilestone(proposals: proposals, now: now) {
            if level == .important && !milestone.important { return nil }
            return milestone
        }

        if let biometric, biometric.category == .bodyPositive {
            if level == .important && !biometric.important { return nil }
            return biometric
        }

        return nil
    }

    static func detectSetback(proposals: [PlanProposal], now: Date) -> ProactiveSignal? {

        let declines = declineStreak(proposals)
        if declines >= CoachPlanStore.declineStreakFloor {
            return ProactiveSignal(category: .setback, important: true,
                                   seed: "\(declines) suggested sessions declined in a row")
        }

        let skips = countStatuses(proposals, in: [.skipped], within: windowDays, now: now)
        if skips >= setbackSkips {
            return ProactiveSignal(category: .setback, important: true,
                                   seed: "\(skips) committed sessions missed in the last \(windowDays) days")
        }
        return nil
    }

    static func detectMilestone(proposals: [PlanProposal], now: Date) -> ProactiveSignal? {
        let streak = completionStreak(proposals)
        if streak >= bigMilestoneStreak {
            return ProactiveSignal(category: .milestone, important: true,
                                   seed: "\(streak) sessions completed in a row")
        }
        if streak >= milestoneStreak {
            return ProactiveSignal(category: .milestone, important: false,
                                   seed: "\(streak) sessions completed in a row")
        }
        let completions = countStatuses(proposals, in: [.completed], within: windowDays, now: now)
        if completions >= strongWeekCompletions {
            return ProactiveSignal(category: .milestone, important: false,
                                   seed: "\(completions) sessions completed in the last \(windowDays) days")
        }
        return nil
    }

    static func detectBiometricSignal(days: [DailyMetric], now: Date) -> ProactiveSignal? {
        if let hrvDown = trendSignal(days: days, now: now, field: \.avgHrv, nights: trailingNights,
                                     ratio: hrvDownRatio, direction: .down,
                                     seedFormat: { "HRV down about \(percentText($0)) over the last \(trailingNights) nights" }) {
            return ProactiveSignal(category: .bodyConcern, important: true, seed: hrvDown)
        }
        if let recoveryLow = detectSustainedLowRecovery(days: days, now: now) {
            return ProactiveSignal(category: .bodyConcern, important: true, seed: recoveryLow)
        }
        if let rhrUp = trendSignal(days: days, now: now, field: { $0.restingHr.map(Double.init) },
                                   nights: trailingNights, ratio: rhrUpRatio, direction: .up,
                                   seedFormat: { "Resting heart rate up about \(percentText($0)) over the last \(trailingNights) nights" }) {
            return ProactiveSignal(category: .bodyConcern, important: true, seed: rhrUp)
        }
        if let sleepDown = trendSignal(days: days, now: now, field: \.totalSleepMin, nights: trailingNightsShort,
                                       ratio: sleepDownRatio, direction: .down,
                                       seedFormat: { "Sleep duration down about \(percentText($0)) over the last \(trailingNightsShort) nights" }) {
            return ProactiveSignal(category: .bodyConcern, important: false, seed: sleepDown)
        }
        if let hrvUp = trendSignal(days: days, now: now, field: \.avgHrv, nights: trailingNights,
                                   ratio: hrvUpRatio, direction: .up,
                                   seedFormat: { "HRV up about \(percentText($0)) over the last \(trailingNights) nights" }) {
            return ProactiveSignal(category: .bodyPositive, important: false, seed: hrvUp)
        }
        return nil
    }

    private enum TrendDirection { case up, down }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone.current
        return f.string(from: date)
    }

    private static func trendSignal(days: [DailyMetric], now: Date, field: (DailyMetric) -> Double?,
                                    nights: Int, ratio: Double, direction: TrendDirection,
                                    seedFormat: (Double) -> String) -> String? {

        let todayKey = dayKey(now)
        let ordered = days.filter { $0.day <= todayKey }.sorted { $0.day < $1.day }
        let valid = ordered.compactMap(field)
        guard valid.count >= nights + baselineNights else { return nil }
        let trailing = Array(valid.suffix(nights))
        let baseline = Array(valid.suffix(nights + baselineNights).prefix(baselineNights))
        let trailingMean = trailing.reduce(0, +) / Double(trailing.count)
        let baselineMean = baseline.reduce(0, +) / Double(baseline.count)
        guard baselineMean > 0 else { return nil }
        let moved: Bool
        switch direction {
        case .down: moved = trailingMean <= baselineMean * ratio
        case .up:   moved = trailingMean >= baselineMean * ratio
        }
        guard moved else { return nil }
        let percentMove = abs(trailingMean - baselineMean) / baselineMean * 100
        return seedFormat(percentMove)
    }

    private static func percentText(_ percent: Double) -> String { String(format: "%.0f%%", percent) }

    private static func detectSustainedLowRecovery(days: [DailyMetric], now: Date) -> String? {
        let todayKey = dayKey(now)
        let ordered = days.filter { $0.day <= todayKey }.sorted { $0.day < $1.day }
        let valid = ordered.compactMap(\.recovery)
        guard valid.count >= trailingNightsShort else { return nil }
        let trailing = valid.suffix(trailingNightsShort)
        guard trailing.allSatisfy({ $0 < recoveryFloor }) else { return nil }
        return "Recovery under \(Int(recoveryFloor))% for \(trailingNightsShort) nights running"
    }

    static func completionStreak(_ proposals: [PlanProposal]) -> Int {
        var streak = 0
        for p in decidedNewestFirst(proposals) {
            if p.status == .completed { streak += 1 } else { break }
        }
        return streak
    }

    static func declineStreak(_ proposals: [PlanProposal]) -> Int {
        var streak = 0
        for p in decidedNewestFirst(proposals) {
            if p.status == .declined { streak += 1 } else { break }
        }
        return streak
    }

    static func countStatuses(_ proposals: [PlanProposal], in statuses: Set<PlanProposal.Status>,
                              within days: Int, now: Date) -> Int {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return proposals.filter {
            statuses.contains($0.status) && ($0.decidedAt ?? $0.createdAt) >= cutoff
        }.count
    }

    private static func decidedNewestFirst(_ proposals: [PlanProposal]) -> [PlanProposal] {
        proposals.filter { $0.status.isDecided }
            .sorted { ($0.decidedAt ?? $0.createdAt) > ($1.decidedAt ?? $1.createdAt) }
    }
}
