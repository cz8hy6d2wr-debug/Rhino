#if os(iOS)
import SwiftUI
import StrandDesign
import UserNotifications
import UIKit
import Combine

@main
struct StrandiOSApp: App {

    @UIApplicationDelegateAdaptor(HomeScreenQuickActionAppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @StateObject private var health: HealthKitBridge

    @StateObject private var router: NavRouter

    @State private var liveActivity: LiveActivityController

    @State private var liftActivity: LiftLiveActivityController

    @StateObject private var liftSession: LiftSessionController

    @ObservedObject private var imports = NoopDataFlow.shared

    @State private var shortcutOutcome: NoopDataFlow.Phase?
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(ChartStyle.storageKey) private var chartStyleRaw = ChartStyle.fallback.rawValue

    @AppStorage(AccentColor.storageKey) private var accentRaw = AccentColor.mint.rawValue
    @AppStorage(AccentColor.customHexKey) private var accentCustomHex = AccentColor.defaultCustomHex

    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    init() {
        _ = AppLanguage.atLaunch
        NoopSharedLanguage.publish(AppLanguage.atLaunch == .system ? nil : AppLanguage.atLaunch.rawValue)

        NoopSpecType.registerFonts()

        NoopDefaults.register()

        NoopTips.configure()

        NoopMetricReports.shared.start()
        #if DEBUG

        NoopAppIconAssetExporter.exportIfRequested()
        #endif

        CoachEntryPrefs.migrateIfNeeded()

        CoachBriefScheduler.retireIOSScheduleIfNeeded()

        SleepSchedulePrefs.apply()

        PuffinExperiment.migrateContinuousHrvOvernightDefault()
        #if DEBUG

        DemoDayHarness.applyLaunchArgsIfNeeded()

        DemoSyncHarness.applyLaunchArgsIfNeeded()
        #endif

        WidgetSnapshot.assertGroupProvisioned()

        ScheduledDebugExport.register()
        SveaProactiveBackgroundTask.register()
        ModelWatchBackgroundTask.register()
        UpdateCheckBackgroundTask.register()

        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared

        CoachCheckIn.registerCategory()

        let router = NavRouter()
        _router = StateObject(wrappedValue: router)
        NotificationPresenter.shared.onCoachBriefTapped = { [weak router] in router?.openCoach() }
        let model = AppModel()
        SveaProactiveBackgroundTask.attach(coach: model.coach)
        ModelWatchBackgroundTask.attach(coach: model.coach)
        _model = State(initialValue: model)
        CoachBriefScheduler.register(generateBrief: { [weak coach = model.coach] in
            await coach?.generateBriefText()
        }, log: { [weak model] line in
            model?.live.append(log: AppModel.stamped(line))
        })

        SyncKeepAwake.shared.attach(to: model.live)

        SyncLiveActivityController.shared.attach(to: model.live)

        if !UserDefaults.standard.bool(forKey: "noop.sleepChoicesRetired") {
            for key in [UnitPrefs.hrvWindowKey, PuffinExperiment.experimentalSleepV2Key, PuffinExperiment.motionAwareWakeKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            UserDefaults.standard.set(true, forKey: "noop.sleepChoicesRetired")
        }
        PhoneActivity.start()

        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["noop.report.ask"])
        PhoneActivity.onLongLockEnded = { [weak model] in
            guard let model, model.repo.days.last(where: { $0.day == Repository.localDayKey(Date()) })?.recovery == nil else { return }
            model.live.append(log: AppModel.stamped("Awake: first unlock after a long lock, syncing last night"))
            PhoneActivity.nightWanted = true
            model.ble.requestSync(.foreground)
        }
        LiveSessionControl.syncStrap = { _ = await AppModel.startStrapSyncFromShortcut() }
        DrinkLoggingHook.install()
        StacksLoggingHook.install()
        LiveSessionControl.toggleLiveHeartRate = {
            for _ in 0..<8 where LiveActivityController.current == nil {
                try? await Task.sleep(for: .seconds(1))
            }
            _ = await LiveActivityController.current?.applyFromShortcut(.toggle)
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak model] _ in
            MainActor.assumeIsolated {

                SyncReminder.armClosedNotice(enabled: (model?.behavior.syncReminder ?? false)
                                             && !NoopStraps.fitbitOnly(model?.deviceRegistry?.devices ?? []))
            }
        }

        MetricKitLog.shared.attach(to: model.live)

        let liftSession = LiftSessionController(
            buzz: { [weak model] loops in
                model?.buzz(loops: loops, gate: HapticPrefs.liftRest)
            },
            setStrapHandler: { [weak model] handler in
                model?.strapDoubleTapOverride = handler
            },
            log: { [weak model] line in
                model?.live.append(log: AppModel.stamped(line))
            })

        liftSession.holdLength = { line, slot in NoopLiftHold.seconds(line, slot) }
        _liftSession = StateObject(wrappedValue: liftSession)
        let liftActivity = LiftLiveActivityController(log: { [weak model] line in
            model?.live.append(log: AppModel.stamped(line))
        })
        _liftActivity = State(initialValue: liftActivity)

        let liveActivity = LiveActivityController()
        liveActivity.follow(model, standsAside: { [weak liftActivity] in liftActivity?.isShowing == true })
        _liveActivity = State(initialValue: liveActivity)

        AuraTimer.shared.attach(model)
        FastLiveActivityController.shared.attach(model)
        LiveSessionControl.startFast = { await FastLiveActivityController.shared.startFromIntent() }
        LiveSessionControl.endFast = { await FastLiveActivityController.shared.endFromIntent() }
        LiveSessionControl.toggleFast = { await FastLiveActivityController.shared.toggleFromIntent() }
        LiveSessionControl.addTimer = { seconds in
            AuraTimer.shared.add(seconds: seconds)
            LiveActivityController.current?.pushNow()
        }
        LiveSessionControl.stopTimer = {
            AuraTimer.shared.clear()
            LiveActivityController.current?.pushNow()
        }

        LiveSessionControl.togglePause = { [weak model] in model?.toggleWorkoutPause() }

        SyncLiveActivityController.shared.holdsBackNewBanner = { [weak liftSession] in
            liftSession?.isActive == true && UnitPrefs.liftLiveActivityEnabled()
        }

        liftSession.resumeSaved()

        RescoreBackgroundScheduler.register(perform: { [weak model] in
            await model?.runDeferredRescoreIfOwed()
        }, onExpire: { [weak model] in
            model?.live.append(log: "re-score: background processing time expired before the pass finished (#1538)")
        })

        StaleBatteryBackgroundScheduler.register(perform: { [weak model] in
            await model?.checkStrapNotSeen()
        })
        StaleBatteryBackgroundScheduler.schedule()

        StreakCheckBackgroundScheduler.register(perform: { [weak model] in
            guard let model else { return }
            await model.repo.refresh()
            await AuraNotices.refresh(repo: model.repo)
        })
        NoopUpdateDownloads.shared.attach()
        let bridge = HealthKitBridge(
            repo: model.repo,
            appleDeviceId: model.appleDeviceId,
            noopDeviceId: model.deviceId
        )
        _health = StateObject(wrappedValue: bridge)

        HealthWritebackBackgroundScheduler.register { [weak bridge] in
            guard let bridge else { return false }
            let succeeded = await bridge.writeBackAfterNewData()

            if bridge.auth != .authorized {
                HealthWritebackBackgroundScheduler.cancel()
            }
            return succeeded
        }

        model.healthWriteBack = { [weak bridge, weak model] in
            _ = await bridge?.writeBackAfterNewData()
            if let repo = model?.repo {
                await ShortcutHealthExport.writeIfEnabled(repo: repo)
                await ShortcutSessionExport.writeIfEnabled(repo: repo)
            }
        }
    }

