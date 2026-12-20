import Foundation

@MainActor
enum CoachNotifier {

    static func postProactiveSignal(_ signal: ProactiveSignal, level: ProactiveLevel,
                                     store: UpdateStore = .shared, now: Date = Date()) {
        guard level != .off else { return }
        guard level == .normal || signal.important else { return }

        let deepLink = signal.goalId.map { "proactive:\(signal.category.rawValue):\($0.uuidString)" }
            ?? "proactive:\(signal.category.rawValue)"
        let today = Repository.logicalDayKey(now)
        let alreadyPostedToday = store.items.contains {
            $0.deepLink == deepLink && Repository.logicalDayKey($0.date) == today
        }
        guard !alreadyPostedToday else { return }

        let mapped = mapping(for: signal, now: now)
        store.post(UpdateItem(

            kind: .reading,
            title: mapped.title,
            message: signal.seed,
            date: now,
            deepLink: deepLink,
            category: mapped.category,
            priority: mapped.priority,
            expiresAt: mapped.expiresAt,
            actionRequired: false,
            showOnToday: false
        ))
    }

    static func postPlanProposal(_ proposal: PlanProposal, store: UpdateStore = .shared) {
        if let existing = store.items.first(where: {
            $0.category == .actionable && $0.planProposalId == proposal.id
        }) {
            store.refresh(existing.id, message: proposal.summary())
            return
        }
        store.post(UpdateItem(
            kind: .dismissedCard,
            title: String(localized: "Suggested session"),
            message: proposal.summary(),
            category: .actionable,
            priority: .normal,
            actionRequired: true,
            planProposalId: proposal.id,
            showOnToday: true
        ))
    }

    static func retireSessionSuggestions(store: UpdateStore = .shared, defaults: UserDefaults = .standard) {
        let key = "coach.sessionSuggestionsRetired"
        guard !defaults.bool(forKey: key) else { return }
        for item in store.items where item.category == .actionable && item.planProposalId != nil {
            store.remove(item.id)
        }
        defaults.set(true, forKey: key)
    }

    static func syncPlanReconciliation(_ resolutions: [PlanReconciliationResolution],
                                       proposals: [PlanProposal],
                                       store suppliedStore: UpdateStore? = nil,
                                       now: Date = Date()) {
        let store = suppliedStore ?? UpdateStore.shared
        let prefix = "plan-reconciliation:"
        let liveKeys = Set(resolutions.map { prefix + $0.proposalId.uuidString })

        for item in store.items where item.alertKey?.hasPrefix(prefix) == true
            && !liveKeys.contains(item.alertKey ?? "") {
            store.remove(item.id)
        }

        let byId = Dictionary(uniqueKeysWithValues: proposals.map { ($0.id, $0) })
        for resolution in resolutions {
            let key = prefix + resolution.proposalId.uuidString
            guard !store.items.contains(where: { $0.alertKey == key }),
                  let proposal = byId[resolution.proposalId] else { continue }
            let message: String
            switch resolution.kind {
            case .candidates:
                message = String(localized: "We found a possible workout for \(proposal.sport). Please confirm the link.")
            case .overdue:
                message = String(localized: "\(proposal.sport) is still open. Tell NOOP whether it happened, moved, or did not happen.")
            }
            store.post(UpdateItem(
                kind: .strapAlert,
                title: String(localized: "Plan needs your check"),
                message: message,
                date: now,
                category: .statusReminder,
                priority: .normal,
                expiresAt: now.addingTimeInterval(14 * 24 * 3600),
                alertKey: key,
                planProposalId: proposal.id,
                showOnToday: true
            ))
        }
    }

    static func postAutomaticCompletion(proposal: PlanProposal, workout: PlanWorkoutReference,
                                        store suppliedStore: UpdateStore? = nil,
                                        now: Date = Date()) {
        let store = suppliedStore ?? UpdateStore.shared
        let deepLink = "plan-completed:\(proposal.id.uuidString)"
        guard !store.items.contains(where: { $0.deepLink == deepLink }) else { return }
        store.post(UpdateItem(
            kind: .reading,
            title: String(localized: "Plan updated"),
            message: String(localized: "Matched \(workout.sport) to \(proposal.sport)."),
            date: now,
            deepLink: deepLink,
            category: .informative,
            priority: .low,
            expiresAt: now.addingTimeInterval(3 * 24 * 3600)
        ))
    }

    static func syncGoalMonitoring(_ snapshots: [GoalTrackingSnapshot],
                                   store suppliedStore: UpdateStore? = nil,
                                   now: Date = Date()) {
        let store = suppliedStore ?? UpdateStore.shared
        let prefix = "goal-monitoring:"
        let live = snapshots.filter {
            $0.goal.status == .active && ($0.health == .decisionNeeded || $0.health == .atRisk)
        }
        let liveKeys = Set(live.map { prefix + $0.id.uuidString + ":" + String($0.health.rawValue) })

        for item in store.items where item.alertKey?.hasPrefix(prefix) == true
            && !liveKeys.contains(item.alertKey ?? "") {
            store.remove(item.id)
        }
        for snapshot in live {
            let key = prefix + snapshot.id.uuidString + ":" + String(snapshot.health.rawValue)
            guard !store.items.contains(where: { $0.alertKey == key }) else { continue }
            store.post(UpdateItem(
                kind: .strapAlert,
                title: snapshot.health == .decisionNeeded
                    ? String(localized: "Goal needs a decision")
                    : String(localized: "Goal needs a review"),
                message: snapshot.reason,
                date: now,
                category: .statusReminder,
                priority: snapshot.health == .decisionNeeded ? .high : .normal,
                expiresAt: now.addingTimeInterval(14 * 24 * 3600),
                alertKey: key,
                showOnToday: true
            ))
        }
    }

    private struct Mapped {
        let category: UpdateItem.Category
        let priority: UpdateItem.Priority
        let expiresAt: Date?
        let title: String
    }

    private static func mapping(for signal: ProactiveSignal, now: Date) -> Mapped {
        func days(_ n: Int) -> Date { now.addingTimeInterval(Double(n) * 24 * 3600) }
        switch signal.category {
        case .milestone:
            return Mapped(category: .informative,
                          priority: signal.important ? .high : .normal,
                          expiresAt: days(7),
                          title: String(localized: "Nice work"))
        case .setback:
            return Mapped(category: .informative, priority: .high, expiresAt: days(3),
                          title: String(localized: "A quick nudge"))
        case .bodyConcern:
            return Mapped(category: .informative, priority: .high, expiresAt: days(2),
                          title: String(localized: "Worth a look"))
        case .bodyPositive:
            return Mapped(category: .informative, priority: .normal, expiresAt: days(5),
                          title: String(localized: "Nice trend"))
        case .goalDeadline:
            let goalExpiry = signal.goalId.flatMap { CoachGoalStore.shared.goal(id: $0)?.targetDate }
            return Mapped(category: .statusReminder,
                          priority: signal.important ? .high : .normal,
                          expiresAt: goalExpiry ?? days(14),
                          title: String(localized: "Goal deadline"))
        }
    }
}
