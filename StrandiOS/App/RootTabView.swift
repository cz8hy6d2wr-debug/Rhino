#if os(iOS)
import SwiftUI

struct RootTabView: View {
    let homeScreenQuickActionsEnabled: Bool

    @EnvironmentObject private var router: NavRouter
    @EnvironmentObject private var homeScreenQuickActions: HomeScreenQuickActionSceneDelegate
    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var liftSession: LiftSessionController

    @State private var navigation = NoopNavigation.app

    @State private var liveGlance = NoopLiveGlance()
    @State private var resetInProgress = false
    @State private var resetError: String?

    @ObservedObject private var updates = NoopUpdateCenter.shared
    @State private var widgetHelp = false

    var body: some View {
        NoopVerifiedAppShell(navigation: navigation)
            .environment(\.noopNavigation, navigation)
            .environmentObject(liveGlance)
            .sheet(item: $updates.presented) { choice in
                NoopReleaseSheet(release: choice.release) { updates.presented = nil }.noopSheet()
            }
            .sheet(isPresented: $widgetHelp) { NoopWidgetHelpSheet { widgetHelp = false }.noopSheet() }
            .onReceive(NotificationCenter.default.publisher(for: NoopNavigation.openRouteNotification)) { note in
                if let route = note.object as? NoopRoute { navigation.push(route) }
            }
            .onAppear {
                #if DEBUG
                if CommandLine.arguments.contains("--noop-widget-help") { widgetHelp = true }
                #endif
                liveGlance.bind(to: model.live)
                CoachNotifier.retireSessionSuggestions()

                LiveSessionControl.togglePause = { [weak model, weak navigation] in
                    guard let model, model.activeWorkout != nil else { return }
                    model.toggleWorkoutPause()
                    navigation?.toggleSessionPause(at: Date())
                }
                LiveSessionControl.adjustLiftRest = { [weak liftSession] seconds in liftSession?.adjustRest(by: seconds) }
                LiveSessionControl.skipLiftRest = { [weak liftSession] in liftSession?.skipRest() }
                LiveSessionControl.advanceLift = { [weak liftSession] in liftSession?.advance() }
                LiveSessionControl.toggleLiftPause = { [weak liftSession] in liftSession?.togglePause() }
                #if DEBUG

                let args = CommandLine.arguments
                if let flag = args.firstIndex(of: "--noop-start-session"), model.activeWorkout == nil {
                    let sport = args.indices.contains(flag + 1) ? args[flag + 1] : "Running"
                    model.startWorkout(sport: sport)
                    navigation.beginSession(at: model.activeWorkout?.start ?? Date())
                }
                #endif
            }

            .onChange(of: model.activeWorkout?.start, initial: true) { _, _ in
                NoopRouteFollower.shared.attach(model: model)
            }
            .onChange(of: router.requestedDestination) { _, destination in
                guard let destination else { return }
                route(destination)
                router.requestedDestination = nil
            }
            .onChange(of: router.quickActionsRequested) { _, requested in
                guard requested else { return }
                navigation.plus()
                router.quickActionsRequested = false
            }
            .onReceive(NotificationCenter.default.publisher(for: .noopOpenCoachCheckIn)) { _ in
                navigation.openSvea(configured: model.coach.isConfigured)
            }
            .onReceive(NotificationCenter.default.publisher(for: .noopOpenWidgetLink)) { note in
                guard let url = note.object as? URL else { return }
                NotificationPresenter.shared.deliver(url)
            }
            .onReceive(NotificationCenter.default.publisher(for: NotificationPresenter.linkArrived)) { _ in
                consumePendingLinkIfPossible()
            }
            .onReceive(NotificationCenter.default.publisher(for: .noopDeleteAllLocalData)) { _ in
                guard !resetInProgress else { return }
                resetInProgress = true
                Task { @MainActor in
                    let succeeded = await NoopLocalReset.perform(model: model)
                    resetInProgress = false
                    if succeeded {
                        navigation.reset(to: .today)
                    } else {
                        resetError = String(localized: "Noop could not remove the complete local record. The remaining record is still visible; try again.")
                    }
                }
            }
            .onAppear {
                consumeHomeScreenActionIfPossible()
                consumePendingLinkIfPossible()
            }
            .onChange(of: homeScreenQuickActions.pendingAction) { _, _ in
                consumeHomeScreenActionIfPossible()
            }
            .onChange(of: homeScreenQuickActionsEnabled) { _, _ in
                consumeHomeScreenActionIfPossible()
                consumePendingLinkIfPossible()
            }
            .task(id: repo.refreshSeq) {
                await NoopScheduleInference.applyIfReady(repo: repo)
            }
            .overlay {
                if resetInProgress {
                    ZStack {
                        NoopHTMLColor.canvas.opacity(0.9).ignoresSafeArea()
                        VStack(spacing: 13) {
                            ProgressView().tint(NoopHTMLColor.blue)
                            Text("Deleting your local record…")
                                .font(NoopHTMLFont.sans(13, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                        }
                    }
                    .zIndex(100)
                }
            }
            .alert("Couldn’t delete everything", isPresented: Binding(
                get: { resetError != nil },
                set: { if !$0 { resetError = nil } }
            )) {
                Button("Done") { resetError = nil }
            } message: {
                Text(resetError ?? "")
            }
    }

    private func route(_ destination: NavRouter.Destination) {
        switch destination {
        case .devices:
            navigation.push(.devices)
        case .insightsHub, .trends:
            navigation.reset(to: .trends)
        case .labBook:
            navigation.push(.labs)
        case .fusedRecord:
            navigation.openProfile()
        case .rhythm:
            navigation.push(.rhythm)
        case .activeWorkout:
            navigation.push(navigation.selectedWorkout == .intervals ? .intervals : .live)
        case .liveSession:
            navigation.reset(to: .fitness)
        case .breathe:
            navigation.push(.breathe)
        case .journal:
            navigation.push(.journal)
        case .dataSources:
            navigation.push(.data)
        case .sleep:
            navigation.reset(to: .rest)

        case .alarms:
            navigation.enter(.alarm, from: .tonight)

        case .coach:
            navigation.openSvea(configured: model.coach.isConfigured)
        }
    }

    private func consumePendingLinkIfPossible() {
        guard homeScreenQuickActionsEnabled, let url = NotificationPresenter.shared.takePendingLink(),
              let link = WidgetLink(url: url) else { return }
        openWidgetLink(link)
    }

    private func openWidgetLink(_ link: WidgetLink) {
        if link.route == WidgetLink.widgetHelp.route {
            widgetHelp = true
            return
        }
        if link.route == WidgetLink.addFood.route {
            navigation.opensFoodSheet = NoopFood.on
            navigation.addSheetPresented = true
            return
        }
        if link.route == "activity" {
            navigation.openSessionStart = link.item.flatMap(Int.init)
            return
        }

        if link.route == "start-sport" || link.route == "start-routine", let item = link.item {
            if let running = NoopRunningSession.current(app: model, lift: liftSession, navigation: navigation) {
                running.go(navigation: navigation, lift: liftSession)
                return
            }
            navigation.reset(to: .fitness)
            if link.route == "start-sport" {
                _ = NoopCardioStarter.start(item, app: model, live: liftSession, navigation: navigation)
            } else {
                Task { _ = await NoopFitnessRoutineStarter.start(routineID: item, repo: repo, live: liftSession,
                                                                   app: model, navigation: navigation) }
            }
            return
        }
        guard let route = NoopRoute(rawValue: link.route) else { return }
        if route == .live, model.activeWorkout == nil {
            navigation.reset(to: .fitness)
            return
        }

        if route != .nutrition, route == NoopFourthTab.current.route {
            navigation.select(tab: .nutrition)
            return
        }
        guard let parentName = link.parent, let parent = NoopRoute(rawValue: parentName), parent != route else {
            navigation.reset(to: route)
            return
        }
        navigation.reset(to: parent)
        navigation.enter(route, from: parent)
    }

    private func consumeHomeScreenActionIfPossible() {
        guard homeScreenQuickActionsEnabled,
              let action = homeScreenQuickActions.pendingAction else { return }
        homeScreenQuickActions.consume(action)
        switch action {
        case .liveHeartRate:
            navigation.push(.heart)
        case .startWorkout:
            navigation.reset(to: .fitness)
            navigation.plus()
        case .logJournal:
            navigation.push(.journal)
        case .breathe:
            navigation.push(.breathe)
        }
    }
}

enum MoreDestination: Hashable {
    case insightsHub, intelligence, coach, coachSettings, goalJourney, insights, explore, compare
    case live, workouts, health, labBook, stress, breathe, intervals, rhythm
    case fusedRecord, appleHealth, miBand, dataSources, backupSync, shortcutsExport, noopLimitations
    case alarms, automations, testCentre, siriShortcuts, powerSaving, settings
    case settingsSearch(String)
}

private extension NoopNavigation {

    static let app = NoopNavigation()
}
#endif