    private var healthImportAlertPresented: Binding<Bool> {
        Binding(
            get: { imports.pendingShortcut != nil },
            set: { showing in
                if !showing { imports.cancelShortcut() }
            }
        )
    }

    @ViewBuilder
    private var healthImportAlertButtons: some View {
        Button("Import") {
            Task {
                let outcome = await imports.confirmShortcut(model: model)
                imports.finishFlow()
                shortcutOutcome = outcome
            }
        }
        Button("Cancel", role: .cancel) { imports.cancelShortcut() }
    }

    @ViewBuilder
    private var healthImportAlertMessage: some View {
        if let pending = imports.pendingShortcut {
            Text("A Shortcut wants to add \(pending.daysCount) days and \(pending.workoutsCount) workouts to the Apple Health import source.")
        } else {
            Text("A Shortcut wants to add data to the Apple Health import source.")
        }
    }

    private var shortcutOutcomePresented: Binding<Bool> {
        Binding(
            get: { shortcutOutcome != nil },
            set: { showing in if !showing { shortcutOutcome = nil } }
        )
    }

    private var shortcutOutcomeTitle: String {
        if case .rejected = shortcutOutcome { return String(localized: "Couldn't import") }
        return String(localized: "Imported")
    }

    @ViewBuilder
    private var shortcutOutcomeMessage: some View {
        switch shortcutOutcome {
        case .imported(let written):
            let days = written.summary.countsByCategory["days"] ?? 0
            let workouts = written.summary.countsByCategory["workouts"] ?? 0
            if days + workouts == 0 {
                Text("Nothing new to add.")
            } else {
                Text("Added \(days) days and \(workouts) workouts from Apple Health.")
            }
        case .rejected(let refused):
            Text(refused.reason)
        case .idle, .reading, .none:
            EmptyView()
        }
    }

