import SwiftUI
import TipKit
import UIKit
import WhoopStore
import StrandDesign

private struct NoopCardioLiveBar: View {
    var navigation: NoopNavigation

    var measured = false

    @State private var barFrame = NoopPushOriginBox()
    @Environment(AppModel.self) private var app
    @EnvironmentObject private var live: NoopLiveGlance

    private var model: Act3WorkoutModel { navigation.selectedWorkout.act3 }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let elapsed = navigation.sessionElapsed(at: timeline.date)
            let shown = measured
                ? Int(app.activeWorkout?.elapsed(at: timeline.date) ?? 0)
                : navigation.sessionElapsedDisplay(at: timeline.date)
            let paused = measured ? (app.activeWorkout?.isPaused ?? false) : navigation.sessionPaused

            NoopSessionBar(title: measured ? (app.activeWorkout?.sport ?? "Session") : model.name,
                           tint: paused ? Color(hex: 0x7F8A85) : NoopHTMLColor.blue,
                           bpm: paused ? nil : (measured ? live.heartRate : Self.bpm(model: model, elapsed: elapsed)),
                           open: {
                               navigation.pushOriginFrame = barFrame.frame
                               navigation.push(measured ? .live : navigation.liveRoute)
                           }) {
                Text(paused ? "Paused" : Self.clock(shown))
                    .foregroundStyle(paused ? NoopHTMLColor.inkSoft : NoopHTMLColor.blueLight)
            }
            .noopTracksFrame(barFrame)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }

    private static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private static func bpm(model: Act3WorkoutModel, elapsed: Int) -> Int {
        let middle = Double(model.low + model.high) / 2
        return Int((middle + 9 * sin(Double(elapsed) / 7) + 4 * sin(Double(elapsed) / 2.4)).rounded())
    }
}

private struct NoopLiftLiveBar: View {
    var navigation: NoopNavigation
    @EnvironmentObject private var session: LiftSessionController
    @EnvironmentObject private var glance: NoopLiveGlance

    @State private var barFrame = NoopPushOriginBox()
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    private var unitSystem: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    var body: some View {

        NoopLiftSessionBar(units: unitSystem, bpm: glance.heartRate, open: openSession) {
            if session.engine?.allCompleted == true { openSession() } else { session.advance() }
        }
        .noopTracksFrame(barFrame)
        .accessibilityAction(named: "Open the running lift session") { openSession() }
    }

    private func openSession() {
        session.isPresented = true
        navigation.pushOriginFrame = barFrame.frame
        navigation.reset(to: .liftLive)
    }
}

@MainActor
enum NoopAmbient {
    static func color(for route: NoopRoute, warmEffort: Bool) -> Color {
        switch route.act {
        case .night: NoopHTMLColor.night

        case .picture, .ages: NoopAgeTone.shared.accent
        case .plumbing:
            switch route {
            case .strap, .devices, .pair: NoopHTMLColor.blue
            case .lab: NoopHTMLColor.night
            default: NoopHTMLColor.blush
            }
        case .svea: NoopHTMLColor.night
        case .goals: NoopHTMLColor.warm
        case .instrument: NoopHTMLColor.night
        case .effort: warmEffort ? NoopHTMLColor.warm : NoopHTMLColor.blue

        case .lift: NoopHTMLColor.blue

        case .fitness: NoopHTMLColor.volt

        case .nutrition: NoopHTMLColor.aqua
        default: NoopHTMLColor.blue
        }
    }

    static func opacity(for route: NoopRoute, warmEffort: Bool) -> Double {
        switch route.act {
        case .picture, .ages, .goals, .fitness, .nutrition: 0.15
        case .instrument: 0.16
        case .svea: 0.16
        case .effort: warmEffort ? 0.15 : 0.17
        case .plumbing:
            switch route {
            case .strap, .devices, .pair: 0.14
            default: 0.13
            }
        default: 0.17
        }
    }
}

struct NoopPremiumCanvas: View {
    let route: NoopRoute

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x111615), NoopHTMLColor.canvas, Color(hex: 0x070908)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [NoopAmbient.color(for: route, warmEffort: false).opacity(0.07), .clear],
                           center: UnitPoint(x: 1.0, y: 0.6), startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()

        .drawingGroup()
        .allowsHitTesting(false)
    }
}

struct NoopNightAmbientGlow: View {

    var body: some View {
        VStack {
            Ellipse()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: NoopHTMLColor.night.opacity(0.20), location: 0),
                            .init(color: NoopHTMLColor.night.opacity(0), location: 0.70)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 312
                    )
                )
                .frame(width: 470, height: 430)
                .blur(radius: 18)
                .offset(y: -170)
            Spacer()
        }

        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .ignoresSafeArea()

        .drawingGroup()
        .opacity(0.72)
        .allowsHitTesting(false)
    }
}

private struct NoopRealtimeHRHold: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var holding = false

    func body(content: Content) -> some View {
        content
            .onAppear { hold(scenePhase != .background) }
            .onChange(of: scenePhase) { _, phase in hold(phase != .background) }
            .onDisappear { hold(false) }
    }

    private func hold(_ want: Bool) {
        guard want != holding else { return }
        holding = want
        if want { model.startRealtimeHR() } else { model.stopRealtimeHR() }
    }
}

struct NoopVerifiedAppShell: View {
    @Bindable var navigation: NoopNavigation
    @ObservedObject private var tabBarScroll = NoopTabBarScroll.shared
    @Environment(Repository.self) private var repo
    @EnvironmentObject private var router: NavRouter
    @EnvironmentObject private var coach: AICoachEngine
    @EnvironmentObject private var liftSession: LiftSessionController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var labDraft = NoopLabReviewDraft()

    @State private var labReadyBanner = false
    @StateObject private var instrumentStore = NoopInstrumentLiveStore()
    @StateObject private var liftFlow = NoopLiftFlowModel()
    @StateObject private var fitnessStore = NoopFitnessModel()
    @StateObject private var fitnessSettings = NoopFitnessSettings()
    @State private var tappedActivity: WorkoutRow?

    @State private var tappedActivityStart = 0
    @Namespace private var shellZoom

    @State private var bugReport: NoopBugReportDraft?
    @StateObject private var restStore = NoopRestStore()

    @AppStorage(SleepNeedPrefs.key) private var sleepNeedUserMinutes = 0

    @AppStorage(NoopFourthTab.key) private var fourthTabRaw = NoopFourthTab.nutrition.rawValue
    @AppStorage(NoopFood.key) private var foodOn = true

    private var shellWatchers: some View {
        verifiedBackSwipe.onChange(of: navigation.path, countVisit)

            .onChange(of: fourthTabRaw) { _, _ in keptTabs.forget(.nutrition) }
            .onChange(of: foodOn) { _, _ in keptTabs.forget(.nutrition) }
    }
    @StateObject private var dayStore = NoopDayStore()
    @StateObject private var trendsStore = NoopTrendsStore()
    @StateObject private var youStore = NoopYouStore()
    @StateObject private var historyStore = NoopHistoryStore()
    @StateObject private var effortStore = NoopEffortStore()
    @StateObject private var agesStore = NoopAgesStore()
    @ObservedObject private var ageTone = NoopAgeTone.shared

    @StateObject private var backSwipe = NoopBackSwipeModel()

    @StateObject private var systemSwipe = NoopSystemBackSwipe()

    @State private var stackNavs = NoopStackNavs()

    @State private var beneath = NoopBeneathPage()

    @State private var keptTabs = NoopKeptTabs()

    @State private var visits: [String: Int] = [:]

    @State private var loadedKeys: [String: String] = [:]

    @State private var syncStartedAt: Date?
    @Environment(ProfileStore.self) private var profile
    @Environment(AppModel.self) private var model

    @EnvironmentObject private var live: NoopLiveGlance

    private static let canonicalLabRoutes: Set<NoopRoute> = [.labs, .picker, .review]

    private static let canonicalBreatheRoutes: Set<NoopRoute> = [.breathe, .bcatalog, .bplayer, .bsweep, .bfound]

    private static let canonicalDataRoutes: Set<NoopRoute> = [
        .data, .importHistory, .reading, .imported, .rejected, .backup
    ]

    private static let canonicalInstrumentRoutes: Set<NoopRoute> = [
        .instrumentIndex, .instrumentMetric, .instrumentCompare, .instrumentEffects,
        .instrumentRaw, .instrumentCapture
    ]

    private static let canonicalLiftRoutes: Set<NoopRoute> = [
        .liftLive, .liftLibrary, .liftDetail,
        .liftEdit, .liftImport, .liftReview, .liftMuscles
    ]

    private static let canonicalNightRoutes: Set<NoopRoute> = [.rest, .alarm, .tonight]

    private static let canonicalDayRoutes: Set<NoopRoute> = [.today, .vitals, .stress, .heart, .journal, .inbox, .recovery, .strain]

    private static let canonicalPictureRoutes: Set<NoopRoute> = [.trends, .rhythm]

    private static let canonicalAgesRoutes: Set<NoopRoute> = [.ages, .driver, .method, .health]

    private static let canonicalEffortRoutes: Set<NoopRoute> = [.session, .pick, .ready, .live, .intervals]

    private static let canonicalSveaRoutes: Set<NoopRoute> = [.coach, .setup, .consent, .memory]

    private static let canonicalYouRoutes: Set<NoopRoute> = [.shortcuts, .you, .zones, .settings, .lab, .strap, .history, .devices, .apple, .googleHealth, .fitbit, .sources, .widgets, .appIcon, .doubleTap, .automations, .pair,
        .howItWorks, .limitations, .siri, .shortcutExport, .storage, .digest, .report, .hydration, .companion, .biscuitStyle,
        .settingsToday, .settingsSleep, .settingsFitness, .settingsScores, .settingsYou, .settingsStrap, .settingsAlerts, .settingsSvea, .settingsData, .settingsLook, .settingsLater, .settingsAbout, .settingsBattery, .settingsUpdates]

    private var usesCanonicalCanvas: Bool { Self.usesCanonicalCanvas(navigation.route) }

    private static func usesCanonicalCanvas(_ route: NoopRoute) -> Bool {
        route == .energy || route == .nutrition
            || canonicalNightRoutes.contains(route)
            || canonicalDayRoutes.contains(route)
            || canonicalPictureRoutes.contains(route)
            || canonicalEffortRoutes.contains(route)
            || canonicalAgesRoutes.contains(route)
            || canonicalSveaRoutes.contains(route)
            || canonicalYouRoutes.contains(route)
            || canonicalLabRoutes.contains(route)
            || canonicalBreatheRoutes.contains(route)
            || canonicalDataRoutes.contains(route)
            || canonicalInstrumentRoutes.contains(route)
            || canonicalLiftRoutes.contains(route)
            || route.act == .fitness
    }

    private var strapCharging: Bool { live.connected && live.charging == true }

    private func openActivity(near start: Int) {
        tappedActivityStart = start
        Task { @MainActor in
            let days = max(3, (Int(Date().timeIntervalSince1970) - start) / 86_400 + 2)
            tappedActivity = (await repo.workoutRows(days: days))
                .filter { abs($0.startTs - start) <= 20 * 60 }
                .min { abs($0.startTs - start) < abs($1.startTs - start) }
        }
    }

    private var liveBarInset: CGFloat {
        (liftSession.isActive || navigation.sessionRunning || model.activeWorkout != nil) && !navigation.route.hidesBottomBar ? NoopSessionBarMetrics.height + 6 : 0
    }

    private var sheetStack: NoopSheetStackContext {
        NoopSheetStackContext(navigation: navigation, build: { AnyView(stackedSheetPage($0)) })
    }

    private var tabBarCover: CGFloat {
        guard !navigation.route.hidesTabBar, !overviewOpen else { return 0 }
        let live: CGFloat = liftSession.isActive || navigation.sessionRunning || model.activeWorkout != nil ? NoopSessionBarMetrics.height + 6 : 0
        return NoopBottomNavigation.height + NoopBottomNavigation.edge + 24 + live
    }

    private var swipeProgress: Double {
        if systemSwipe.beneath != nil { return systemSwipe.progress }
        guard backSwipe.active, backSwipe.standIn != nil else { return 0 }
        if backSwipe.covering { return 1 }
        return min(1, max(0, Double(backSwipe.offset / max(UIScreen.main.bounds.width, 1))))
    }

    private func swiping(_ value: (NoopRoute) -> Double) -> Double {
        let here = value(navigation.route)
        guard let beneath = systemSwipe.beneath ?? backSwipe.standIn?.route else { return here }
        return here + (value(beneath) - here) * swipeProgress
    }

    private var stackTab: NoopTab? {
        guard let first = navigation.path.first else { return nil }
        return NoopTab.allCases.first { $0.root == first }
    }

    private func stackPath(_ tab: NoopTab) -> Binding<[NoopStackEntry]> {
        Binding(
            get: {
                guard stackTab == tab else { return [] }
                return navigation.path.enumerated().dropFirst().map { NoopStackEntry(depth: $0.offset, route: $0.element) }
            },
            set: { entries in
                guard stackTab == tab else { return }
                navigation.followStack([tab.root] + entries.map(\.route))
            })
    }

    private func tabStack(_ tab: NoopTab) -> some View {
        let shown = stackTab == tab
        return NavigationStack(path: stackPath(tab)) {
            stackPage(NoopStackEntry(depth: 0, route: tab.root), in: tab)
                .background {
                    NoopNavigationProbe(swipe: systemSwipe) {

                        guard stackTab == tab, navigation.overlay == nil, navigation.hasSwipeBack else { return nil }
                        let path = navigation.path
                        return path.count > 1 ? path[path.count - 2] : nil
                    }
                }
                .navigationDestination(for: NoopStackEntry.self) { stackPage($0, in: tab) }
        }

        .environment(\.noopTabBarCover, tabBarCover)
        .environment(\.noopLiveBarInset, liveBarInset)
        .environment(\.noopAccent, sectionAccent)
        .environment(\.noopSheetStack, sheetStack)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
    }

