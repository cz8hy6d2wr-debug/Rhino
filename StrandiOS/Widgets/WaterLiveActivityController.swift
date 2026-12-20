#if os(iOS)
import ActivityKit
import Foundation
import StrandAnalytics
import UIKit

@MainActor
final class WaterLiveActivityController {
    static let shared = WaterLiveActivityController()

    private static let startsKey = "notices.waterActivity.starts"
    private static let maxStartsPerDay = 2

    private static let metShownFor: TimeInterval = 60 * 30

    private var activity: Activity<WaterActivityAttributes>?
    private let authInfo = ActivityAuthorizationInfo()

    private init() {}

    func update(day: HydrationDay?, enabled: Bool, now: Date = Date()) {
        adoptExisting()
        let hub = AuraBannerFocus.shared
        guard enabled, let day else {
            hub.setWater(nil)
            if let activity { end(activity, final: nil) }
            return
        }
        let hour = HydrationDay.hour(now)

        guard hour < day.window.end else {
            hub.setWater(nil)
            if let activity { end(activity, final: nil) }
            return
        }
        let state = Self.state(day: day, now: now)

        if hub.carries {
            if let activity { end(activity, final: nil) }
            let metUntil = hub.water?.goalMet == true ? hub.waterUntil : now.addingTimeInterval(Self.metShownFor)
            hub.setWater(state, until: state.goalMet ? metUntil : nil)
            return
        }
        hub.setWater(nil)
        if state.goalMet {
            if let activity { end(activity, final: state, dismissAt: now.addingTimeInterval(Self.metShownFor)) }
            return
        }
        if let activity {
            Task { await activity.update(ActivityContent(state: state, staleDate: Self.staleDate(state, now: now))) }
            return
        }
        guard hour >= day.window.start, UIApplication.shared.applicationState == .active,
              authInfo.areActivitiesEnabled, startsToday(now) < Self.maxStartsPerDay else { return }
        do {
            activity = try Activity.request(attributes: WaterActivityAttributes(),
                                            content: ActivityContent(state: state, staleDate: Self.staleDate(state, now: now)),
                                            pushType: nil)
            countStart(now)
        } catch {
            #if DEBUG
            NSLog("WaterActivity: request failed: \(error)")
            #endif
            activity = nil
        }
    }

    static func state(day: HydrationDay, now: Date) -> WaterActivityAttributes.ContentState {
        let start = NoopCycleDay.dayStart(for: now)
        let first = HydrationEngine.reminderHours(totalML: day.totalMl, needML: day.need.totalML,
                                                  hour: HydrationDay.hour(now), window: day.window,
                                                  shape: day.shape, glassML: Double(day.glassMl)).first
        let behind = max(0, day.status(at: now).deficitML)
        return .init(drankMl: Int(day.totalMl.rounded()), goalMl: day.need.totalML, glassMl: day.glassMl,
                     behindAt: start.addingTimeInterval((first ?? day.window.end) * 3600),
                     behindMl: Int((behind / 10).rounded()) * 10)
    }

    private static func staleDate(_ state: WaterActivityAttributes.ContentState, now: Date) -> Date? {
        state.behindAt > now ? state.behindAt : nil
    }

    private func adoptExisting() {
        guard activity == nil else { return }
        activity = Activity<WaterActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    private func end(_ activity: Activity<WaterActivityAttributes>, final state: WaterActivityAttributes.ContentState?,
                     dismissAt: Date? = nil) {
        self.activity = nil
        Task {
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            await activity.end(content, dismissalPolicy: dismissAt.map { .after($0) } ?? .immediate)
        }
    }

    private func startsToday(_ now: Date) -> Int {
        let starts = UserDefaults.standard.array(forKey: Self.startsKey) as? [Date] ?? []
        return starts.filter { Calendar.current.isDate($0, inSameDayAs: now) }.count
    }

    private func countStart(_ now: Date) {
        let starts = (UserDefaults.standard.array(forKey: Self.startsKey) as? [Date] ?? [])
            .filter { Calendar.current.isDate($0, inSameDayAs: now) }
        UserDefaults.standard.set(starts + [now], forKey: Self.startsKey)
    }
}
#endif
