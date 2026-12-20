import Foundation
import StrandAnalytics

struct CoachGoal: Codable, Identifiable, Equatable {

    enum Kind: String, Codable, CaseIterable, Identifiable {
        case run
        case consistency
        case sleep
        case strength
        case weight
        case stress
        case recovery
        case custom

        var id: String { rawValue }

        var label: String {
            switch self {
            case .run:         return "Running"
            case .consistency: return "Train regularly"
            case .sleep:       return "Sleep better"
            case .strength:    return "Build strength"
            case .weight:      return "Body weight"
            case .stress:      return "Reduce stress"
            case .recovery:    return "Recover better"
            case .custom:      return "Something else"
            }
        }

        var blurb: String {
            switch self {
            case .run:         return "A distance or time you're building toward."
            case .consistency: return "Show up a set number of times a week."
            case .sleep:       return "More, or steadier, nightly sleep."
            case .strength:    return "Get stronger over time."
            case .weight:      return "Move your body weight toward a target."
            case .stress:      return "Bring your daily load down."
            case .recovery:    return "Give your body more room to bounce back."
            case .custom:      return "Anything else — the coach will hold it."
            }
        }

        var icon: String {
            switch self {
            case .run:         return "figure.run"
            case .consistency: return "calendar.badge.checkmark"
            case .sleep:       return "bed.double.fill"
            case .strength:    return "dumbbell.fill"
            case .weight:      return "scalemass.fill"
            case .stress:      return "wind"
            case .recovery:    return "heart.fill"
            case .custom:      return "sparkles"
            }
        }

        var unit: String {
            switch self {
            case .run:         return "km"
            case .consistency: return "sessions/week"
            case .sleep:       return "h"
            case .weight:      return "kg"

            case .strength:    return "min/week"

            case .stress, .recovery, .custom: return ""
            }
        }

        var isQuantified: Bool {
            switch self {
            case .run, .consistency, .sleep, .weight: return true
            case .strength, .stress, .recovery, .custom: return false
            }
        }
    }

    enum MotivationTag: String, Codable, CaseIterable, Identifiable {
        case moreEnergy, feelHealthier, lessExhausted, buildRoutine, manageWeight, performBetter

        var id: String { rawValue }

        var label: String {
            switch self {
            case .moreEnergy:    return "More energy"
            case .feelHealthier: return "Feel healthier"
            case .lessExhausted: return "Less exhausted"
            case .buildRoutine:  return "Build a routine"
            case .manageWeight:  return "Manage my weight"
            case .performBetter: return "Perform better day to day"
            }
        }

        var icon: String {
            switch self {
            case .moreEnergy:    return "bolt.fill"
            case .feelHealthier: return "leaf.fill"
            case .lessExhausted: return "battery.75"
            case .buildRoutine:  return "repeat"
            case .manageWeight:  return "scalemass"
            case .performBetter: return "chart.line.uptrend.xyaxis"
            }
        }
    }

    enum Status: String, Codable, CaseIterable {
        case active, paused, achieved, abandoned, archived
    }

    enum PauseReason: String, Codable, CaseIterable, Identifiable {
        case illness, pain, travel, life, other

        var id: String { rawValue }

        var label: String {
            switch self {
            case .illness: return "Illness"
            case .pain:    return "Pain"
            case .travel:  return "Travel"
            case .life:    return "Life got busy"
            case .other:   return "Something else"
            }
        }
    }

    struct PauseInterval: Codable, Equatable {
        let startedAt: Date
        var endedAt: Date?
        let reason: PauseReason

        func intersects(_ interval: DateInterval) -> Bool {
            let end = endedAt ?? .distantFuture
            return startedAt < interval.end && end >= interval.start
        }
    }

    struct Closure: Codable, Equatable {
        enum Kind: String, Codable { case achieved, setAside, replaced }
        let kind: Kind
        let date: Date
        let reason: String?
    }

    struct RiskAcknowledgement: Codable, Equatable {

        let verdict: String

        let reason: String
        let date: Date
    }

    struct Event: Codable, Equatable {
        let date: Date
        let what: String
    }

    let id: UUID
    var kind: Kind

    var title: String

    var baseline: Double?

    var target: Double?
    var targetDate: Date?
    var status: Status

    var motivation: String

    var motivationTags: [MotivationTag]

    var shareMotivation: Bool
    var acknowledgedRisk: RiskAcknowledgement?
    let createdAt: Date
    var history: [Event]
    var pauseIntervals: [PauseInterval]
    var closure: Closure?