    private func stackPage(_ entry: NoopStackEntry, in tab: NoopTab) -> some View {
        let front = stackTab == tab && entry.depth == navigation.path.count - 1
        let id = "\(entry.depth)-\(entry.route.rawValue)"

        let path = stackTab == tab ? Array(navigation.path.prefix(entry.depth)) + [entry.route] : [tab.root]
        let nav = front ? navigation : stackNavs.nav(for: entry, in: tab, path: path, from: navigation)
        return page(for: nav)
            .environment(\.noopPageHidden, !front && systemSwipe.beneath == nil)
            .environment(\.noopScrollKey, nav.scrollKey)
            .environment(\.noopScrollMemory, nav.scrollMemory)
            .environment(\.noopSettingsSurface, entry.route.isSettingsPage)
            .environment(\.noopPageTitle, nav.currentScreenTitle)
            .environment(\.noopBackLabel, nav.previousScreenTitle)
            .environment(\.noopReturning, front ? navigation.arrival == .popped : true)
            .environment(\.noopStandIn, !front)
            .environment(\.noopScrollReports, front)
            .environment(\.noopVisits, visits[id] ?? 0)

            .ignoresSafeArea(.container, edges: Self.usesCanonicalCanvas(entry.route) ? .all : [])
            .background { backdrop(for: entry.route).ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
    }

    private var searchAmount: Double { swiping { $0 == .settings ? 1 : 0 } }

    private var barShown: Double { overviewOpen ? 0 : swiping { $0.hidesTabBar ? 0 : 1 } }

    private var overviewOpen: Bool { navigation.overviewPresented && navigation.route == .today }

    private var sveaPage: NoopSveaPage? {
        switch navigation.route {
        case .rest: navigation.selectedRestDay == 0 ? .sleep : nil
        case .recovery: .recovery
        case .fitness: .fitness
        case .nutrition: .nutrition
        case .hydration: .water

        case .trends: .ages
        default: nil
        }
    }

    var body: some View {
        ZStack {
            if navigation.route.isSettingsPage { Color.black.ignoresSafeArea() } else { NoopPremiumCanvas(route: navigation.route) }
            if !navigation.route.isSettingsPage { verifiedAmbientGlow }

            ForEach(pageLayers.filter { layer in !NoopTab.allCases.contains { $0.root == layer.nav.path.first } }) { layer in
                pageLayer(layer)
            }

            ForEach(NoopTab.allCases) { tab in
                NoopHeldWhenHidden(hidden: stackTab != tab) { tabStack(tab) }.equatable()
            }

            NoopBackSwipeReader(track: backSwipe.track, system: systemSwipe) {
                if barShown > 0 {
                    VStack(spacing: 6) {
                        Spacer()

                        NoopToastSlot()
                            .frame(width: max(0, UIScreen.main.bounds.width - NoopBottomNavigation.edge * 2))

                        if let page = sveaPage {
                            NoopSveaPageFloat(page: page, navigation: navigation, folded: tabBarScroll.pageScrolled)
                                .padding(.bottom, 6)
                        }
                        if liftSession.isActive {
                            NoopLiftLiveBar(navigation: navigation)
                                .frame(width: max(0, UIScreen.main.bounds.width - NoopBottomNavigation.edge * 2))
                                .transition(reduceMotion
                                    ? .opacity
                                    : .move(edge: .bottom).combined(with: .opacity))
                        } else if model.activeWorkout != nil {
                            NoopCardioLiveBar(navigation: navigation, measured: true)
                                .frame(width: max(0, UIScreen.main.bounds.width - NoopBottomNavigation.edge * 2))
                        }

                        NoopMorphingBottomBar(navigation: navigation, search: searchAmount)
                            .frame(width: max(0, UIScreen.main.bounds.width - NoopBottomNavigation.edge * 2))
                            .padding(.bottom, NoopBottomNavigation.edge)
                    }
                    .opacity(barShown)

                    .ignoresSafeArea(navigation.route == .settings ? .container : .all, edges: .bottom)

                    .offset(y: tabBarScroll.hidden && !reduceMotion ? 130 : 0)
                    .opacity(tabBarScroll.hidden ? 0 : 1)
                    .noopAnimation(NoopMotion.reveal, value: tabBarScroll.hidden)
                    .onChange(of: navigation.route) { _, _ in tabBarScroll.pageChanged() }
                }
            }
            .zIndex(5)

            NoopSveaChatsSidebar(navigation: navigation)
                .zIndex(6)

            if let overlay = navigation.overlay {

                NoopOverlayHost(overlay: overlay, navigation: navigation)

                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .zIndex(20)
            }
        }
        .foregroundStyle(NoopHTMLColor.ink)
        .font(NoopHTMLFont.sans(14))
        .preferredColorScheme(.dark)
        .contentShape(Rectangle())
        .background { shellWatchers }

        .onReceive(NotificationCenter.default.publisher(for: .noopDeviceDidShake)) { _ in
            guard bugReport == nil, !liftSession.isActive, !navigation.sessionRunning, model.activeWorkout == nil else { return }
            NoopHaptics.play(.tick)
            bugReport = NoopBugReportDraft.capture()
        }

        .onReceive(NotificationCenter.default.publisher(for: .noopOpenBugReport)) { _ in
            guard bugReport == nil else { return }
            bugReport = NoopBugReportDraft.capture()
        }
        .onAppear {

            let swipe = backSwipe
            navigation.animatedBack = { [weak navigation] pop in

                guard let navigation, !NoopTab.allCases.contains(where: { $0.root == navigation.path.first }), !swipe.active, !UIAccessibility.isReduceMotionEnabled else { return false }
                let standIn = navigation.standIn()
                standIn.back()
                guard standIn.route != navigation.route else { return false }
                swipe.began(revealing: reveal(standIn))
                swipe.slideOff(width: UIScreen.main.bounds.width) {
                    navigation.popsQuietly = true
                    pop()
                    navigation.popsQuietly = false
                }
                return true
            }
        }
        #if DEBUG
        .task { await runScript() }
        .task {

            guard CommandLine.arguments.contains("--noop-open-bug-report") else { return }
            try? await Task.sleep(for: .seconds(4))
            bugReport = NoopBugReportDraft.capture()
        }
        .task { await openLabPhotoFromArguments() }

        .task { await labDraft.resumePending() }
        .modifier(NoopLabReadyBanner(draft: labDraft, navigation: navigation, shown: $labReadyBanner))
        #endif
        .sheet(item: $bugReport) { draft in
            NoopBugReportSheet(draft: draft, logText: { model.live.exportableLogText() }) { bugReport = nil }
                .noopSheet([.large])
        }
        .sheet(isPresented: Binding(get: { navigation.fitnessSheet != nil }, set: { if !$0 { navigation.fitnessSheet = nil } })) {
            NoopFitnessSheet(navigation: navigation, fitness: fitnessStore)
                .environment(\.noopAccent, sectionAccent)
        }
        .sheet(item: Binding(get: { navigation.cardioFinish.map(NoopTappedActivity.init) },
                             set: { navigation.cardioFinish = $0?.row })) { item in
            NoopCardioFinishSheet(row: item.row)
                .environment(repo)
                .noopSheet()
        }
        .sheet(item: Binding(get: { tappedActivity.map(NoopTappedActivity.init) }, set: { tappedActivity = $0?.row })) { item in
            NoopActivityConfirmSheet(row: item.row)
                .environment(repo)
                .noopSheet()
                .zoomDestination(id: "session-\(tappedActivityStart)", namespace: shellZoom)
        }

        .noopStreakMoments(repo: repo, busy: liftSession.isActive || model.activeWorkout != nil
                           || navigation.overlay != nil || navigation.cardioFinish != nil
                           || navigation.fitnessSheet != nil || tappedActivity != nil || navigation.addSheetPresented)
        .noopGoalsPrompt(navigation: navigation)
        .noopClosedExplainer()
        .modifier(NoopAskSveaHandoff(navigation: navigation, coach: coach))
        .modifier(NoopSveaPageNotesUpkeep(coach: coach))
        .onChange(of: navigation.openSessionStart) { _, start in
            guard let start else { return }
            navigation.openSessionStart = nil
            openActivity(near: start)
        }
        .sheet(isPresented: $navigation.sveaSheetOpen) {
            NoopSveaCoach(navigation: navigation)
                .environment(\.noopSveaInSheet, true)
                .environment(repo)
                .presentationBackground(NoopHTMLColor.canvas)
                .presentationCornerRadius(32)
        }
        .sheet(item: $navigation.metricSheet) { request in
            NoopMetricSheet(metrics: request.metrics, selectedID: request.selectedID)
                .environment(repo)
                .noopSheet()
                .environment(\.noopAccent, sectionAccent)
        }
        .sheet(isPresented: $navigation.addSheetPresented) {
            NoopFitnessAddSheet(navigation: navigation)
                .noopSheet()
        }
        .modifier(NoopJetLagPresenter(repo: repo))
        .modifier(AuraShareMomentPresenter())
        .sheet(item: Binding(get: { navigation.sleepSheet.map(NoopSleepSheetItem.init) },
                             set: { navigation.sleepSheet = $0?.route })) { item in
            sleepSheetPage(item.route)
        }
        .sheet(isPresented: $navigation.heartSheetPresented) {
            heartSheetPage
        }
        .sheet(isPresented: $navigation.energySheetPresented) {
            energySheetPage
        }
        .sheet(isPresented: $navigation.stressSheetPresented) {
            stressSheetPage
        }
        .sheet(isPresented: $navigation.zonesSheetPresented) {
            NoopZonesSheet(navigation: navigation)
        }
        .sheet(isPresented: $navigation.labPickerPresented) {
            NoopLabPicker(navigation: navigation, draft: labDraft)
                .environment(\.noopScrollMemory, NoopScrollMemory())
                .environment(\.noopScrollKey, "lab-picker-sheet")
                .noopSheet()
        }
        .onReceive(NotificationCenter.default.publisher(for: NoopFitnessModel.changed)) { _ in
            navigation.workoutRevision += 1
        }
        .onChange(of: router.logRequested, initial: true) { _, asked in
            guard asked else { return }
            router.logRequested = false
            navigation.plus()
        }

        .environment(\.noopSheetStack, sheetStack)
        .environment(\.noopShellZoom, shellZoom)
        .environment(\.noopLiveBarInset, liveBarInset)
        .environment(\.noopTabBarCover, tabBarCover)

        .ignoresSafeArea(.container, edges: usesCanonicalCanvas ? .all : [])
        .modifier(NoopRealtimeHRHold())
        .environment(\.noopBackLabel, navigation.previousScreenTitle)
        .environment(\.noopPageTitle, navigation.currentScreenTitle)
        .environment(\.noopSettingsSurface, navigation.route.isSettingsPage)

        .environment(\.auraDayStore, dayStore)
        .environment(\.noopScrollKey, navigation.scrollKey)
        .environment(\.noopAccent, sectionAccent)
        .environment(\.noopScrollMemory, navigation.scrollMemory)
        .overlay { NoopBiscuitFlightLayer() }
        .onAppear {
            NoopAISwitches.settle(hasProvider: coach.isConfigured)

            coach.extraWeightReadings = { [repo] in
                guard let store = await repo.storeHandle() else { return [] }
                let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
                return await NoopFitnessBodyScreen.mergingHealth(logged, store: store)
                    .filter { $0.kind == .weight }
                    .map { (date: Date(timeIntervalSince1970: TimeInterval($0.ts)), kg: $0.value) }
            }
        }
        .task(id: whileActive(instrumentLoadKey)) {
            await loadOnce("instrument", whileActive(instrumentLoadKey)) { await instrumentStore.load(from: repo) }
        }
        .task(id: whileActive(restLoadKey)) {
            await loadOnce("rest", whileActive(restLoadKey)) { await restStore.load(from: repo) }
        }
        .task(id: "\(repo.loaded)-\(Repository.localDayKey(Date()))") {
            guard repo.loaded else { return }
            await loadJournal()
        }

        .onChange(of: live.syncing) { _, now in
            if now { syncStartedAt = Date(); return }
            guard let start = syncStartedAt else { return }
            syncStartedAt = nil
            let took = Date().timeIntervalSince(start)
            if took >= 10 { NoopHaptics.play(took > 60 ? .syncBig : .syncDone) }
        }
        .task(id: whileActive(youLoadKey)) {
            guard whileActive(youLoadKey) != nil else { return }
            await youStore.load(from: repo)
            if navigation.route == .history { await historyStore.load(from: repo) }
        }
        .task(id: whileActive(trendsLoadKey)) { await loadTrends(whileActive(trendsLoadKey)) }
        .task(id: whileActive(agesLoadKey)) { await loadAges(whileActive(agesLoadKey)) }
        .task(id: repo.loaded) { await loadTrendsAhead() }
        .task(id: whileActive(effortLoadKey)) {
            await loadOnce("effort", whileActive(effortLoadKey)) { await effortStore.load(from: repo) }
        }
        .task(id: whileActive(dayLoadKey)) { await loadDay() }
        .task(id: whileActive(pastDayLoadKey)) {
            guard navigation.todayDayOffset > 0, scenePhase != .background else { return }
            await dayStore.loadPast(daysBack: navigation.todayDayOffset, from: repo, profile: profile, stamp: pastDayStamp)
        }
    }

    private func loadTrends(_ key: String?) async {
        await loadOnce("trends", key) {
            await NoopPerf.time("trends.load") { await trendsStore.load(from: repo) }
        }
    }

    private func loadAges(_ key: String?) async {
        await loadOnce("ages", key) {
            await NoopPerf.time("ages.load") { await agesStore.load(from: repo, profile: profile) }
        }
    }

    private func loadTrendsAhead() async {
        guard repo.loaded else { return }
        try? await Task.sleep(for: .seconds(1.5))
        guard !Task.isCancelled, scenePhase == .active else { return }
        await loadTrends(trendsKey)
        await loadAges(agesKey)
    }

    private func loadDay() async {
        await loadOnce("day", whileActive(dayLoadKey)) { await dayStore.load(from: repo, profile: profile) }

        if navigation.route == .today, navigation.todayDayOffset == 0, !Task.isCancelled {
            await dayStore.loadAhead(from: repo, profile: profile, stamp: pastDayStamp)
        }
    }

    private func loadOnce(_ store: String, _ key: String?, _ load: () async -> Void) async {
        guard let key, loadedKeys[store] != key else { return }
        await load()
        if !Task.isCancelled { loadedKeys[store] = key }
    }

    private func whileActive(_ key: String?) -> String? { scenePhase == .background ? nil : key }

    private var youLoadKey: String? {
        Self.canonicalYouRoutes.contains(navigation.route)
            ? "\(navigation.route.rawValue)-\(repo.loaded)-\(repo.refreshSeq)-\(sleepNeedUserMinutes)" : nil
    }

    private var trendsKey: String { "\(repo.loaded)-\(repo.refreshSeq)-\(sleepNeedUserMinutes)" }

    private var trendsLoadKey: String? {

        Self.canonicalPictureRoutes.contains(navigation.route) || navigation.sleepSheet == .rhythm ? trendsKey : nil
    }

    private var agesKey: String { "\(repo.loaded)-\(repo.refreshSeq)-\(profileSignature)" }

    private var agesLoadKey: String? {

        Self.canonicalAgesRoutes.contains(navigation.route) || navigation.route == .trends
            || (navigation.route == .fitnessGoals && !AgesTargets.shared.all.isEmpty)
            ? agesKey : nil
    }

    private var profileSignature: String {
        "\(profile.age)-\(profile.sex)-\(profile.weightKg)-\(profile.heightCm)-\(smokingAnswer)-\(typicalDrinks)"
    }

    @AppStorage(NoopAgesRecord.smokingKey) private var smokingAnswer = ""
    @AppStorage(AgesSetupAnswers.drinksKey) private var typicalDrinks = -1.0

    private var effortLoadKey: String? {
        Self.canonicalEffortRoutes.contains(navigation.route) ? "\(repo.loaded)-\(repo.refreshSeq)" : nil
    }

    private var dayLoadKey: String? {

        Self.canonicalDayRoutes.contains(navigation.route)
            ? "\(repo.loaded)-\(repo.refreshSeq)-\(navigation.workoutRevision)-\(profileSignature)-\(sleepNeedUserMinutes)-\(Int(Date().timeIntervalSince1970) / 300)" : nil
    }

    private var pastDayLoadKey: String { "\(navigation.todayDayOffset)-\(pastDayStamp)" }

    private var pastDayStamp: String {
        "\(repo.loaded)-\(repo.refreshSeq)-\(navigation.workoutRevision)-\(profileSignature)"
    }

    private var restLoadKey: String? {

        Self.canonicalNightRoutes.contains(navigation.route) || (navigation.sleepSheet != nil && navigation.sleepSheet != .rhythm)
            ? "\(repo.loaded)-\(repo.refreshSeq)-\(sleepNeedUserMinutes)" : nil
    }

    private func loadJournal() async {
        let day = NoopCycleDay.day()
        navigation.journalAnsweredToday = await repo.logEntries(day: day)
            .filter { !LogBook.ownedElsewhere.contains($0.item) }.count
    }

    private var instrumentLoadKey: String? {
        Self.canonicalInstrumentRoutes.contains(navigation.route) ? "\(repo.deviceId)-\(repo.loaded)-\(repo.refreshSeq)" : nil
    }

    private var sectionAccent: NoopAccent { NoopAccent.of(NoopAmbient.color(for: navigation.route, warmEffort: false)) }

    private var verifiedAmbientGlow: some View { ambientGlow(for: navigation.route) }

    @ViewBuilder
    private func backdrop(for route: NoopRoute) -> some View {
        if route.isSettingsPage {
            Color.black.ignoresSafeArea()
        } else {
            ZStack {
                NoopPremiumCanvas(route: route)
                ambientGlow(for: route)
            }
        }
    }

    @ViewBuilder
    private func ambientGlow(for route: NoopRoute) -> some View {
        if Self.usesCanonicalCanvas(route) && route.act == .night {
            NoopNightAmbientGlow()
        } else if Self.usesCanonicalCanvas(route) {
            let act = route.act
            let isLab = act == .ages || act == .svea || act == .goals

            let warmEffort = false

            let sky = route == .today ? DaySky.now : nil
            let color = sky.map(NoopWeatherSky.glow) ?? NoopAmbient.color(for: route, warmEffort: warmEffort)
            let opacity = sky == nil ? NoopAmbient.opacity(for: route, warmEffort: warmEffort) : 0.75
            VStack {
                Ellipse()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: color.opacity(opacity), location: 0),
                            .init(color: color.opacity(0), location: 0.7)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: isLab ? 319 : 312
                    ))
                    .frame(width: isLab ? 480 : 470, height: isLab ? 420 : 410)
                    .blur(radius: 18)
                    .offset(y: isLab ? -170 : -150)
                Spacer()
            }

            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .ignoresSafeArea()

