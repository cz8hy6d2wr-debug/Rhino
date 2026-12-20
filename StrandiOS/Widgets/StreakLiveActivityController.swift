#if os(iOS)
import ActivityKit
import Foundation
import StrandFitness
import UIKit

@MainActor
final class StreakLiveActivityController {
    static let shared = StreakLiveActivityController()

    static let opensAtHour = 18

    private static let keptShownFor: TimeInterval = 60 * 30

    private var activity: Activity<StreakActivityAttributes>?
    private let authInfo = ActivityAuthorizationInfo()
    private var isStarting = false

    private init() {}

    func update(streak: ActivityStreak.Reading?, enabled: Bool, now: Date = Date(), calendar: Calendar = .current) {
        #if DEBUG

        if CommandLine.arguments.contains("--streak-countdown") { return }
        #endif
        adoptExisting()
        let today = calendar.startOfDay(for: now)
        let deadline = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)

        if let activity, activity.content.state.deadline <= now {
            end(activity, final: nil)
            return
        }
        let hub = AuraBannerFocus.shared
        guard enabled, let streak, streak.current > 0 else {
            hub.setStreak(nil)
            if let activity { end(activity, final: nil) }
            return
        }

        if hub.carries {
            if let activity { end(activity, final: nil) }
            if streak.atRisk {
                hub.setStreak(calendar.component(.hour, from: now) >= Self.opensAtHour
                              ? Self.atRisk(days: streak.current, deadline: deadline) : nil)
            } else if hub.streak?.phase == .atRisk, streak.todayCover == .trained {
                hub.setStreak(Self.kept(days: streak.current, deadline: deadline),
                              until: now.addingTimeInterval(Self.keptShownFor))
            } else if hub.streak?.phase != .kept {
                hub.setStreak(nil)
            }
            return
        }
        hub.setStreak(nil)

        if streak.atRisk {
            let state = Self.atRisk(days: streak.current, deadline: deadline)
            if let activity {
                if activity.content.state != state { push(activity, state, staleAt: deadline) }
                return
            }
            guard UIApplication.shared.applicationState == .active,
                  calendar.component(.hour, from: now) >= Self.opensAtHour,
                  authInfo.areActivitiesEnabled else { return }
            request(state, staleAt: deadline)
        } else if let activity, activity.content.state.phase == .atRisk, streak.todayCover == .trained {
            end(activity, final: Self.kept(days: streak.current, deadline: deadline), dismissAt: now.addingTimeInterval(Self.keptShownFor))
        } else if let activity, activity.content.state.phase == .atRisk {

            end(activity, final: nil)
        }
    }

    #if DEBUG

    func previewIfRequested(now: Date = Date()) {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--streak-countdown"), args.indices.contains(flag + 1) else { return }
        adoptExisting()
        let deadline = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        let state = args[flag + 1] == "kept" ? Self.kept(days: 13, deadline: deadline) : Self.atRisk(days: 12, deadline: deadline)
        if let activity { push(activity, state, staleAt: deadline) } else { request(state, staleAt: deadline) }
    }
    #endif

    static func atRisk(days: Int, deadline: Date) -> StreakActivityAttributes.ContentState {
        .init(phase: .atRisk, days: days, deadline: deadline,
              title: "Keep your \(days)-day streak",
              detail: "No session yet today. A 15-minute walk keeps it.")
    }

    static func kept(days: Int, deadline: Date) -> StreakActivityAttributes.ContentState {
        .init(phase: .kept, days: days, deadline: deadline,
              title: "Streak kept",
              detail: "Day \(days). See you tomorrow.")
    }

    private func adoptExisting() {
        guard activity == nil else { return }
        activity = Activity<StreakActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    private func request(_ state: StreakActivityAttributes.ContentState, staleAt: Date) {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            activity = try Activity.request(attributes: StreakActivityAttributes(),
                                            content: ActivityContent(state: state, staleDate: staleAt),
                                            pushType: nil)
        } catch {
            activity = nil
        }
    }

    private func push(_ activity: Activity<StreakActivityAttributes>, _ state: StreakActivityAttributes.ContentState,
                      staleAt: Date) {
        Task { await activity.update(ActivityContent(state: state, staleDate: staleAt)) }
    }

    private func end(_ activity: Activity<StreakActivityAttributes>, final state: StreakActivityAttributes.ContentState?,
                     dismissAt: Date? = nil) {
        self.activity = nil
        Task {
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            await activity.end(content, dismissalPolicy: dismissAt.map { .after($0) } ?? .immediate)
        }
    }
}
#endif