    private var configuredRoot: some View {
            iOSRootView()
                .modifier(StoreRecoveryNotice())
                .environment(model)
                .environmentObject(model.ble)
                .environmentObject(model.live)
                .environment(model.repo)
                .environment(model.profile)
                .environmentObject(model.behavior)
                .environmentObject(model.intelligence)
                .environmentObject(model.coach)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { AppIconRecord.atLaunch() }

                    FitbitLiveLink.shared.attach(live: model.live)
                    if phase == .active { FitbitLiveLink.shared.setActive(true) }
                    if phase == .background { FitbitLiveLink.shared.setActive(model.activeWorkout != nil) }

                    if phase == .active || phase == .background { FitbitAlarm.shared.scene(active: phase == .active) }

                    if phase == .active { NoopSupportPrompt.shared.noteActive() }
                    if phase == .background { NoopSupportPrompt.shared.noteBackground() }
                    if phase == .active {
                        Task { await model.coach.checkForNewModels() }
                        Task { await NoopProfileWeight.sync(repo: model.repo, profile: model.profile) }
                        Task { await NoopProfileWeight.writeToHealth(repo: model.repo, health: health, profile: model.profile) }
                        Task { await health.syncWater(repo: model.repo) }
                    }

                    if phase == .active { UpdateCheckBackgroundTask.lookIfDue() }
                    if phase == .background { UpdateCheckBackgroundTask.schedule() }

                    if phase == .active {
                        StreakLiveActivityController.shared.update(streak: NoopGoalsStore.shared.streak,
                                                                   enabled: AuraNotices.isOn(.streak))

                        Task {
                            if await DayWeather.refresh() { model.repo.noteHydrationChanged() }
                            await WaterReminders.plan(repo: model.repo, sex: model.profile.sex)
                        }
                        #if DEBUG
                        StreakLiveActivityController.shared.previewIfRequested()
                        #endif
                    }
                }
                .environmentObject(health)
                .environmentObject(router)
                .environmentObject(UpdateStore.shared)
                .environmentObject(liftSession)

                .environment(\.stressNudgeCenter, model.stressNudgeCenter)

