#if os(iOS)
import Foundation
import ActivityKit
import UIKit

@MainActor
final class LiftLiveActivityController {
    private var activity: Activity<LiftActivityAttributes>?

    var isShowing: Bool { activity != nil }

    private let log: (String) -> Void

    private var waitingForForeground = false
    private var lastPush: Date = .distantPast
    private var lastSignature: String?

    private var lastState: LiftActivityAttributes.ContentState?

    private let authInfo = ActivityAuthorizationInfo()

    private var isStarting = false

    private static let staleAfter: TimeInterval = 15 * 60

    static let silentAlertSound = "lift-step-silence.caf"

    enum LightUp {
        case askedIOS, appOnScreen, noBanner

        var logLine: String {
            switch self {
            case .askedIOS:    return "Lift Log: strap step sent to the Lock Screen with a light-up alert"
            case .appOnScreen: return "Lift Log: strap step not lighting the Lock Screen — NOOP is open on screen"
            case .noBanner:    return "Lift Log: strap step not lighting the Lock Screen — no Lift Log banner is running"
            }
        }
    }

    init(log: @escaping (String) -> Void = { _ in }) {
        self.log = log
    }

    @discardableResult
    func update(state: LiftActivityAttributes.ContentState?, alert: Bool = false) -> LightUp? {
        guard authInfo.areActivitiesEnabled else { return alert ? .noBanner : nil }

        if let current = activity, !Self.isShowing(current) { activity = nil }

        let adopted = activity == nil
            ? Activity<LiftActivityAttributes>.activities.first(where: Self.isShowing) : nil
        if let adopted { activity = adopted }

        guard UnitPrefs.liftLiveActivityEnabled(), let state else {
            if activity != nil { Task { await end() } }
            return alert ? .noBanner : nil
        }
        if adopted != nil {
            log("Lift Log: Lock Screen banner picked up again after NOOP restarted")
            waitingForForeground = false
        }

        let signature = [
            state.isPaused ? "paused" : state.isResting ? "rest" : "work",
            state.isReady ? "ready" : "",
            state.exercise, state.status,
            state.detail ?? "", state.progress, state.next,
            "\(state.stageStartedAt.timeIntervalSince1970)",
            "\(state.restEndsAt?.timeIntervalSince1970 ?? 0)",
            "\(state.heldClockSeconds ?? -1)",
        ].joined(separator: "|")

        let contentChanged = signature != lastSignature
        let heartRateDue = LiftBannerPushPolicy.heartRateDue(
            shown: lastState?.bpm, latest: state.bpm, sinceLastPush: Date().timeIntervalSince(lastPush))
        let content = ActivityContent(state: state,
                                      staleDate: Date().addingTimeInterval(Self.staleAfter))

        if let activity {
            let appOnScreen = UIApplication.shared.applicationState == .active
            let lightsScreen = alert && !appOnScreen
            guard contentChanged || heartRateDue || lightsScreen else { return alert ? .appOnScreen : nil }
            lastSignature = signature
            lastState = state
            lastPush = Date()
            if lightsScreen {
                let stepAlert = AlertConfiguration(
                    title: LocalizedStringResource(stringLiteral: state.exercise),
                    body: LocalizedStringResource(stringLiteral: state.detail.map { "\(state.status) — \($0)" }
                                                  ?? state.status),
                    sound: .named(Self.silentAlertSound))
                Task { await activity.update(content, alertConfiguration: stepAlert) }
            } else {
                Task { await activity.update(content) }
            }
            return alert ? (lightsScreen ? .askedIOS : .appOnScreen) : nil
        } else {

            guard UIApplication.shared.applicationState == .active else {
                if !waitingForForeground {
                    waitingForForeground = true
                    log("Lift Log: no Lock Screen banner — iOS starts one only while NOOP is open, so it "
                        + "comes back the next time NOOP is opened")
                }
                return alert ? .noBanner : nil
            }
            waitingForForeground = false

            guard !isStarting else { return alert ? .noBanner : nil }
            isStarting = true
            do {
                activity = try Activity.request(
                    attributes: LiftActivityAttributes(),
                    content: content,
                    pushType: nil)
                lastSignature = signature
                lastState = state
                lastPush = Date()
            } catch {
                activity = nil
            }
            isStarting = false

            return alert ? .noBanner : nil
        }
    }

    func updateHeartRate(_ bpm: Int?) {
        guard let activity, let state = lastState, state.bpm != bpm else { return }
        guard LiftBannerPushPolicy.heartRateDue(shown: state.bpm, latest: bpm,
                                                sinceLastPush: Date().timeIntervalSince(lastPush)) else { return }
        var next = state
        next.bpm = bpm
        lastState = next
        lastPush = Date()
        let content = ActivityContent(state: next, staleDate: Date().addingTimeInterval(Self.staleAfter))
        Task { await activity.update(content) }
    }

    func end() async {

        for act in Activity<LiftActivityAttributes>.activities {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
        lastSignature = nil
        lastState = nil
        waitingForForeground = false
    }

    private static func isShowing(_ activity: Activity<LiftActivityAttributes>) -> Bool {
        switch activity.activityState {
        case .ended, .dismissed: return false
        default: return true
        }
    }
}
#endif