            .drawingGroup()
            .allowsHitTesting(false)
        }
    }

    private func verifiedBack() {
        if navigation.canGoBack {
            navigation.back()
            return
        }

        switch navigation.route.act {
        case .effort:
            navigation.reset(to: .fitness)
        case .plumbing:
            navigation.reset(to: .settings)
        default:
            navigation.reset(to: navigation.route.tab.root)
        }
    }

    private func sleepSheetPage(_ route: NoopRoute) -> some View {
        Group {
            if route == .rhythm {
                NoopAct4Screens(navigation: navigation, trends: trendsStore.record(for: repo.deviceId),
                                ages: agesStore.record, sheetRoute: route)
            } else {
                NoopAct1Screens(navigation: navigation, rest: restStore.record, sheetRoute: route)
            }
        }

        .environment(\.noopScrollMemory, NoopScrollMemory())
        .environment(\.noopScrollKey, "sleep-sheet-\(route.rawValue)")
        .environment(\.noopPageInSheet, true)
        .environment(\.noopScreenTopCap, 6)
        .environment(\.noopLiveBarInset, 0)
        .noopPageSheetHeader(route.screenTitle)
        .noopSheet()

        .environment(\.noopAccent, route == .rhythm ? sectionAccent
                                                    : NoopAccent.of(NoopAmbient.color(for: route, warmEffort: false)))
    }

    private var heartSheetPage: some View {
        NoopAct2Screens(navigation: navigation,
                        day: navigation.route == .today && navigation.todayDayOffset > 0
                            ? (dayStore.past ?? NoopDayRecord()) : dayStore.record,
                        heartSheet: true)
            .environmentObject(fitnessSettings)

            .sheet(item: $navigation.metricSheet) { request in
                NoopMetricSheet(metrics: request.metrics, selectedID: request.selectedID)
                    .environment(repo)
                    .noopSheet()
                    .environment(\.noopAccent, sectionAccent)
            }
            .noopSheet()
    }

    private var energySheetPage: some View {
        NoopVerifiedEnergyScreen(navigation: navigation)
            .environment(\.noopScrollMemory, NoopScrollMemory())
            .environment(\.noopScrollKey, "energy-sheet")
            .environment(\.noopPageInSheet, true)
            .environment(\.noopScreenTopCap, 6)
            .environment(\.noopLiveBarInset, 0)
            .noopPageSheetHeader(NoopRoute.energy.screenTitle)
            .noopSheet()
    }

    private var stressSheetPage: some View {
        let d = navigation.route == .today && navigation.todayDayOffset > 0 ? (dayStore.past ?? NoopDayRecord()) : dayStore.record
        return NoopStressSheet(timeline: d.stressTimeline, scoredHours: d.stressScoredHours,
                               sleep: d.ribbonSleep, sessions: d.ribbonSessions, personal: d.stressPersonal,
                               onBreathe: { navigation.push(.breathe) }, navigation: navigation)
            .noopSheet()
    }

    @ViewBuilder
    private func stackedSheetPage(_ route: NoopRoute) -> some View {
        if route == .heart { heartSheetPage } else if route == .energy { energySheetPage } else if route == .stress { stressSheetPage } else if route == .zones { NoopZonesSheet(navigation: navigation) } else { sleepSheetPage(route) }
    }

    @ViewBuilder
    private func page(for nav: NoopNavigation) -> some View {
        if nav.route == .energy {
            NoopVerifiedEnergyScreen(navigation: nav)
        } else if nav.route == .nutrition {
            NoopNutritionScreen(navigation: nav)
        } else if nav.route.act == .fitness {
            NoopFitnessScreens(navigation: nav, fitness: fitnessStore, layout: fitnessSettings)
                .environmentObject(fitnessSettings)
                .environmentObject(liftFlow)
        } else if Self.canonicalSveaRoutes.contains(nav.route) {
            NoopAct7Screens(navigation: nav)
        } else if Self.canonicalYouRoutes.contains(nav.route) {
            NoopAct5Screens(navigation: nav, you: youStore.record,
                            battery: WidgetSnapshot.activeBatteryPct(from: model),
                            history: historyStore.record)
        } else if Self.canonicalAgesRoutes.contains(nav.route) {
            NoopAct6Screens(navigation: nav, measured: agesStore.record)
        } else if Self.canonicalEffortRoutes.contains(nav.route) {
            NoopAct3Screens(navigation: nav, effort: effortStore.record,
                            battery: WidgetSnapshot.activeBatteryPct(from: model))
        } else if Self.canonicalPictureRoutes.contains(nav.route) {
            NoopAct4Screens(navigation: nav, trends: trendsStore.record(for: repo.deviceId),
                            battery: WidgetSnapshot.activeBatteryPct(from: model),
                            ages: agesStore.record)
        } else if Self.canonicalDayRoutes.contains(nav.route) {
            NoopAct2Screens(navigation: nav, day: nav.route == .today && nav.todayDayOffset > 0 ? (dayStore.past ?? NoopDayRecord()) : dayStore.record,
                            battery: WidgetSnapshot.activeBatteryPct(from: model),
                            charging: strapCharging,
                            displayName: profile.displayName)

                .environmentObject(fitnessSettings)
        } else if Self.canonicalNightRoutes.contains(nav.route) {
            NoopAct1Screens(navigation: nav, rest: restStore.record,
                            battery: WidgetSnapshot.activeBatteryPct(from: model))
        } else if Self.canonicalLabRoutes.contains(nav.route) {
            NoopAct8Screens(navigation: nav, labDraft: labDraft)
        } else if Self.canonicalBreatheRoutes.contains(nav.route) {
            NoopBreatheScreens(navigation: nav)
        } else if Self.canonicalDataRoutes.contains(nav.route) {
            NoopDataScreen(navigation: nav)
        } else if Self.canonicalInstrumentRoutes.contains(nav.route) {
            NoopAct9Screens(navigation: nav, data: instrumentStore.data(for: repo.deviceId), loadState: instrumentStore.state(for: repo.deviceId),
                              retry: { Task { await instrumentStore.load(from: repo, force: true) } })
        } else if Self.canonicalLiftRoutes.contains(nav.route) {
            NoopAct10Screens(navigation: nav, flow: liftFlow)
        } else {
            NoopVerifiedRouteScreen(
                route: nav.route,
                repo: repo,
                backAction: verifiedBack
            )
        }

    }

    private static func layerID(_ nav: NoopNavigation) -> String { "\(nav.path.count - 1)-\(nav.route.rawValue)" }

    private var pageLayers: [NoopPageLayer] {
        let frontID = Self.layerID(navigation)
        if navigation.path.count == 1, let tab = NoopTab.allCases.first(where: { $0.root == navigation.route }) {
            keptTabs.keep(tab) { navigation.standIn() }
        }
        var layers: [NoopPageLayer] = []
        let under = beneathNavigation().flatMap { Self.layerID($0) != frontID ? $0 : nil }
        let underID = under.map(Self.layerID)
        for nav in keptTabs.pages {
            let id = Self.layerID(nav)
            if id != frontID, id != underID { layers.append(NoopPageLayer(id: id, nav: nav, front: false, kept: true)) }
        }
        if let under, let underID { layers.append(NoopPageLayer(id: underID, nav: under, front: false)) }
        layers.append(NoopPageLayer(id: frontID, nav: navigation, front: true))
        return layers
    }

    private func beneathNavigation() -> NoopNavigation? {
        if let held = beneath.held(for: navigation.path) { return held }
        let standIn = navigation.standIn()
        var under: NoopNavigation?
        if standIn.hasSwipeBack {
            verifiedSwipeBack(on: standIn)
            if standIn.route != navigation.route { under = standIn }
        }
        beneath.hold(under, for: navigation.path)
        return under
    }

    private func reveal(_ landing: NoopNavigation) -> NoopNavigation {
        let id = Self.layerID(landing)
        var page = landing
        if let held = beneathNavigation(), Self.layerID(held) == id { page = held } else { beneath.hold(landing, for: navigation.path) }
        visits[id, default: 0] += 1
        beneath.revealed = id
        return page
    }

    private func countVisit(from old: [NoopRoute], to new: [NoopRoute]) {
        let popped = new.count == old.count - 1 && Array(old.prefix(new.count)) == new
        let id = Self.layerID(navigation)
        if popped, beneath.revealed != id { visits[id, default: 0] += 1 }
        beneath.revealed = nil

        let tab = new.count == 1 ? NoopTab.allCases.first { $0.root == new[0] } : nil
        if keptTabs.changed(to: tab), !popped, old != new { visits[id, default: 0] += 1 }
    }

    private func pageLayer(_ layer: NoopPageLayer) -> some View {
        let nav = layer.nav
        let width = UIScreen.main.bounds.width
        let sliding = backSwipe.active && !backSwipe.covering

        let shown = layer.front || (!layer.kept && (backSwipe.active || navigation.closingToOrigin))
        return page(for: nav)
            .environment(\.noopPageHidden, !shown)
            .environment(\.noopScrollKey, nav.scrollKey)
            .environment(\.noopScrollMemory, nav.scrollMemory)

            .environment(\.noopSettingsSurface, nav.route.isSettingsPage)
            .environment(\.noopPageTitle, nav.currentScreenTitle)
            .environment(\.noopBackLabel, nav.previousScreenTitle)

            .environment(\.noopReturning, layer.front ? navigation.arrival == .popped : true)
            .environment(\.noopStandIn, !layer.front)

            .environment(\.noopScrollReports, layer.front)
            .environment(\.noopVisits, visits[layer.id] ?? 0)
            .background {
                if !layer.front {
                    ZStack {
                        NoopHTMLColor.canvas
                        backdrop(for: nav.route)
                    }
                    .ignoresSafeArea()
                } else if sliding {

                    ZStack {
                        NoopHTMLColor.canvas
                        if nav.route.isSettingsPage { Color.black } else { verifiedAmbientGlow }
                    }
                    .ignoresSafeArea()
                }
            }
            .overlay(alignment: .leading) {
                if layer.front && sliding {
                    LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                        .offset(x: -14)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .modifier(NoopBackSwipeFollow(track: backSwipe.track, front: layer.front, sliding: sliding, width: width))

            .opacity(shown ? 1 : 0)
            .allowsHitTesting(layer.front)
            .accessibilityHidden(!layer.front)

            .zIndex(0.01 * Double(min(nav.path.count, 9)))

            .transition(.asymmetric(insertion: verifiedInsertion, removal: verifiedRemoval))
    }

    private var verifiedInsertion: AnyTransition {
        if backSwipe.landing { return .identity }
        if reduceMotion { return navigation.arrival == .popped ? .identity : .opacity }
        switch navigation.arrival {
        case .coverIn: return .move(edge: .bottom)
        case .pushed:

            if let origin = navigation.pushOrigin { return grow(from: origin) }
            return .opacity.combined(with: .offset(y: 9))

        case .popped: return .identity
        case .arrived, .coverOut: return .opacity
        }
    }

    private var verifiedRemoval: AnyTransition {

        if navigation.closingToOrigin, let origin = navigation.origins[navigation.route] { return grow(from: origin) }
        if !reduceMotion, navigation.arrival == .coverOut { return .move(edge: .bottom) }
        return .opacity
    }

    private func grow(from origin: CGRect) -> AnyTransition {
        let backdrop = AnyView(backdrop(for: navigation.route))
        return .modifier(active: NoopCardGrow(progress: 0, origin: origin, backdrop: backdrop),
                         identity: NoopCardGrow(progress: 1, origin: origin, backdrop: backdrop))
    }

    private var verifiedBackSwipe: some View {
        NoopBackSwipeRecognizer(

            canStart: { navigation.overlay == nil ? stackTab == nil && navigation.hasSwipeBack : $0 <= 32 },
            began: swipeBegan, moved: swipeMoved, ended: swipeEnded)
    }

    private func swipeBegan() {
        guard navigation.overlay == nil else { return }

        backSwipe.began(revealing: beneathNavigation().map(reveal))
    }

    private func swipeMoved(_ x: CGFloat) {
        if navigation.overlay == nil { backSwipe.moved(to: x) }
    }

    private func swipeEnded(_ commit: Bool, _ width: CGFloat) {
        if navigation.overlay != nil {
            if commit { navigation.back() }
        } else if commit {
            backSwipe.finish(width: width) {
                navigation.popsQuietly = true
                verifiedSwipeBack(on: navigation)
                navigation.popsQuietly = false
            }
        } else {
            backSwipe.cancelled()
        }
    }

    #if DEBUG

    private func openLabPhotoFromArguments() async {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--noop-lab-photo"), flag + 1 < arguments.count,
              let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[flag + 1])) else { return }
        try? await Task.sleep(for: .seconds(2))
        guard labDraft.begin(NoopPickedLabPhoto(data: data, filename: "report")) else { return }
        navigation.reset(to: .labs)
        navigation.push(.review)
        await labDraft.read(data)
    }

    private func runScript() async {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--noop-script"), i + 1 < args.count else { return }
        try? await Task.sleep(for: .seconds(3))
        let width = UIScreen.main.bounds.width
        for step in args[i + 1].split(separator: " ") {
            let parts = step.split(separator: ":").map(String.init)
            switch parts[0] {
            case "push": if let r = NoopRoute(rawValue: parts[1]) { navigation.push(r) }
            case "back": navigation.back()
            case "tab": if let tab = NoopTab(rawValue: parts[1]) { navigation.select(tab: tab) }
            case "wait": try? await Task.sleep(for: .seconds(Double(parts[1]) ?? 1))
            case "swipe":
                let (to, seconds, commit): (CGFloat, Double, Bool) = switch parts[1] {
                case "slow": (0.85, 2.0, true)
                case "half": (0.5, 1.2, true)
                case "cancel": (0.4, 1.0, false)
                default: (0.3, 0.15, true)
                }
                swipeBegan()
                let steps = Int(seconds * 60)
                for n in 1...steps {
                    swipeMoved(width * to * CGFloat(n) / CGFloat(steps))
                    try? await Task.sleep(for: .seconds(1.0 / 60))
                }
                if !commit {
                    for n in stride(from: steps, through: 0, by: -2) {
                        swipeMoved(width * to * CGFloat(n) / CGFloat(steps))
                        try? await Task.sleep(for: .seconds(1.0 / 60))
                    }
                }
                swipeEnded(commit, width)
            default: break
            }
        }
    }
    #endif

    private func verifiedSwipeBack(on navigation: NoopNavigation) {
        switch navigation.route {
        case .labs:
            navigation.back(or: .trends)
        case .picker, .review:
            navigation.back(or: .labs)
        case .breathe:
            navigation.back(or: .today)
        case .bcatalog, .bplayer, .bsweep, .bfound:
            navigation.back(or: .breathe)
        case .data:
            navigation.back(or: .settings)
        case .importHistory, .backup:
            navigation.back(or: .data)
        case .reading, .imported, .rejected:

            return
        case .instrumentIndex:
            navigation.back(or: .trends)
        case .instrumentMetric, .instrumentCompare, .instrumentEffects:
            navigation.back(or: .instrumentIndex)
        case .instrumentRaw:
            navigation.back(or: .instrumentIndex)
        case .instrumentCapture:
            navigation.back(or: .instrumentRaw)
        default:

            if !usesCanonicalCanvas {

                if navigation === self.navigation { verifiedBack() }
            } else {
                navigation.handleBackSwipe(
                    startX: 0, translation: CGSize(width: 79, height: 0))
            }
        }
    }
}