                .preferredColorScheme(.dark)
                .environment(\.locale, AppLanguage.activeLocale)
                .chartStyle(chartStyleRaw)

    }

    private var workoutRoot: some View {
            configuredRoot
                .onReceive(health.$latestImportedWeightKg) { _ in
                    Task { await NoopProfileWeight.sync(repo: model.repo, profile: model.profile) }
                }

                .onReceive(NotificationCenter.default.publisher(for: .noopWeightRecorded)) { _ in
                    Task { await NoopProfileWeight.sync(repo: model.repo, profile: model.profile) }
                    Task { await NoopProfileWeight.writeToHealth(repo: model.repo, health: health, profile: model.profile) }
                }
                .modifier(NoopFoodHealthSync(health: health, repo: model.repo))
                .noopAccent(accentRaw, customHex: accentCustomHex)

                .dynamicTypeSize(.large ... .xLarge)
                .minimumScaleFactor(0.8)

                .onReceive(model.live.$heartRate) { hr in

                    liftActivity.updateHeartRate(model.live.connected || FitbitLiveLink.shared.streaming ? (model.bpm ?? hr) : nil)
                }

                .onReceive(liftSession.changesSettled) { _ in pushLiftActivity() }

                .onReceive(model.activeWorkoutPublisher.map { $0 == nil }.removeDuplicates()) { ended in
                    if ended, scenePhase == .background { FitbitLiveLink.shared.setActive(false) }
                }

                .onAppear { LiveSessionControl.pushLiftBanner = { pushLiftActivity() } }

                .onReceive(liftSession.strapStepTaken) { _ in pushLiftActivity(alert: true) }

    }

    private var widgetRoot: some View {
            workoutRoot
                .onReceive(model.repo.refreshSeqPublisher.dropFirst()) { _ in
                    guard scenePhase == .active else { return }
                    Task { await WidgetSnapshot.publish(from: model) }
                }

                .onReceive(model.repo.loadedPublisher.removeDuplicates().filter { $0 }) { _ in
                    Task { await WidgetPanelsPublisher.publish(from: model, force: true) }
                }
                .onReceive(NotificationCenter.default.publisher(for: NoopFitnessModel.changed)) { _ in
                    Task { await WidgetPanelsPublisher.publish(from: model, force: true) }
                }

                .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in
                    Task { await WidgetPanelsPublisher.publish(from: model, force: true) }
                }

                .onReceive(model.repo.hydrationSeqPublisher.removeDuplicates().dropFirst()) { _ in
                    Task {
                        await WidgetPanelsPublisher.publish(from: model, force: true)
                        await WaterReminders.plan(repo: model.repo, sex: model.profile.sex)
                        await NoopGoalsStore.shared.refreshWater(repo: model.repo)
                    }
                }

    }

    var body: some Scene {
        WindowGroup {
            widgetRoot
                .onReceive(model.live.$batteryPct.dropFirst()) { _ in
                    guard scenePhase == .active else { return }
                    Task { await WidgetSnapshot.publishLive(from: model) }
                }
                .onReceive(model.live.$connected.dropFirst()) { _ in
                    guard scenePhase == .active else { return }
                    Task { await WidgetSnapshot.publishLive(from: model) }
                }

                .onReceive(model.bpmUpdates.dropFirst()) { _ in
                    guard scenePhase == .active else { return }
                    guard WidgetSnapshot.HRPublishThrottle.admit() else { return }
                    Task { await WidgetSnapshot.publishLive(from: model) }
                }
                .onChange(of: effortScaleRaw) { _, _ in
                    guard scenePhase == .active else { return }
                    Task { await WidgetSnapshot.publish(from: model) }
                }

                .onChange(of: health.auth) { _, auth in
                    HealthWritebackBackgroundScheduler.updateSchedule(isAuthorized: auth == .authorized)
                }

                .onOpenURL { url in
                    if url.isFileURL {

                        imports.openShared(url, model: model)
                        NotificationPresenter.shared.deliver(UNMutableNotificationContent.link(route: NoopRoute.importHistory.rawValue,
                                                                                               parent: NoopRoute.settingsData.rawValue))
                    } else if url.host == "import-health" {
                        shortcutOutcome = imports.stageShortcut(url)
                    } else if url.host == WidgetLink.host {

                        NotificationPresenter.shared.deliver(url)
                    }
                }
                .alert("Import Apple Health data?", isPresented: healthImportAlertPresented) {
                    healthImportAlertButtons
                } message: {
                    healthImportAlertMessage
                }
                .alert(shortcutOutcomeTitle, isPresented: shortcutOutcomePresented) {
                    Button("OK", role: .cancel) { shortcutOutcome = nil }
                } message: {
                    shortcutOutcomeMessage
                }

                .task { WorkoutFocusSession.shared.attach(model: model, lift: liftSession, store: health.store) }
        }

        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                PhoneActivity.recordOpen()

                model.coach.openTodaysChatIfNewDay()
                CoachBriefScheduler.activateIfEnabled { await model.coach.generateBriefText() }
                model.drainPendingIntents(router: router)

                pushLiftActivity()

                liveActivity.appBecameActive()
                AuraTimer.shared.reconcile()

                SyncLiveActivityController.shared.reconcile(live: model.live)

                SyncReminder.clearDelivered()
                model.rearmSyncReminder()

                model.applySmartAlarm()

                Task {
                    try? await Task.sleep(for: .seconds(2))
                    if scenePhase == .active { model.ble.requestSync(.foreground) }
                }

                Task { await CoachCheckIn.refreshDynamicScheduleIfNeeded(repo: model.repo) }

                Task {
                    try? await Task.sleep(for: .seconds(3))
                    var waited = 3
                    while waited < 25, model.live.connected, RescoreBackgroundScheduler.isRescoreOwed {
                        try? await Task.sleep(for: .seconds(1))
                        waited += 1
                    }
                    await model.runDeferredRescoreIfOwed()
                }
                Task {
                    health.refreshAuthIfPreviouslyGranted()
                    HealthWritebackBackgroundScheduler.updateSchedule(
                        isAuthorized: health.auth == .authorized)
                    await HealthSyncRefreshCoordinator.run(
                        sync: { await health.sync() },
                        refresh: {
                            await model.refreshAfterAppleHealthSync(
                                authorized: health.auth == .authorized)
                        }
                    )
                    await PlanReconciliationCoordinator.reconcile(repo: model.repo)
                    await GoalTrackingStore.shared.refresh(repo: model.repo)

                    await model.personalZones.refresh(repo: model.repo, profile: model.profile)

                    await HevySync.shared.syncIfDue(repo: model.repo)

                    await StravaSync.shared.syncIfDue(repo: model.repo)

                    await IntervalsSync.shared.syncIfDue(repo: model.repo)
                    await WidgetSnapshot.publish(from: model)

                    DailyFolderBackup.startWhenQuiet { await model.repo.checkpointForBackup() }
                }
            } else if phase == .background {

                model.rearmSyncReminder()

                HealthWritebackBackgroundScheduler.updateSchedule(
                    isAuthorized: health.auth == .authorized)

                if RescoreBackgroundScheduler.isRescoreOwed {
                    RescoreBackgroundScheduler.schedule(notBefore: PhoneActivity.nextLikelyOpen?.addingTimeInterval(-20 * 60))
                }
                model.live.append(log: AppModel.stamped(PhoneActivity.ledgerLine))

                Task { await WidgetSnapshot.publish(from: model) }

                Task { await ShortcutHealthExport.writeIfEnabled(repo: model.repo) }

                Task { await ShortcutSessionExport.writeIfEnabled(repo: model.repo) }
            }
        }
    }

    @MainActor
    private func pushLiftActivity(alert: Bool = false) {
        let system = UnitSystem(rawValue: unitSystemRaw) ?? .metric
        guard let p = liftSession.presentation(system: system) else {
            liftActivity.update(state: nil)
            return
        }

        var track: (exercise: String, set: Int, count: Int, done: Int, detail: String?)?
        var holdEnds: Date?
        if let engine = liftSession.engine {
            let slot: LiftSlot? = p.isResting ? (engine.upcomingSlot ?? engine.currentSlot) : (engine.currentSlot ?? engine.nextPendingSlot)
            if let slot, let item = engine.planItem(for: slot) {
                let slots = engine.slots(forExercise: slot.exerciseIndex)
                track = (item.exercise, slot.setIndex, slots.count, slots.filter { engine.isCompleted($0) }.count,
                         liftSession.setNumbers(for: slot, system: system))
                if !p.isResting, let hold = liftSession.holdLength(item, slot) {
                    holdEnds = p.stageStartedAt.addingTimeInterval(TimeInterval(hold))
                }
            }
        }

        let totalSeconds = p.sessionElapsedSeconds + (p.isPaused ? 0 : max(0, LiftSessionController.unixNow - liftSession.now))
        let lightUp = liftActivity.update(
            state: LiftActivityAttributes.ContentState(
                isResting: p.isResting,
                isPaused: p.isPaused,
                isReady: p.isReady,
                programName: liftSession.programName ?? "",
                exercise: p.exercise,
                status: p.status,
                detail: p.detail,
                progress: String(localized: "\(p.setsDone) of \(p.setsPlanned) sets done"),
                setsDone: p.setsDone,
                setsPlanned: p.setsPlanned,
                bpm: model.live.connected || FitbitLiveLink.shared.streaming ? (model.bpm ?? model.live.heartRate) : nil,
                next: p.next,
                stageStartedAt: p.stageStartedAt,
                restEndsAt: p.restEndsAt,
                heldClockSeconds: p.heldClockSeconds,
                trackExercise: track?.exercise,
                trackSet: track?.set,
                trackSetCount: track?.count,
                trackSetsDone: track?.done,
                trackDetail: track?.detail,
                holdEndsAt: holdEnds,
                sessionStartedAt: p.isPaused ? nil : Date().addingTimeInterval(-Double(totalSeconds)),
                heldSessionSeconds: p.isPaused ? totalSeconds : nil,
                allDone: liftSession.engine?.allCompleted),
            alert: alert)

        if let lightUp { model.live.append(log: AppModel.stamped(lightUp.logLine)) }
    }
}