    var milestones: [Milestone]

    struct Milestone: Codable, Equatable, Identifiable {
        var id: UUID = UUID()
        var value: Double
        var expectedDate: Date
        var achievedAt: Date?

        var isCustom: Bool = false
    }

    init(id: UUID = UUID(),
         kind: Kind = .custom,
         title: String = "",
         baseline: Double? = nil,
         target: Double? = nil,
         targetDate: Date? = nil,
         status: Status = .active,
         motivation: String = "",
         motivationTags: [MotivationTag] = [],
         shareMotivation: Bool = false,
         acknowledgedRisk: RiskAcknowledgement? = nil,
         createdAt: Date = Date(),
         history: [Event] = [],
         pauseIntervals: [PauseInterval] = [],
         closure: Closure? = nil,
         milestones: [Milestone] = []) {
        self.id = id
        self.kind = kind
        self.title = title
        self.baseline = baseline
        self.target = target
        self.targetDate = targetDate
        self.status = status
        self.motivation = motivation
        self.motivationTags = motivationTags
        self.shareMotivation = shareMotivation
        self.acknowledgedRisk = acknowledgedRisk
        self.createdAt = createdAt
        self.history = history
        self.pauseIntervals = pauseIntervals
        self.closure = closure
        self.milestones = milestones
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, baseline, target, targetDate, status
        case motivation, motivationTags, shareMotivation, acknowledgedRisk, createdAt, history
        case pauseIntervals, closure, milestones
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .custom
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        baseline = try c.decodeIfPresent(Double.self, forKey: .baseline)
        target = try c.decodeIfPresent(Double.self, forKey: .target)
        targetDate = try c.decodeIfPresent(Date.self, forKey: .targetDate)
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .active
        motivation = try c.decodeIfPresent(String.self, forKey: .motivation) ?? ""
        motivationTags = try c.decodeIfPresent([MotivationTag].self, forKey: .motivationTags) ?? []
        shareMotivation = try c.decodeIfPresent(Bool.self, forKey: .shareMotivation) ?? false
        acknowledgedRisk = try c.decodeIfPresent(RiskAcknowledgement.self, forKey: .acknowledgedRisk)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        history = try c.decodeIfPresent([Event].self, forKey: .history) ?? []
        pauseIntervals = try c.decodeIfPresent([PauseInterval].self, forKey: .pauseIntervals) ?? []
        closure = try c.decodeIfPresent(Closure.self, forKey: .closure)

        milestones = try c.decodeIfPresent([Milestone].self, forKey: .milestones) ?? []
    }

    func weeksRemaining(from now: Date = Date()) -> Double? {
        guard let targetDate else { return nil }
        return targetDate.timeIntervalSince(now) / (7 * 24 * 3600)
    }

    func remainingChange() -> Double? {
        guard let baseline, let target else { return nil }
        return target - baseline
    }

    func phase(from now: Date = Date()) -> String? {
        guard kind == .run || kind == .strength, let weeks = weeksRemaining(from: now), weeks > 0
        else { return nil }
        switch weeks {
        case ..<2:  return "taper"
        case ..<4:  return "peak"
        case ..<12: return "build"
        default:    return "base"
        }
    }
}

@MainActor
final class CoachGoalStore: ObservableObject {

    static let shared = CoachGoalStore()

    static let maxActiveGoals = 5

    @Published var goals: [CoachGoal] = [] { didSet { save() } }

    private let d: UserDefaults
    private static let goalsKey = "ai.goals"

    private static let legacySingularGoalKey = "ai.goal"

    static let legacyGoalKey = "ai.trainingGoal"

    init(defaults: UserDefaults = .standard) {
        self.d = defaults
        if let data = defaults.data(forKey: Self.goalsKey),
           let decoded = try? JSONDecoder().decode([CoachGoal].self, from: data) {
            self.goals = decoded
        } else if let seeded = Self.migrateSingular(defaults: defaults) {
            self.goals = [seeded]
        } else if let legacy = Self.migrateLegacy(defaults: defaults) {
            self.goals = [legacy]
        } else {
            self.goals = []
        }
    }

    private static func migrateSingular(defaults: UserDefaults) -> CoachGoal? {
        guard let data = defaults.data(forKey: legacySingularGoalKey),
              let decoded = try? JSONDecoder().decode(CoachGoal.self, from: data) else { return nil }
        return decoded
    }