private struct NoopVerifiedRouteScreen: View {
    let route: NoopRoute
    var repo: Repository
    let backAction: () -> Void

    private var latest: DailyMetric? { repo.days.last }

    var body: some View {
        NoopScreen {
            VStack(alignment: .leading, spacing: 14) {

                NoopBackHeader(label: route.hidesBottomBar ? (route.act == .effort ? "Session" : "You") : "Today",
                               action: backAction)
                NoopScreenHeader(title, eyebrow: eyebrow)

                if !repo.loaded {
                    NoopHTMLCard {
                        HStack(spacing: 12) {
                            ProgressView().tint(NoopHTMLColor.blue)
                            Text("Loading your local record…")
                                .font(NoopHTMLFont.sans(13.5, weight: .medium))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                        }
                    }
                } else if let latest {
                    recordedCard(latest)
                } else {
                    NoopHTMLCard {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("No recorded measurements")
                                .font(NoopHTMLFont.sans(14.5, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text("This screen will remain empty until a measured, imported, or user-entered value is available.")
                                .font(NoopHTMLFont.sans(12.5))
                                .foregroundStyle(NoopHTMLColor.copy)
                                .lineSpacing(3)
                        }
                    }
                }
            }
        }
    }

    private func recordedCard(_ day: DailyMetric) -> some View {
        NoopHTMLCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    NoopSectionLabel("Local record")
                    Spacer()
                    Text(day.day.noopLocalized)
                        .font(NoopHTMLFont.sans(11))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .monospacedDigit()
                }

                verifiedMetric("Sleep", day.totalSleepMin.map(formatMinutes), unit: "")
                verifiedMetric("Recovery", day.recovery.map { String(Int($0.rounded())) }, unit: "%")
                verifiedMetric("Strain", day.strain.map { $0.formatted(.number.precision(.fractionLength(1))) }, unit: "")
                verifiedMetric("Resting heart rate", day.restingHr.map(String.init), unit: "bpm")
                verifiedMetric("Heart-rate variability", day.avgHrv.map { String(Int($0.rounded())) }, unit: "ms")
                verifiedMetric("Breathing rate", day.respRateBpm.map { $0.formatted(.number.precision(.fractionLength(1))) }, unit: "/min")
                verifiedMetric("Blood oxygen", day.spo2Pct.map { $0.formatted(.number.precision(.fractionLength(0...1))) }, unit: "%")

                verifiedMetric("Skin-temperature deviation", day.skinTempDevC.map {
                    let defaults = UserDefaults.standard
                    let fahrenheit = UnitPrefs.resolveTemperature(
                        system: UnitSystem(rawValue: defaults.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric,
                        override: defaults.string(forKey: UnitPrefs.temperatureKey) ?? "") == .fahrenheit
                    return UnitFormatter.skinTempSignalPhrase($0, fahrenheit: fahrenheit, locale: AppLanguage.activeLocale)
                }, unit: "")

                Text("Values without a recorded source are omitted.")
                    .font(NoopHTMLFont.sans(11.5))
                    .foregroundStyle(NoopHTMLColor.faint)
            }
        }
    }

    @ViewBuilder
    private func verifiedMetric(_ name: String, _ value: String?, unit: String) -> some View {
        if let value {
            HStack(alignment: .firstTextBaseline) {
                Text(name.noopLocalized)
                    .font(NoopHTMLFont.sans(13))
                    .foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                Text(value.noopLocalized)
                    .font(NoopHTMLFont.outfit(20, weight: .light))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                if !unit.isEmpty {
                    Text(unit.noopLocalized)
                        .font(NoopHTMLFont.sans(10.5))
                        .foregroundStyle(NoopHTMLColor.faint)
                }
            }
        }
    }

    private func formatMinutes(_ value: Double) -> String {
        let minutes = max(0, Int(value.rounded()))
        return NoopDurationText.short(minutes: minutes, showZeroHours: true)
    }

    private var eyebrow: String {
        switch route.act {
        case .night: "The night"
        case .day: "The day"
        case .effort: "The strain"
        case .picture: "The bigger picture"
        case .plumbing: "The plumbing"
        case .ages: "Your ages"
        case .svea: "Svea"
        case .goals: "Goals and labs"
        case .instrument: "The instrument"
        case .lift: "The lift"
        case .fitness: "Fitness"
        case .nutrition: "Nutrition"
        }
    }

    private var title: String { route.screenTitle }
}

enum NoopCanonicalGlyphName {
    case today, trends, moon, you, spark
    case cup, drop, plate, glass, heart, bed
    case lungs, bolt, clock, check, bike, walk, run, weight, wave, timer
    case pause, play, stop
    case read, scale, alarm, bell, screen, watch, cloud
    case shield, download, upload, trash, globe, ruler, sparkSingle, camera
    case person, sync, link, copy, share, x, flask, search, file
    case plus, grid, key, chart, gauge, mic, ask, overlay, chat, calendar
}

struct NoopCanonicalGlyph: View {
    let name: NoopCanonicalGlyphName
    var size: CGFloat = 19
    var color: Color = Color(hex: 0x7F8A85)

