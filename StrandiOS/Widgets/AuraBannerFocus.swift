#if os(iOS)
import Foundation
import Combine
import ActivityKit

@MainActor
final class AuraBannerFocus {
    static let shared = AuraBannerFocus()

    let changed = PassthroughSubject<Void, Never>()

    private(set) var timer: NOOPActivityAttributes.Countdown?
    private(set) var timerUntil: Date?
    private(set) var sync: SyncActivityAttributes.ContentState?
    private(set) var syncUntil: Date?
    private(set) var water: WaterActivityAttributes.ContentState?
    private(set) var waterUntil: Date?
    private(set) var streak: StreakActivityAttributes.ContentState?
    private(set) var streakUntil: Date?
    private(set) var fast: FastActivityAttributes.ContentState?

    private init() {}

    var carries: Bool { LiveActivityController.current?.isCarrying == true }

    func setTimer(_ state: NOOPActivityAttributes.Countdown?, until: Date? = nil) {
        guard timer != state || timerUntil != until else { return }
        timer = state; timerUntil = until; changed.send()
    }

    func setSync(_ state: SyncActivityAttributes.ContentState?, until: Date? = nil) {
        guard sync != state || syncUntil != until else { return }
        sync = state; syncUntil = until; changed.send()
    }

    func setWater(_ state: WaterActivityAttributes.ContentState?, until: Date? = nil) {
        guard water != state || waterUntil != until else { return }
        water = state; waterUntil = until; changed.send()
    }

    func setStreak(_ state: StreakActivityAttributes.ContentState?, until: Date? = nil) {
        guard streak != state || streakUntil != until else { return }
        streak = state; streakUntil = until; changed.send()
    }

    func setFast(_ state: FastActivityAttributes.ContentState?) {
        guard fast != state else { return }
        fast = state; changed.send()
    }

    func absorbStandalone() {
        for act in Activity<WaterActivityAttributes>.activities {
            if act.activityState == .active || act.activityState == .stale { setWater(act.content.state) }
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
        for act in Activity<StreakActivityAttributes>.activities {
            if act.activityState == .active || act.activityState == .stale { setStreak(act.content.state) }
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
        for act in Activity<FastActivityAttributes>.activities {
            if act.activityState == .active || act.activityState == .stale { setFast(act.content.state) }
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
        for act in Activity<SyncActivityAttributes>.activities {
            let state = act.content.state
            if act.activityState == .active, state.phase == .connecting || state.phase == .syncing { setSync(state) }
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func focus(now: Date = Date()) -> NOOPActivityAttributes.Focus? {
        Self.pick(timer: timer, timerUntil: timerUntil, sync: sync, syncUntil: syncUntil, water: water, waterUntil: waterUntil,
                  streak: streak, streakUntil: streakUntil, fast: fast, now: now)
    }

    nonisolated static func pick(timer: NOOPActivityAttributes.Countdown? = nil, timerUntil: Date? = nil,
                                 sync: SyncActivityAttributes.ContentState?, syncUntil: Date?,
                                 water: WaterActivityAttributes.ContentState?, waterUntil: Date?,
                                 streak: StreakActivityAttributes.ContentState?, streakUntil: Date?,
                                 fast: FastActivityAttributes.ContentState? = nil,
                                 now: Date) -> NOOPActivityAttributes.Focus? {
        func open(_ until: Date?) -> Bool { until.map { now < $0 } ?? true }
        if let timer, open(timerUntil) { return .init(timer: timer) }
        if let sync, open(syncUntil) { return .init(sync: sync) }
        if let water {
            let shows = water.goalMet ? waterUntil.map { now < $0 } ?? false : water.behindAt <= now
            if shows { return .init(water: water) }
        }
        if let streak, streak.deadline > now, open(streakUntil) { return .init(streak: streak) }

        if let fast { return .init(fast: fast) }
        return nil
    }
}
#endif