@MainActor
enum LockedLaunch {
    private(set) static var startedLocked = false

    static func start(_ application: UIApplication) {
        guard !application.isProtectedDataAvailable else { return }
        startedLocked = true
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                                               object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if UIApplication.shared.applicationState == .background { exit(0) }
            }
        }
    }
}

private struct LockedLaunchNotice: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("Aura started before your phone was unlocked")
                .font(.headline)
            Text("Your data could not be read then. Close Aura and open it again to load it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Close Aura") { exit(0) }
                .buttonStyle(.borderedProminent)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StrandPalette.surfaceBase.ignoresSafeArea())
    }
}

private struct iOSRootView: View {
    @AppStorage("noop.onboarded") private var onboarded = false
    @AppStorage("noop.lastSeenChangelogVersion") private var lastSeenChangelog = ""
    @AppStorage("noop.acceptedTermsVersion") private var acceptedTerms = ""

    @AppStorage("noop.acceptedTermsAt") private var acceptedTermsAt = ""
    @State private var showWhatsNew = false

    @State private var automaticLaunchSheetResolved = false

    var body: some View {
        #if DEBUG

        if let board = WidgetBoard.requested {
            return AnyView(board)
        }
        if let demo = DemoScreens.requested {

            return AnyView(
                NavigationStack {
                    demo
                        .background(StrandPalette.surfaceBase.ignoresSafeArea())
                        .navigationBarTitleDisplayMode(.inline)
                }
            )
        }
        #endif
        if LockedLaunch.startedLocked { return AnyView(LockedLaunchNotice()) }
        return AnyView(shell)
    }