    private static func migrateLegacy(defaults: UserDefaults) -> CoachGoal? {
        let legacy = (defaults.string(forKey: legacyGoalKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !legacy.isEmpty else { return nil }
        return CoachGoal(kind: .custom, title: legacy,
                         history: [.init(date: Date(), what: "Carried over from your previous goal note")])
    }

    var activeGoals: [CoachGoal] { goals.filter { $0.status == .active || $0.status == .paused } }

    func goal(id: UUID) -> CoachGoal? { goals.first(where: { $0.id == id }) }

    func activeGoal(for kind: CoachGoal.Kind) -> CoachGoal? {
        activeGoals.first(where: { $0.kind == kind })
    }

    enum GoalLimitError: Equatable {

        case kindAlreadyActive(existingId: UUID)

        case tooManyActive
    }

    func canAdd(kind: CoachGoal.Kind, replacing: UUID? = nil) -> GoalLimitError? {
        let others = activeGoals.filter { $0.id != replacing }
        if let existing = others.first(where: { $0.kind == kind }) {
            return .kindAlreadyActive(existingId: existing.id)
        }
        if others.count >= Self.maxActiveGoals { return .tooManyActive }
        return nil
    }

    func note(_ id: UUID, _ what: String) {
        guard let idx = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[idx].history.append(.init(date: Date(), what: what))
        if goals[idx].history.count > 20 { goals[idx].history.removeFirst(goals[idx].history.count - 20) }
    }

    func markAchieved(_ id: UUID, on date: Date = Date()) {
        guard let idx = goals.firstIndex(where: { $0.id == id }),
              goals[idx].status == .active || goals[idx].status == .paused else { return }
        closeOpenPause(at: idx, on: date)
        goals[idx].status = .achieved
        goals[idx].closure = .init(kind: .achieved, date: date, reason: nil)
        goals[idx].history.append(.init(date: date, what: "Goal achieved"))
    }

    func setAside(_ id: UUID, reason: String, on date: Date = Date()) {
        guard let idx = goals.firstIndex(where: { $0.id == id }),
              goals[idx].status == .active || goals[idx].status == .paused else { return }
        closeOpenPause(at: idx, on: date)
        goals[idx].status = .abandoned
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        goals[idx].closure = .init(kind: .setAside, date: date, reason: why.isEmpty ? nil : why)
        goals[idx].history.append(.init(date: date, what: why.isEmpty ? "Goal set aside" : "Goal set aside — \(why)"))
    }

    func pause(_ id: UUID, reason: CoachGoal.PauseReason, on date: Date = Date()) {
        guard let idx = goals.firstIndex(where: { $0.id == id }), goals[idx].status == .active else { return }
        goals[idx].status = .paused
        goals[idx].pauseIntervals.append(.init(startedAt: date, endedAt: nil, reason: reason))
        goals[idx].history.append(.init(date: date, what: "Goal paused — \(reason.label)"))
        trimHistory(at: idx)
    }

    func resume(_ id: UUID, on date: Date = Date()) {
        guard let idx = goals.firstIndex(where: { $0.id == id }), goals[idx].status == .paused else { return }
        closeOpenPause(at: idx, on: date)
        goals[idx].status = .active
        goals[idx].history.append(.init(date: date, what: "Goal resumed"))
        trimHistory(at: idx)
    }

    func remove(_ id: UUID) {
        goals.removeAll { $0.id == id }

        CoachGoalNudgeStamps.clear(goalId: id, defaults: d)
    }

    func commit(_ draft: CoachGoal, editingId: UUID? = nil, replacing: UUID? = nil,
                acknowledgedRisk: CoachGoal.RiskAcknowledgement? = nil, clearStaleAck: Bool = false) {
        if let replacing, let idx = goals.firstIndex(where: { $0.id == replacing }) {
            let replacedAt = Date()
            closeOpenPause(at: idx, on: replacedAt)
            goals[idx].status = .abandoned
            goals[idx].closure = .init(kind: .replaced, date: replacedAt, reason: nil)
            goals[idx].history.append(.init(date: replacedAt, what: "Replaced by a new goal"))
        }

        var g = draft
        g.status = .active
        if let editingId, let existing = goal(id: editingId) {
            g = CoachGoal(id: existing.id, kind: g.kind, title: g.title,
                          baseline: g.baseline, target: g.target, targetDate: g.targetDate,
                          status: .active, motivation: g.motivation,
                          motivationTags: g.motivationTags,
                          shareMotivation: g.shareMotivation,
                          acknowledgedRisk: existing.acknowledgedRisk,
                          createdAt: existing.createdAt, history: existing.history,
                          pauseIntervals: existing.pauseIntervals, closure: existing.closure,

                          milestones: existing.milestones)
        }
        if let ack = acknowledgedRisk {
            g.acknowledgedRisk = ack
        } else if clearStaleAck {
            g.acknowledgedRisk = nil
        }
        g.history.append(.init(date: Date(), what: editingId == nil ? "Goal set" : "Goal updated"))
        if g.history.count > 20 { g.history.removeFirst(g.history.count - 20) }

        if let editingId, let idx = goals.firstIndex(where: { $0.id == editingId }) {
            goals[idx] = g
        } else {
            goals.insert(g, at: 0)
        }
    }

    func ensureMilestones(now: Date = Date()) {
        for index in goals.indices {
            let goal = goals[index]
            guard goal.status == .active || goal.status == .paused,
                  let baseline = goal.baseline, let target = goal.target,
                  let targetDate = goal.targetDate else { continue }

            let suggested = GoalMilestones.suggest(baseline: baseline, target: target,
                                                   createdAt: goal.createdAt, targetDate: targetDate)
            guard !suggested.isEmpty else { continue }

            func key(_ value: Double) -> Double { (value * 1000).rounded() }
            var byValue: [Double: CoachGoal.Milestone] = [:]
            for milestone in goal.milestones { byValue[key(milestone.value)] = milestone }

            var merged: [CoachGoal.Milestone] = suggested.map { suggestion in
                guard var existing = byValue[key(suggestion.value)] else {
                    return CoachGoal.Milestone(value: suggestion.value,
                                               expectedDate: suggestion.expectedDate)
                }

                if !existing.isCustom { existing.expectedDate = suggestion.expectedDate }
                return existing
            }

            let suggestedValues = Set(suggested.map { key($0.value) })
            merged += goal.milestones.filter {
                ($0.isCustom || $0.achievedAt != nil) && !suggestedValues.contains(key($0.value))
            }
            merged.sort { lhs, rhs in baseline < target ? lhs.value < rhs.value : lhs.value > rhs.value }
            if merged != goal.milestones { goals[index].milestones = merged }
        }
    }

    func updateMilestone(goalId: UUID, milestoneId: UUID, value: Double, expectedDate: Date) {
        guard let g = goals.firstIndex(where: { $0.id == goalId }),
              let m = goals[g].milestones.firstIndex(where: { $0.id == milestoneId }),
              goals[g].milestones[m].achievedAt == nil,
              value.isFinite else { return }
        goals[g].milestones[m].value = value
        goals[g].milestones[m].expectedDate = expectedDate
        goals[g].milestones[m].isCustom = true
        let ascending = (goals[g].target ?? 0) > (goals[g].baseline ?? 0)
        goals[g].milestones.sort { ascending ? $0.value < $1.value : $0.value > $1.value }
    }

    func removeMilestone(goalId: UUID, milestoneId: UUID) {
        guard let g = goals.firstIndex(where: { $0.id == goalId }) else { return }
        goals[g].milestones.removeAll { $0.id == milestoneId && $0.achievedAt == nil }
    }

    func resetMilestones(goalId: UUID, now: Date = Date()) {
        guard let g = goals.firstIndex(where: { $0.id == goalId }) else { return }
        goals[g].milestones = goals[g].milestones.filter { $0.achievedAt != nil }
        ensureMilestones(now: now)
    }

    func markMilestonesReached(goalId: UUID, current: Double, on date: Date = Date()) {
        guard let index = goals.firstIndex(where: { $0.id == goalId }),

              goals[index].status == .active || goals[index].status == .paused,
              let baseline = goals[index].baseline, let target = goals[index].target,
              baseline != target else { return }
        let ascending = target > baseline
        for m in goals[index].milestones.indices where goals[index].milestones[m].achievedAt == nil {
            let value = goals[index].milestones[m].value
            let reached = ascending ? current >= value : current <= value
            if reached { goals[index].milestones[m].achievedAt = date }
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(goals) else { return }
        d.setIfChanged(data, forKey: Self.goalsKey)
    }

    private func closeOpenPause(at index: Int, on date: Date) {
        guard let pauseIndex = goals[index].pauseIntervals.lastIndex(where: { $0.endedAt == nil }) else { return }
        goals[index].pauseIntervals[pauseIndex].endedAt = date
    }

    private func trimHistory(at index: Int) {
        if goals[index].history.count > 20 {
            goals[index].history.removeFirst(goals[index].history.count - 20)
        }
    }
}