    var lineWidth: CGFloat = 1.7

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let path = canonicalPath.applying(CGAffineTransform(scaleX: scale, y: scale))
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(
                    lineWidth: lineWidth * scale,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var canonicalPath: Path {
        var path = Path()
        switch name {
        case .today:
            path.move(to: CGPoint(x: 12, y: 3)); path.addLine(to: CGPoint(x: 12, y: 5))
            path.move(to: CGPoint(x: 12, y: 19)); path.addLine(to: CGPoint(x: 12, y: 21))
            path.move(to: CGPoint(x: 4.2, y: 12)); path.addLine(to: CGPoint(x: 2, y: 12))
            path.move(to: CGPoint(x: 22, y: 12)); path.addLine(to: CGPoint(x: 20, y: 12))
            path.move(to: CGPoint(x: 5.6, y: 5.6)); path.addLine(to: CGPoint(x: 4.2, y: 4.2))
            path.move(to: CGPoint(x: 19.8, y: 19.8)); path.addLine(to: CGPoint(x: 18.4, y: 18.4))
            path.move(to: CGPoint(x: 18.4, y: 5.6)); path.addLine(to: CGPoint(x: 19.8, y: 4.2))
            path.move(to: CGPoint(x: 4.2, y: 19.8)); path.addLine(to: CGPoint(x: 5.6, y: 18.4))
            path.addEllipse(in: CGRect(x: 7.5, y: 7.5, width: 9, height: 9))
        case .trends:
            path.move(to: CGPoint(x: 4, y: 18)); path.addLine(to: CGPoint(x: 4, y: 9))
            path.move(to: CGPoint(x: 9.5, y: 18)); path.addLine(to: CGPoint(x: 9.5, y: 5))
            path.move(to: CGPoint(x: 15, y: 18)); path.addLine(to: CGPoint(x: 15, y: 12))
            path.move(to: CGPoint(x: 20.5, y: 18)); path.addLine(to: CGPoint(x: 20.5, y: 9))
        case .moon:
            path.move(to: CGPoint(x: 20, y: 14.5))
            addCircularArc(&path, from: CGPoint(x: 20, y: 14.5), to: CGPoint(x: 9.5, y: 4), radius: 8.5, largeArc: false, sweep: true)
            addCircularArc(&path, from: CGPoint(x: 9.5, y: 4), to: CGPoint(x: 20, y: 14.5), radius: 8.5, largeArc: true, sweep: false)
            path.closeSubpath()
        case .you:
            path.addEllipse(in: CGRect(x: 8.8, y: 4.5, width: 6.4, height: 6.4))
            path.move(to: CGPoint(x: 5.5, y: 19.5))
            path.addCurve(to: CGPoint(x: 12, y: 14.2), control1: CGPoint(x: 5.5, y: 16.2), control2: CGPoint(x: 8.4, y: 14.2))
            path.addCurve(to: CGPoint(x: 18.5, y: 19.5), control1: CGPoint(x: 15.6, y: 14.2), control2: CGPoint(x: 18.5, y: 16.2))
        case .spark:
            path.move(to: CGPoint(x: 12, y: 3.5))
            path.addLine(to: CGPoint(x: 13.9, y: 8.6))
            path.addLine(to: CGPoint(x: 19, y: 10.5))
            path.addLine(to: CGPoint(x: 13.9, y: 12.4))
            path.addLine(to: CGPoint(x: 12, y: 17.5))
            path.addLine(to: CGPoint(x: 10.1, y: 12.4))
            path.addLine(to: CGPoint(x: 5, y: 10.5))
            path.addLine(to: CGPoint(x: 10.1, y: 8.6))
            path.closeSubpath()
            path.move(to: CGPoint(x: 18.5, y: 16.5))
            path.addLine(to: CGPoint(x: 19.3, y: 18.5))
            path.addLine(to: CGPoint(x: 21.3, y: 19.3))
            path.addLine(to: CGPoint(x: 19.3, y: 20.1))
            path.addLine(to: CGPoint(x: 18.5, y: 22.1))
            path.addLine(to: CGPoint(x: 17.7, y: 20.1))
            path.addLine(to: CGPoint(x: 15.7, y: 19.3))
            path.addLine(to: CGPoint(x: 17.7, y: 18.5))
            path.closeSubpath()
        case .watch:
            path.move(to: CGPoint(x: 8.6, y: 4.4)); path.addLine(to: CGPoint(x: 15.4, y: 4.4)); path.addLine(to: CGPoint(x: 16.1, y: 7.5))
            path.move(to: CGPoint(x: 8.6, y: 19.6)); path.addLine(to: CGPoint(x: 15.4, y: 19.6)); path.addLine(to: CGPoint(x: 16.1, y: 16.5))
            path.addEllipse(in: CGRect(x: 6.6, y: 6.6, width: 10.8, height: 10.8))
            path.move(to: CGPoint(x: 12, y: 10)); path.addLine(to: CGPoint(x: 12, y: 12.4)); path.addLine(to: CGPoint(x: 13.8, y: 13.6))
        case .cloud:
            path.move(to: CGPoint(x: 7.6, y: 18)); path.addLine(to: CGPoint(x: 16.8, y: 18))
            path.addCurve(
                to: CGPoint(x: 17.1, y: 11.6),
                control1: CGPoint(x: 19.4, y: 17.8),
                control2: CGPoint(x: 19.6, y: 13.2)
            )
            path.addCurve(
                to: CGPoint(x: 8, y: 9.7),
                control1: CGPoint(x: 14.8, y: 7.2),
                control2: CGPoint(x: 10.3, y: 7.4)
            )
            path.addCurve(
                to: CGPoint(x: 7.6, y: 18),
                control1: CGPoint(x: 3.2, y: 9.8),
                control2: CGPoint(x: 2.7, y: 17.7)
            )
            path.closeSubpath()
        case .cup:
            path.move(to: CGPoint(x: 4.5, y: 8)); path.addLine(to: CGPoint(x: 15.5, y: 8))
            path.addLine(to: CGPoint(x: 15.5, y: 13))
            addCircularArc(&path, from: CGPoint(x: 15.5, y: 13), to: CGPoint(x: 4.5, y: 13), radius: 5.5, largeArc: false, sweep: true)
            path.addLine(to: CGPoint(x: 4.5, y: 8)); path.closeSubpath()
            path.move(to: CGPoint(x: 15.5, y: 9)); path.addLine(to: CGPoint(x: 18, y: 9))
            addCircularArc(&path, from: CGPoint(x: 18, y: 9), to: CGPoint(x: 18, y: 13.8), radius: 2.4, largeArc: false, sweep: true)
            path.addLine(to: CGPoint(x: 15.5, y: 13.8))
            path.move(to: CGPoint(x: 4, y: 20)); path.addLine(to: CGPoint(x: 17, y: 20))
        case .drop:
            path.move(to: CGPoint(x: 12, y: 3.6))
            path.addCurve(to: CGPoint(x: 17, y: 12.3), control1: CGPoint(x: 15.2, y: 7.3), control2: CGPoint(x: 17, y: 9.9))
            addCircularArc(&path, from: CGPoint(x: 17, y: 12.3), to: CGPoint(x: 7, y: 12.3), radius: 5, largeArc: false, sweep: true)
            path.addCurve(to: CGPoint(x: 12, y: 3.6), control1: CGPoint(x: 7, y: 9.9), control2: CGPoint(x: 8.8, y: 7.3))
            path.closeSubpath()
        case .plate:
            path.addEllipse(in: CGRect(x: 4.6, y: 4.6, width: 14.8, height: 14.8))
            path.addEllipse(in: CGRect(x: 9.2, y: 9.2, width: 5.6, height: 5.6))
        case .glass:
            path.move(to: CGPoint(x: 7, y: 4.5)); path.addLine(to: CGPoint(x: 17, y: 4.5))
            path.addLine(to: CGPoint(x: 15.6, y: 11.6))
            addCircularArc(&path, from: CGPoint(x: 15.6, y: 11.6), to: CGPoint(x: 12, y: 14), radius: 3.9, largeArc: false, sweep: true)
            addCircularArc(&path, from: CGPoint(x: 12, y: 14), to: CGPoint(x: 8.4, y: 11.6), radius: 3.9, largeArc: false, sweep: true)
            path.addLine(to: CGPoint(x: 7, y: 4.5)); path.closeSubpath()
            path.move(to: CGPoint(x: 12, y: 14)); path.addLine(to: CGPoint(x: 12, y: 19.5))
            path.move(to: CGPoint(x: 9, y: 19.5)); path.addLine(to: CGPoint(x: 15, y: 19.5))
        case .heart:
            path.move(to: CGPoint(x: 12, y: 20))
            path.addCurve(to: CGPoint(x: 5, y: 10.6), control1: CGPoint(x: 12, y: 20), control2: CGPoint(x: 5, y: 15.4))
            addCircularArc(&path, from: CGPoint(x: 5, y: 10.6), to: CGPoint(x: 12, y: 8), radius: 3.8, largeArc: false, sweep: true)
            addCircularArc(&path, from: CGPoint(x: 12, y: 8), to: CGPoint(x: 19, y: 10.6), radius: 3.8, largeArc: false, sweep: true)
            path.addCurve(to: CGPoint(x: 12, y: 20), control1: CGPoint(x: 19, y: 15.4), control2: CGPoint(x: 12, y: 20))
            path.closeSubpath()
        case .bed:
            path.move(to: CGPoint(x: 3, y: 19)); path.addLine(to: CGPoint(x: 3, y: 13))
            path.addLine(to: CGPoint(x: 16, y: 13))
            path.addCurve(to: CGPoint(x: 20, y: 17), control1: CGPoint(x: 18.7, y: 13), control2: CGPoint(x: 20, y: 14.3))
            path.addLine(to: CGPoint(x: 20, y: 19))
            path.move(to: CGPoint(x: 3, y: 13)); path.addLine(to: CGPoint(x: 3, y: 7))
            path.addEllipse(in: CGRect(x: 5.5, y: 7.5, width: 4, height: 4))
            path.move(to: CGPoint(x: 3, y: 19)); path.addLine(to: CGPoint(x: 20, y: 19))
        case .lungs:
            path.move(to: CGPoint(x: 12, y: 4)); path.addLine(to: CGPoint(x: 12, y: 12))
            path.move(to: CGPoint(x: 8.6, y: 20))
            path.addCurve(to: CGPoint(x: 5, y: 16.6), control1: CGPoint(x: 6.6, y: 20), control2: CGPoint(x: 5, y: 18.6))
            path.addCurve(to: CGPoint(x: 7.5, y: 9.9), control1: CGPoint(x: 5, y: 13.9), control2: CGPoint(x: 5.9, y: 11.5))
            path.addCurve(to: CGPoint(x: 9.6, y: 10.8), control1: CGPoint(x: 8.3, y: 9), control2: CGPoint(x: 9.6, y: 9.6))
            path.addLine(to: CGPoint(x: 9.6, y: 17.7))
            path.addCurve(to: CGPoint(x: 8.6, y: 20), control1: CGPoint(x: 9.6, y: 19), control2: CGPoint(x: 9.1, y: 20))
            path.closeSubpath()
            path.move(to: CGPoint(x: 15.4, y: 20))
            path.addCurve(to: CGPoint(x: 19, y: 16.6), control1: CGPoint(x: 17.4, y: 20), control2: CGPoint(x: 19, y: 18.6))
            path.addCurve(to: CGPoint(x: 16.5, y: 9.9), control1: CGPoint(x: 19, y: 13.9), control2: CGPoint(x: 18.1, y: 11.5))
            path.addCurve(to: CGPoint(x: 14.4, y: 10.8), control1: CGPoint(x: 15.7, y: 9), control2: CGPoint(x: 14.4, y: 9.6))
            path.addLine(to: CGPoint(x: 14.4, y: 17.7))
            path.addCurve(to: CGPoint(x: 15.4, y: 20), control1: CGPoint(x: 14.4, y: 19), control2: CGPoint(x: 14.9, y: 20))
            path.closeSubpath()
        case .bolt:
            path.move(to: CGPoint(x: 13.2, y: 3)); path.addLine(to: CGPoint(x: 6, y: 13.6))
            path.addLine(to: CGPoint(x: 10.6, y: 13.6)); path.addLine(to: CGPoint(x: 9.8, y: 21))
            path.addLine(to: CGPoint(x: 17.4, y: 10.2)); path.addLine(to: CGPoint(x: 12.7, y: 10.2))
            path.closeSubpath()
        case .clock:
            path.move(to: CGPoint(x: 12, y: 7.6)); path.addLine(to: CGPoint(x: 12, y: 12.5)); path.addLine(to: CGPoint(x: 15, y: 14.5))
            path.addEllipse(in: CGRect(x: 4.4, y: 4.4, width: 15.2, height: 15.2))
        case .check:
            path.move(to: CGPoint(x: 5, y: 12.8)); path.addLine(to: CGPoint(x: 9.6, y: 17.4)); path.addLine(to: CGPoint(x: 19, y: 7.6))
        case .bike:
            path.addEllipse(in: CGRect(x: 3.5, y: 12.5, width: 6, height: 6))
            path.addEllipse(in: CGRect(x: 14.5, y: 12.5, width: 6, height: 6))
            path.move(to: CGPoint(x: 6.8, y: 15.5)); path.addLine(to: CGPoint(x: 11.6, y: 15.5)); path.addLine(to: CGPoint(x: 14.6, y: 8.3))
            path.move(to: CGPoint(x: 12.4, y: 8.3)); path.addLine(to: CGPoint(x: 16.5, y: 8.3)); path.addLine(to: CGPoint(x: 17.9, y: 15.5))
            path.move(to: CGPoint(x: 9.4, y: 8.3)); path.addLine(to: CGPoint(x: 13.4, y: 8.3))
        case .walk:
            path.addEllipse(in: CGRect(x: 11.8, y: 4.2, width: 2.8, height: 2.8))
            path.move(to: CGPoint(x: 12.4, y: 8.6)); path.addLine(to: CGPoint(x: 10, y: 13.2)); path.addLine(to: CGPoint(x: 12.7, y: 14.8)); path.addLine(to: CGPoint(x: 13.3, y: 20))
            path.move(to: CGPoint(x: 10, y: 13.2)); path.addLine(to: CGPoint(x: 8, y: 20))
            path.move(to: CGPoint(x: 14.4, y: 10.2)); path.addLine(to: CGPoint(x: 17.2, y: 12))
        case .calendar:
            path.addRoundedRect(in: CGRect(x: 4, y: 5.5, width: 16, height: 14.5), cornerSize: CGSize(width: 2.5, height: 2.5))
            path.move(to: CGPoint(x: 4, y: 10)); path.addLine(to: CGPoint(x: 20, y: 10))
            path.move(to: CGPoint(x: 8.5, y: 3.5)); path.addLine(to: CGPoint(x: 8.5, y: 7))
            path.move(to: CGPoint(x: 15.5, y: 3.5)); path.addLine(to: CGPoint(x: 15.5, y: 7))
        case .run:
            path.addEllipse(in: CGRect(x: 14, y: 3, width: 3, height: 3))
            path.move(to: CGPoint(x: 13.6, y: 8)); path.addLine(to: CGPoint(x: 11, y: 13))
            path.addLine(to: CGPoint(x: 14.2, y: 15.4)); path.addLine(to: CGPoint(x: 13.2, y: 20.5))
            path.move(to: CGPoint(x: 11, y: 13)); path.addLine(to: CGPoint(x: 8.6, y: 16.4)); path.addLine(to: CGPoint(x: 4.8, y: 16.8))
            path.move(to: CGPoint(x: 13.6, y: 8)); path.addLine(to: CGPoint(x: 16.4, y: 11.2)); path.addLine(to: CGPoint(x: 19.4, y: 10.6))
            path.move(to: CGPoint(x: 13.6, y: 8)); path.addLine(to: CGPoint(x: 10, y: 9)); path.addLine(to: CGPoint(x: 7.8, y: 11.8))
        case .weight:
            path.move(to: CGPoint(x: 4, y: 9)); path.addLine(to: CGPoint(x: 4, y: 15))
            path.move(to: CGPoint(x: 7, y: 6.5)); path.addLine(to: CGPoint(x: 7, y: 17.5))
            path.move(to: CGPoint(x: 17, y: 6.5)); path.addLine(to: CGPoint(x: 17, y: 17.5))
            path.move(to: CGPoint(x: 20, y: 9)); path.addLine(to: CGPoint(x: 20, y: 15))
            path.move(to: CGPoint(x: 7, y: 12)); path.addLine(to: CGPoint(x: 17, y: 12))
        case .wave:
            path.move(to: CGPoint(x: 3, y: 10))
            path.addCurve(to: CGPoint(x: 9, y: 10), control1: CGPoint(x: 5, y: 8), control2: CGPoint(x: 7, y: 12))
            path.addCurve(to: CGPoint(x: 15, y: 10), control1: CGPoint(x: 11, y: 8), control2: CGPoint(x: 13, y: 12))
            path.addCurve(to: CGPoint(x: 21, y: 10), control1: CGPoint(x: 17, y: 8), control2: CGPoint(x: 19, y: 12))
            path.move(to: CGPoint(x: 3, y: 16))
            path.addCurve(to: CGPoint(x: 9, y: 16), control1: CGPoint(x: 5, y: 14), control2: CGPoint(x: 7, y: 18))
            path.addCurve(to: CGPoint(x: 15, y: 16), control1: CGPoint(x: 11, y: 14), control2: CGPoint(x: 13, y: 18))
            path.addCurve(to: CGPoint(x: 21, y: 16), control1: CGPoint(x: 17, y: 14), control2: CGPoint(x: 19, y: 18))
        case .timer:
            path.move(to: CGPoint(x: 12, y: 7.6)); path.addLine(to: CGPoint(x: 12, y: 12.5)); path.addLine(to: CGPoint(x: 15, y: 14.5))
            path.addEllipse(in: CGRect(x: 4.4, y: 4.4, width: 15.2, height: 15.2))
            path.move(to: CGPoint(x: 9.6, y: 2.6)); path.addLine(to: CGPoint(x: 14.4, y: 2.6))
        case .pause:
            path.move(to: CGPoint(x: 9.5, y: 6)); path.addLine(to: CGPoint(x: 9.5, y: 18))
            path.move(to: CGPoint(x: 14.5, y: 6)); path.addLine(to: CGPoint(x: 14.5, y: 18))
        case .play:
            path.move(to: CGPoint(x: 8.5, y: 5.5)); path.addLine(to: CGPoint(x: 18, y: 12)); path.addLine(to: CGPoint(x: 8.5, y: 18.5)); path.closeSubpath()
        case .stop:
            path.addRect(CGRect(x: 7.5, y: 7.5, width: 9, height: 9))
        case .read:
            path.move(to: CGPoint(x: 5, y: 4.5)); path.addLine(to: CGPoint(x: 11, y: 4.5))
            path.addCurve(to: CGPoint(x: 13, y: 6.5), control1: CGPoint(x: 12.1, y: 4.5), control2: CGPoint(x: 13, y: 5.4))
            path.addLine(to: CGPoint(x: 13, y: 20))
            path.addCurve(to: CGPoint(x: 11.4, y: 18.4), control1: CGPoint(x: 13, y: 19.1), control2: CGPoint(x: 12.3, y: 18.4))
            path.addLine(to: CGPoint(x: 5, y: 18.4)); path.closeSubpath()
            path.move(to: CGPoint(x: 19, y: 4.5)); path.addLine(to: CGPoint(x: 14.6, y: 4.5))
            path.addCurve(to: CGPoint(x: 12.6, y: 6.5), control1: CGPoint(x: 13.5, y: 4.5), control2: CGPoint(x: 12.6, y: 5.4))
            path.addLine(to: CGPoint(x: 12.6, y: 20))
            path.addCurve(to: CGPoint(x: 14.2, y: 18.4), control1: CGPoint(x: 12.6, y: 19.1), control2: CGPoint(x: 13.3, y: 18.4))
            path.addLine(to: CGPoint(x: 19, y: 18.4)); path.closeSubpath()
        case .scale:
            path.move(to: CGPoint(x: 12, y: 4.5)); path.addLine(to: CGPoint(x: 12, y: 19.5))
            path.move(to: CGPoint(x: 4.5, y: 19.5)); path.addLine(to: CGPoint(x: 19.5, y: 19.5))
            path.move(to: CGPoint(x: 7, y: 8.5)); path.addLine(to: CGPoint(x: 4, y: 14)); path.addLine(to: CGPoint(x: 10, y: 14)); path.closeSubpath()
            path.move(to: CGPoint(x: 17, y: 8.5)); path.addLine(to: CGPoint(x: 14, y: 14)); path.addLine(to: CGPoint(x: 20, y: 14)); path.closeSubpath()
            path.move(to: CGPoint(x: 7, y: 8.5)); path.addLine(to: CGPoint(x: 12, y: 7)); path.addLine(to: CGPoint(x: 17, y: 8.5))
        case .alarm:
            path.move(to: CGPoint(x: 12, y: 8.6)); path.addLine(to: CGPoint(x: 12, y: 13)); path.addLine(to: CGPoint(x: 15, y: 14.7))
            path.addEllipse(in: CGRect(x: 4, y: 5.2, width: 16, height: 16))
            path.move(to: CGPoint(x: 5.4, y: 3.4)); path.addLine(to: CGPoint(x: 3.2, y: 5.2))
            path.move(to: CGPoint(x: 18.6, y: 3.4)); path.addLine(to: CGPoint(x: 20.8, y: 5.2))
        case .bell:
            path.move(to: CGPoint(x: 18, y: 15.2)); path.addLine(to: CGPoint(x: 18, y: 11))
            path.addCurve(to: CGPoint(x: 6, y: 11), control1: CGPoint(x: 18, y: 3), control2: CGPoint(x: 6, y: 3))
            path.addLine(to: CGPoint(x: 6, y: 15.2)); path.addLine(to: CGPoint(x: 4.4, y: 17.6)); path.addLine(to: CGPoint(x: 19.6, y: 17.6)); path.closeSubpath()
            path.move(to: CGPoint(x: 10, y: 20.4)); path.addCurve(to: CGPoint(x: 14, y: 20.4), control1: CGPoint(x: 10.7, y: 22.4), control2: CGPoint(x: 13.3, y: 22.4))
        case .screen:
            path.addRect(CGRect(x: 4, y: 5.5, width: 16, height: 9.5))
            path.move(to: CGPoint(x: 9.5, y: 19.5)); path.addLine(to: CGPoint(x: 14.5, y: 19.5))
            path.move(to: CGPoint(x: 12, y: 15)); path.addLine(to: CGPoint(x: 12, y: 19.5))
        case .shield:
            path.move(to: CGPoint(x: 12, y: 3.5)); path.addLine(to: CGPoint(x: 5.5, y: 6))
            path.addLine(to: CGPoint(x: 5.5, y: 12))
            path.addCurve(to: CGPoint(x: 12, y: 20.5), control1: CGPoint(x: 5.5, y: 16), control2: CGPoint(x: 8.3, y: 18.9))
            path.addCurve(to: CGPoint(x: 18.5, y: 12), control1: CGPoint(x: 15.7, y: 18.9), control2: CGPoint(x: 18.5, y: 16))
            path.addLine(to: CGPoint(x: 18.5, y: 6)); path.closeSubpath()
        case .download:
            path.move(to: CGPoint(x: 12, y: 4.6)); path.addLine(to: CGPoint(x: 12, y: 14.4))
            path.move(to: CGPoint(x: 8.2, y: 11)); path.addLine(to: CGPoint(x: 12, y: 14.8)); path.addLine(to: CGPoint(x: 15.8, y: 11))
            path.move(to: CGPoint(x: 5, y: 19.4)); path.addLine(to: CGPoint(x: 19, y: 19.4))
        case .upload:
            path.move(to: CGPoint(x: 12, y: 19.4)); path.addLine(to: CGPoint(x: 12, y: 9.6))
            path.move(to: CGPoint(x: 8.2, y: 13)); path.addLine(to: CGPoint(x: 12, y: 9.2)); path.addLine(to: CGPoint(x: 15.8, y: 13))
            path.move(to: CGPoint(x: 5, y: 4.6)); path.addLine(to: CGPoint(x: 19, y: 4.6))
        case .trash:
            path.move(to: CGPoint(x: 5.5, y: 7.5)); path.addLine(to: CGPoint(x: 18.5, y: 7.5))
            path.move(to: CGPoint(x: 9.6, y: 7.5)); path.addLine(to: CGPoint(x: 9.6, y: 5.3)); path.addLine(to: CGPoint(x: 14.4, y: 5.3)); path.addLine(to: CGPoint(x: 14.4, y: 7.5))
            path.move(to: CGPoint(x: 7.2, y: 7.5)); path.addLine(to: CGPoint(x: 8.1, y: 19.5)); path.addLine(to: CGPoint(x: 15.9, y: 19.5)); path.addLine(to: CGPoint(x: 16.8, y: 7.5))
            path.move(to: CGPoint(x: 10.6, y: 11)); path.addLine(to: CGPoint(x: 10.6, y: 16))
            path.move(to: CGPoint(x: 13.4, y: 11)); path.addLine(to: CGPoint(x: 13.4, y: 16))
        case .globe:
            path.addEllipse(in: CGRect(x: 4, y: 4, width: 16, height: 16))
            path.move(to: CGPoint(x: 4.4, y: 12)); path.addLine(to: CGPoint(x: 19.6, y: 12))
            path.move(to: CGPoint(x: 12, y: 4))
            path.addCurve(to: CGPoint(x: 15.3, y: 12), control1: CGPoint(x: 14.2, y: 6.3), control2: CGPoint(x: 15.3, y: 9))
            path.addCurve(to: CGPoint(x: 12, y: 20), control1: CGPoint(x: 15.3, y: 15), control2: CGPoint(x: 14.2, y: 17.7))
            path.addCurve(to: CGPoint(x: 8.7, y: 12), control1: CGPoint(x: 9.8, y: 17.7), control2: CGPoint(x: 8.7, y: 15))
            path.addCurve(to: CGPoint(x: 12, y: 4), control1: CGPoint(x: 8.7, y: 9), control2: CGPoint(x: 9.8, y: 6.3))
        case .ruler:
            path.move(to: CGPoint(x: 4, y: 14.6)); path.addLine(to: CGPoint(x: 14.6, y: 4)); path.addLine(to: CGPoint(x: 20, y: 9.4)); path.addLine(to: CGPoint(x: 9.4, y: 20)); path.closeSubpath()
            path.move(to: CGPoint(x: 8, y: 10.6)); path.addLine(to: CGPoint(x: 10, y: 12.6))
            path.move(to: CGPoint(x: 11, y: 7.6)); path.addLine(to: CGPoint(x: 13, y: 9.6))
        case .sparkSingle:
            path.move(to: CGPoint(x: 12, y: 3.5)); path.addLine(to: CGPoint(x: 13.6, y: 9))
            path.addLine(to: CGPoint(x: 19, y: 10.6)); path.addLine(to: CGPoint(x: 13.6, y: 12))
            path.addLine(to: CGPoint(x: 12, y: 17.5)); path.addLine(to: CGPoint(x: 10.4, y: 12))
            path.addLine(to: CGPoint(x: 5, y: 10.6)); path.addLine(to: CGPoint(x: 10.4, y: 9)); path.closeSubpath()
        case .camera:
            path.move(to: CGPoint(x: 4.5, y: 8.4)); path.addLine(to: CGPoint(x: 7.5, y: 8.4)); path.addLine(to: CGPoint(x: 8.9, y: 6.4))
            path.addLine(to: CGPoint(x: 15.1, y: 6.4)); path.addLine(to: CGPoint(x: 16.5, y: 8.4)); path.addLine(to: CGPoint(x: 19.5, y: 8.4))
            path.addLine(to: CGPoint(x: 19.5, y: 18.4)); path.addLine(to: CGPoint(x: 4.5, y: 18.4)); path.closeSubpath()
            path.addEllipse(in: CGRect(x: 8.8, y: 10.4, width: 6.4, height: 6.4))
        case .person:
            path.addEllipse(in: CGRect(x: 8.6, y: 4.2, width: 6.8, height: 6.8))
            path.move(to: CGPoint(x: 5, y: 20))
            path.addCurve(to: CGPoint(x: 12, y: 14.4), control1: CGPoint(x: 5, y: 16.5), control2: CGPoint(x: 8.1, y: 14.4))
            path.addCurve(to: CGPoint(x: 19, y: 20), control1: CGPoint(x: 15.9, y: 14.4), control2: CGPoint(x: 19, y: 16.5))
        case .sync:
            path.move(to: CGPoint(x: 19.4, y: 12))
            addCircularArc(&path, from: CGPoint(x: 19.4, y: 12), to: CGPoint(x: 6.7, y: 17.2), radius: 7.4, largeArc: false, sweep: true)
            path.move(to: CGPoint(x: 4.6, y: 12))
            addCircularArc(&path, from: CGPoint(x: 4.6, y: 12), to: CGPoint(x: 17.3, y: 6.8), radius: 7.4, largeArc: false, sweep: true)
            path.move(to: CGPoint(x: 17.3, y: 4)); path.addLine(to: CGPoint(x: 17.3, y: 7)); path.addLine(to: CGPoint(x: 14.3, y: 7))
            path.move(to: CGPoint(x: 6.7, y: 20)); path.addLine(to: CGPoint(x: 6.7, y: 17)); path.addLine(to: CGPoint(x: 9.7, y: 17))
        case .link:
            path.move(to: CGPoint(x: 10, y: 13.6))
            addCircularArc(&path, from: CGPoint(x: 10, y: 13.6), to: CGPoint(x: 15.1, y: 13.6), radius: 3.6, largeArc: false, sweep: false)
            path.addLine(to: CGPoint(x: 17.7, y: 11))
            addCircularArc(&path, from: CGPoint(x: 17.7, y: 11), to: CGPoint(x: 12.6, y: 5.9), radius: 3.6, largeArc: false, sweep: false)
            path.addLine(to: CGPoint(x: 11.6, y: 6.9))
            path.move(to: CGPoint(x: 14, y: 10.4))
            addCircularArc(&path, from: CGPoint(x: 14, y: 10.4), to: CGPoint(x: 8.9, y: 10.4), radius: 3.6, largeArc: false, sweep: false)
            path.addLine(to: CGPoint(x: 6.3, y: 13))
            addCircularArc(&path, from: CGPoint(x: 6.3, y: 13), to: CGPoint(x: 11.4, y: 18.1), radius: 3.6, largeArc: false, sweep: false)
            path.addLine(to: CGPoint(x: 12.4, y: 17.1))
        case .copy:
            path.move(to: CGPoint(x: 9, y: 9)); path.addLine(to: CGPoint(x: 9, y: 5.5)); path.addLine(to: CGPoint(x: 19, y: 5.5)); path.addLine(to: CGPoint(x: 19, y: 16)); path.addLine(to: CGPoint(x: 15.5, y: 16))
            path.addRect(CGRect(x: 5, y: 8.5, width: 10, height: 10.5))
        case .share:
            path.move(to: CGPoint(x: 12, y: 15.4)); path.addLine(to: CGPoint(x: 12, y: 4.6))
            path.move(to: CGPoint(x: 8.4, y: 8)); path.addLine(to: CGPoint(x: 12, y: 4.6)); path.addLine(to: CGPoint(x: 15.6, y: 8))
            path.move(to: CGPoint(x: 5.4, y: 13.6)); path.addLine(to: CGPoint(x: 5.4, y: 19)); path.addLine(to: CGPoint(x: 18.6, y: 19)); path.addLine(to: CGPoint(x: 18.6, y: 13.6))
        case .x:
            path.addEllipse(in: CGRect(x: 4.4, y: 4.4, width: 15.2, height: 15.2))
            path.move(to: CGPoint(x: 9.2, y: 9.2)); path.addLine(to: CGPoint(x: 14.8, y: 14.8))
            path.move(to: CGPoint(x: 14.8, y: 9.2)); path.addLine(to: CGPoint(x: 9.2, y: 14.8))
        case .flask:
            path.move(to: CGPoint(x: 9.4, y: 4)); path.addLine(to: CGPoint(x: 14.6, y: 4))
            path.move(to: CGPoint(x: 10.2, y: 4)); path.addLine(to: CGPoint(x: 10.2, y: 9.2)); path.addLine(to: CGPoint(x: 5.8, y: 18.2))
            path.addCurve(to: CGPoint(x: 7, y: 20.2), control1: CGPoint(x: 5.4, y: 19), control2: CGPoint(x: 6, y: 20.2))
            path.addLine(to: CGPoint(x: 17, y: 20.2))
            path.addCurve(to: CGPoint(x: 18.2, y: 18.2), control1: CGPoint(x: 18, y: 20.2), control2: CGPoint(x: 18.6, y: 19))
            path.addLine(to: CGPoint(x: 13.8, y: 9.2)); path.addLine(to: CGPoint(x: 13.8, y: 4))
            path.move(to: CGPoint(x: 8.4, y: 14.6)); path.addLine(to: CGPoint(x: 15.6, y: 14.6))
        case .search:
            path.addEllipse(in: CGRect(x: 4.6, y: 4.6, width: 12.8, height: 12.8))
            path.move(to: CGPoint(x: 15.6, y: 15.6)); path.addLine(to: CGPoint(x: 19.6, y: 19.6))
        case .file:
            path.move(to: CGPoint(x: 6.5, y: 4)); path.addLine(to: CGPoint(x: 13.5, y: 4)); path.addLine(to: CGPoint(x: 18, y: 8.5))
            path.addLine(to: CGPoint(x: 18, y: 20)); path.addLine(to: CGPoint(x: 6.5, y: 20)); path.closeSubpath()
            path.move(to: CGPoint(x: 13.2, y: 4)); path.addLine(to: CGPoint(x: 13.2, y: 9)); path.addLine(to: CGPoint(x: 17.8, y: 9))
        case .plus:
            path.move(to: CGPoint(x: 12, y: 5.4)); path.addLine(to: CGPoint(x: 12, y: 18.6))
            path.move(to: CGPoint(x: 5.4, y: 12)); path.addLine(to: CGPoint(x: 18.6, y: 12))
        case .grid:
            path.addRect(CGRect(x: 4.6, y: 4.6, width: 6, height: 6))
            path.addRect(CGRect(x: 13.4, y: 4.6, width: 6, height: 6))
            path.addRect(CGRect(x: 4.6, y: 13.4, width: 6, height: 6))
            path.addRect(CGRect(x: 13.4, y: 13.4, width: 6, height: 6))
        case .key:
            path.move(to: CGPoint(x: 15.4, y: 4.6))
            addCircularArc(&path, from: CGPoint(x: 15.4, y: 4.6), to: CGPoint(x: 12.2, y: 12.5), radius: 4.6, largeArc: true, sweep: false)
            path.addLine(to: CGPoint(x: 11, y: 13.7)); path.addLine(to: CGPoint(x: 9.4, y: 13.5)); path.addLine(to: CGPoint(x: 9.1, y: 15.2))
            path.addLine(to: CGPoint(x: 7.4, y: 15.4)); path.addLine(to: CGPoint(x: 7.6, y: 17.1)); path.addLine(to: CGPoint(x: 5.8, y: 17.4))
            path.addLine(to: CGPoint(x: 4.5, y: 18.7)); path.addLine(to: CGPoint(x: 4.5, y: 20.1)); path.addLine(to: CGPoint(x: 6.9, y: 20.1)); path.addLine(to: CGPoint(x: 14, y: 13))
            addCircularArc(&path, from: CGPoint(x: 14, y: 13), to: CGPoint(x: 15.4, y: 4.6), radius: 4.6, largeArc: true, sweep: false)
            path.move(to: CGPoint(x: 16.6, y: 8.2)); path.addLine(to: CGPoint(x: 16.61, y: 8.2))
        case .chart:
            path.move(to: CGPoint(x: 4.6, y: 4.6)); path.addLine(to: CGPoint(x: 4.6, y: 19.4)); path.addLine(to: CGPoint(x: 19.4, y: 19.4))
            path.move(to: CGPoint(x: 8, y: 16.4)); path.addLine(to: CGPoint(x: 8, y: 11))
            path.move(to: CGPoint(x: 12, y: 16.4)); path.addLine(to: CGPoint(x: 12, y: 7.6))
            path.move(to: CGPoint(x: 16, y: 16.4)); path.addLine(to: CGPoint(x: 16, y: 13))
        case .gauge:
            path.move(to: CGPoint(x: 4.6, y: 17.4))
            addCircularArc(&path, from: CGPoint(x: 4.6, y: 17.4), to: CGPoint(x: 19.4, y: 17.4), radius: 8, largeArc: true, sweep: true)
            path.move(to: CGPoint(x: 12, y: 12.4)); path.addLine(to: CGPoint(x: 15.4, y: 9))
        case .mic:
            path.addRoundedRect(
                in: CGRect(x: 9.2, y: 4, width: 5.6, height: 10),
                cornerSize: CGSize(width: 2.8, height: 2.8)
            )
            path.move(to: CGPoint(x: 5.8, y: 11.6))
            addCircularArc(&path, from: CGPoint(x: 5.8, y: 11.6), to: CGPoint(x: 18.2, y: 11.6), radius: 6.2, largeArc: false, sweep: true)
            path.move(to: CGPoint(x: 12, y: 17.8)); path.addLine(to: CGPoint(x: 12, y: 20.2))
            path.move(to: CGPoint(x: 9.2, y: 20.2)); path.addLine(to: CGPoint(x: 14.8, y: 20.2))
        case .ask:
            path.addEllipse(in: CGRect(x: 4.4, y: 4.4, width: 12.4, height: 12.4))
            path.move(to: CGPoint(x: 15.2, y: 15.2)); path.addLine(to: CGPoint(x: 20, y: 20))
        case .overlay:
            path.move(to: CGPoint(x: 3, y: 16.4))
            path.addCurve(to: CGPoint(x: 11.6, y: 7.4), control1: CGPoint(x: 6.4, y: 16.4), control2: CGPoint(x: 7.6, y: 7.4))
            path.addCurve(to: CGPoint(x: 20, y: 13.8), control1: CGPoint(x: 15.6, y: 7.4), control2: CGPoint(x: 16.4, y: 13.8))
            path.move(to: CGPoint(x: 3, y: 8.6))
            path.addCurve(to: CGPoint(x: 11.6, y: 17.6), control1: CGPoint(x: 6.4, y: 8.6), control2: CGPoint(x: 7.6, y: 17.6))
        case .chat:
            path.move(to: CGPoint(x: 12, y: 4.4))
            path.addCurve(to: CGPoint(x: 4.4, y: 10.4), control1: CGPoint(x: 7.7, y: 4.4), control2: CGPoint(x: 4.4, y: 7))
            path.addCurve(to: CGPoint(x: 7.4, y: 15.3), control1: CGPoint(x: 4.4, y: 12.4), control2: CGPoint(x: 5.6, y: 14.2))
            path.addLine(to: CGPoint(x: 6.6, y: 19)); path.addLine(to: CGPoint(x: 10.3, y: 17))
            path.addCurve(to: CGPoint(x: 12, y: 17.2), control1: CGPoint(x: 10.9, y: 17.1), control2: CGPoint(x: 11.5, y: 17.2))
            path.addCurve(to: CGPoint(x: 19.6, y: 11.3), control1: CGPoint(x: 16.3, y: 17.2), control2: CGPoint(x: 19.6, y: 14.6))
            path.addCurve(to: CGPoint(x: 12, y: 4.4), control1: CGPoint(x: 19.6, y: 7.9), control2: CGPoint(x: 16.3, y: 4.4))
        }
        return path
    }

    private func addCircularArc(
        _ path: inout Path,
        from start: CGPoint,
        to end: CGPoint,
        radius requestedRadius: CGFloat,
        largeArc: Bool,
        sweep: Bool
    ) {
        let halfDX = (start.x - end.x) / 2
        let halfDY = (start.y - end.y) / 2
        let chordFactor = sqrt(halfDX * halfDX + halfDY * halfDY) / requestedRadius
        let radius = requestedRadius * max(1, chordFactor)
        let numerator = max(0, radius * radius - halfDX * halfDX - halfDY * halfDY)
        let denominator = max(.leastNonzeroMagnitude, halfDX * halfDX + halfDY * halfDY)
        let sign: CGFloat = largeArc == sweep ? -1 : 1
        let coefficient = sign * sqrt(numerator / denominator)
        let center = CGPoint(
            x: (start.x + end.x) / 2 + coefficient * halfDY,
            y: (start.y + end.y) / 2 - coefficient * halfDX
        )

        let startAngle = atan2((start.y - center.y) / radius, (start.x - center.x) / radius)
        var delta = atan2(
            (start.x - center.x) * (end.y - center.y) - (start.y - center.y) * (end.x - center.x),
            (start.x - center.x) * (end.x - center.x) + (start.y - center.y) * (end.y - center.y)
        )
        if sweep, delta < 0 { delta += 2 * .pi }
        if !sweep, delta > 0 { delta -= 2 * .pi }

        let segmentCount = max(1, Int(ceil(abs(delta) / (.pi / 2))))
        let segmentDelta = delta / CGFloat(segmentCount)
        for index in 0..<segmentCount {
            let angle0 = startAngle + CGFloat(index) * segmentDelta
            let angle1 = angle0 + segmentDelta
            let alpha = 4 / 3 * tan(segmentDelta / 4)
            let point0 = CGPoint(x: center.x + radius * cos(angle0), y: center.y + radius * sin(angle0))
            let point1 = CGPoint(x: center.x + radius * cos(angle1), y: center.y + radius * sin(angle1))
            let control0 = CGPoint(x: point0.x - alpha * radius * sin(angle0), y: point0.y + alpha * radius * cos(angle0))
            let control1 = CGPoint(x: point1.x + alpha * radius * sin(angle1), y: point1.y - alpha * radius * cos(angle1))
            path.addCurve(to: point1, control1: control0, control2: control1)
        }
    }
}

struct NoopBottomNavigation: View {

