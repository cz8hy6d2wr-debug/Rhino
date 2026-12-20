import SwiftUI
import Combine
import Observation
import WhoopProtocol
import WhoopStore
import StrandAnalytics
import StrandImport
import OuraProtocol
#if os(iOS)
import UserNotifications
#if os(iOS)
import WidgetKit
#endif
#endif

enum HRCoachingHapticOwner: Equatable {
    case ceiling
    case zoneTraining
    case none

    static func resolve(ceilingActive: Bool, zoneTrainingActive: Bool) -> Self {
        if ceilingActive { return .ceiling }
        if zoneTrainingActive { return .zoneTraining }
        return .none
    }
}

@MainActor
@Observable
final class AppModel {

    static let backstopLaunchDelayNs: UInt64 = 60_000_000_000

    static weak var shared: AppModel?

    static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    static func stamped(_ line: String) -> String {
        "[\(logTimeFormatter.string(from: Date()))] \(line)"
    }

    let deviceId = "my-whoop"

    let appleDeviceId = "apple-health"

    let live: LiveState

    let ble: BLEManager

    let repo: Repository

    let profile = ProfileStore()

    let personalZones = PersonalZonesModel()

    let behavior = BehaviorStore()

    @ObservationIgnored private var hrCeilingEngine = HRCeilingAlertEngine()
    @ObservationIgnored private var lastHRCeilingBPM: Double?
    @ObservationIgnored private var lastHRCeilingGate = false
    @ObservationIgnored private var lastHRCeilingReminderMode: HRCeilingReminderMode?
    @ObservationIgnored private var zoneTrainingEngine = HRZoneTrainingEngine()
    @ObservationIgnored private var zoneHapticGeneration = 0
    @ObservationIgnored private var zoneHapticActiveUntil = Date.distantPast

    let intelligence: IntelligenceEngine

    let coach: AICoachEngine

    private(set) var deviceRegistry: DeviceRegistry? { didSet { deviceRegistrySubject.send(deviceRegistry) } }

    @ObservationIgnored private let deviceRegistrySubject = CurrentValueSubject<DeviceRegistry?, Never>(nil)
    var deviceRegistryPublisher: AnyPublisher<DeviceRegistry?, Never> { deviceRegistrySubject.eraseToAnyPublisher() }

    @ObservationIgnored private(set) var sourceCoordinator: SourceCoordinator?

    var moments: [Date] = []

    var sleepMarks: [Date] = []

    var activeWorkout: ActiveWorkout? {
        didSet {
            Repository.sessionsUnderWay["cardio"] = activeWorkout.map { Int($0.start.timeIntervalSince1970) }
            activeWorkoutSubject.send(activeWorkout)
        }
    }

    @ObservationIgnored private let activeWorkoutSubject = CurrentValueSubject<ActiveWorkout?, Never>(nil)
    var activeWorkoutPublisher: AnyPublisher<ActiveWorkout?, Never> { activeWorkoutSubject.eraseToAnyPublisher() }

    @ObservationIgnored private var zoneTrainingTargetZone: Int?

    var lastWorkout: WorkoutRow?

    let gpsRecorder = GpsWorkoutRecorder()
    let autoPause = WorkoutAutoPause()
    let voiceCues = WorkoutVoiceCues()

    @ObservationIgnored private var activeWorkoutIsGps = false

    struct ActiveWorkout: Equatable {
        let start: Date

        var sport: String = WorkoutCatalog.defaultSportName
        var samples: [HRSample] = []
        var liveStrain: Double = 0
        var avgHr: Int = 0
        var peakHr: Int = 0

        var targetZone: Int? = nil
        var pausedAt: Date?
        var pausedDuration: TimeInterval = 0

        var goal: CardioGoal? = nil

        var goalReached = false

        var isPaused: Bool { pausedAt != nil }

        mutating func recordSample(_ sample: HRSample) -> Bool {
            if let last = samples.last, last.ts == sample.ts {
                peakHr = max(peakHr, sample.bpm)
                return false
            }
            samples.append(sample)
            return true
        }

        var savedPeak: Int? { samples.map(\.bpm).max().map { max($0, peakHr) } }

        func elapsed(at now: Date = Date()) -> TimeInterval {
            ActiveWorkoutClock.activeElapsed(start: start, pausedAt: pausedAt,
                                             pausedDuration: pausedDuration, now: now)
        }
    }
    struct HealthAlert: Equatable {
        let message: IllnessSignalEngine.Message
        let firedSignals: [String]
    }

    var healthAlert: HealthAlert?

    var illnessSignal: IllnessSignalEngine.Result?

    var illnessDistance: IllnessDistance.Result?

    var cyclePhase: CyclePhaseEngine.Result?

    var cycleCurve: [Double] = []

    var circadianPhase: CircadianEngine.PhaseEstimate?

    let stressNudgeCenter = StressNudgeCenter()

    @ObservationIgnored private var lastDoubleTapAt: Date = .distantPast
    @ObservationIgnored private var lastCoachZone: Int = -1

    @ObservationIgnored private var rrBuf: [Int] = []

    @ObservationIgnored private var stressPackets = RRPacketCursor()
    @ObservationIgnored private var stressState = BiofeedbackPrefs.loadStressState()

    @ObservationIgnored var bpm: Int? {
        willSet {
        }
        didSet { bpmUpdates.send(bpm) }
    }
    let bpmUpdates = CurrentValueSubject<Int?, Never>(nil)
    @ObservationIgnored private var hrWindow: [(t: Date, v: Double)] = []
    @ObservationIgnored private var hrCancellables = Set<AnyCancellable>()

    @ObservationIgnored private var lastActivityScan = Date.distantPast
    private static let activityScanIntervalS: TimeInterval = 4 * 60

    @ObservationIgnored private var readSpineCancellable: AnyCancellable?

    @ObservationIgnored private var smartAlarmRearmTimer: Timer?

    @ObservationIgnored private var lastSyncFingerprint: String?

    init() {
        let live = LiveState()
        self.live = live

        WhoopStrain.tables = WhoopStrain.Tables.load(from: .main)
        AlarmWakeOverrides.cancelRemovedWindDownReminderOnce()

        self.ble = BLEManager(state: live, deviceId: deviceId)
        self.repo = Repository(deviceId: deviceId)
        EcgRecorder.shared.attach(ble: ble, repo: repo)
        self.repo.startLogBook()
        self.coach = AICoachEngine(repo: repo)
        self.intelligence = IntelligenceEngine(repo: repo, profile: profile, deviceId: deviceId)

        self.intelligence.diagnosticSink = { [live] line, domain in live.append(log: line, domain: domain) }

        self.repo.workoutsLog = { [live] line in live.append(log: line, domain: .workouts) }
        self.gpsRecorder.workoutsLog = { [live] line in live.append(log: line, domain: .workouts) }

        self.repo.strainProfile = Repository.StrainProfile(hrMax: Double(profile.hrMax), sex: profile.sex)
        followStrainProfile()

        live.$heartRate.sink { [weak self] hr in
            guard let self else { return }
            self.ingestHR(heartRate: hr, rr: self.live.rr)
        }.store(in: &hrCancellables)
        live.$rr.sink { [weak self] rr in
            guard let self else { return }
            self.ingestHR(heartRate: self.live.heartRate, rr: rr)
        }.store(in: &hrCancellables)

        live.$connected.sink { [weak self] isConnected in

            guard isConnected, let self else { return }
            Task { await self.refreshRRTransportFacts() }
        }.store(in: &hrCancellables)

        live.onDoubleTap = { [weak self] in self?.handleDoubleTap() }
        live.onWristChange = { [weak self] worn in self?.handleWristChange(worn) }

        live.$charging.removeDuplicates().sink { charging in
            if charging == true { WearNotifier.withdraw() }
        }.store(in: &hrCancellables)

        live.onSmartAlarmFired = { [weak self] in
            guard let self, self.wakeAlarmActive else { return }
            self.wakeStarted()

            AppModel.postSmartAlarm()
            self.applySmartAlarm()
        }

        live.onBatteryUpdate = { [weak self] pct in
            guard let self else { return }
            BatteryNotifier.onBatteryUpdate(pct: Int(pct.rounded()),
                                            charging: self.live.charging,
                                            enabled: self.behavior.batteryAlerts)

            BatteryNotifier.onRuntimeEstimate(remainingHours: self.live.batteryEstimate?.remainingHours,
                                              charging: self.live.charging,
                                              enabled: self.behavior.batteryAlerts
                                                    && self.behavior.batteryPredictiveAlerts)

            BatteryNotifier.onCriticalBattery(pct: Int(pct.rounded()),
                                              charging: self.live.charging,
                                              enabled: self.behavior.batteryAlerts)

            BatteryNotifier.onBedtimeRunway(
                nowSecOfDay: Self.localSecOfDayNow(),
                habitualMidsleepSec: self.habitualMidsleepCache,
                typicalSleepHours: BatteryEstimator.typicalSleepHours(
                    nightlyHours: self.repo.days.compactMap { $0.totalSleepMin.map { $0 / 60.0 } }),
                usableRemainingHours: self.live.batteryEstimate.map(BatteryEstimator.usableRemainingHours),
                charging: self.live.charging,
                enabled: self.behavior.batteryAlerts && self.behavior.batteryPredictiveAlerts)
        }

        bpmUpdates.sink { [weak self] hr in
            guard let self else { return }
            self.coachZone(hr)

            let ceilingCue = self.evaluateHRCeiling(hr, at: Date())
            self.evaluateHRZoneTraining(hr, at: Date(), ceilingCue: ceilingCue)

            if Date().timeIntervalSince(self.lastActivityScan) >= Self.activityScanIntervalS {
                self.lastActivityScan = Date()
                Task { @MainActor in
                    if await self.repo.autoLogDetectedActivities() > 0 { await self.repo.refresh() }
                }
            }
        }.store(in: &hrCancellables)

        repo.daysPublisher.sink { [weak self] days in
            self?.evaluateIllness(days)
            self?.evaluateStrainTarget()

            self?.refreshHabitualMidsleep()
        }.store(in: &hrCancellables)
        #if os(iOS)

        repo.daysPublisher.debounce(for: .seconds(3), scheduler: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            Task { await AuraNotices.refresh(repo: self.repo) }
        }.store(in: &hrCancellables)
        #endif

        live.$connectSettled.dropFirst().sink { [weak self] _ in
            guard let self, self.wakeAlarmActive || self.ble.disarmPending else { return }
            self.applySmartAlarm()
        }.store(in: &hrCancellables)

        scheduleDailySmartAlarmRearm()

        live.$bonded.removeDuplicates().sink { [weak self] _ in
            guard let self else { return }
            self.ble.setKeepRealtimeForData(PuffinExperiment.keepRealtimeForDataEnabled)
            self.applyPowerSaving()
        }.store(in: &hrCancellables)

        live.$lastSyncedAt
            .dropFirst()
            .compactMap { $0 }
            .removeDuplicates()
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { [weak self] in await self?.refreshAfterCompletedBackfill() }
            }
            .store(in: &hrCancellables)
        #if os(iOS)