    private var shell: some View {
        ZStack {
            RootTabView(homeScreenQuickActionsEnabled:
                demoBypass || (onboarded && acceptedTerms == Terms.currentVersion
                    && automaticLaunchSheetResolved))

                .frame(width: UIScreen.main.bounds.width)
            if !onboarded && !demoBypass {
                NoopOnboardingView(onFinished: {
                    onboarded = true

                    lastSeenChangelog = Self.updateTag
                })
                .transition(.opacity)
                .zIndex(1)
            }

            if acceptedTerms != Terms.currentVersion && !demoBypass {
                TermsGateView(onAccept: {

                    automaticLaunchSheetResolved = false
                    acceptedTermsAt = ISO8601DateFormatter().string(from: Date())
                    acceptedTerms = Terms.currentVersion
                })
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: onboarded)
        .animation(.easeInOut(duration: 0.35), value: acceptedTerms)
        .background(NoopBackupRunHost())
        .sheet(isPresented: $showWhatsNew, onDismiss: { automaticLaunchSheetResolved = true }) {
            WhatsNewView(onClose: {
                lastSeenChangelog = Self.updateTag
                showWhatsNew = false
            }, onFind: { route in
                lastSeenChangelog = Self.updateTag
                showWhatsNew = false
                Task {
                    try? await Task.sleep(for: .seconds(0.35))
                    NotificationCenter.default.post(name: NoopNavigation.openRouteNotification, object: route)
                }
            })
        }

        .onAppear {
            #if DEBUG
            LiveHRIslandPreview.startIfRequested()
            #endif
            showWhatsNewIfDue()

            UpdateStore.shared.seedWhatsNewIfNeeded()
            UpdateStore.shared.seedBugReportNoteIfNeeded()

            if onboarded && acceptedTerms == Terms.currentVersion {
                UpdateWatch.runIfDue(currentVersion: UpdateWatch.installedVersion, sideloadHint: true)
                NoopUpdateCenter.shared.clearInstalledDownloads()
            }
        }
        .onChange(of: acceptedTerms) { _, _ in showWhatsNewIfDue() }
    }

    private var demoBypass: Bool {
        #if DEBUG
        return CommandLine.arguments.contains("--demo-seed")
        #else
        return false
        #endif
    }

    private static var updateTag: String {
        "\(AppChangelog.currentVersion)-\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")"
    }