    static let height: CGFloat = 62
    static let edge: CGFloat = 21

    @ObservedObject private var ageTone = NoopAgeTone.shared
    var navigation: NoopNavigation

    var bare = false

    var reveal: Double = 1
    var reduceMotion = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var pill
    @AppStorage(NoopAISwitches.companionKey) private var companionOn = false
    @AppStorage(NoopAISwitches.biscuitKey) private var biscuitOn = false

    @AppStorage(NoopFourthTab.key) private var fourthTabRaw = NoopFourthTab.nutrition.rawValue
    @AppStorage(NoopFood.key) private var foodOn = true

    @State private var heldPlus = false

    @State private var scrubTab: NoopTab?

    @State private var dragX: CGFloat?

    @State private var slid = false

    @State private var lensStretch: CGFloat = 0
    @State private var barWidth: CGFloat = 0
    private var slotWidth: CGFloat { max(1, (barWidth - 12) / 5) }

    var body: some View {

        HStack(spacing: 0) {
            tab(.today).modifier(slotReveal(0))
            tab(.trends).modifier(slotReveal(1))
            biscuitSlot.modifier(slotReveal(2))
            tab(.fitness).modifier(slotReveal(3))
            tab(.nutrition).modifier(slotReveal(4))
        }

        .frame(height: Self.height - 12)
        .background(alignment: .leading) {
            if let dragX {

                let width = slotWidth + 14 + lensStretch
                lens(tint: tint(selected: true))
                    .frame(width: width, height: 58 - lensStretch * 0.25)
                    .matchedGeometryEffect(id: "pill", in: pill)

                    .position(x: dragX - 6, y: 21)
                    .allowsHitTesting(false)
            }
        }
        .padding(6)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .simultaneousGesture(scrub)
        .sensoryFeedback(.selection, trigger: scrubTab)
        .popoverTip(NoopTabBarDragTip(), arrowEdge: .bottom)

        .onChange(of: navigation.addSheetPresented || navigation.overlay != nil, initial: true) { _, covered in
            NoopTabBarDragTip.barInView = !covered
        }
        .modifier(NoopGlassBar(reduceTransparency: reduceTransparency, enabled: !bare))
        .shadow(color: .black.opacity(bare ? 0 : 0.42), radius: 13, y: 8)
        .noopAnimation(NoopMotion.pop, value: navigation.selectedTab)
    }