        live.$lastSyncedAt
            .compactMap { $0 }
            .removeDuplicates()
            .sink { [weak self] _ in self?.rearmSyncReminder() }
            .store(in: &hrCancellables)
        #endif

        moments = (UserDefaults.standard.array(forKey: "moments") as? [Double] ?? [])
            .map { Date(timeIntervalSince1970: $0) }
        sleepMarks = (UserDefaults.standard.array(forKey: "sleepMarks") as? [Double] ?? [])
            .map { Date(timeIntervalSince1970: $0) }

        rehydrateActiveWorkout()

        if !PendingWorkoutSaves.all().isEmpty {
            Task { [weak self] in await self?.savePendingWorkouts() }
        }

        AppModel.shared = self

        ble.setKeepRealtimeForData(PuffinExperiment.keepRealtimeForDataEnabled)
        applyPowerSaving()

        Task.detached { AppModel.purgeImportInbox(); AppModel.purgeImportTemp() }

        Task(priority: .utility) { [weak self] in
            guard let self else { return }
            #if DEBUG

            if AppleDemoSeeder.requested, let store = await self.repo.storeHandle() {
                await AppleDemoSeeder.seedIfRequested(into: store)

                self.live.batteryPct = 68
            }
            #endif

            let refreshStarted = Date()
            await self.repo.refresh(days: 120)
            self.live.append(log: Self.stamped(String(format: "Launch: first data ready in %.1f s",
                                                      Date().timeIntervalSince(refreshStarted))))
            await self.repo.refresh()
            await self.wireSourceCoordinator()
            await self.recordAppVersionChangeIfNeeded()

            if let store = await self.repo.storeHandle(),
               await WhoopImporter.repairAbsoluteSkinTempIfNeeded(store: store, deviceId: self.deviceId) {
                await self.repo.refresh()
            }
            try? await Task.sleep(nanoseconds: 6_000_000_000)

            var importWaited = 0
            while NoopDataFlow.shared.isReading && !Task.isCancelled && importWaited < 180 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                importWaited += 1
            }

            await self.intelligence.runTimestampHealIfNeeded()

            await self.intelligence.runEffortRescoreIfNeeded()

