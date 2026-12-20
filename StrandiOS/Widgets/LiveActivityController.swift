#if os(iOS)
import Foundation
import ActivityKit
import Combine
import UIKit

@MainActor
final class LiveActivityController {
    private var activity: Activity<NOOPActivityAttributes>?

    private weak var model: AppModel?

    private var standsAside: () -> Bool = { false }
    private var cancellables: Set<AnyCancellable> = []
    private var lastPush: Date = .distantPast

    private var shownState: NOOPActivityAttributes.ContentState?

    private let authInfo = ActivityAuthorizationInfo()

    private var isStarting = false

    private var startedAt: Date?

    private var lastShownBPM: Int?
    private var lastShownAt: Date?

    private var recentBPM: [(at: Date, bpm: Int)] = []
    private static let startedKey = "liveActivity.hr.startedAt"

    private var isEnding = false

    private var refusalLogged = false

    private var removing: Set<String> = []

    static let staleAfter: TimeInterval = 30

    func follow(_ model: AppModel, standsAside: @escaping () -> Bool) {
        Self.current = self
        self.model = model
        self.standsAside = standsAside

        LiveHRBannerInputs.settled([model.live.$heartRate.map { _ in () }.eraseToAnyPublisher(),
                                    model.live.$connected.map { _ in () }.eraseToAnyPublisher(),
                                    model.live.$charging.map { _ in () }.eraseToAnyPublisher(),
                                    model.live.$batteryPct.map { _ in () }.eraseToAnyPublisher(),
                                    model.bpmUpdates.map { _ in () }.eraseToAnyPublisher(),
                                    FitbitLiveLink.shared.$streaming.map { _ in () }.eraseToAnyPublisher()])
            .sink { [weak self] in self?.refreshBanner() }
            .store(in: &cancellables)

        model.activeWorkoutPublisher
            .map { $0.map { [$0.sport, "\($0.start.timeIntervalSince1970)", "\($0.pausedAt?.timeIntervalSince1970 ?? 0)",
                             "\(String(describing: $0.goal))", "\($0.goalReached)"] } }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshBanner() }
            .store(in: &cancellables)

        model.gpsRecorder.$distanceM
            .removeDuplicates { Int($0 / 10) == Int($1 / 10) }
            .throttle(for: .seconds(Self.figuresEvery), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                guard self?.model?.activeWorkout != nil else { return }
                self?.refreshBanner()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .map { _ in UnitPrefs.liveActivityEnabled() }
            .prepend(UnitPrefs.liveActivityEnabled())
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.refreshBanner() }
            .store(in: &cancellables)