    private func tabAt(_ x: CGFloat) -> NoopTab? {
        guard barWidth > 12 else { return nil }
        let slot = Int(((x - 6) / ((barWidth - 12) / 5)).rounded(.down))
        switch max(0, min(4, slot)) {
        case 0: return .today
        case 1: return .trends
        case 3: return .fitness
        case 4: return .nutrition
        default: return nil
        }
    }

    private func nearestTab(_ x: CGFloat) -> NoopTab {
        if let tab = tabAt(x) { return tab }
        return x < barWidth / 2 ? .trends : .fitness
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .onChanged { value in

                guard tabAt(value.startLocation.x) != nil || dragX != nil else { return }
                let x = min(max(6 + slotWidth / 2, value.location.x), barWidth - 6 - slotWidth / 2)
                if dragX == nil {
                    slid = true

                    noopWithAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8)) { dragX = x }
                } else {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { dragX = x }
                }

                let stretch = reduceMotion ? 0 : min(26, abs(value.velocity.width) / 60)
                noopWithAnimation(.spring(response: 0.22, dampingFraction: 0.75)) { lensStretch = stretch }
                let over = tabAt(x)
                if over != scrubTab, over != nil { scrubTab = over }
            }
            .onEnded { value in
                guard dragX != nil else { return }

                let target = nearestTab(min(max(0, value.predictedEndLocation.x), barWidth))
                noopWithAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.74)) {
                    dragX = nil
                    lensStretch = 0
                    scrubTab = nil
                    if target != navigation.selectedTab || navigation.route != target.root || navigation.route.act == .svea { navigation.select(tab: target) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { slid = false }
            }
    }

    @ViewBuilder private func lens(tint: Color) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            Color.clear
                .glassEffect(.clear.tint(tint.opacity(0.12)).interactive(), in: Capsule())
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
        } else {
            pillShape(tint: tint).scaleEffect(1.14).shadow(color: .black.opacity(0.25), radius: 8, y: 4)
        }
    }

    private func magnification(_ tab: NoopTab) -> CGFloat {
        guard let dragX, !reduceMotion else { return 1 }
        let index: CGFloat = switch tab { case .today: 0; case .trends: 1; case .fitness: 3; default: 4 }
        let centre = 6 + slotWidth * (index + 0.5)
        return 1 + 0.3 * max(0, 1 - abs(dragX - centre) / slotWidth)
    }

    private func pillShape(tint: Color) -> some View {
        RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0.14)], startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), tint.opacity(0.22)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
            )
            .shadow(color: tint.opacity(0.35), radius: 10, y: 2)
    }

    private func slotReveal(_ index: Int) -> NoopSlotReveal {
        let start = Double(index) * 0.075
        let local = min(1, max(0, (reveal - start) / 0.7))
        return NoopSlotReveal(amount: NoopMorphingBottomBar.ease(local), reduceMotion: reduceMotion)
    }

    @ViewBuilder private var biscuitSlot: some View {
        if companionOn && biscuitOn {
            NoopTabBiscuit(navigation: navigation)
                .frame(maxWidth: .infinity)
        } else {
            plusButton
        }
    }

    private var onSvea: Bool { navigation.route.act == .svea }

    private var plusButton: some View {
        Button {
            if heldPlus {
                heldPlus = false
            } else if onSvea {
                NoopHaptics.play(.settle)
                navigation.closeSvea()
            } else {
                navigation.plus()
            }
        } label: {
            Text("+")
                .font(NoopHTMLFont.outfit(23, weight: .light))
                .offset(y: -1)
                .rotationEffect(.degrees(onSvea ? 45 : 0))
                .animation(NoopMotion.reveal, value: onSvea)
                .foregroundStyle(NoopHTMLColor.blueInk)
                .frame(width: 44, height: 44)
                .background(NoopHTMLColor.blue, in: Circle())
                .shadow(color: NoopHTMLColor.blue.opacity(0.4), radius: 7, y: 4)
        }
        .buttonStyle(NoopHTMLPressStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in
            guard companionOn, !onSvea else { return }
            heldPlus = true
            NoopHaptics.play(.settle)
            navigation.reset(to: .coach)
            navigation.askFocusRequest += 1
        })
        .frame(maxWidth: .infinity)
        .accessibilityLabel(onSvea ? "Close Svea" : "Add")
        .accessibilityHint(companionOn && !onSvea ? "Hold to talk to Svea" : "")
    }

    private func tint(selected: Bool) -> Color {
        guard selected else { return NoopHTMLColor.copy }

        if navigation.selectedTab == .nutrition { return NoopFourthTab.current.tint }

        let act = navigation.route.tab == navigation.selectedTab ? navigation.route.act : navigation.selectedTab.root.act
        switch act {
        case .night, .svea, .instrument: return NoopHTMLColor.night
        case .picture, .ages: return ageTone.accent
        case .plumbing: return NoopHTMLColor.blush
        case .goals: return NoopHTMLColor.warm
        case .fitness: return NoopHTMLColor.volt
        case .nutrition: return NoopHTMLColor.aqua
        default: return NoopHTMLColor.blue
        }
    }

    private func tab(_ tab: NoopTab) -> some View {

        let lit = scrubTab.map { $0 == tab } ?? (navigation.selectedTab == tab && navigation.route.act != .svea)

        let selected = dragX == nil && lit
        let tint = tint(selected: lit)

        return Button {
            guard !slid else { return }
            navigation.select(tab: tab)
            NoopTips.donate(NoopTips.tabTapped)
        } label: {
            tabIcon(tab, color: lit ? tint : Self.unselectedIcon)
            .scaleEffect(magnification(tab))
            .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.8), value: magnification(tab))
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background {
                if selected {

                    pillShape(tint: tint)
                        .matchedGeometryEffect(id: "pill", in: pill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(tab.title.noopLocalized)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private static let unselectedIcon = Color(hex: 0x95A09A)

    @ViewBuilder private func tabIcon(_ tab: NoopTab, color: Color) -> some View {
        if tab == .fitness || tab == .nutrition {
            Image(systemName: tab.symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
        } else {
            let size: CGFloat = switch tab { case .trends: 23; default: 19 }
            NoopCanonicalGlyph(name: glyph(for: tab), size: size, color: color, lineWidth: Self.iconStroke * 24 / size)
                .frame(width: 20, height: 20)
        }
    }

    private static let iconStroke: CGFloat = 2.0 * 20 / 24

    private func glyph(for tab: NoopTab) -> NoopCanonicalGlyphName {
        switch tab {
        case .today: .today
        case .trends: .trends
        case .fitness: .run
        case .nutrition: .you
        }
    }

}

private struct NoopOverlayHost: View {
    let overlay: NoopOverlay
    var navigation: NoopNavigation

    @ViewBuilder
    var body: some View {
        switch overlay {
        case .importCatalog:
            NoopImportCatalogSheet(navigation: navigation)
        case .addRecord:
            NoopAddRecordSheet(navigation: navigation)
        case .deepInsightsConfirmation:
            EmptyView()
        case .destructiveConfirmation(let item):
            NoopDestructiveConfirmation(item: item, navigation: navigation)
        case .instrumentSignalPickerA:
            NoopInstrumentSignalPickerSheet(navigation: navigation, slot: .first)
        case .instrumentSignalPickerB:
            NoopInstrumentSignalPickerSheet(navigation: navigation, slot: .second)
        }
    }
}

private struct NoopAddRecordSheet: View {
    var navigation: NoopNavigation

    var body: some View {
        GeometryReader { proxy in
            let viewportWidth = min(proxy.size.width, UIScreen.main.bounds.width)
            ZStack(alignment: .bottom) {
                NoopBackdropBlur(style: .regular, intensity: 0.18)
                Color(hex: 0x040605, alpha: 0.66)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: navigation.dismissOverlay)

                VStack(alignment: .leading, spacing: 12) {
                    NoopSheetGrabber()
                        .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Add to your record")
                            .font(NoopHTMLFont.sheetTitle)
                            .tracking(-0.525)
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text("The four things Noop cannot work out by watching you.")
                            .font(.custom("Instrument Sans", fixedSize: 12))
                            .foregroundStyle(Color(hex: 0x7F8A85))
                            .modifier(NoopSheetLineBox(fontSize: 12, ratio: 1.55))
                    }
                    .padding(.horizontal, 2)
                    .padding(.top, 6)
                    .padding(.bottom, 2)

                    VStack(spacing: 7) {
                        choice("Body measurements", "height, weight, and the optional waist", .ruler, "BODY", .fitnessBody)
                        choice("Profile photo", "stays on this phone, never uploaded", .camera, "PROFILE", nil)
                        choice("Date of birth and sex", "the two facts the models need", .person, "PROFILE", nil)

                        choice("A lab result to import", "photograph the sheet, or type the numbers in by hand", .file, "LABS", .picker)
                    }

                    Button(action: navigation.dismissOverlay) {
                        Text("Not now")
                            .font(.custom("Instrument Sans", fixedSize: 13.5))
                            .foregroundStyle(Color(hex: 0x7F8A85))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                    }
                    .buttonStyle(NoopPlainHitStyle())
                }
                .frame(width: max(0, viewportWidth - 36), alignment: .leading)
                .padding(.top, 12)
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
                .background(NoopHTMLColor.card, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                        .stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.6), radius: 22, y: -14)
                .noopDragToDismiss(navigation.dismissOverlay)
            }
            .frame(width: viewportWidth, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func choice(
        _ title: String,
        _ detail: String,
        _ symbol: NoopCanonicalGlyphName,
        _ chip: String,
        _ route: NoopRoute?
    ) -> some View {
        Button {
            if let route { navigation.dismissSheetThenPush(route) } else { navigation.openProfile() }
        } label: {
            HStack(spacing: 13) {
                NoopCanonicalGlyph(name: symbol, size: 21, color: NoopHTMLColor.blush)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.noopLocalized)
                        .font(.custom("Instrument Sans", fixedSize: 14).weight(.semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .modifier(NoopSheetLineBox(fontSize: 14, ratio: 18 / 14))
                    Text(detail.noopLocalized)
                        .font(.custom("Instrument Sans", fixedSize: 11.5))
                        .foregroundStyle(Color(hex: 0x7F8A85))
                        .multilineTextAlignment(.leading)
                        .modifier(NoopSheetLineBox(fontSize: 11.5, ratio: 1.45))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(chip.noopLocalized)
                    .font(.custom("Instrument Sans", fixedSize: 10).weight(.semibold))
                    .noopCapsTracking(0.8)
                    .foregroundStyle(Color(hex: 0x8B958F))
                    .fixedSize()
            }

            .padding(.horizontal, 17)
            .padding(.vertical, 15)
            .frame(minHeight: 18 + 2 + 11.5 * 1.45 * (route == .review ? 2 : 1) + 32)
            .background(NoopHTMLColor.blush.opacity(0.07), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.blush.opacity(0.2), lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .frame(maxWidth: .infinity)
    }
}

private struct NoopSheetLineBox: ViewModifier {
    let fontSize: CGFloat
    let ratio: CGFloat

    func body(content: Content) -> some View {
        let nativeHeight = UIFont(name: "Instrument Sans", size: fontSize)?.lineHeight ?? fontSize * 1.22
        let leading = max(0, fontSize * ratio - nativeHeight)
        content
            .lineSpacing(leading)
            .padding(.vertical, leading / 2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct NoopDestructiveConfirmation: View {
    let item: String
    var navigation: NoopNavigation

    var body: some View {
        NoopBottomSheet(title: String(localized: "Delete \(item)?"), dismiss: navigation.dismissOverlay) {
            VStack(alignment: .leading, spacing: 16) {
                Text("This cannot be undone.")
                    .font(NoopHTMLFont.sans(13))
                    .foregroundStyle(NoopHTMLColor.copy)
                Button("Delete") {
                    navigation.dismissOverlay()
                    if item == "your account and data" {
                        NotificationCenter.default.post(name: .noopDeleteAllLocalData, object: nil)
                    }
                }
                    .buttonStyle(NoopHTMLButtonStyle(kind: .destructive, fullWidth: true))
                Button("Cancel") { navigation.dismissOverlay() }
                    .buttonStyle(NoopHTMLButtonStyle(kind: .quiet, fullWidth: true))
            }
        }
    }
}

struct NoopFlowLayout: Layout {
    var spacing: CGFloat = 8
    var fill = false

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((index, size))
            x += size.width + spacing
        }
        return rows.filter { !$0.isEmpty }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let rows = rows(subviews, width: width)
        let height = rows.reduce(0) { $0 + ($1.map(\.size.height).max() ?? 0) } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let rowHeight = row.map(\.size.height).max() ?? 0
            let used = row.reduce(0) { $0 + $1.size.width } + spacing * CGFloat(row.count - 1)
            let extra = fill ? max(0, bounds.width - used) / CGFloat(row.count) : 0
            var x = bounds.minX
            for item in row {
                let w = item.size.width + extra
                subviews[item.index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w, height: item.size.height))
                x += w + spacing
            }
            y += rowHeight + spacing
        }
    }
}

private struct NoopGlassBar: ViewModifier {
    let reduceTransparency: Bool

    var enabled = true

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        if !enabled {
            content
        } else if reduceTransparency {
            content.background(Color(hex: 0x171C1A), in: shape)
                .overlay(shape.stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5))
        } else if #available(iOS 26.0, *) {

            content.background {
                Color.clear.glassEffect(.clear.tint(.black.opacity(0.22)), in: shape)
            }
        } else {
            content
                .background {
                    ZStack {
                        NoopBackdropBlur(style: .systemUltraThinMaterialDark, intensity: 1)
                        LinearGradient(colors: [Color(hex: 0x1C2220, alpha: 0.55), Color(hex: 0x111514, alpha: 0.70)],
                                       startPoint: .top, endPoint: .bottom)

                        LinearGradient(colors: [Color.white.opacity(0.10), .clear],
                                       startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.45))
                    }
                    .clipShape(shape)
                }
                .overlay(
                    shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.05)],
                                                      startPoint: .top, endPoint: .bottom),
                                       lineWidth: 0.6)
                )
        }
    }
}