            await self.refreshV5Signals()
            try? await Task.sleep(nanoseconds: Self.backstopLaunchDelayNs)
            while !Task.isCancelled {

                await self.intelligence.runTimestampHealIfNeeded()

                await RescoreBackgroundScheduler.run(owesOnDefer: false,
                                                     log: { [live = self.live] line in
                                                         live.append(log: line)
                                                     }) {
                    await self.intelligence.analyzeRecent(force: false)
                }

                await self.refreshV5Signals()

                try? await Task.sleep(nanoseconds: 1_800_000_000_000)
            }
        }
    }

    func applyPowerSaving() {
        let on = PuffinExperiment.powerSavingEnabled

        ble.setLowRefreshMode(on && PuffinExperiment.lowRefreshEnabled)
        ble.setLowBatteryOffloadThrottle(on ? PuffinExperiment.powerSavingBatteryPct : 0)

        ble.setPauseCaptureOnPowerSave(on && PuffinExperiment.pauseHrvOnPowerSaveEnabled,
                                       thresholdPct: PuffinExperiment.powerSavingBatteryPct)
    }

    private func refreshRRTransportFacts() async {

        guard let store = await repo.storeHandle() else {
            live.clearRRTransport()
            return
        }
        let owner = repo.deviceId
        let strict = (try? await store.isWhoop5RRSource(deviceId: owner)) ?? false

        guard strict else {
            live.setRRTransport(strictWhoop5: false, firstRecordedUnix: nil, firstScorableUnix: nil)
            return
        }
        let firstRecorded = (try? await store.firstRecordedRRTimestamp(deviceId: owner)) ?? nil
        let firstScorable = (try? await store.firstScorableWhoop5RRTimestamp(deviceId: owner)) ?? nil

        live.setRRTransport(strictWhoop5: strict, firstRecordedUnix: firstRecorded,
                            firstScorableUnix: firstScorable)
    }

    private func recordAppVersionChangeIfNeeded() async {
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let last = UserDefaults.standard.string(forKey: "noop.lastSeenVersion")
        guard AppVersionEvent.shouldRecord(lastSeen: last, current: current), let last else {

            UserDefaults.standard.setIfChanged(current, forKey: "noop.lastSeenVersion")
            return
        }

        guard let store = await repo.storeHandle() else { return }
        let payload = AppVersionEvent.payloadJson(from: last, to: current,
                                                  schemaVersion: WhoopStoreInfo.schemaVersion)
        do {
            try await store.recordEvent(deviceId: "noop-app", ts: Int(Date().timeIntervalSince1970),
                                        kind: AppVersionEvent.kind, payloadJSON: payload)
            UserDefaults.standard.setIfChanged(current, forKey: "noop.lastSeenVersion")
        } catch {

        }
    }

    private func wireSourceCoordinator() async {
        guard sourceCoordinator == nil, let store = await repo.storeHandle() else { return }
        let registry = DeviceRegistry(store: DeviceRegistryStore(dbQueue: store.registryWriter))
        registry.reload()

        if registry.reclaimLegacyWhoop() {
            live.append(log: "Re-paired strap folded back onto its original history (my-whoop).")
        }
        let coordinator = SourceCoordinator(
            registry: registry,
            live: live,
            storeHandle: { [weak self] in await self?.repo.storeHandle() },

            startWhoop: { [weak self] in self?.ble.setWhoopIsActiveDevice(true); self?.scan() },
            stopWhoop: { [weak self] in self?.ble.setWhoopIsActiveDevice(false); self?.disconnect() },

            setWhoopPreferredPeripheral: { [weak self] uuid in self?.ble.setPreferredPeripheral(uuid) },
            setWhoopActiveDeviceId: { [weak self] id in self?.ble.setActiveDeviceId(id) },

            connectedPeripheralUUID: ble.$connectedPeripheralUUID.eraseToAnyPublisher(),

            straplog: { [weak self] line in
                self?.live.append(log: "[\(AppModel.logTimeFormatter.string(from: Date()))] \(line)")
            },
            ouraNightBand: { [weak self] in self?.ouraNightBand() })
        coordinator.start()
        self.deviceRegistry = registry

        self.ble.onSerialIdentityAdopted = { [weak registry] serialId in
            registry?.setActive(serialId)
        }
        self.sourceCoordinator = coordinator
        bindOuraFeatureStatusMirror()

        readSpineCancellable = registry.$activeDeviceId
            .removeDuplicates()
            .sink { [weak self] id in
                Task { await self?.adoptActiveDevice(id) }
            }
    }

    private func adoptActiveDevice(_ activeId: String) async {
        let trimmed = activeId.trimmingCharacters(in: .whitespaces)
        let repoMoved = repo.adoptActiveDeviceId(trimmed)
        guard repoMoved else { return }
        live.append(log: "Read spine re-pointed to active device after registry change (#814).")
        await repo.refresh()
        await intelligence.analyzeRecent()
    }

    #if os(iOS)

    @ObservationIgnored var healthWriteBack: (() async -> Void)?
    #endif

    func runDeferredRescoreIfOwed() async {
        await intelligence.runSleepWearRescoreIfNeeded()

        guard RescoreBackgroundScheduler.isRescoreOwed, !intelligence.computing else { return }

        let fromCompletedPass = RescoreBackgroundScheduler.isOwedAfterCompletedPass
        live.append(log: "re-score: resuming a pass an earlier attempt could not finish (#1538)"
                    + (fromCompletedPass ? " — debt is from a completed pass, gating on the fingerprint (#2238)" : ""))
        await intelligence.analyzeRecent(skipIfUnchanged: fromCompletedPass,
                                         triggerLabel: fromCompletedPass ? "resume-gated" : "resume-forced")
        #if os(iOS)

        await WidgetSnapshot.publish(from: self)

        await healthWriteBack?()
        #endif
    }

    private var postOffloadRefreshInFlight = false

    private var postOffloadRefreshPending = false

    private func refreshAfterCompletedBackfill() async {
        if postOffloadRefreshInFlight {
            postOffloadRefreshPending = true
            return
        }
        postOffloadRefreshInFlight = true
        await refreshAfterCompletedBackfillOnce()

        postOffloadRefreshInFlight = false
        if postOffloadRefreshPending {
            postOffloadRefreshPending = false
            await refreshAfterCompletedBackfill()
        }
    }

    private func refreshAfterCompletedBackfillOnce() async {

        let waitStartedAt = ProcessInfo.processInfo.systemUptime
        while PostBackfillPacing.keepWaiting(now: ProcessInfo.processInfo.systemUptime,
                                             waitStartedAt: waitStartedAt,
                                             lastChunkAt: live.lastBackfillChunkAt) {
            try? await Task.sleep(nanoseconds: UInt64(PostBackfillPacing.pollSeconds * 1_000_000_000))
        }
        #if os(iOS)

        UpdateCheckBackgroundTask.lookIfDue()
        #endif

        if live.connected, !live.chargeEdgeSeen {
            let since = Int(Date().timeIntervalSince1970) - 6 * 3600
            live.seedChargeEdges(await repo.chargeEdges(since: since))
        }

        let fingerprint = try? await repo.storeHandle()?.analysisFingerprint()
        if let fingerprint, fingerprint == lastSyncFingerprint, !RescoreBackgroundScheduler.isRescoreOwed {
            live.append(log: "Backfill: nothing new, skipping refresh and scoring")
            return
        }
        lastSyncFingerprint = fingerprint
        PhoneActivity.countSync()
        live.append(log: "Backfill: refreshing dashboard cache from completed sync")
        await repo.refresh(days: 120)

        let todayIsScored = repo.days.last { $0.day == Repository.localDayKey(Date()) }?.recovery != nil
            || RescoreBackgroundScheduler.completedToday
        if !RescoreBackgroundScheduler.isBackgrounded,
           BackgroundWorkPolicy.skipForegroundRescore(secondsSinceLastPass: RescoreBackgroundScheduler.secondsSinceLastAttempt,
                                                      todayIsScored: todayIsScored, hot: PhoneActivity.hot) {

            live.append(log: "re-score: skipped, the last pass was moments ago and today is scored")
        } else if RescoreBackgroundScheduler.isBackgrounded,
                  BackgroundWorkPolicy.skipBackgroundRescore(secondsSinceLastPass: RescoreBackgroundScheduler.secondsSinceLastAttempt,
                                                             todayIsScored: todayIsScored, nightWanted: PhoneActivity.nightWanted,
                                                             hot: PhoneActivity.hot) {

            live.append(log: "re-score: background, waiting out the 15-minute spacing")
        } else {
        await RescoreBackgroundScheduler.run(passInProgress: intelligence.computing,
                                             log: { [live] line in live.append(log: line) }) {
            await intelligence.analyzeRecent(skipIfUnchanged: true)
        }
        }
        await refreshV5Signals()
        #if os(iOS)

        await WidgetSnapshot.publish(from: self)

        await healthWriteBack?()
        #endif
    }

    #if os(iOS)

    func rearmSyncReminder() {
        SyncReminder.rearm(enabled: behavior.syncReminder, lastSyncedAt: live.lastSyncedAt,
                           log: { [live] line in live.append(log: AppModel.stamped(line)) })
    }
    #endif

    private func ingestHR(heartRate: Int?, rr: [Int]) {
        var inst: Double?
        if let hr = heartRate, hr >= 30, hr <= 220 {
            inst = Double(hr)
        } else if let rr = rr.last, rr > 0 {
            let v = 60_000.0 / Double(rr)
            if v >= 30, v <= 220 { inst = v }
        }
        guard let inst else {

            if heartRate == nil && rr.isEmpty { resetSmoothing() }
            return
        }
        let now = Date()
        hrWindow.append((now, inst))
        hrWindow.removeAll { now.timeIntervalSince($0.t) > 10 }
        if hrWindow.count > 40 { hrWindow.removeFirst(hrWindow.count - 40) }
        let vals = hrWindow.map(\.v).sorted()

        let smoothed = vals.isEmpty ? nil : Int(vals[vals.count / 2].rounded())
        if bpm != smoothed { bpm = smoothed }
        captureWorkoutSample()
        evaluateStress()
    }

    func startWorkout(sport: String = WorkoutCatalog.defaultSportName, targetZone: Int? = nil,
                      goal: CardioGoal? = nil) {
        guard activeWorkout == nil else { return }
        lastWorkout = nil
        let name = sport.trimmingCharacters(in: .whitespaces)
        let resolved = name.isEmpty ? WorkoutCatalog.defaultSportName : name
        let started = Date()

        let validatedTarget = targetZone.flatMap { (1...5).contains($0) ? $0 : nil }
        activeWorkout = ActiveWorkout(start: started, sport: resolved, targetZone: validatedTarget,
                                      goal: goal.flatMap { $0.isValid ? $0 : nil })
        zoneTrainingTargetZone = validatedTarget
        ZoneTrainingPrefs.setLastTargetZone(validatedTarget)

        activeWorkoutIsGps = WorkoutCatalog.sport(named: resolved)?.isDistanceSport ?? false
        if activeWorkoutIsGps {
            gpsRecorder.start(startMs: Int64(started.timeIntervalSince1970 * 1000))
            armAutoPause(sport: resolved)
        }

        persistActiveWorkout()

        emitWorkoutsTrace(WorkoutsTrace.sessionLine(
            event: "start", sportKey: WorkoutSource.traceSportKey(resolved), hrSamples: 0))
        buzz(loops: 1, gate: HapticPrefs.workout)
    }

    private func emitWorkoutsTrace(_ build: @autoclosure () -> String) {
        guard TestCentre.active(.workouts) else { return }
        live.append(log: build(), domain: .workouts)
    }

    private func persistActiveWorkout() {
        guard let w = activeWorkout else { return }
        ActiveWorkoutPersistence.store(
            ActiveWorkoutPersistence.Snapshot(
                startSec: Int(w.start.timeIntervalSince1970),
                sport: w.sport,
                samples: w.samples,
                avgHr: w.avgHr,
                peakHr: w.peakHr,
                liveStrain: w.liveStrain,
                targetZone: w.targetZone,
                pausedAtSec: w.pausedAt.map { Int($0.timeIntervalSince1970) },
                pausedDurationSec: Int(w.pausedDuration),
                goal: w.goal, goalReached: w.goalReached ? true : nil))
    }

    private func rehydrateActiveWorkout() {
        guard activeWorkout == nil, let snap = ActiveWorkoutPersistence.load() else { return }
        var w = ActiveWorkout(start: Date(timeIntervalSince1970: TimeInterval(snap.startSec)),
                              sport: snap.sport)
        w.samples = snap.samples
        w.avgHr = snap.avgHr
        w.peakHr = snap.peakHr
        w.liveStrain = snap.liveStrain
        w.targetZone = snap.targetZone
        w.pausedAt = snap.pausedAtSec.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        w.pausedDuration = TimeInterval(snap.pausedDurationSec ?? 0)
        w.goal = snap.goal
        w.goalReached = snap.goalReached ?? false
        activeWorkout = w
        zoneTrainingTargetZone = w.targetZone

        activeWorkoutIsGps = WorkoutCatalog.sport(named: snap.sport)?.isDistanceSport ?? false
        if activeWorkoutIsGps {
            gpsRecorder.restore(
                startMs: Int64(snap.startSec) * 1000,
                pausedAtMs: snap.pausedAtSec.map { Int64($0) * 1000 },
                pausedDurationMs: Int64(snap.pausedDurationSec ?? 0) * 1000
            )
            armAutoPause(sport: snap.sport)
        }
    }

    func setWorkoutGoal(_ goal: CardioGoal?) {
        guard var w = activeWorkout else { return }
        w.goal = goal.flatMap { $0.isValid ? $0 : nil }
        w.goalReached = false
        activeWorkout = w
        persistActiveWorkout()
        checkWorkoutGoal()
    }

    func setWorkoutTargetZone(_ zone: Int?) {
        guard var w = activeWorkout else { return }
        w.targetZone = zone.flatMap { (1...5).contains($0) ? $0 : nil }
        activeWorkout = w
        zoneTrainingTargetZone = w.targetZone
        ZoneTrainingPrefs.setLastTargetZone(w.targetZone)
        persistActiveWorkout()
    }

    func workoutGoalProgress(at now: Date = Date()) -> Double? {
        guard let w = activeWorkout, let goal = w.goal else { return nil }
        return goal.progress(elapsedSeconds: w.elapsed(at: now), meters: gpsRecorder.distanceM)
    }

    func checkWorkoutGoal(at now: Date = Date()) {
        guard var w = activeWorkout, !w.isPaused, !w.goalReached,
              let p = workoutGoalProgress(at: now), p >= 1 else { return }
        w.goalReached = true
        activeWorkout = w
        persistActiveWorkout()
        buzz(loops: 3, gate: HapticPrefs.workout)
        NotificationCenter.default.post(name: Self.workoutGoalReached, object: nil)
    }

    static let workoutGoalReached = Notification.Name("noop.workout.goalReached")

    private func armAutoPause(sport: String) {
        gpsRecorder.onSpeed = { [weak self] v, t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.autoPause.speed(v, at: t)
                if let w = self.activeWorkout, !w.isPaused {
                    self.voiceCues.progress(meters: self.gpsRecorder.distanceM,
                                            activeSeconds: TimeInterval(w.elapsed(at: Date())),
                                            bpm: w.samples.last?.bpm)
                }
            }
        }
        autoPause.arm(sport: sport) { [weak self] event in self?.applyAutoPause(event) }
        voiceCues.arm()
    }

    private func applyAutoPause(_ event: AutoPause.Event) {
        guard var w = activeWorkout, activeWorkoutIsGps else { return }
        switch event {
        case .pause:
            guard !w.isPaused else { return }
            w.pausedAt = Date()
            gpsRecorder.hold()
            voiceCues.paused(true)
        case .resume:
            guard let pausedAt = w.pausedAt, gpsRecorder.holding else { return }
            w.pausedDuration += Date().timeIntervalSince(pausedAt)
            w.pausedAt = nil
            gpsRecorder.release()
            voiceCues.paused(false)
        }
        activeWorkout = w
        persistActiveWorkout()
    }

    func toggleWorkoutPause() {
        autoPause.resetAfterManual()
        guard var w = activeWorkout else { return }
        if let pausedAt = w.pausedAt {
            w.pausedDuration += Date().timeIntervalSince(pausedAt)
            w.pausedAt = nil
            if activeWorkoutIsGps { gpsRecorder.resume(); voiceCues.paused(false) }
        } else {
            w.pausedAt = Date()
            if activeWorkoutIsGps { gpsRecorder.pause(); voiceCues.paused(true) }
        }
        activeWorkout = w
        persistActiveWorkout()
    }

    func discardWorkout() {
        guard activeWorkout != nil else { return }
        activeWorkout = nil
        if activeWorkoutIsGps { gpsRecorder.stop() }
        autoPause.disarm()
        voiceCues.disarm()
        activeWorkoutIsGps = false
        ActiveWorkoutPersistence.clear()
        lastWorkout = nil
    }

    static let minimumWorkoutSeconds: TimeInterval = 60

    nonisolated static func isTooShortToSave(elapsedSeconds: TimeInterval) -> Bool {
        elapsedSeconds < minimumWorkoutSeconds
    }

    func endWorkout() {
        guard let w = activeWorkout else { return }
        activeWorkout = nil
        let wasGps = activeWorkoutIsGps
        activeWorkoutIsGps = false

        ActiveWorkoutPersistence.clear()

        var route: WorkoutRoute?
        if wasGps {
            gpsRecorder.stop()
            autoPause.disarm()
            voiceCues.disarm()
            route = gpsRecorder.capturedRoute()
        }
        let samples = w.samples
        let end = Date()

        let elapsed = w.elapsed(at: end)
        if Self.isTooShortToSave(elapsedSeconds: elapsed) {
            emitWorkoutsTrace(WorkoutsTrace.sessionLine(
                event: "discarded", sportKey: WorkoutSource.traceSportKey(w.sport),
                hrSamples: samples.count, durationSec: Int(elapsed),
                gpsPoints: wasGps ? gpsRecorder.pointCount : nil))

            lastWorkout = nil
            return
        }
        let avg = samples.isEmpty ? nil
            : Int((Double(samples.map(\.bpm).reduce(0, +)) / Double(samples.count)).rounded())
        let peak = w.savedPeak

        let restingHR = repo.today?.restingHr.map(Double.init) ?? StrainScorer.defaultRestingHR
        let strain = samples.count >= 2
            ? StrainScorer.strain(samples, maxHR: Double(profile.hrMax),
                                  restingHR: restingHR,
                                  method: PuffinExperiment.effortMethod.forWorkout, sex: profile.sex) : nil

        let up = UserProfile(weightKg: profile.weightKg, heightCm: profile.heightCm,
                             age: Double(profile.age), sex: profile.sex)
        let kcal = samples.count >= 2

            ? Calories.estimateBoutCalories(samples, profile: up, hrmax: Double(profile.hrMax),
                                            restingHR: restingHR).0
            : 0
        let startTs = Int(w.start.timeIntervalSince1970)
        let row = WorkoutRow(
            startTs: startTs, endTs: Int(end.timeIntervalSince1970),
            sport: w.sport, source: "manual", durationS: w.elapsed(at: end),
            energyKcal: kcal > 0 ? kcal : nil, avgHr: avg, maxHr: peak, strain: strain,

            distanceM: route?.distanceM, zonesJSON: nil, notes: nil, steps: nil)

        if let route { RouteStore.store(route, startTs: startTs, sport: w.sport) }
        lastWorkout = row

        emitWorkoutsTrace(WorkoutsTrace.sessionLine(
            event: "end", sportKey: WorkoutSource.traceSportKey(w.sport), hrSamples: samples.count,
            durationSec: Int(w.elapsed(at: end)),
            gpsPoints: wasGps ? gpsRecorder.pointCount : nil))
        buzz(loops: 2, gate: HapticPrefs.workout)

        PendingWorkoutSaves.add(row)
        Task { [weak self] in
            await self?.savePendingWorkouts()
        }
    }

    func savePendingWorkouts() async {
        let pending = PendingWorkoutSaves.all()
        guard !pending.isEmpty, let store = await repo.storeHandle() else { return }
        var saved = 0
        for row in pending {
            do {
                try await store.upsertWorkouts([row], deviceId: deviceId)
                PendingWorkoutSaves.remove(row)
                saved += 1

                NotificationCenter.default.post(name: Notification.Name("noop.fitness.changed"), object: nil)
            } catch {
                live.append(log: "Workout save failed, kept to retry: \(row.sport) at \(row.startTs) — \(error.localizedDescription)")
            }
        }
        if saved > 0 { await repo.refresh() }
    }

    private func captureWorkoutSample() {
        guard var w = activeWorkout, !w.isPaused, let hr = bpm else { return }

        let peakBefore = w.peakHr
        guard w.recordSample(HRSample(ts: Int(Date().timeIntervalSince1970), bpm: hr)) else {
            if w.peakHr != peakBefore { activeWorkout = w }
            return
        }
        w.peakHr = max(w.peakHr, hr)
        w.avgHr = Int((Double(w.samples.map(\.bpm).reduce(0, +)) / Double(w.samples.count)).rounded())
        w.liveStrain = StrainScorer.strain(w.samples, maxHR: Double(profile.hrMax),
                                              method: PuffinExperiment.effortMethod.forWorkout, sex: profile.sex) ?? 0
        activeWorkout = w

        persistActiveWorkout()
        checkWorkoutGoal()
    }

    func resetSmoothing() {
        hrWindow.removeAll()
        bpm = nil
    }

    private func evaluateStress() {

        guard stressPackets.isNew(live.rrSeq) else { return }
        let fresh = live.rr.filter { $0 > 300 && $0 < 2000 }
        guard !fresh.isEmpty else { return }
        rrBuf.append(contentsOf: fresh)
        if rrBuf.count > 120 { rrBuf.removeFirst(rrBuf.count - 120) }

        let cfg = BiofeedbackPrefs.stressConfig()
        guard cfg.enabled, live.bonded, live.worn else { return }
        let decision = StressOnsetDetector.evaluate(
            rrBuffer: rrBuf,
            currentHR: bpm.map(Double.init),
            recentMotionG: nil,
            sessionActive: stressNudgeCenter.pending != nil,
            state: stressState,
            config: cfg,
            nowSec: Int(Date().timeIntervalSince1970),
            tzOffsetSec: TimeZone.current.secondsFromGMT())
        stressState = decision.nextState
        BiofeedbackPrefs.saveStressState(decision.nextState)
        guard decision.shouldNudge else { return }
        if canBuzz { buzz(loops: UInt8(clamping: decision.buzzLoops)) }
        stressNudgeCenter.present(fastRMSSD: decision.fastRMSSD, baselineRMSSD: decision.baselineRMSSD)
        live.append(log: "Stress check-in , HRV dipped while still")
    }

    private var canBuzz: Bool { live.bonded && live.encryptedBond }

    func scan(model: WhoopModel? = nil) {
        let chosen = model
            ?? UserDefaults.standard.string(forKey: "selectedWhoopModel").flatMap(WhoopModel.init(rawValue:))
            ?? .whoop4
        ble.connect(model: chosen)
    }
    func disconnect() { ble.disconnect() }

    func rebootStrap() { ble.rebootStrap() }

    func rebootProbe(_ variant: RebootProbeVariant) { ble.rebootProbe(variant) }

    func probeExtendedBatteryInfo() { ble.probeExtendedBatteryInfo() }
    func clearExtendedBatteryProbe() { ble.clearExtendedBatteryProbe() }

    func probeBodyLocationAndStatus() { ble.probeBodyLocationAndStatus() }
    func clearBodyLocationProbe() { ble.clearBodyLocationProbe() }

    func probeFeatureFlags() { ble.probeFeatureFlags() }
    func clearFeatureFlagProbe() { ble.clearFeatureFlagProbe() }

    var isWhoop5MG: Bool { ble.isWhoop5MG }

    func ecgSelectWrist(_ wrist: Whoop5Ecg.WristSelection) { ble.ecgSelectWrist(wrist) }
    func ecgStartCapture() { ble.ecgStartCapture() }

    func ecgStopCapture(reportsResult: Bool = true) { ble.ecgStopCapture(reportsResult: reportsResult) }
    func clearEcgProbe() { ble.clearEcgProbe() }

    var ecgMayBeRunning: Bool { ble.ecgMayBeRunning }

    func probeDeviceConfigValues() { ble.probeDeviceConfigValues() }
    func clearDeviceConfigProbe() { ble.clearDeviceConfigProbe() }

    func prepareStrapSwitch() { ble.prepareForModelSwitch() }

    var discoveredWhoops: [(uuid: String, name: String, rssi: Int)] { ble.discoveredWhoops }

    var whoop5Detected: Bool { ble.isWhoop5 }

    func presentWhoopScan(model: WhoopModel) {
        UserDefaults.standard.set(model.rawValue, forKey: "selectedWhoopModel")
        ble.prepareForPresentScan(model: model)
        ble.connect(model: model)
        ble.scanForWhoops()
    }

    func stopWhoopScan() { ble.stopWhoopScan() }

    func registerDevice(_ device: PairedDevice, makeActive: Bool) {
        guard let registry = deviceRegistry else { return }
        registry.add(device)
        if makeActive {

            registry.setActive(device.id)

            let activeId = registry.reclaimLegacyWhoop() ? registry.activeDeviceId : device.id
            Task { [weak self] in await self?.adoptActiveDevice(activeId) }
        }
    }

    #if os(iOS)

    func refreshAfterAppleHealthSync(authorized: Bool, now: Date = Date()) async {
        await wireSourceCoordinator()
        guard let registry = deviceRegistry, let store = await repo.storeHandle() else {
            await repo.refresh()
            return
        }

        let current = registry.devices.first(where: { $0.id == registry.activeDeviceId })
        var currentHasRecentData = false
        if let current {
            let range = AppleWatchDevice.recentDayRange(now: now)
            let cutoff = Int(now.timeIntervalSince1970) - AppleWatchDevice.recentWindowDays * 86_400
            let latestHR = (try? await store.latestHRSampleTs(deviceId: current.id)) ?? nil
            let recentDaily = (try? await store.dailyMetrics(
                deviceId: current.id, from: range.from, to: range.to)) ?? []
            currentHasRecentData = (latestHR ?? 0) >= cutoff || !recentDaily.isEmpty
        }

        await AppleWatchDevice.registerIfAuthorized(
            registry: registry, store: store, authorized: authorized, now: now)
        guard registry.devices.contains(where: { $0.id == AppleWatchDevice.deviceId }) else {
            await repo.refresh()
            return
        }

        if AppleWatchDevice.shouldAutoActivate(
            current: current, currentHasRecentData: currentHasRecentData) {
            registry.setActive(AppleWatchDevice.deviceId)
            await adoptActiveDevice(AppleWatchDevice.deviceId)
        } else if registry.activeDeviceId == AppleWatchDevice.deviceId {

            await adoptActiveDevice(AppleWatchDevice.deviceId)
            await repo.refresh()
        } else {
            await repo.refresh()
        }
    }
    #endif

    private(set) var ouraAdoptPhase: OuraLiveSource.AdoptPhase = .idle

    private(set) var ouraNeedsPairing: String?

    @ObservationIgnored private var ouraAdoptCancellables = Set<AnyCancellable>()

    private(set) var ouraFeatureStatuses: [Int: OuraFeatureStatus] = [:]
    @ObservationIgnored private var ouraFeatureStatusCancellable: AnyCancellable?

    private(set) var ouraLinkPhase: OuraLiveSource.LinkPhase = .disconnected
    @ObservationIgnored private var ouraLinkPhaseCancellable: AnyCancellable?

    private func bindOuraFeatureStatusMirror() {
        guard let coordinator = sourceCoordinator else { return }
        ouraFeatureStatusCancellable = coordinator.$ouraSource
            .flatMap { source -> AnyPublisher<[Int: OuraFeatureStatus], Never> in
                source?.$featureStatuses.eraseToAnyPublisher()
                    ?? Just([:]).eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.ouraFeatureStatuses = $0 }
        ouraLinkPhaseCancellable = coordinator.$ouraSource
            .flatMap { source -> AnyPublisher<OuraLiveSource.LinkPhase, Never> in
                source?.$linkPhase.eraseToAnyPublisher()
                    ?? Just(.disconnected).eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.ouraLinkPhase = $0 }
    }

    func reconnectOuraRing() {
        sourceCoordinator?.reconnectActiveRing()
    }

    func adoptOuraRing(_ device: PairedDevice) {
        sourceCoordinator?.requestOuraAdopt(deviceId: device.id)

        ouraAdoptPhase = .idle
        ouraNeedsPairing = nil
        registerDevice(device, makeActive: true)
        bindOuraAdoptMirror()
    }

    private func bindOuraAdoptMirror() {
        ouraAdoptCancellables.removeAll()
        guard let coordinator = sourceCoordinator else { return }
        coordinator.$ouraSource
            .flatMap { source -> AnyPublisher<OuraLiveSource.AdoptPhase, Never> in
                source?.$adoptPhase.eraseToAnyPublisher()
                    ?? Just(.idle).eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.ouraAdoptPhase = $0 }
            .store(in: &ouraAdoptCancellables)
        coordinator.$ouraSource
            .flatMap { source -> AnyPublisher<String?, Never> in
                source?.$needsPairing.eraseToAnyPublisher()
                    ?? Just(nil).eraseToAnyPublisher()
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.ouraNeedsPairing = $0 }
            .store(in: &ouraAdoptCancellables)
    }

    @ObservationIgnored private var realtimeWanters = 0

    func startRealtimeHR() {
        if realtimeWanters == 0 {
            resetSmoothing()
            ble.startRealtime()
        }
        realtimeWanters += 1
    }

    func stopRealtimeHR() {
        realtimeWanters = max(0, realtimeWanters - 1)
        if realtimeWanters == 0 { ble.stopRealtime() }
    }

    func rearmRealtimeIfWanted() {
        guard realtimeWanters > 0 else { return }
        ble.startRealtime()
    }

    func getBattery() { ble.refreshBattery() }

    func buzz(loops: UInt8 = 2) {
        ble.send(.runHapticsPattern, payload: [2, loops, 0, 0, 0])
    }

    func buzz(loops: UInt8 = 2, gate: String) {
        if HapticPrefs.enabled(gate) { buzz(loops: loops) }
    }

    func buzzStrapOnce() {
        ble.buzzStrapOnce()
    }

    func stopHaptics() {
        ble.send(.stopHaptics, payload: [0x00])
    }

    static let wristAlertsMasterKey = "notif.masterEnabled"

    static func postInactivity(minutes: Int) {
        #if os(iOS)
        let body = minutes > 0
            ? String(localized: "You've been seated for about \(minutes) min. Time to move.")
            : String(localized: "Time to move. You've been seated a while.")
        postWristAlert(identifier: "inactivity-nudge", title: String(localized: "Move reminder"), body: body, route: "today")
        #endif
    }

    static func postSmartAlarm() {
        #if os(iOS)
        postWristAlert(identifier: "smart-alarm-wake", title: String(localized: "Smart alarm"),
                       body: String(localized: "Good morning. Your smart alarm just woke you."),
                       route: "alarm", parent: "tonight")
        #endif
    }

    #if os(iOS)

    private static func postWristAlert(identifier: String, title: String, body: String,
                                       route: String, parent: String? = nil) {
        guard UserDefaults.standard.bool(forKey: wristAlertsMasterKey) else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.opens(route, from: parent)
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        }
    }
    #endif

    private static let smartAlarmBackupId = "smart-alarm-wake-backup"
    private static var smartAlarmBackupIds: [String] {
        [smartAlarmBackupId] + (1...7).map { "\(smartAlarmBackupId)-d\($0)" }
    }

    static func scheduleSmartAlarmBackupNotification(minutes: Int, weekdays: Set<Int>,
                                                     overrides: [Int: Int] = [:],
                                                     log: ((String) -> Void)? = nil) {
        #if os(iOS)
        let center = UNUserNotificationCenter.current()

        center.removePendingNotificationRequests(withIdentifiers: smartAlarmBackupIds)

        let valid = weekdays.filter { (1...7).contains($0) }

        if !weekdays.isEmpty && valid.isEmpty { return }

        let cleanOverrides = overrides.filter { (1...7).contains($0.key) && (0..<24 * 60).contains($0.value) }

        func addRequests() {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Smart alarm")
            content.opens("alarm", from: "tonight")
            content.body = String(localized: "Backup wake: your smart alarm time is here.")
            content.sound = .default
            if weekdays.isEmpty {

                if cleanOverrides.isEmpty {
                    let hour = minutes / 60
                    let minute = minutes % 60
                    var comps = DateComponents()
                    comps.hour = hour
                    comps.minute = minute
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    center.add(UNNotificationRequest(identifier: smartAlarmBackupId, content: content, trigger: trigger))
                } else {
                    for weekday in 1...7 {
                        let m = cleanOverrides[weekday] ?? minutes
                        var comps = DateComponents()
                        comps.weekday = weekday
                        comps.hour = m / 60
                        comps.minute = m % 60
                        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                        center.add(UNNotificationRequest(identifier: "\(smartAlarmBackupId)-d\(weekday)",
                                                         content: content, trigger: trigger))
                    }
                }
            } else {
                for weekday in valid {
                    let m = cleanOverrides[weekday] ?? minutes
                    var comps = DateComponents()
                    comps.weekday = weekday
                    comps.hour = m / 60
                    comps.minute = m % 60
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                    center.add(UNNotificationRequest(identifier: "\(smartAlarmBackupId)-d\(weekday)",
                                                     content: content, trigger: trigger))
                }
            }
        }

        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized:
                addRequests()
            case .notDetermined:

                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { addRequests() }
                    else { log?("Smart alarm: backup notification NOT scheduled (notification permission denied)") }
                }
            default:
                log?("Smart alarm: backup notification NOT scheduled (notifications not authorized)")
            }
        }
        #endif
    }

    static func cancelSmartAlarmBackupNotification() {
        #if os(iOS)
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: smartAlarmBackupIds)
        #endif
    }

    @MainActor
    func checkStrapNotSeen() async {
        guard let last = await repo.latestBattery() else { return }
        BatteryNotifier.onStrapNotSeen(
            lastSocPct: last.soc.map { Int($0.rounded()) },
            lastTsSec: last.ts,
            lastCharging: last.charging,
            nowSec: Int(Date().timeIntervalSince1970),
            connected: false,
            enabled: behavior.batteryAlerts)
    }

    func applySmartAlarm() {
        #if os(iOS)
        moveLegacyAlarmTimesOnce()
        #endif
        let overrides = AlarmWakeOverrides.perDay

        WakeSchedules.tidy(now: Date().addingTimeInterval(-Self.wakeTail))
        guard wakeAlarmActive else {
            ble.disableStrapAlarm()
            self.cancelWakeWindowSweep()
            Self.cancelSmartAlarmBackupNotification()
            planPhoneWake(nil)
            return
        }
        guard let next = nextWakeAlarm else {

            ble.disableStrapAlarm()
            self.cancelWakeWindowSweep()
            Self.cancelSmartAlarmBackupNotification()
            planPhoneWake(nil)
            return
        }

        let now = Date()
        let snoozed = alarmSnoozedUntil.flatMap { $0 > now ? $0 : nil }
        let wake = wakeTargets(next)
        let ahead = snoozed.map { wakeTargets($0, offset: 0) } ?? wake

        var buzzAt = ahead.buzz ?? ahead.alarm
        if buzzAt <= now, let after = scheduledWake(from: next) {
            buzzAt = wakeTargets(after).buzz ?? after
        }
        ble.armStrapAlarm(at: buzzAt)
        planPhoneWake(ahead)
        if snoozed == nil {

            #if os(iOS)
            let phoneSounds = WakeAlarm.authorized
            #else
            let phoneSounds = false
            #endif
            WakeSchedules.logPlanned(phoneSounds ? wake : WakeTiming.Targets(alarm: wake.alarm, buzz: wake.buzz, phone: nil),
                                     at: now)
        }

        #if os(iOS)
        let phoneAlarm = WakeAlarm.authorized
        #else
        let phoneAlarm = false
        #endif
        if phoneAlarm {
            Self.cancelSmartAlarmBackupNotification()
        } else {
            Self.scheduleSmartAlarmBackupNotification(minutes: behavior.smartAlarmMinutes,
                                                      weekdays: behavior.smartAlarmWeekdays,
                                                      overrides: overrides,
                                                      log: { [weak self] line in
                                                          Task { @MainActor in self?.live.append(log: line) }
                                                      })
        }

        scheduleWakeWindowSweep(wake: wake.first)
    }

    @ObservationIgnored private var wakeWindowSweepTimer: Timer?

    private static let wakeWindowFiredWakeKey = "wakeWindow.lastFiredWakeEpoch"

    private func scheduleWakeWindowSweep(wake: Date) {
        cancelWakeWindowSweep()
        guard behavior.wakeWindowEnabled else { return }
        guard wake.timeIntervalSinceNow > 0 else { return }
        let timer = Timer(fire: Date().addingTimeInterval(5), interval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.wakeWindowTick(wake: wake) }
        }
        RunLoop.main.add(timer, forMode: .common)
        wakeWindowSweepTimer = timer
        live.append(log: Self.stamped("Wake window: \(behavior.wakeWindowMinutes) min early-fire zone before \(AppClock.hourMinute(wake)); strap alarm stays at the wake time"))
    }

    private func cancelWakeWindowSweep() {
        wakeWindowSweepTimer?.invalidate()
        wakeWindowSweepTimer = nil
    }

    @discardableResult
    func wakeWindowTick(wake: Date) -> WakeWindow.Decision {
        let now = Date()
        defer { if now >= wake { cancelWakeWindowSweep() } }
        guard behavior.smartAlarmEnabled, behavior.wakeWindowEnabled else {
            cancelWakeWindowSweep()
            return WakeWindow.Decision(fire: false, buzzLoops: 0, reason: "sweep disabled")
        }
        guard now < wake else {
            return WakeWindow.Decision(fire: false, buzzLoops: 0, reason: "wake passed")
        }

        let wakeEpoch = Int(wake.timeIntervalSince1970)
        guard UserDefaults.standard.object(forKey: Self.wakeWindowFiredWakeKey) as? Int != wakeEpoch else {
            return WakeWindow.Decision(fire: false, buzzLoops: 0, reason: "already fired for this alarm")
        }

        if wake.timeIntervalSince(now) > TimeInterval(min(max(behavior.wakeWindowMinutes, WakeWindow.minWindowMinutes), WakeWindow.maxWindowMinutes) * 60) {
            return WakeWindow.Decision(fire: false, buzzLoops: 0, reason: "before window")
        }

        Task { @MainActor in
            let nowS = Int(Date().timeIntervalSince1970)
            let hr = await self.repo.hrSamples(from: nowS - Int(WakeWindow.lookbackSeconds), to: nowS, limit: 4_000)
            let decision = WakeWindow.evaluate(now: Date(), wake: wake,
                                               windowMinutes: self.behavior.wakeWindowMinutes,
                                               recent: hr)
            guard decision.fire else {

                return
            }

            UserDefaults.standard.set(wakeEpoch, forKey: Self.wakeWindowFiredWakeKey)
            self.ble.buzzStrapEarly(loops: decision.buzzLoops, reason: decision.reason)
            self.cancelWakeWindowSweep()
        }
        return WakeWindow.Decision(fire: false, buzzLoops: 0, reason: "evaluating (async)")
    }

    nonisolated static func nextSmartAlarmDate(minutes: Int,
                                               weekdays: Set<Int>,
                                               overrides: [Int: Int] = [:],
                                               from now: Date = Date(),
                                               calendar cal: Calendar = .current) -> Date? {
        let valid = weekdays.filter { (1...7).contains($0) }

        if !weekdays.isEmpty && valid.isEmpty { return nil }

        let cleanOverrides = overrides.filter { (1...7).contains($0.key) && (0..<24 * 60).contains($0.value) }

        for offset in 0...7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now) else { continue }

            let dow = cal.component(.weekday, from: day)
            if !weekdays.isEmpty && !valid.contains(dow) { continue }
            let wakeMin = cleanOverrides[dow] ?? minutes
            let hour = wakeMin / 60
            let minute = wakeMin % 60
            guard let fire = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
            if fire <= now { continue }
            return fire
        }
        return nil
    }

    private func scheduleDailySmartAlarmRearm() {
        smartAlarmRearmTimer?.invalidate()
        let cal = Calendar.current
        guard let firstFire = cal.nextDate(after: Date(),
                                           matching: DateComponents(hour: 0, minute: 1, second: 0),
                                           matchingPolicy: .nextTime) else { return }
        let timer = Timer(fire: firstFire, interval: 24 * 60 * 60, repeats: true) { [weak self] _ in

            Task { @MainActor in self?.applySmartAlarm() }
        }
        RunLoop.main.add(timer, forMode: .common)
        smartAlarmRearmTimer = timer
    }

    @ObservationIgnored var strapDoubleTapOverride: (@MainActor () -> Void)?

    @ObservationIgnored private var alarmFiredAt: Date?
    @ObservationIgnored private var alarmSnoozedUntil: Date?

    private static var alarmSnoozeWindow: TimeInterval {
        let phoneAfterBuzz = WakeTiming.phoneRings ? max(0, -WakeTiming.strapOffset) : 0
        return TimeInterval((6 + phoneAfterBuzz) * 60)
    }

    private static var wakeTail: TimeInterval {
        WakeTiming.phoneRings ? TimeInterval(max(0, WakeTiming.strapOffset) * 60) : 0
    }
    private static var alarmSnoozeLength: TimeInterval { TimeInterval(WakeSchedules.snoozeMinutes * 60) }

    var nextWakeAlarm: Date? { currentWake(now: Date()) }

    func currentWake(now: Date) -> Date? {
        WakeTiming.current(now: now, tail: Self.wakeTail, stoppedAt: WakeSchedules.lastWake?.stoppedAt,
                           next: scheduledWake(from:), targets: { self.wakeTargets($0) })
    }

    private func scheduledWake(from: Date) -> Date? {
        WakeSchedules.next(
            main: behavior.smartAlarmEnabled
                ? (behavior.smartAlarmMinutes, behavior.smartAlarmWeekdays, AlarmWakeOverrides.perDay) : nil,
            extras: WakeSchedules.extras,
            oneOff: WakeSchedules.oneOff,
            skipped: WakeSchedules.skipped,
            from: from)
    }

    func wakeTargets(_ alarm: Date, offset: Int? = nil) -> WakeTiming.Targets {
        #if os(iOS)
        WakeTiming.targets(alarm: alarm, buzzes: alarmBuzzes, phoneRings: WakeTiming.phoneRings,
                           offset: offset ?? WakeTiming.strapOffset)
        #else

        WakeTiming.targets(alarm: alarm, buzzes: true, phoneRings: false, offset: 0)
        #endif
    }

    func skipNextWake() {
        guard let next = nextWakeAlarm else { return }
        if let oneOff = WakeSchedules.oneOff, abs(oneOff.timeIntervalSince(next)) < 30 {
            WakeSchedules.oneOff = nil
        } else {
            WakeSchedules.skipped = next
        }
        applySmartAlarm()
    }

    func unskipWake() {
        WakeSchedules.skipped = nil
        applySmartAlarm()
    }

    func setOneOffWake(minutes: Int?) {
        WakeSchedules.oneOff = minutes.flatMap { Self.nextSmartAlarmDate(minutes: $0, weekdays: []) }
        applySmartAlarm()
    }

    var wakeAlarmActive: Bool {
        behavior.smartAlarmEnabled || WakeSchedules.extras.contains(where: \.enabled) || WakeSchedules.oneOff != nil
    }

    @ObservationIgnored private var sessionStopAskedAt: Date?
    private static let sessionStopWait: TimeInterval = 6

    private func toggleSessionFromStrap() {
        guard activeWorkout != nil else {
            startWorkout()
            return
        }
        if let asked = sessionStopAskedAt, Date().timeIntervalSince(asked) < Self.sessionStopWait {
            sessionStopAskedAt = nil
            endWorkout()
        } else {
            sessionStopAskedAt = Date()
            buzz(loops: 2)
            live.append(log: Self.stamped("Double-tap: tap again to end the session"))
        }
    }

    private func logItemFromStrap() {
        guard let item = LogCatalog.items.first(where: { $0.id == behavior.doubleTapLogItem }) else { return }
        Task { @MainActor in
            let now = Date()
            let added = await repo.addLogEntry(item: item.id, day: NoopCycleDay.day(for: now),
                                               start: Int(now.timeIntervalSince1970), amount: nil, unit: nil,
                                               answer: { if case .yesNo = item.kind { return true } else { return nil } }())
            if !added.isEmpty { buzz(loops: 1) }
            live.append(log: Self.stamped(added.isEmpty ? "Double-tap: \(item.name) did not save" : "Double-tap: logged \(item.name)"))
        }
    }

    private func handleDoubleTap() {
        let now = Date()
        let since = now.timeIntervalSince(lastDoubleTapAt)
        guard since > 1.2 else {
            live.append(log: Self.stamped(String(format: "Double-tap ignored: %.1f s after the previous one (debounce 1.2 s)", since)))
            return
        }
        lastDoubleTapAt = now

        if wakeAlarmActive, let fired = alarmFiredAt, now.timeIntervalSince(fired) < Self.alarmSnoozeWindow {
            if behavior.doubleTapSnooze {
                snoozeWake(source: "strap", phoneRingsItself: false)
                buzz(loops: 1)
            } else {
                stopWake(source: "strap")
            }
            return
        }
        if let override = strapDoubleTapOverride {
            live.append(log: Self.stamped("Double-tap → Lift Log: next"))
            override()
            return
        }
        live.append(log: Self.stamped("Double-tap → \(behavior.doubleTapAction.label)"))
        runMacAction(behavior.doubleTapAction, shortcut: behavior.doubleTapShortcut)
    }

    #if os(iOS)

    var alarmStrapBuzzes: Bool {
        !NoopStraps.paired(deviceRegistry?.devices ?? []).isEmpty && (!ble.isWhoop5 || PuffinExperiment.isEnabled)
    }

    private var alarmBuzzes: Bool { alarmStrapBuzzes || FitbitAlarm.buzzes(strapBuzzes: alarmStrapBuzzes) }

    private func moveLegacyAlarmTimesOnce() {
        guard deviceRegistry != nil else { return }

        let hasAlarm = UserDefaults.standard.object(forKey: "behavior.smartAlarmMinutes") != nil
            || !WakeSchedules.extras.isEmpty || WakeSchedules.oneOff != nil
        guard let shift = WakeTiming.migrateOnce(buzzed: alarmBuzzes && hasAlarm) else { return }
        let main = WakeTiming.shift(minutes: behavior.smartAlarmMinutes, weekdays: behavior.smartAlarmWeekdays, by: shift)
        behavior.smartAlarmMinutes = main.minutes
        behavior.smartAlarmWeekdays = main.weekdays
        AlarmWakeOverrides.perDay = WakeTiming.shift(overrides: AlarmWakeOverrides.perDay, by: shift)
        WakeSchedules.extras = WakeSchedules.extras.map { extra in
            var moved = extra
            (moved.minutes, moved.weekdays) = WakeTiming.shift(minutes: extra.minutes, weekdays: extra.weekdays, by: shift)
            return moved
        }
        let seconds = TimeInterval(shift * 60)
        WakeSchedules.oneOff = WakeSchedules.oneOff?.addingTimeInterval(seconds)
        WakeSchedules.skipped = WakeSchedules.skipped?.addingTimeInterval(seconds)
        live.append(log: Self.stamped("Alarm times now mean the phone ring: moved \(shift) min later, strap \(shift) min before"))
    }
    #endif

    private func planPhoneWake(_ wake: WakeTiming.Targets?) {
        #if os(iOS)

        let fitbitBuzzes = FitbitAlarm.buzzes(strapBuzzes: alarmStrapBuzzes)
        FitbitAlarm.shared.plan(wake: fitbitBuzzes ? wake?.buzz : nil)
        let snooze = behavior.doubleTapSnooze ? Int(Self.alarmSnoozeLength / 60) : nil
        WakeAlarm.enqueue { await WakeAlarm.plan(key: wake?.first, ring: wake?.phone, snooze: snooze) }
        let phoneAt = WakeAlarm.authorized ? wake?.phone : nil
        if WidgetAlarm(next: wake?.alarm, phoneAt: phoneAt, skipped: WakeSchedules.skipped).saveIfChanged() {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetAlarm.kind)
            if #available(iOS 18.0, *) { ControlCenter.shared.reloadControls(ofKind: WidgetAlarm.controlKind) }
        }
        #endif
    }

    private func wakeStarted() {
        let now = Date()
        alarmFiredAt = now
        alarmSnoozedUntil = nil
        WakeSchedules.recordFired(at: now)
    }

    func stopWake(source: String) {
        alarmFiredAt = nil
        alarmSnoozedUntil = nil
        live.append(log: Self.stamped("Alarm stopped on the \(source)"))
        stopHaptics()
        WakeSchedules.recordStop(source: source)
        #if os(iOS)
        FitbitAlarm.shared.stopRinging()
        WakeAlarm.enqueue { WakeAlarm.standDown() }
        #endif
        applySmartAlarm()
    }

    func snoozeWake(source: String, phoneRingsItself: Bool = false) {
        let until = Date().addingTimeInterval(Self.alarmSnoozeLength)
        alarmFiredAt = nil
        alarmSnoozedUntil = until
        live.append(log: Self.stamped("Alarm snoozed on the \(source), \(WakeSchedules.snoozeMinutes) min"))
        stopHaptics()
        WakeSchedules.recordSnooze()
        #if os(iOS)
        if phoneRingsItself {
            WakeAlarm.enqueue { WakeAlarm.adoptSnooze(wake: until) }
        } else {
            WakeAlarm.enqueue { WakeAlarm.standDown() }
        }
        #endif
        applySmartAlarm()
    }

    #if os(iOS)
    func wakeAlarmStopped(from source: String) { stopWake(source: source) }
    func wakeAlarmSnoozed() { snoozeWake(source: "phone", phoneRingsItself: true) }
    #endif

    func runMacAction(_ kind: MacActionKind, shortcut: String) {
        switch kind {
        case .none: break
        case .lockScreen:
            if !MacActions.lockScreen() {

            }
        case .buzzBack: buzz(loops: 1)
        case .markMoment: markMoment()
        case .sleepMark: markSleep()
        case .hapticClock: ble.buzzTimeNow(is24h: Self.localeUses24HourClock)
        case .runShortcut: MacActions.runShortcut(shortcut)
        case .logItem: logItemFromStrap()
        case .sessionLap: if activeWorkout != nil { markMoment() }
        case .sessionToggle: toggleSessionFromStrap()
        case .stopBuzz: stopHaptics()
        }
    }

    static var localeUses24HourClock: Bool {
        let fmt = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: AppLanguage.activeLocale) ?? "h"
        return !fmt.contains("a")
    }

    func markMoment() { markMoment(at: Date()) }

    func markMoment(at date: Date) {
        moments.append(date)
        if moments.count > 500 { moments.removeFirst(moments.count - 500) }
        UserDefaults.standard.set(moments.map(\.timeIntervalSince1970), forKey: "moments")
        buzz(loops: 1)
        live.append(log: "Moment marked")
    }

    func markSleep() { markSleep(at: Date()) }
    func markSleep(at date: Date) {
        sleepMarks.append(date)
        if sleepMarks.count > 500 { sleepMarks.removeFirst(sleepMarks.count - 500) }
        UserDefaults.standard.set(sleepMarks.map(\.timeIntervalSince1970), forKey: "sleepMarks")
        buzz(loops: 1)
        let hhmm = DateFormatter()
        hhmm.locale = Locale(identifier: "en_US_POSIX")
        hhmm.dateFormat = "HH:mm"
        live.append(log: "Sleep mark @ \(hhmm.string(from: date))")

        let mark = SleepMark(type: .bedtime, at: date)
        Task { [weak self] in
            guard let self, let store = await self.repo.storeHandle() else { return }
            try? await store.upsertMetricSeries([mark.metricPoint], deviceId: self.repo.deviceId)
        }
    }

    private func handleWristChange(_ worn: Bool) {
        WearNotifier.wristChanged(worn: worn, charging: live.charging, enabled: behavior.wearAlerts)
        if worn {
            if !behavior.wristOnShortcut.isEmpty { MacActions.runShortcut(behavior.wristOnShortcut) }
        } else {
            if !behavior.wristOffShortcut.isEmpty { MacActions.runShortcut(behavior.wristOffShortcut) }
        }
    }

    var resolvedHRCeilingBPM: Double? {
        switch behavior.hrCeilingThresholdMode {
        case .zone:
            return HRCeilingAlertEngine.profileZoneCeiling(
                zoneSet: profile.hrZoneSet,
                allowedZone: behavior.hrCeilingAllowedZone)
        case .bpm:
            return Double(behavior.hrCeilingBPM)
        }
    }

    private var hrCeilingScopeActive: Bool {
        switch behavior.hrCeilingScope {
        case .always: return true
        case .workout: return activeWorkout != nil
        }
    }

    var liveActivityCeilingBPM: Int? {
        guard behavior.zoneCoaching, hrCeilingScopeActive, live.bonded, live.worn,
              let threshold = resolvedHRCeilingBPM, threshold.isFinite else { return nil }
        return Int(threshold.rounded(.up))
    }

    @discardableResult
    private func evaluateHRCeiling(_ hr: Int?, at date: Date) -> HRCeilingAlertEngine.Cue? {
        let ceiling = resolvedHRCeilingBPM
        let gate = behavior.zoneCoaching && live.bonded && live.worn && hrCeilingScopeActive && ceiling != nil

        if lastHRCeilingBPM != ceiling || lastHRCeilingGate != gate
            || lastHRCeilingReminderMode != behavior.hrCeilingReminderMode {
            hrCeilingEngine.reset()
            lastHRCeilingBPM = ceiling
            lastHRCeilingGate = gate
            lastHRCeilingReminderMode = behavior.hrCeilingReminderMode
        }
        guard let ceiling else { return nil }
        let cue = hrCeilingEngine.update(now: Int(date.timeIntervalSince1970), bpm: hr,
                                         ceilingBPM: ceiling, enabled: gate,
                                         reminderMode: behavior.hrCeilingReminderMode)
        switch cue {
        case .warning:
            cancelZoneTrainingHaptics(stopCurrent: true)
            buzz(loops: behavior.hrCeilingReminderMode == .everyTwoSeconds ? 1 : 3)
        case .recovered:
            cancelZoneTrainingHaptics(stopCurrent: true)
            buzz(loops: 1)
        case nil:        break
        }
        return cue
    }

    private func evaluateHRZoneTraining(_ hr: Int?, at date: Date,
                                        ceilingCue: HRCeilingAlertEngine.Cue?) {
        let target = activeWorkout?.targetZone
        let gate = target != nil && live.bonded && live.worn
        let cue = zoneTrainingEngine.update(now: Int(date.timeIntervalSince1970), bpm: hr,
                                            zoneSet: profile.hrZoneSet,
                                            targetZone: target,
                                            enabled: gate)
        zoneTrainingTargetZone = gate ? target : nil

        let owner = HRCoachingHapticOwner.resolve(
            ceilingActive: ceilingCue != nil || hrCeilingEngine.episodeActive,
            zoneTrainingActive: gate)
        guard let cue, owner == .zoneTraining else { return }
        fireZoneTrainingCue(cue)
    }

    private func fireZoneTrainingCue(_ cue: HRZoneTrainingEngine.Cue) {
        let pulses: [HapticClock.Pulse]
        switch cue {
        case .target:
            cancelZoneTrainingHaptics(stopCurrent: false)
            buzz(loops: 1)
            zoneHapticActiveUntil = Date().addingTimeInterval(0.2)
            return
        case .increase:
            pulses = LiveSessionHaptics.pulses(for: .push)
        case .easeOff:
            pulses = LiveSessionHaptics.pulses(for: .easeOff)
        }

        cancelZoneTrainingHaptics(stopCurrent: true)
        zoneHapticGeneration += 1
        let generation = zoneHapticGeneration
        var offsetMs = 0
        for pulse in pulses {
            let loops = pulse.isLong ? 2 : 1
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(offsetMs)) { [weak self] in
                guard let self,
                      self.zoneHapticGeneration == generation,
                      self.zoneTrainingTargetZone != nil,
                      !self.hrCeilingEngine.episodeActive else { return }
                self.buzz(loops: UInt8(clamping: loops))
            }
            offsetMs += pulse.durationMs + pulse.gapMs
        }
        zoneHapticActiveUntil = Date().addingTimeInterval(Double(offsetMs) / 1000)
    }

    private func cancelZoneTrainingHaptics(stopCurrent: Bool) {
        zoneHapticGeneration += 1
        if stopCurrent, Date() < zoneHapticActiveUntil { stopHaptics() }
        zoneHapticActiveUntil = .distantPast
    }

    private func coachZone(_ hr: Int?) {
        guard behavior.zoneCoaching, live.bonded, live.worn, let hr, hr >= 30 else { return }
        guard profile.hrMax > 0 else { return }

        let zone = profile.hrZoneSet.zoneNumber(forBPM: Double(hr))
        defer { lastCoachZone = zone }
        guard lastCoachZone != -1, zone != lastCoachZone else { return }
        if zone == 5, lastCoachZone < 5 { buzz(loops: 3) }
        else if zone <= 1, lastCoachZone > 1 { buzz(loops: 1) }
    }

    @ObservationIgnored private var habitualMidsleepCache: Int? = nil
    @ObservationIgnored private var habitualMidsleepCachedAt: Date? = nil

    private func refreshHabitualMidsleep() {
        if let at = habitualMidsleepCachedAt, Date().timeIntervalSince(at) < 3600 { return }
        habitualMidsleepCachedAt = Date()
        Task { [weak self] in
            guard let self else { return }
            self.habitualMidsleepCache = await self.repo.habitualMidsleepSec()
        }
    }

    static func localSecOfDayNow(_ now: Date = Date()) -> Int {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute, .second], from: now)
        return (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
    }

    private func evaluateIllness(_ days: [DailyMetric]) {
        guard behavior.illnessWatch, days.count >= 14,
              let latestDay = days.last?.day, latestDay == repo.today?.day else {
            healthAlert = nil; illnessSignal = nil; illnessDistance = nil; return
        }
        Task { [weak self] in
            guard let self else { return }

            let recentDays = Set(days.suffix(2).map(\.day))
            let journal = await self.repo.journalEntries(days: 7)
            var ctxAlcohol = false, ctxHardWorkout = false, ctxAlreadyUnwell = false
            for e in journal where e.answeredYes && recentDays.contains(e.day) {
                let q = e.question.lowercased()
                if q.contains("alcohol") || q.contains("drink") { ctxAlcohol = true }
                if q.contains("workout") || q.contains("train") || q.contains("exercise") { ctxHardWorkout = true }
                if q.contains("sick") || q.contains("ill") || q.contains("unwell") { ctxAlreadyUnwell = true }
            }
            self.applyIllnessSignal(days, alcohol: ctxAlcohol, hardOrLateWorkout: ctxHardWorkout,
                                    alreadyUnwell: ctxAlreadyUnwell)
        }
    }

    private var displayTemperatureUnit: TemperatureUnit {
        let d = UserDefaults.standard
        let system = UnitSystem(rawValue: d.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric
        return UnitPrefs.resolveTemperature(system: system,
                                            override: d.string(forKey: UnitPrefs.temperatureKey) ?? "")
    }

    private func applyIllnessSignal(_ days: [DailyMetric], alcohol: Bool,
                                    hardOrLateWorkout: Bool, alreadyUnwell: Bool) {

        guard days.last?.day == repo.days.last?.day, days.last?.day == repo.today?.day else { return }
        let previous = healthAlert
        let recent = Array(days.suffix(2))
        let latest = days[days.count - 1]
        let base = Array(days.suffix(31).dropLast(3))
        func mean(_ vals: [Double]) -> Double? { vals.isEmpty ? nil : vals.reduce(0, +) / Double(vals.count) }
        func rm(_ kp: (DailyMetric) -> Double?) -> Double? { mean(recent.compactMap(kp)) }

        func signal(_ kp: (DailyMetric) -> Double?, cfgKey: String, illnessUp: Bool) -> (IllnessSignalEngine.SignalReading, Bool)? {
            guard let cfg = Baselines.metricCfg[cfgKey], let recentMean = rm(kp),
                  let latestValue = kp(latest) else { return nil }
            let state = Baselines.foldHistory(base.map(kp), cfg: cfg)
            guard state.usable else { return (IllnessSignalEngine.SignalReading(zIllnessward: 0, present: false), false) }
            let dev = Baselines.deviation(recentMean, state: state)
            let latestDev = Baselines.deviation(latestValue, state: state)

            let z = illnessUp ? min(dev.z, latestDev.z) : min(-dev.z, -latestDev.z)
            return (IllnessSignalEngine.SignalReading(zIllnessward: z), state.trusted)
        }

        let rhr = signal({ $0.restingHr.map(Double.init) }, cfgKey: "resting_hr", illnessUp: true)
        let hrv = signal({ $0.avgHrv }, cfgKey: "hrv", illnessUp: false)
        let resp = signal({ $0.respRateBpm }, cfgKey: "resp", illnessUp: true)

        var skin: (IllnessSignalEngine.SignalReading, Bool)? = nil
        if let recentSkin = rm({ $0.skinTempDevC }), let latestSkin = latest.skinTempDevC {
            let z = min(recentSkin, latestSkin) / 0.3
            skin = (IllnessSignalEngine.SignalReading(zIllnessward: z), true)
        }

        let inputs = IllnessSignalEngine.Inputs(
            restingHR: rhr?.0, skinTemp: skin?.0, hrv: hrv?.0, respiration: resp?.0)

        func zIfPresent(_ r: (IllnessSignalEngine.SignalReading, Bool)?) -> Double? {
            guard let reading = r?.0, reading.present else { return nil }
            return reading.zIllnessward
        }
        let distanceFeatures = IllnessDistance.FeatureVector(
            restingHR: zIfPresent(rhr),
            rmssd: zIfPresent(hrv),
            skinTemp: zIfPresent(skin),
            respiration: zIfPresent(resp))
        illnessDistance = IllnessDistance.evaluate(features: distanceFeatures, correlation: nil)

        let trusted = (rhr?.1 ?? false) || (hrv?.1 ?? false)
        let context = IllnessSignalEngine.Context(
            alcohol: alcohol, hardOrLateWorkout: hardOrLateWorkout,
            alreadyUnwell: alreadyUnwell, baselineTrusted: trusted)

        var labels: [String: String] = [:]
        if let r = latest.restingHr.map(Double.init), let b = mean(base.compactMap { $0.restingHr.map(Double.init) }), r > b {
            let delta = Int((r - b).rounded())
            labels["restingHR"] = String(localized: "RHR +\(delta)")
        }
        if let r = latest.avgHrv, let b = mean(base.compactMap { $0.avgHrv }), b > 0, r < b {
            let percent = Int(((1 - r / b) * 100).rounded())
            labels["hrv"] = String(localized: "HRV −\(percent)%")
        }
        if let r = latest.skinTempDevC, r > 0 {

            let temperature = UnitFormatter.skinTempSignalPhrase(
                r,
                fahrenheit: displayTemperatureUnit == .fahrenheit,
                locale: AppLanguage.activeLocale)
            labels["skinTemp"] = String(localized: "Skin temperature \(temperature)")
        }
        if let r = latest.respRateBpm, let b = mean(base.compactMap { $0.respRateBpm }), r > b {
            labels["respiration"] = String(localized: "Respiration up")
        }

        let result = IllnessSignalEngine.evaluate(inputs, context: context, firedLabels: labels)
        illnessSignal = result

        switch result.level {
        case .raised:
            healthAlert = HealthAlert(message: result.message ?? .raised,
                                      firedSignals: result.firedSignals)
        case .alreadyUnwell:
            healthAlert = HealthAlert(message: result.message ?? .alreadyUnwell,
                                      firedSignals: result.firedSignals)
        case .quiet, .mild, .suppressed:
            healthAlert = nil
        }
        if healthAlert != nil, previous == nil {

            IllnessNotifier.post(result.copy)
        }
    }

    func evaluateStrainTarget() {
        guard let row = repo.today else { return }

        StrainTargetNotifier.onAuraDayUpdate(
            day: row.day, effort: row.strain, recovery: row.recovery, enabled: behavior.strainTargetNudge,
            scale: UnitPrefs.resolveEffortScale(UserDefaults.standard.string(forKey: UnitPrefs.effortScaleKey) ?? ""))
    }

    func reevaluateIllness() {
        evaluateIllness(repo.days)
    }

    static let cycleAwarenessKey = "noopCycleAwareness"
    var cycleAwarenessEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.cycleAwarenessKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.cycleAwarenessKey) }
    }

    static let cycleAwarenessHiddenKey = "noopCycleAwarenessHidden"
    var cycleAwarenessHidden: Bool {
        get { UserDefaults.standard.bool(forKey: Self.cycleAwarenessHiddenKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.cycleAwarenessHiddenKey) }
    }

    static let polarDebugLoggingKey = "noopPolarDebugLogging"
    var polarDebugLogging: Bool {
        get { UserDefaults.standard.bool(forKey: Self.polarDebugLoggingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.polarDebugLoggingKey) }
    }

    static let ouraOnsetKeyingKey = "noopOuraOnsetKeying"
    var ouraOnsetKeying: Bool {
        get { UserDefaults.standard.bool(forKey: Self.ouraOnsetKeyingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.ouraOnsetKeyingKey) }
    }

    static let ouraNotifyMaskFullKey = "noopOuraNotifyMaskFull"
    var ouraNotifyMaskFull: Bool {
        get { UserDefaults.standard.bool(forKey: Self.ouraNotifyMaskFullKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.ouraNotifyMaskFullKey) }
    }

    static let ouraAllDayLiveHRKey = "noopOuraAllDayLiveHR"
    var ouraAllDayLiveHR: Bool {
        get { UserDefaults.standard.bool(forKey: Self.ouraAllDayLiveHRKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.ouraAllDayLiveHRKey) }
    }

    func ouraNightBand() -> NightStandDown.Band? {
        NightStandDown.band(
            habitualMidsleepSec: habitualMidsleepCache,
            typicalSleepHours: BatteryEstimator.typicalSleepHours(
                nightlyHours: repo.days.compactMap { $0.totalSleepMin.map { $0 / 60.0 } }))
    }

    func refreshV5Signals() async {
        await computeCyclePhase()
        await computeCircadianPhase()
    }

    private func computeCyclePhase() async {
        guard cycleAwarenessEnabled else { cyclePhase = nil; cycleCurve = []; return }
        let days = repo.days

        let tempCfg = Baselines.skinTempDeviationCfg
        guard let rhrCfg = Baselines.metricCfg["resting_hr"],
              let hrvCfg = Baselines.metricCfg["hrv"] else { return }

        let sorted = days.sorted { $0.day < $1.day }
        let skinState = Baselines.foldHistory(sorted.map { $0.skinTempDevC }, cfg: tempCfg)
        let rhrState = Baselines.foldHistory(sorted.map { $0.restingHr.map(Double.init) }, cfg: rhrCfg)
        let hrvState = Baselines.foldHistory(sorted.map { $0.avgHrv }, cfg: hrvCfg)

        var nights: [CyclePhaseEngine.Night] = []
        var curve: [Double] = []
        for d in sorted {
            let tempZ = d.skinTempDevC.map { skinState.usable ? Baselines.deviation($0, state: skinState).z : $0 / 0.3 }
            let rhrZ = (rhrState.usable ? d.restingHr.map { Baselines.deviation(Double($0), state: rhrState).z } : nil)
            let hrvZ = (hrvState.usable ? d.avgHrv.map { Baselines.deviation($0, state: hrvState).z } : nil)
            nights.append(CyclePhaseEngine.Night(day: d.day, tempZ: tempZ, rhrZ: rhrZ, hrvZ: hrvZ))
            if let fused = CyclePhaseEngine.fusedIndex(tempZ: tempZ, rhrZ: rhrZ, hrvZ: hrvZ) { curve.append(fused) }
        }

        let loggedPeriodStarts = await repo.periodStarts()
        cyclePhase = CyclePhaseEngine.classify(nights,
                                               baselineUsable: skinState.usable,
                                               loggedPeriodStarts: loggedPeriodStarts)
        cycleCurve = curve
    }

    private func computeCircadianPhase() async {
        let now = Int(Date().timeIntervalSince1970)
        let from = now - 14 * 86_400
        let buckets = await repo.hrBuckets(from: from, to: now, bucketSeconds: 3_600)
        guard buckets.count >= 24 else { circadianPhase = nil; return }
        let tz = TimeZone.current.secondsFromGMT()

        var sums = [Double](repeating: 0, count: 24)
        var counts = [Int](repeating: 0, count: 24)
        var daySet = Set<Int>()
        for b in buckets {
            let local = b.ts + tz
            let hour = (local % 86_400 + 86_400) % 86_400 / 3_600
            sums[hour] += b.bpm; counts[hour] += 1
            daySet.insert(local / 86_400)
        }
        let bins: [CircadianEngine.ActivityBin] = (0..<24).compactMap { h in
            counts[h] > 0 ? CircadianEngine.ActivityBin(hour: Double(h), activity: sums[h] / Double(counts[h])) : nil
        }
        guard bins.count >= 6 else { circadianPhase = nil; return }

        let wakeHour = habitualWakeHour() ?? 7.0
        circadianPhase = CircadianEngine.estimatePhase(
            bins: bins, daysObserved: daySet.count, habitualWakeHour: wakeHour)
    }

    private func habitualWakeHour() -> Double? {
        guard let last = repo.sleeps.last else { return nil }
        let tz = TimeZone.current.secondsFromGMT()
        let local = (last.endTs + tz) % 86_400
        return Double((local + 86_400) % 86_400) / 3_600.0
    }

    struct ImportFile: Sendable {
        let url: URL
        private let temp: URL?

        private let inboxOriginal: URL?
        init(url: URL, temp: URL?, inboxOriginal: URL? = nil) {
            self.url = url; self.temp = temp; self.inboxOriginal = inboxOriginal
        }
        func cleanup() {
            if let temp { try? FileManager.default.removeItem(at: temp) }
            if let inboxOriginal, Self.isInImportInbox(inboxOriginal) {
                try? FileManager.default.removeItem(at: inboxOriginal)
            }
        }

        static func isInImportInbox(_ url: URL) -> Bool {
            guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            else { return false }
            let inbox = docs.appendingPathComponent("Inbox").standardizedFileURL.path
            let candidate = url.standardizedFileURL.path
            return candidate.hasPrefix(inbox + "/")
        }
    }

    nonisolated static func materializeForImport(_ picked: URL) async throws -> ImportFile {
        let ext = picked.pathExtension.isEmpty ? "dat" : picked.pathExtension
        let dst = NoopScratch.file("import-\(UUID().uuidString)")
            .appendingPathExtension(ext)
        var coordError: NSError?
        var ioError: Error?

        NSFileCoordinator().coordinate(readingItemAt: picked, options: [.forUploading], error: &coordError) { readURL in
            do {
                if FileManager.default.fileExists(atPath: dst.path) {
                    try FileManager.default.removeItem(at: dst)
                }
                try FileManager.default.copyItem(at: readURL, to: dst)
            } catch { ioError = error }
        }
        if let coordError { throw coordError }
        if let ioError { throw ioError }

        return ImportFile(url: dst, temp: dst, inboxOriginal: picked)
    }

    nonisolated static func purgeImportInbox() {
        #if os(iOS)
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = docs.appendingPathComponent("Inbox")
        guard let items = try? fm.contentsOfDirectory(at: inbox,
                                                      includingPropertiesForKeys: [.contentModificationDateKey],
                                                      options: []) else { return }
        let cutoff = Date().addingTimeInterval(-60)
        for item in items {
            let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified > cutoff { continue }
            try? fm.removeItem(at: item)
        }
        #endif
    }

    struct StorageReport: Equatable, Sendable {
        var db: Int64?
        var inbox: Int64
        var importTemp: Int64

        var backups: Int64 = 0
        var backupCount = 0

        var inventory: StorageInventory?
    }

    func storageReport() async -> StorageReport {
        let db = await repo.storeHandle()?.databaseFileSizeBytes()
        let inbox = Self.inboxSizeBytes()
        let temp = Self.importTempSizeBytes()
        let backups = FolderBackup.phoneBackups()
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let inventory = await Task.detached(priority: .utility) {
            StorageInventory.scan(home: home, record: db ?? 0, backups: backups, working: inbox + temp)
        }.value
        return StorageReport(db: db, inbox: inbox, importTemp: temp,
                             backups: backups.reduce(0) { $0 + $1.bytes }, backupCount: backups.count,
                             inventory: inventory)
    }

    func safeClean(_ inventory: StorageInventory) async -> StorageReport {
        Self.purgeImportInbox()
        Self.purgeImportTemp()
        let doomed = inventory.oldRestoreCopies + inventory.duplicateBackups
        await Task.detached(priority: .utility) {
            for url in doomed { try? FileManager.default.removeItem(at: url) }
        }.value
        if let store = await repo.storeHandle() { try? await store.checkpointWAL() }
        return await storageReport()
    }

    nonisolated static func inboxSizeBytes() -> Int64 {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return 0 }
        return directorySizeBytes(docs.appendingPathComponent("Inbox"))
    }

    nonisolated static func importTempSizeBytes() -> Int64 {
        NoopScratch.sizeBytes { item in
            let vals = try? item.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if vals?.isDirectory == true { return directorySizeBytes(item) }
            return Int64(vals?.fileSize ?? 0)
        }
    }

    nonisolated private static func directorySizeBytes(_ dir: URL) -> Int64 {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey], options: []) else { return 0 }
        var total: Int64 = 0
        for item in items {
            let vals = try? item.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if vals?.isDirectory == true { total += directorySizeBytes(item) }
            else { total += Int64(vals?.fileSize ?? 0) }
        }
        return total
    }

    nonisolated static func purgeImportTemp() { NoopScratch.purge() }
}

extension AppModel {

    fileprivate func followStrainProfile() {
        withObservationTracking {
            _ = profile.hrMax
            _ = profile.sex
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.repo.strainProfile = Repository.StrainProfile(hrMax: Double(self.profile.hrMax), sex: self.profile.sex)
                self.followStrainProfile()
            }
        }
    }
}