        AuraBannerFocus.shared.changed
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refreshBanner() }
            .store(in: &cancellables)
    }

    var isCarrying: Bool { activity != nil && !isEnding }

    private(set) static weak var current: LiveActivityController?

    enum ShortcutOutcome { case on, off, disabledInSettings, liftShowing, refused }

    func applyFromShortcut(_ action: LiveHeartRateAction) async -> ShortcutOutcome {
        let showing = Activity<NOOPActivityAttributes>.activities.contains(where: Self.isShowing)
        let turnOn: Bool
        switch action {
        case .on: turnOn = true
        case .off: turnOn = false
        case .toggle: turnOn = !showing
        }
        if turnOn, !authInfo.areActivitiesEnabled { return .disabledInSettings }
        UserDefaults.standard.set(turnOn, forKey: UnitPrefs.liveActivityKey)
        if !turnOn {
            refreshBanner()
            await waitForEnding()
            return .off
        }

        await waitForEnding()
        guard !standsAside() else { return .liftShowing }
        refreshBanner(appActive: true, requested: true)
        return activity == nil ? .refused : .on
    }

    private func waitForEnding() async {
        for _ in 0..<40 where isEnding {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func appBecameActive() {
        refreshBanner(appActive: true)
    }

    func pushNow() { refreshBanner() }

    private func refreshBanner(appActive: Bool? = nil, requested: Bool = false) {
        guard let model else { return }

        let fitbit = !model.live.connected && FitbitLiveLink.shared.streaming
        let connected = model.live.connected || fitbit
        let day = model.repo.cachedWidgetAnchor()
        update(bpm: connected ? (model.bpm ?? model.live.heartRate) : nil,
               recovery: day?.recovery.map { Int($0.rounded()) }, connected: connected, fitbit: fitbit, standsAside: standsAside(),
               appActive: appActive ?? (UIApplication.shared.applicationState == .active), requested: requested,
               effort: day?.strain.map { Int($0.rounded()) },
               workout: Self.workout(model.activeWorkout, meters: model.gpsRecorder.distanceM,
                                     secPerKm: model.gpsRecorder.paceSecPerKm,
                                     routed: model.gpsRecorder.isRecording || model.gpsRecorder.isPaused),
               focus: AuraBannerFocus.shared.focus())
    }

    static func workout(_ active: AppModel.ActiveWorkout?, meters: Double = 0, secPerKm: Double? = nil,
                        routed: Bool = false, now: Date = Date()) -> NOOPActivityAttributes.Workout? {
        guard let active else { return nil }
        let paused = active.isPaused ? Int(active.elapsed(at: now).rounded(.down)) : nil
        var w = NOOPActivityAttributes.Workout(sport: active.sport, symbol: NoopFitnessCardioLive.symbol(for: active.sport),
                                               clockStart: active.start.addingTimeInterval(active.pausedDuration),
                                               pausedElapsed: paused)
        switch active.goal {
        case .time(let s)?:
            w.goalSeconds = s
            w.goalLabel = "of \(NoopCardioGoalText.clock(s))"
        case .distance(let m)?:

            w.goalFraction = (min(1, meters / m) * 100).rounded(.down) / 100
            w.goalLabel = "\(NoopCardioGoalText.km(meters)) of \(NoopCardioGoalText.km(m)) km"
        case nil: break
        }
        if active.goal != nil { w.goalReached = active.goalReached }

        let kind = NOOPActivityAttributes.Workout.Kind.of(sport: active.sport, routed: routed)
        w.kind = kind
        if kind.usesRoute {
            w.meters = (max(0, meters) / 10).rounded(.down) * 10

            w.secPerKm = meters >= 50 ? secPerKm.flatMap { $0 > 0 && $0 < 3600 ? $0.rounded() : nil } : nil
        }
        w.avgBpm = active.avgHr > 0 ? active.avgHr : nil
        w.peakBpm = active.peakHr > 0 ? active.peakHr : nil
        w.strain = active.liveStrain > 0 ? (active.liveStrain * 10).rounded() / 10 : nil
        return w
    }

    static let figuresEvery: TimeInterval = 5

    static func untimed(_ s: NOOPActivityAttributes.ContentState) -> NOOPActivityAttributes.ContentState {
        var c = s
        c.sampledAt = nil
        c.lastSampledAt = nil
        return c
    }

    private func update(bpm: Int?, recovery: Int?, connected: Bool, fitbit: Bool = false, standsAside: Bool, appActive: Bool, requested: Bool = false,
                        effort: Int?, workout: NOOPActivityAttributes.Workout?,
                        focus: NOOPActivityAttributes.Focus? = nil) {
        guard authInfo.areActivitiesEnabled else { return }
        #if DEBUG

        if CommandLine.arguments.contains("--noop-live-hr-preview") { return }
        #endif

        if !isEnding, let activity, !Self.isShowing(activity) {
            self.activity = nil
            shownState = nil
            startedAt = nil
            log((Self.listed(activity) == .ended ? "ended by iOS" : "gone from the Lock Screen (dismissed)")
                + "; started again when NOOP is next on screen")
        }

        if activity == nil {
            let listed = Activity<NOOPActivityAttributes>.activities
            removeLeftovers(listed, beside: nil)
            if let adopted = listed.first(where: Self.isShowing) {
                activity = adopted
                startedAt = (UserDefaults.standard.dictionary(forKey: Self.startedKey)?[adopted.id] as? Double)
                    .map(Date.init(timeIntervalSince1970:))
                log("picked up the one already on the Lock Screen")
            }
        }

        let now = Date()
        let switchOn = UnitPrefs.liveActivityEnabled()
        let timing = focus?.timer != nil
        let age = startedAt.map { now.timeIntervalSince($0) }
        let step = LiveHRBannerLifecycle.step(

            switchOn: switchOn || workout != nil || timing, standsAside: standsAside,
            linkUp: connected || workout != nil || timing || requested,
            showing: activity != nil, age: age, appActive: appActive)

        if workout == nil, !timing, !connected, activity != nil,
           shownState?.workout != nil || shownState?.focus?.timer != nil, !isEnding {
            isEnding = true
            log("ended: its session or timer finished and no strap is connected")
            Task { await end() }
            return
        }
        switch step {
        case .nothing: return
        case .end:
            guard !isEnding else { return }
            isEnding = true
            log(switchOn ? "ended: the Lift Log banner takes its place" : "ended: its switch is off")
            Task { await end() }
            return
        case .start, .push, .renew: break
        }

        let shown = connected ? bpm : nil
        if let shown, shown > 0 { lastShownBPM = shown; lastShownAt = now }

        if let shown, shown > 0, now.timeIntervalSince(recentBPM.last?.at ?? .distantPast) >= 15 {
            recentBPM.append((now, shown))
        }
        recentBPM.removeAll { now.timeIntervalSince($0.at) > 300 }
        let state = NOOPActivityAttributes.ContentState(
            bpm: shown, recovery: recovery, bonded: connected, effort: effort,
            sampledAt: shown == nil ? nil : now, lastBPM: lastShownBPM, lastSampledAt: lastShownAt,
            zoneNumber: shown.flatMap { b in model.map { $0.profile.hrZoneSet.zoneNumber(forBPM: Double(b)) } },
            ceilingBPM: model?.liveActivityCeilingBPM,
            workout: workout,

            charging: connected && !fitbit && model?.live.charging == true ? true : nil,
            batteryPct: connected && !fitbit ? model?.live.batteryPct.map { Int($0.rounded()) } : nil,
            focus: focus,
            recent: shown == nil || recentBPM.count < 2 ? nil : recentBPM.map(\.bpm),
            source: fitbit && shown != nil ? "Fitbit" : nil)

        if step == .renew, activity != nil {

            if start(state, at: now) {
                log("renewed after \(age.map { "\(Int($0 / 60)) min" } ?? "an unknown time"), "
                    + "so iOS's eight-hour limit starts again")
                removeLeftovers(Activity<NOOPActivityAttributes>.activities, beside: activity)
                AuraBannerFocus.shared.absorbStandalone()
            }
        } else if let activity {

            let figuresDue = shownState?.workout != state.workout
                && now.timeIntervalSince(lastPush) >= Self.figuresEvery
            guard shownState?.workout?.edges != state.workout?.edges
                    || shownState?.focus != state.focus
                    || figuresDue
                    || shownState?.charging != state.charging
                    || (state.charging == true && shownState?.batteryPct != state.batteryPct)
                    || LiveHRBannerPushPolicy.due(shown: shownState.map(Self.untimed), next: Self.untimed(state), reading: \.bpm,
                                                  sinceLastPush: now.timeIntervalSince(lastPush),
                                                  staleAfter: Self.staleAfter,
                                                  spacing: UIApplication.shared.applicationState == .active
                                                      ? LiveHRBannerPushPolicy.minimumSpacing
                                                      : LiveHRBannerPushPolicy.offScreenSpacing) else { return }
            if let shown = shownState, (shown.bpm == nil) != (state.bpm == nil) { logReading(state) }
            lastPush = now
            shownState = state
            let staleDate = now.addingTimeInterval(Self.staleAfter)
            Task { await activity.update(ActivityContent(state: state, staleDate: staleDate)) }
        } else if start(state, at: now) {
            log(state.bpm == nil ? "started, showing – until a heart rate arrives" : "started")
            removeLeftovers(Activity<NOOPActivityAttributes>.activities, beside: activity)
            AuraBannerFocus.shared.absorbStandalone()
        }
    }

    private func removeLeftovers(_ listed: [Activity<NOOPActivityAttributes>],
                                 beside fresh: Activity<NOOPActivityAttributes>?) {
        for act in listed where act.id != fresh?.id {
            let state = Self.listed(act)
            guard LiveHRBannerLifecycle.removes(state, besideFresh: fresh != nil),
                  removing.insert(act.id).inserted else { continue }
            if state == .ended { log("removed one iOS had ended, which could only show its last number") }
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
    }

    @discardableResult
    private func start(_ state: NOOPActivityAttributes.ContentState, at now: Date) -> Bool {

        guard !isStarting else { return false }
        isStarting = true
        defer { isStarting = false }
        do {
            let started = try Activity.request(
                attributes: NOOPActivityAttributes(title: String(localized: "Live HR")),
                content: ActivityContent(state: state, staleDate: now.addingTimeInterval(Self.staleAfter)),
                pushType: nil
            )
            activity = started
            startedAt = now
            UserDefaults.standard.set([started.id: now.timeIntervalSince1970], forKey: Self.startedKey)
            lastPush = now
            shownState = state
            refusalLogged = false
            return true
        } catch {
            if !refusalLogged {
                refusalLogged = true
                log("iOS did not start it: \(error.localizedDescription)")
            }
            return false
        }
    }

    private func logReading(_ state: NOOPActivityAttributes.ContentState) {
        if state.bpm != nil {
            log("heart rate again")
        } else {
            log(state.bonded ? "– (strap connected, no heart rate)" : "– (strap not connected)")
        }
    }

    private func log(_ line: String) {
        model?.live.append(log: AppModel.stamped("Live HR banner: " + line))
    }

    private static func isShowing(_ activity: Activity<NOOPActivityAttributes>) -> Bool {
        listed(activity) == .showing
    }

    private static func listed(_ activity: Activity<NOOPActivityAttributes>) -> LiveHRBannerLifecycle.Listed {
        switch activity.activityState {
        case .active, .stale: return .showing
        case .ended: return .ended
        default: return .gone
        }
    }

    private func end() async {

        for act in Activity<NOOPActivityAttributes>.activities {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        self.activity = nil
        shownState = nil
        startedAt = nil
        isEnding = false
    }
}
#endif

#if DEBUG

enum LiveHRIslandPreview {
    @MainActor static func startIfRequested() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--noop-live-hr-preview") else { return }
        let now = Date()

        let kind = args.indices.contains(flag + 1) ? args[flag + 1] : ""
        let focus: NOOPActivityAttributes.Focus? = switch kind {
        case "water": .init(water: .init(drankMl: 1_330, goalMl: 3_700, glassMl: 250,
                                         behindAt: now.addingTimeInterval(-600), behindMl: 1_980))
        case "streak": .init(streak: StreakLiveActivityController.atRisk(
            days: 12, deadline: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now))
        case "sync": .init(sync: .init(phase: .syncing, chunks: 14, startedAt: now.addingTimeInterval(-42),
                                       status: "Syncing", detail: "About 30 pages behind"))
        case "timer": .init(timer: .init(label: "Eggs", endsAt: now.addingTimeInterval(7 * 60)))
        default: nil
        }
        let state = NOOPActivityAttributes.ContentState(
            bpm: 132, recovery: nil, bonded: true, sampledAt: now.addingTimeInterval(-13),
            zoneNumber: 3, ceilingBPM: nil, focus: focus,
            recent: [118, 121, 124, 122, 127, 130, 128, 126, 129, 133, 131, 132])
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(600))

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            let open = Activity<NOOPActivityAttributes>.activities
            if open.isEmpty {
                _ = try? Activity.request(attributes: NOOPActivityAttributes(title: "Live HR"),
                                          content: content, pushType: nil)
            }
            for act in open { await act.update(content) }
        }
    }
}
#endif