struct NoopMorphingBottomBar: View, Animatable {
    var navigation: NoopNavigation
    var search: Double

    var animatableData: Double {
        get { search }
        set { search = newValue }
    }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let s = min(1, max(0, search))

        if s <= 0 {
            NoopBottomNavigation(navigation: navigation)
        } else if s >= 1 {
            NoopSettingsSearchBar(navigation: navigation)
        } else {
            ZStack {
                NoopBottomNavigation(navigation: navigation, bare: true, reveal: 1 - s, reduceMotion: reduceMotion)
                    .allowsHitTesting(false)
                NoopSettingsSearchBar(navigation: navigation, bare: true)
                    .opacity(Self.ease(s))
                    .blur(radius: reduceMotion ? 0 : (1 - s) * 8)
                    .scaleEffect(reduceMotion ? 1 : 0.96 + 0.04 * s)
                    .offset(x: reduceMotion ? 0 : (1 - s) * 28)
                    .allowsHitTesting(false)
            }
            .frame(height: NoopBottomNavigation.height)
            .frame(maxWidth: .infinity)
            .modifier(NoopGlassBar(reduceTransparency: reduceTransparency))
            .shadow(color: .black.opacity(0.42), radius: 13, y: 8)
        }
    }

    static func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}

struct NoopSlotReveal: ViewModifier {
    let amount: Double
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(amount)
            .blur(radius: reduceMotion ? 0 : (1 - amount) * 7)
            .scaleEffect(reduceMotion ? 1 : 0.72 + 0.28 * amount)
            .offset(x: reduceMotion ? 0 : -(1 - amount) * 16)
    }
}

private struct NoopTappedActivity: Identifiable {
    let row: WorkoutRow
    var id: String { "\(row.source):\(row.startTs)" }
}

struct NoopSettingsSearchBar: View {
    @Bindable var navigation: NoopNavigation

    var bare = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: 10) {
            field

            if focused {
                Button {
                    NoopHaptics.play(.tick)
                    noopWithAnimation(.smooth(duration: 0.24)) { navigation.settingsQuery = "" }
                    focused = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .frame(width: NoopBottomNavigation.height, height: NoopBottomNavigation.height)
                        .contentShape(Circle())
                        .modifier(NoopGlassBar(reduceTransparency: reduceTransparency))
                        .shadow(color: .black.opacity(0.42), radius: 13, y: 8)
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityLabel("Close search")
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .noopAnimation(.smooth(duration: 0.24), value: focused)
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(NoopSettingsColor.secondary)
            TextField("Search every setting", text: $navigation.settingsQuery)
                .font(.body)
                .foregroundStyle(NoopHTMLColor.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
            if !navigation.settingsQuery.isEmpty {
                Button {
                    noopWithAnimation(.smooth(duration: 0.24)) { navigation.settingsQuery = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(NoopSettingsColor.secondary)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel("Clear search")
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, navigation.settingsQuery.isEmpty ? 20 : 10)
        .frame(height: NoopBottomNavigation.height)
        .frame(maxWidth: .infinity)
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .modifier(NoopGlassBar(reduceTransparency: reduceTransparency, enabled: !bare))
        .shadow(color: .black.opacity(bare ? 0 : 0.42), radius: 13, y: 8)
        .noopAnimation(.smooth(duration: 0.2), value: navigation.settingsQuery.isEmpty)
    }
}

private struct NoopSleepSheetItem: Identifiable {
    let route: NoopRoute
    var id: String { route.rawValue }
}

private struct NoopCardGrow: ViewModifier, Animatable {
    var progress: Double
    let origin: CGRect
    let backdrop: AnyView

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = progress
        let reveal = min(1, max(0, (p - 0.45) / 0.4))
        let origin = origin

        let startRadius = origin.height < 80 ? origin.height / 2 : NoopRadius.card
        content
            .opacity(reveal)
            .visualEffect { view, proxy in
                let page = proxy.frame(in: .global)
                let scale = origin.width / max(page.width, 1) * (1 - p) + p
                return view
                    .scaleEffect(scale)
                    .offset(x: (origin.midX - page.midX) * (1 - p), y: (origin.midY - page.midY) * (1 - p))
            }

            .background {
                ZStack {
                    backdrop
                    NoopHTMLColor.card.opacity(1 - reveal)
                }
                .opacity(p < 1 ? 1 : 0)
                .ignoresSafeArea()
            }
            .mask {
                GeometryReader { geo in
                    let page = geo.frame(in: .global)
                    let w = origin.width + (page.width - origin.width) * p
                    let h = origin.height + (page.height - origin.height) * p
                    let x = origin.midX + (page.midX - origin.midX) * p - page.minX
                    let y = origin.midY + (page.midY - origin.midY) * p - page.minY
                    RoundedRectangle(cornerRadius: startRadius * (1 - p), style: .continuous)
                        .frame(width: w, height: h)
                        .position(x: x, y: y)
                }
                .ignoresSafeArea()
            }
    }
}

private struct NoopHeldWhenHidden<Content: View>: View, Equatable {
    let hidden: Bool

    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.hidden && rhs.hidden }
}

private struct NoopStackEntry: Hashable {
    let depth: Int
    let route: NoopRoute
}

@MainActor
private final class NoopStackNavs {
    private var held: [String: NoopNavigation] = [:]

    func nav(for entry: NoopStackEntry, in tab: NoopTab, path: [NoopRoute], from navigation: NoopNavigation) -> NoopNavigation {
        let key = "\(tab.rawValue)-\(entry.depth)"
        if let kept = held[key], kept.path == path { return kept }
        let nav = navigation.standIn(path: path)
        held[key] = nav
        return nav
    }
}

private struct NoopPageLayer: Identifiable {
    let id: String
    let nav: NoopNavigation
    let front: Bool

    var kept = false
}

private final class NoopKeptTabs {
    private var held: [NoopTab: NoopNavigation] = [:]

    private var keptAt: [NoopTab: Int] = [:]
    private var changes = 0

    var pages: [NoopNavigation] { NoopTab.allCases.compactMap { held[$0] } }

    func forget(_ tab: NoopTab) {
        held[tab] = nil
        keptAt[tab] = nil
    }

    func keep(_ tab: NoopTab, _ make: () -> NoopNavigation) {
        guard held[tab] == nil else { return }
        held[tab] = make()
        keptAt[tab] = changes
    }

    func changed(to tab: NoopTab?) -> Bool {
        defer { changes += 1 }
        guard let tab, let at = keptAt[tab] else { return false }
        return at < changes
    }
}

private final class NoopBeneathPage {
    private var path: [NoopRoute]?
    private var nav: NoopNavigation?

    var revealed: String?

    func held(for path: [NoopRoute]) -> NoopNavigation?? {
        self.path == path ? .some(nav) : nil
    }

    func hold(_ nav: NoopNavigation?, for path: [NoopRoute]) {
        self.path = path
        self.nav = nav
    }
}

extension NoopFourthTab {

    var tint: Color {
        switch self {
        case .nutrition: NoopHTMLColor.aqua
        case .water: NoopIntakeTone.water
        case .sleep: NoopHTMLColor.night
        }
    }
}

struct NoopAskSveaHandoff: ViewModifier {
    let navigation: NoopNavigation
    let coach: AICoachEngine

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: .noopAskSvea)) { note in
            guard let question = note.object as? String, !question.isEmpty else { return }
            navigation.openSvea(configured: coach.isConfigured)
            let origin = note.userInfo?["origin"] as? String ?? coach.lastScreen?.label
            coach.newConversation(origin: origin)
            if let screen = coach.lastScreen, screen.label == origin { coach.screenContext = screen }
            coach.startSend(question)
        }
        .onReceive(NotificationCenter.default.publisher(for: .noopChangeWithSvea)) { note in
            guard let screen = note.object as? CoachScreenContext else { return }
            navigation.openSvea(configured: coach.isConfigured)
            coach.newConversation(origin: screen.label)
            coach.screenContext = screen
            coach.composerSeed = note.userInfo?["seed"] as? String
        }
        .onReceive(NotificationCenter.default.publisher(for: .noopOpenSveaNote)) { note in
            guard let pageNote = note.object as? SveaPageNote else { return }
            navigation.openSvea(configured: coach.isConfigured)
            coach.openPageNote(pageNote, label: note.userInfo?["origin"] as? String ?? pageNote.page)
        }
    }
}

private struct NoopLabReadyBanner: ViewModifier {
    @ObservedObject var draft: NoopLabReviewDraft
    var navigation: NoopNavigation
    @Binding var shown: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: draft.state) { old, new in
                guard old == .reading, new == .read || new == .nothingLegible,
                      navigation.route != .labs, navigation.route != .review else { return }
                NoopHaptics.play(.tick)
                withAnimation(.smooth(duration: 0.35)) { shown = true }
            }
            .overlay(alignment: .top) {
                if shown { banner }
            }
    }

    private static var topInset: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.safeAreaInsets.top ?? 54
    }

    private var banner: some View {
        Button {
            withAnimation(.smooth(duration: 0.25)) { shown = false }
            navigation.reset(to: .labs)
            navigation.push(.review)
        } label: {

            HStack(spacing: 8) {

                Image(systemName: "drop.fill").font(.system(size: 13)).foregroundStyle(NoopHTMLColor.red)
                Text(draft.state == .read ? "Your report is ready" : "Your report needs a look")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("Review").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
            }
            .padding(.horizontal, NoopSpace.m).frame(minHeight: 40)
            .noopPopupGlass(Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())

        .padding(.top, Self.topInset + 6)
        .transition(.move(edge: .top).combined(with: .opacity))
        .task {
            try? await Task.sleep(for: .seconds(8))
            withAnimation(.smooth(duration: 0.3)) { shown = false }
        }
    }
}