    private func showWhatsNewIfDue() {
        if demoBypass {
            automaticLaunchSheetResolved = true
            return
        }

        if onboarded && acceptedTerms == Terms.currentVersion
            && lastSeenChangelog != Self.updateTag {
            automaticLaunchSheetResolved = false
            showWhatsNew = true
        } else {
            automaticLaunchSheetResolved = true
        }
    }
}

#if DEBUG

enum DemoScreens {

    static var requested: AnyView? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--demo-screen"), i + 1 < args.count else { return nil }
        switch args[i + 1].lowercased() {

        case "release": return AnyView(WhatsNewView(presentation: .bump, onClose: {}))
        case "releasebell": return AnyView(WhatsNewView(presentation: .bell, onClose: {}))
        case "terms": return AnyView(TermsGateView(onAccept: {}))
        case "addwizard": return AnyView(AddWizardDemoHost())

        case "ouraonboarding": return AnyView(OuraOnboardingDemoHost())

        case "ouradevice": return AnyView(OuraDeviceDemoScreen())
        default:         return nil
        }
    }
}
#endif
#endif

#if DEBUG

private struct AddWizardDemoHost: View {
    @EnvironmentObject var live: LiveState
    var body: some View { AddDeviceWizard(live: live, onClose: {}) }
}

private struct OuraOnboardingDemoHost: View {
    @EnvironmentObject var live: LiveState
    var body: some View {
        AddDeviceWizard(live: live, onClose: {}, startAt: (.oura, .prep))
    }

}
#endif

private struct NoopFoodHealthSync: ViewModifier {
    let health: HealthKitBridge
    let repo: Repository

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)) { _ in
            Task { await health.syncFood(repo: repo) }
        }

        .onReceive(repo.hydrationSeqPublisher.removeDuplicates().dropFirst()
            .debounce(for: .seconds(2), scheduler: RunLoop.main)) { _ in
            Task { await health.syncWater(repo: repo) }
        }
    }
}

@MainActor
private enum DailyFolderBackup {
    private static var waiting = false

    static func startWhenQuiet(checkpoint: @escaping () async -> Bool) {
        guard !waiting else { return }
        waiting = true
        Task(priority: .background) {
            try? await Task.sleep(for: .seconds(60))
            await FolderBackup.catchUpIfDue(checkpoint: checkpoint)
            await MainActor.run { waiting = false }
        }
    }
}
