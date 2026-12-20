import Foundation
import CoreBluetooth
import WhoopProtocol
import WhoopStore
import StrandAnalytics

import UIKit

struct MarginalRadioDetector {

    let tripThreshold: Int

    let quickTimeoutWindow: TimeInterval

    private(set) var consecutiveArmTimeouts = 0

    private(set) var tripped = false

    init(tripThreshold: Int = 2, quickTimeoutWindow: TimeInterval = 20) {
        self.tripThreshold = tripThreshold
        self.quickTimeoutWindow = quickTimeoutWindow
    }

    mutating func connectionEnded(wasArmed: Bool, secondsSinceArm: TimeInterval?, timedOut: Bool) -> Bool {

        let armCausedTimeout = wasArmed && timedOut
            && (secondsSinceArm.map { $0 <= quickTimeoutWindow } ?? false)
        guard armCausedTimeout else {
            consecutiveArmTimeouts = 0
            return false
        }
        consecutiveArmTimeouts += 1
        if !tripped && consecutiveArmTimeouts >= tripThreshold {
            tripped = true
            return true
        }
        return false
    }

    mutating func reset() {
        consecutiveArmTimeouts = 0
        tripped = false
    }
}

struct PostBondTimeoutLoopDetector {

    let tripThreshold: Int

    let quickTimeoutWindow: TimeInterval

    private(set) var consecutiveBondTimeouts = 0

    private(set) var tripped = false

    init(tripThreshold: Int = 2, quickTimeoutWindow: TimeInterval = 8) {
        self.tripThreshold = tripThreshold
        self.quickTimeoutWindow = quickTimeoutWindow
    }

    mutating func connectionEnded(wasBonded: Bool, secondsSinceBond: TimeInterval?, timedOut: Bool,
                                  threshold: Int? = nil) -> Bool {

        let bondThenQuickTimeout = wasBonded && timedOut
            && (secondsSinceBond.map { $0 <= quickTimeoutWindow } ?? false)
        guard bondThenQuickTimeout else {
            consecutiveBondTimeouts = 0
            return false
        }
        consecutiveBondTimeouts += 1
        if !tripped && consecutiveBondTimeouts >= (threshold ?? tripThreshold) {
            tripped = true
            return true
        }
        return false
    }

    mutating func reset() {
        consecutiveBondTimeouts = 0
        tripped = false
    }
}

enum BondLoopPauseCause: Equatable {
    case refusedBond
    case pairingNeverFinished
    case droppedAfterPairing(cycles: Int)

    var pausedReason: String {
        switch self {
        case .refusedBond: return "strap keeps refusing to pair"
        case .pairingNeverFinished: return "pairing never finished"
        case .droppedAfterPairing(let cycles):
            return "the link dropped within seconds of pairing \(cycles) times in a row"
        }
    }
}

struct BondRefusalGiveUp {

    let giveUpThreshold: Int

    private(set) var refusals = 0

    private(set) var gaveUp = false

    init(giveUpThreshold: Int = 5) { self.giveUpThreshold = giveUpThreshold }

    mutating func recordRefusal(threshold: Int? = nil) -> Bool {
        refusals += 1
        if !gaveUp && refusals >= (threshold ?? giveUpThreshold) {
            gaveUp = true
            return true
        }
        return false
    }

    mutating func reset() {
        refusals = 0
        gaveUp = false
    }

    static func epitaphLine(refusals: Int, opaqueId: String) -> String {
        "Bond epitaph: the strap [\(opaqueId)] refused the encrypted bond \(refusals)x in a row with no successful bond - giving up auto-reconnect to stop hammering it. It is almost certainly held by the official WHOOP app or a stale phone pairing. Free it (close the WHOOP app, put the strap in pairing mode, forget it in Bluetooth settings) then reconnect in NOOP."
    }

    static func pausedHint() -> String {
        "Noop stopped retrying because your strap keeps refusing to pair. It is likely still held by the official WHOOP app, or your phone is holding an old pairing. Close the WHOOP app, put the strap in pairing mode (tap until the LEDs flash blue), and if it is listed in your Bluetooth settings choose Forget This Device. Then tap Connect to try again."
    }

    static func helloSuppressedEpitaph(refusals: Int, opaqueId: String) -> String {
        "Bond epitaph: the strap [\(opaqueId)] never acknowledged the secure handshake \(refusals)x in a row, and the attempt is what drops the link - leaving the handshake off so live heart rate keeps streaming. Tap Connect to try it again."
    }

    static func helloSuppressedHint() -> String {
        "The secure handshake with your strap never completes, and the attempt itself is what drops the link. Noop has switched it off for this strap so live heart rate keeps streaming. History sync stays unavailable until it pairs, and so do motion, skin temperature, SpO₂ and respiratory rate, so sleep is staged from heart rate alone. Some straps have paired again after being put in pairing mode. Tap until the LEDs flash blue, then tap Connect."
    }

    static func pausedHintHandshakeUnanswered() -> String {
        "Noop stopped retrying because the secure handshake with your strap never completes: the strap does not answer, and the link drops a few seconds later. Auto-reconnect is paused so it stops draining both batteries. Tap Connect to try again, and if it keeps happening please share your strap log."
    }

    static func opaqueId(fromLocalUUID uuid: String) -> String {
        let hex = uuid.replacingOccurrences(of: "-", with: "").lowercased()
        return String(hex.prefix(8))
    }
}

struct EmptySyncTracker {

    let threshold: Int
    private(set) var consecutiveEmptySyncs = 0

    init(threshold: Int = 3) { self.threshold = threshold }

    mutating func recordCompletedSync(bankedSensorRecords: Bool, consoleOnly: Bool,
                                      strapOffWrist: Bool = false) -> Bool {
        guard consoleOnly, !bankedSensorRecords else {
            consecutiveEmptySyncs = 0
            return false
        }
        if strapOffWrist { return consecutiveEmptySyncs >= threshold }
        consecutiveEmptySyncs += 1
        return consecutiveEmptySyncs >= threshold
    }
}

struct Whoop5EmptyOffloadTracker {

    let quietThreshold: Int

    private(set) var consecutiveEmpty = 0

    private(set) var historyEmpty = false

    init(quietThreshold: Int = 2) { self.quietThreshold = quietThreshold }

    mutating func recordOffload(bankedRecords: Bool) -> Bool {
        guard !bankedRecords else {
            consecutiveEmpty = 0
            historyEmpty = false
            return false
        }
        consecutiveEmpty += 1
        if !historyEmpty && consecutiveEmpty >= quietThreshold {
            historyEmpty = true
            return true
        }
        return false
    }

    mutating func reset() {
        consecutiveEmpty = 0
        historyEmpty = false
    }
}

struct BackfillContinuation {

    static let defaultMaxAutoContinues = 24

    static let defaultBehindGapSeconds = 300

    static let defaultFutureSkewSeconds = 48 * 3600

    static func derivesClockCorrelation(_ family: DeviceFamily) -> Bool { family == .whoop4 }

    static func isFutureDatedNewest(_ strapNewestTs: Int?, wallNowUnix: Int,
                                    futureSkewSeconds: Int = defaultFutureSkewSeconds) -> Bool {
        guard let n = strapNewestTs else { return false }
        return n > wallNowUnix + futureSkewSeconds
    }

    static func shouldAutoContinue(stillConnected: Bool,
                                   strapNewestTs: Int?,
                                   ourFrontierTs: Int?,
                                   wallNowUnix: Int,
                                   persistedSensorRows: Bool = false,
                                   lastTrimAdvanced: Bool,
                                   consecutiveCount: Int,
                                   maxAutoContinues: Int = defaultMaxAutoContinues,
                                   behindGapSeconds: Int = defaultBehindGapSeconds,
                                   futureSkewSeconds: Int = defaultFutureSkewSeconds) -> Bool {
        guard stillConnected else { return false }
        guard consecutiveCount < maxAutoContinues else { return false }
        guard lastTrimAdvanced else { return false }

        guard persistedSensorRows else { return false }

        let futureDated = isFutureDatedNewest(strapNewestTs, wallNowUnix: wallNowUnix,
                                              futureSkewSeconds: futureSkewSeconds)
        let plausibleNewest = futureDated ? nil : strapNewestTs

        if let newest = plausibleNewest, let frontier = ourFrontierTs, (newest - frontier) > behindGapSeconds {
            return true
        }

        if futureDated { return false }

        return persistedSensorRows
    }
}

struct ContinuousHrvSchedule {

    static let quietStartKey = "notif.quietStartMinutes"
    static let quietEndKey = "notif.quietEndMinutes"
    static let defaultStartMinutes = 22 * 60
    static let defaultEndMinutes = 7 * 60

    static func windowContains(_ minuteOfDay: Int, startMin: Int, endMin: Int) -> Bool {
        if startMin <= endMin { return minuteOfDay >= startMin && minuteOfDay < endMin }
        return minuteOfDay >= startMin || minuteOfDay < endMin
    }

    static func streamWanted(continuousHrv: Bool, overnightOnly: Bool,
                             minuteOfDay: Int, startMin: Int, endMin: Int) -> Bool {
        guard continuousHrv else { return false }
        guard overnightOnly else { return true }
        return windowContains(minuteOfDay, startMin: startMin, endMin: endMin)
    }
}

@MainActor
public final class BLEManager: NSObject, ObservableObject {

    static let customService   = CBUUID(string: "61080001-8d6d-82b8-614a-1c8cb0f8dcc6")
    static let whoop5Service   = CBUUID(string: "fd4b0001-cce1-4033-93ce-002d5875f58a")
    static let cmdWriteChar    = CBUUID(string: "61080002-8d6d-82b8-614a-1c8cb0f8dcc6")
    static let cmdNotifyChar   = CBUUID(string: "61080003-8d6d-82b8-614a-1c8cb0f8dcc6")
    static let eventNotifyChar = CBUUID(string: "61080004-8d6d-82b8-614a-1c8cb0f8dcc6")
    static let dataNotifyChar  = CBUUID(string: "61080005-8d6d-82b8-614a-1c8cb0f8dcc6")

    static let whoop5CmdWriteChar = CBUUID(string: "fd4b0002-cce1-4033-93ce-002d5875f58a")
    static let whoop5NotifyChars: [CBUUID] = [
        CBUUID(string: "fd4b0003-cce1-4033-93ce-002d5875f58a"),
        CBUUID(string: "fd4b0004-cce1-4033-93ce-002d5875f58a"),
        CBUUID(string: "fd4b0005-cce1-4033-93ce-002d5875f58a"),
        CBUUID(string: "fd4b0007-cce1-4033-93ce-002d5875f58a"),
    ]
    static let heartRateService = CBUUID(string: "180D")
    static let heartRateChar    = CBUUID(string: "2A37")
    static let batteryService   = CBUUID(string: "180F")
    static let batteryChar      = CBUUID(string: "2A19")

    static let disService       = CBUUID(string: "180A")
    static let disSerialChar    = CBUUID(string: "2A25")
    static let disHwRevChar     = CBUUID(string: "2A27")
    static let disFwRevChar     = CBUUID(string: "2A26")
    static let disManufacturerChar = CBUUID(string: "2A29")
    static let disModelNumberChar  = CBUUID(string: "2A24")
    static let disSwRevChar     = CBUUID(string: "2A28")

    static let disChars: Set<CBUUID> = [
        disSerialChar, disHwRevChar, disFwRevChar,
        disManufacturerChar, disModelNumberChar, disSwRevChar,
    ]

    static let restoreID = "com.openwhoop.ble.central"

    public let state: LiveState
    private let router: FrameRouter
    private var collector: Collector?

    var onSerialIdentityAdopted: ((String) -> Void)?
    private var registryStore: DeviceRegistryStore?

    private var batterySeedStore: WhoopStore?

    private var modelStamped = false

    private var backfiller: Backfiller?

    private var backfilling = false

    private var lastOffloadFrameAt: Date?

    static let deepPacketLiveCooldownSeconds: TimeInterval = 10

    static let inactivityLookbackSeconds = 4 * 3600

    private var stuckDetector = StuckStrapDetector(stuckAfterSeconds: 600, behindGapSeconds: 300)

    private var strapNewestTs: Int?

    private var backfillTimeout: DispatchWorkItem?

    private var backfillTimer: DispatchSourceTimer?

    private var lowRefreshMode = false

    static let backfillIntervalSeconds = 900

    static let backfillTimerLeewaySeconds = 60

    static let lowBatteryBackfillIntervalSeconds = 2700

    static let lowRefreshBackfillIntervalSeconds = 3600

    static func lowPowerThrottleActive(batteryPct: Int, charging: Bool, thresholdPct: Int) -> Bool {
        thresholdPct > 0 && !charging && batteryPct <= thresholdPct
    }

    static func offloadInterval(baseSeconds: Int, lowSeconds: Int,
                                batteryPct: Int, charging: Bool, thresholdPct: Int) -> Int {
        lowPowerThrottleActive(batteryPct: batteryPct, charging: charging, thresholdPct: thresholdPct)
            ? max(baseSeconds, lowSeconds) : baseSeconds
    }

    static func baseBackfillInterval(lowRefresh: Bool) -> Int {
        lowRefresh ? lowRefreshBackfillIntervalSeconds : backfillIntervalSeconds
    }

    static func batteryPollDue(tick: Int, charging: Bool) -> Bool {
        charging || tick % 2 == 0
    }

    static func shouldPollWhoop5Battery(lastReadAt: Date?, now: Date = Date(),
                                        charging: Bool = false) -> Bool {
        guard let last = lastReadAt else { return true }

        let minInterval = charging
            ? whoop5BatteryReadMinIntervalSeconds / 2
            : whoop5BatteryReadMinIntervalSeconds
        return now.timeIntervalSince(last) >= minInterval
    }

    static func whoop5EmptyHistoryBackfillInterval(baseSeconds: Int, lowSeconds: Int,
                                                   historyEmpty: Bool) -> Int {
        historyEmpty ? max(baseSeconds, lowSeconds) : baseSeconds
    }

    private var keepAliveTimer: DispatchSourceTimer?
    static let keepAliveIntervalSeconds = 30
    private var keepAliveTick = 0

    static let whoop5BatteryReadMinIntervalSeconds: TimeInterval = 60
    private var lastBatteryReadAt: Date?

    private var scanFallbackWorkItem: DispatchWorkItem?
    static let scanFallbackDelaySeconds: TimeInterval = 8

    private var pendingConnectProbe: DispatchWorkItem?
    static let pendingConnectProbeSeconds: TimeInterval = 15

    private var inboundFrames = 0
    private var inboundBytes = 0
    private var cmdChannelFrames = 0

    private var liveHr = 0
    private var liveRr = 0
    private var offloadHr = 0
    private var offloadRr = 0
    private var offloadGravity = 0
    private var offloadResp = 0
    private var offloadSkinTemp = 0
    private var offloadSpo2 = 0

    private var offloadChunks = 0

    private var rssiReads = 0
    private var rssiWorstDbm: Int?
    private var rssiSumDbm = 0

    private var lastRssiDbm: Int?

    private var lastRssiAt: DispatchTime?

    private var lastRssiReadAt: Date?

    private static let rssiReadIntervalSeconds: TimeInterval = 60

    private var linkUpSince: DispatchTime?

    private var lastDataAt = Date()

    private var liveHrConfirmedBeforeBond = false
    private var liveHrConfirmedAt: Date?
    private var lastLiveHrValueAt: Date?
    private var liveHrRenewalTried = false

    private var screenWantsRealtime = false

    private var keepRealtimeForData = false

    private var lowBatteryOffloadPct = 0

    private var pauseCaptureBatteryPct = 0

    private var wantsRealtime = false

    private var realtimeArmed = false

    private var marginalRadio = MarginalRadioDetector()

    private var postBondLoop = PostBondTimeoutLoopDetector()

    private var bondedAt: Date?

    private var connectGeneration = 0

    private var connectAttemptStartedAt: Date?

    private var connReconnectCount = 0

    private var connSessionStartedAt: Date?

    private var emptySyncTracker = EmptySyncTracker()

    private var whoop5EmptyOffload = Whoop5EmptyOffloadTracker()

    private var standardHRFallback = false

    private var realtimeArmedAt: Date?

    static let backfillLastAtKey = "backfillLastAt"

    private var backfillStarted = false

    private var consecutiveAutoContinues = 0

    private var consecutiveEmptyOffloads = 0

    private var lastSessionEndTrim: UInt32?

    private var connectHandshakeDone = false

    private var cmdNotifyConfirmedActive = false

    private var connectSettledSignaled = false

    private var restoreNeedsResubscribe = false

    private var rawCaptureInFlight = false
    private var rawCaptureStoppedAt = Date.distantPast
    private var unexpectedImuStopAt = Date.distantPast

    private static let backfillDrainBatchSize = 12

    lazy var backfillDrain = BackfillDrain(
        batchSize: Self.backfillDrainBatchSize,
        ingest: { [weak self] frame in await self?.backfiller?.ingest(frame) },
        afterIngest: { [weak self] in
            guard let self else { return false }
            self.afterBackfillIngest()
            return self.backfilling
        },
        log: { [weak self] line in self?.log(line) })

    private lazy var puffinRecorder = PuffinFrameRecorder(state: state)
    private lazy var puffinEventLog = PuffinEventLog()

    private lazy var puffinDeepBufferLog = PuffinDeepBufferLog()

    public func flushPuffinCaptures() async { await puffinRecorder.flush() }

    @discardableResult
    func markWhoop5OpticalPhase(_ phase: PuffinOpticalExperimentPhase) -> Bool {
        puffinDeepBufferLog.appendOpticalPhase(phase)
    }

    func whoop5OpticalExperimentURL() -> URL? {
        puffinDeepBufferLog.opticalExperimentURL()
    }

    private var centralStorage: CBCentralManager?
    private var central: CBCentralManager! {
        if centralStorage == nil { makeCentral() }
        return centralStorage
    }

    @Published public private(set) var bluetoothAuthorization = CBCentralManager.authorization

    public func startBluetooth() {
        _ = central
    }

    private func makeCentral() {

        centralStorage = CBCentralManager(delegate: self, queue: .main,
                                          options: [CBCentralManagerOptionRestoreIdentifierKey: BLEManager.restoreID])
    }
    private var peripheral: CBPeripheral?

    private var preferredPeripheralUUID: UUID?

    private var isPresentingScan = false

    @Published public private(set) var connectedPeripheralUUID: String?

    @Published public private(set) var discoveredWhoops: [(uuid: String, name: String, rssi: Int)] = []

    private var restoredPeripheral: CBPeripheral?

    @Published public private(set) var radioStateErrorShown = false

    private var unauthorizedSettleWork: DispatchWorkItem?

    private var clientHelloWriteAt: Date?
    private var cmdCharacteristic: CBCharacteristic?

    private var commandChannelReady: Bool {
        state.connected && peripheral?.state == .connected && cmdCharacteristic != nil
    }

    private(set) var disarmPending = false
    private var cmdNotifyCharacteristic: CBCharacteristic?
    private var eventNotifyCharacteristic: CBCharacteristic?
    private var dataNotifyCharacteristic: CBCharacteristic?
    private var heartRateCharacteristic: CBCharacteristic?
    private var batteryCharacteristic: CBCharacteristic?

    private var gattTreeDumpedFor: UUID?

    private var disSerialCharacteristic: CBCharacteristic?
    private var disHwRevCharacteristic: CBCharacteristic?
    private var disRead = false

    static let unbondedDisReadDelay: TimeInterval = 3.0

    private var harvardSerialGate = RepeatedSerialGate()
    private var harvardSerialConfirmed: String?

    private var disSerial: String?
    private var disHwRev: String?

    private var disModelNumber: String?

    private var disExtraCharacteristics: [CBCharacteristic] = []

    private var disFirmware: String?

    private var whoop5NotifyCharacteristics: [CBCharacteristic] = []
    private var reassembler = Reassembler()
    private var seq: UInt8 = 0
    private var didBond = false

    private var helloRetryRequested = false

    private var whoop5RealtimeArmed = false

    var whoop5SessionStarted = false

    private var historicalAckLogCounter = 0

    private var ecgProbeSteps: [Whoop5EcgProbe.Step] = []

    private var ecgProbeCandidates: [String] = []
    private var ecgProbePacketsSeen = 0

    private var ecgProbeDeadline: Date?

    private var ecgProbeRunToken = 0
    private var clockRequested = false

    private var clockRetries = 0
    private var intentionalDisconnect = false

    private var backgroundScanHandoffObserver: NSObjectProtocol?

    private var linkEndedAtRadioLoss: String?

    private var failedConnectAttempts = 0

    nonisolated static func bondLoopTripThreshold(family: DeviceFamily) -> Int? {
        family == .whoop5 ? 8 : nil
    }

    nonisolated static let standingConnectRetryFloor: TimeInterval = 30

    nonisolated static let standingConnectFastFailureS: TimeInterval = 2

    private var standingConnectAt: Date?

    enum ReconnectStep: Equatable, Sendable {
        case standingConnect
        case standingConnectAfter(delay: TimeInterval)
    }

    nonisolated static func reconnectStep(secondsSinceStandingConnect: TimeInterval?) -> ReconnectStep {

        let since = secondsSinceStandingConnect ?? .greatestFiniteMagnitude

        guard since < standingConnectFastFailureS else { return .standingConnect }
        return .standingConnectAfter(delay: standingConnectRetryFloor - since)
    }

    private func scheduleReconnect() {
        guard !intentionalDisconnect, !autoReconnectPausedForBondLoop else { return }
        failedConnectAttempts += 1
        switch Self.reconnectStep(
            secondsSinceStandingConnect: standingConnectAt.map { Date().timeIntervalSince($0) }) {
        case .standingConnect:
            issueStandingConnect()
        case .standingConnectAfter(let wait):

            log("Standing connect failed instantly — re-issuing in \(Int(wait))s (attempt \(failedConnectAttempts))")
            standingConnectAt = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, !self.intentionalDisconnect, !self.autoReconnectPausedForBondLoop else { return }
                self.issueStandingConnect()
            }
        }
    }

    private func issueStandingConnect(whilePausedForBondLoop: Bool = false) {
        guard whoopConnectAllowed("standing-connect") else { return }
        guard !intentionalDisconnect else { return }

        guard whilePausedForBondLoop || !autoReconnectPausedForBondLoop else { return }
        guard central.state == .poweredOn else {
            log("Standing reconnect deferred — Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }

        let target: CBPeripheral? = {
            if let p = peripheral, isPreferredPeripheral(p) { return p }
            if let id = preferredPeripheralUUID { return central.retrievePeripherals(withIdentifiers: [id]).first }
            return peripheral
        }()
        guard let p = target else {

            guard !whilePausedForBondLoop else {
                log("Bond-loop pause: no cached strap to park a standing connect against — staying passive (#1539)")
                return
            }

            log("No cached strap for a standing connect — scanning instead")
            connectFromSystem()
            return
        }
        preparePeripheral(p)
        standingConnectAt = Date()
        log("Leaving a STANDING connect outstanding for \(p.identifier) — CoreBluetooth will reconnect "
            + "whenever the strap is reachable, including while the app is suspended (#1413)")
        central.connect(p, options: nil)
    }

    private var lastBondedPeripheralUUID: UUID?

    private var bondRefusalStreak = 0

    private var bondGiveUp = BondRefusalGiveUp()

    private var autoReconnectPausedForBondLoop = false

    private var bondLoopPauseCause: BondLoopPauseCause = .refusedBond

    private var bondLoopPausedAt: Date?

    private var bondLoopParkRetry: DispatchWorkItem?

    private var foregroundSalvageObserver: NSObjectProtocol?

    private var pinnedBondRefusals = 0

    private let pinBondRefusalLimit = 3

    private var readoptingTo: UUID?

    private var selectedModel: WhoopModel = .persisted { didSet { applyBatteryRatedLife() } }
    private var lastStandardHRLogAt: Date?

    private var heartRateReadability = LiveHeartRateReadability()

    private var lastLoggedHRContact: StandardHRContact?

    var isWhoop5: Bool { selectedModel.deviceFamily == .whoop5 }

    var isWhoop4: Bool { selectedModel.deviceFamily == .whoop4 }

    var whoop5Variant: Whoop5Variant {
        guard selectedModel.deviceFamily == .whoop5 else { return .unknown }
        return Whoop5Variant.from(serial: disSerial, hardwareRevision: disHwRev, modelNumber: disModelNumber)
    }

    var isWhoop5MG: Bool { whoop5Variant.isMG }

    private var whoopIsActiveDevice = true

    private var lastBlockedConnectReason: String?

    private var advertisementLogged = false

    private(set) var deviceId: String

    private(set) var clockRef: ClockRef?

    private var strapClockNow: Int {
        let wallNow = Int(Date().timeIntervalSince1970)
        guard let ref = clockRef else { return wallNow }
        return ref.device + (wallNow - ref.wall)
    }

    public init(state: LiveState, deviceId: String = "my-whoop") {
        self.state = state
        self.deviceId = deviceId
        self.router = FrameRouter(state: state)

        self.collector = nil
        super.init()
        applyBatteryRatedLife()
        installBackgroundScanHandoff()

        if CBCentralManager.authorization != .notDetermined { makeCentral() }

        router.onSyncTrigger = { [weak self] in self?.requestSync(.strap) }
        router.onStrapSerial = { [weak self] serial in self?.noteHarvardSerial(serial) }

        installForegroundSalvageProbe()
    }

    private func seedLastSyncFromActiveStrap(registry: DeviceRegistryStore) {

        let rows = (try? registry.all()) ?? []
        let activeId = (try? registry.activeDeviceId()) ?? nil
        let activeAddr = rows.first(where: { $0.id == activeId })?.peripheralId
        let d = UserDefaults.standard
        guard let seed = LastSyncAttribution.resolve(
            perDevice: LastSyncAttribution.prefKey(peripheralId: activeAddr)
                .flatMap { d.object(forKey: $0) as? Double },
            legacyGlobal: d.object(forKey: "lastSyncedAt") as? Double,
            pairedCount: rows.count) else { return }
        Task { @MainActor [state] in

            if state.lastSyncedAt == nil { state.lastSyncedAt = seed }
        }
    }

    private var bootstrapInFlight: Task<Void, Never>?

    func bootstrapStore() async {
        guard collector == nil else { return }
        if let running = bootstrapInFlight {

            log("Backfill: store bootstrap already in flight — waiting for it")
            await running.value
            return
        }
        let task = Task { @MainActor in await self.bootstrapStoreOnce() }
        bootstrapInFlight = task
        await task.value
        bootstrapInFlight = nil
    }

    private func bootstrapStoreOnce() async {
        guard collector == nil else { return }

        let path: String
        do {
            path = try StorePaths.defaultDatabasePath()
        } catch {
            log("Backfill: bootstrap FAILED resolving DB path — \(error)")
            return
        }
        let store: WhoopStore
        do {
            store = try await WhoopStore(path: path)
        } catch {
            let ns = error as NSError
            log("Backfill: bootstrap FAILED opening store — \(ns.domain) code=\(ns.code): \(ns.localizedDescription)")
            return
        }

        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        self.registryStore = registry
        seedLastSyncFromActiveStrap(registry: registry)
        if let activeId = try? registry.activeDeviceId(), !activeId.isEmpty {

            let activeRow = (try? registry.all())?.first(where: { $0.id == activeId })
            if let activeRow, !SourceIdentity.isWhoop(activeRow) {
                setWhoopIsActiveDevice(false)
                log("Active device \(activeId) is not a WHOOP — leaving sample attribution on \(deviceId) (#1881)")
            } else {
                self.deviceId = activeId
            }
        }

        ecgMayBeRunning = UserDefaults.standard.bool(forKey: BLEManager.ecgRunningKey(deviceId))
        if ecgMayBeRunning {
            log("ECG probe: a capture was still latched for \(deviceId) at launch — the strap may still "
                + "be generating; Stop stays available on the Devices card")
        }

        let registeredName = (try? registry.all())?.first(where: { $0.id == deviceId })?.displayName
        try? await store.upsertDevice(id: deviceId, mac: nil, name: registeredName)

        let enableRawCapture = UserDefaults.standard.bool(forKey: "enableRawCapture")
        collector = Collector(store: store, deviceId: deviceId,
                              enableRawCapture: enableRawCapture,
                              log: { [weak self] line in self?.log(line) },
                              onBanked: { [weak self] c in

                                  self?.liveHr += c.hr; self?.liveRr += c.rr
                              })

        collector?.hostReceivedDetail = { TestCentre.active(.hrv) || TestCentre.active(.connection) }

        configureCollectorFamily()
        backfiller = Backfiller(store: store, deviceId: deviceId,
                                ackTrim: { [weak self] trim, endData in
                                    self?.ackHistoricalChunk(trim: trim, endData: endData)
                                },
                                onBankedOffload: { [weak self] c in
                                    guard let self else { return }
                                    self.offloadChunks += 1
                                    self.offloadHr += c.hr; self.offloadRr += c.rr
                                    self.offloadGravity += c.gravity; self.offloadResp += c.resp
                                    self.offloadSkinTemp += c.skinTemp; self.offloadSpo2 += c.spo2
                                },
                                enableRawCapture: enableRawCapture,
                                log: { [weak self] s in self?.log(s) },
                                rejectedSink: { [weak self] frames, trim, family in
                                    self?.archiveRejectedFrames(frames, trim: trim, family: family) ?? true
                                },
                                onChunk: { [weak self] decoded, console in
                                    if decoded { self?.state.decodedChunksThisSession += 1 }
                                    if console { self?.state.consoleChunksThisSession += 1 }
                                },

                                connectionActive: { TestCentre.active(.connection) },
                                connectionLog: { [weak self] s in self?.state.append(log: s, domain: .connection) },

                                firmwareLayout: { [weak self] v in self?.state.setStrapFirmwareLayout(v) })

        backfiller?.storeReplaced = { LiveStoreReplacement.happened }

        let replayKey = "rejectArchiveReplayedAppVersion"
        if UserDefaults.standard.string(forKey: replayKey) != AppChangelog.currentVersion {
            do {
                let rows = try await rejectedHistoryArchive.replay(into: store, deviceId: deviceId)
                if rows > 0 { log("Backfill: retro-decoded \(rows) record(s) from the reject archive after an update.") }

                UserDefaults.standard.set(AppChangelog.currentVersion, forKey: replayKey)
            } catch {
                log("Backfill: reject-archive retro-decode deferred (store insert failed) — will retry next launch.")
            }
        }

        batterySeedStore = store
        await seedBatteryHistory(from: store)
    }

    func seedBatteryHistory(from store: WhoopStore) async {
        let seedNow = Int(Date().timeIntervalSince1970)
        let fourteenDays = 14 * 24 * 3600
        if let rows = try? await store.batterySamples(
            deviceId: deviceId, from: seedNow - fourteenDays, to: seedNow, limit: 2000) {
            let seed = rows.compactMap { row -> (ts: Int, soc: Double)? in
                guard let soc = row.soc else { return nil }
                return (ts: row.ts, soc: soc)
            }
            state.seedBatterySamples(seed)
        }
    }

    private func applyBatteryRatedLife() {
        state.batteryRatedHours = selectedModel.deviceFamily == .whoop5
            ? BatteryEstimator.ratedLifeHoursWhoop5 : BatteryEstimator.ratedLifeHoursWhoop4
    }

    init(state: LiveState, deviceId: String = "my-whoop", collector: Collector?) {
        self.state = state
        self.deviceId = deviceId
        self.router = FrameRouter(state: state)
        self.collector = collector
        super.init()
        applyBatteryRatedLife()
        installBackgroundScanHandoff()

        makeCentral()

        router.onSyncTrigger = { [weak self] in self?.requestSync(.strap) }
        router.onStrapSerial = { [weak self] serial in self?.noteHarvardSerial(serial) }

        installForegroundSalvageProbe()
    }

    func flushStandardHRForLifecycle(reason: LivePersistTrace.StandardHRFlushReason) async {
        await collector?.flushStandardHR(reason: reason)
    }

    public func connect(model: WhoopModel = .persisted) {

        if autoReconnectPausedForBondLoop {
            bondGiveUp.reset()
            autoReconnectPausedForBondLoop = false
            bondLoopPausedAt = nil
        }

        helloRetryRequested = true
        bondGiveUp.reset()
        connectCore(model: model)
    }

    func connectFromSystem(model: WhoopModel = .persisted) {

        guard whoopConnectAllowed("connect-from-system") else { return }
        connectCore(model: model, preferLastStrap: true)
    }

    private func connectCore(model: WhoopModel, preferLastStrap: Bool = false) {
        intentionalDisconnect = false

        connectAttemptStartedAt = Date()
        selectedModel = model

        reassembler = Reassembler(family: model.deviceFamily)
        router.family = model.deviceFamily
        router.deviceId = deviceId

        configureCollectorFamily()
        guard central.state == .poweredOn else {
            log("Bluetooth not powered on (state=\(central.state.rawValue)); cannot scan yet")
            return
        }

        if let p = peripheral, p.state == .connected, isPreferredPeripheral(p) {
            state.connected = true
            linkEndedAtRadioLoss = nil
            p.delegate = self
            log("Already connected to \(model.displayName) — refreshing services and notifications")
            discoverPrimaryServices(on: p)
            enableLiveNotifications(reason: "manual refresh")
            return
        }

        let existing = central.retrieveConnectedPeripherals(
            withServices: [model.scanService, model.fallbackScanModel.scanService])
        if preferredPeripheralUUID != nil {
            for other in existing where !isPreferredPeripheral(other) {
                log("Dropping non-active WHOOP connection \(other.identifier) — not the selected strap")
                central.cancelPeripheralConnection(other)
            }
        }
        if let p = existing.first(where: { isPreferredPeripheral($0) }) {
            log("Found existing \(model.displayName) connection \(p.identifier) — attaching")
            preparePeripheral(p)

            central.connect(p, options: nil)
            return
        }

        if let preferred = preferredPeripheralUUID,
           let p = central.retrievePeripherals(withIdentifiers: [preferred]).first {
            log("Connecting to selected strap \(preferred) — targeted")
            preparePeripheral(p)
            central.connect(p, options: nil)
            return
        }
        #if os(iOS)

        if preferLastStrap || UIApplication.shared.applicationState != .active,
           let last = Self.lastConnectedPeripheralUUID,
           let p = central.retrievePeripherals(withIdentifiers: [last]).first {
            log("Connecting to last strap \(last) — targeted (system-initiated or off screen; no scan needed)")
            preparePeripheral(p)
            central.connect(p, options: nil)
            return
        }
        #endif
        startScan(for: model, allowFallback: true)
    }

    nonisolated static func shouldHandOffScanOnBackground(isScanning: Bool, connected: Bool,
                                                          intentionalDisconnect: Bool, hasKnownStrap: Bool) -> Bool {
        isScanning && !connected && !intentionalDisconnect && hasKnownStrap
    }

    private func installBackgroundScanHandoff() {
        #if os(iOS)
        backgroundScanHandoffObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handOffScanOnBackground() }
        }
        #endif
    }

    private func handOffScanOnBackground() {
        let hasKnownStrap = preferredPeripheralUUID != nil || Self.lastConnectedPeripheralUUID != nil
        guard Self.shouldHandOffScanOnBackground(isScanning: central.isScanning, connected: state.connected,
                                                 intentionalDisconnect: intentionalDisconnect,
                                                 hasKnownStrap: hasKnownStrap) else { return }

        guard whoopConnectAllowed("background-scan-handoff") else { return }
        log("Left the screen while still scanning: switching to a direct reconnect to the known strap (a background scan rarely finds it)")
        cancelScanFallback()
        central.stopScan()
        connectCore(model: .persisted)
    }

    static let lastConnectedPeripheralKey = "ble.lastConnectedPeripheralUUID"
    private static var lastConnectedPeripheralUUID: UUID? {
        UserDefaults.standard.string(forKey: lastConnectedPeripheralKey).flatMap(UUID.init(uuidString:))
    }

    public func disconnect() {
        intentionalDisconnect = true
        cancelScanFallback()

        marginalRadio.reset()
        postBondLoop.reset()
        bondGiveUp.reset()
        autoReconnectPausedForBondLoop = false
        bondLoopPausedAt = nil
        state.reconnectGuide = nil
        readoptingTo = nil
        standardHRFallback = false
        state.standardHRMode = nil
        standingConnectAt = nil
        if let p = peripheral {
            central.cancelPeripheralConnection(p)
        }
        central.stopScan()
    }

    public func forgetDevice(_ peripheralId: String?) {
        let target = peripheralId.flatMap { UUID(uuidString: $0) }
        let isCurrent = target == nil || peripheral?.identifier == target

        let releasedUUID = peripheralId ?? peripheral?.identifier.uuidString
        intentionalDisconnect = true
        cancelScanFallback()
        readoptingTo = nil

        if target == nil || preferredPeripheralUUID == target { setPreferredPeripheral(nil) }
        if target == nil || restoredPeripheral?.identifier == target { restoredPeripheral = nil }

        if target == nil || Self.lastConnectedPeripheralUUID == target {
            UserDefaults.standard.removeObject(forKey: Self.lastConnectedPeripheralKey)
        }

        if isCurrent, let p = peripheral {
            central.cancelPeripheralConnection(p)
            peripheral = nil
            resetCharacteristics()
            state.connected = false
            state.bonded = false
            state.encryptedBond = false
            state.pairingHint = nil
            bondRefusalStreak = 0
        }

        HelloSuppressionStore.setSuppressed(releasedUUID, false)
        bondGiveUp.reset()
        autoReconnectPausedForBondLoop = false
        bondLoopPausedAt = nil
        central.stopScan()
        log("Device removed — released the strap: stopped auto-reconnect, dropped the link, cleared targeting. Put it in pairing mode (blue LEDs) to re-pair if you want it back. (#78)")
    }

    public func prepareForModelSwitch() {
        disconnect()
        state.connected = false
        state.bonded = false
        state.encryptedBond = false
    }

    public func prepareForPresentScan(model: WhoopModel) {
        if state.connected, selectedModel.deviceFamily == model.deviceFamily {
            log("Add-a-WHOOP scan: keeping the live \(selectedModel.displayName) connection (#74) — presenting nearby straps without dropping it")
            return
        }
        prepareForModelSwitch()
    }

    static let bondLoopSalvageFloorSeconds: TimeInterval = 10 * 60

    nonisolated static func shouldSalvageProbe(pausedForBondLoop: Bool,
                                               connected: Bool,
                                               intentionalDisconnect: Bool,
                                               secondsSincePauseTripped: TimeInterval?) -> Bool {
        guard pausedForBondLoop, !connected, !intentionalDisconnect else { return false }
        guard let s = secondsSincePauseTripped else { return false }
        return s >= bondLoopSalvageFloorSeconds
    }

    nonisolated static func shouldStandingConnectWhilePaused(pausedForBondLoop: Bool,
                                                             connected: Bool,
                                                             intentionalDisconnect: Bool,
                                                             secondsSincePauseTripped: TimeInterval?) -> Bool {
        guard pausedForBondLoop, !connected, !intentionalDisconnect else { return false }
        guard let s = secondsSincePauseTripped else { return true }
        return s >= bondLoopSalvageFloorSeconds
    }

    nonisolated static func isInsufficientAuthError(_ error: Error) -> Bool {
        if let att = error as? CBATTError,
           att.code == .insufficientEncryption || att.code == .insufficientAuthentication {
            return true
        }
        let text = error.localizedDescription.lowercased()
        return text.contains("encryption") || text.contains("authentication")
    }

    func salvageProbeIfBondLoopPaused(now: Date = Date()) {
        let since = bondLoopPausedAt.map { now.timeIntervalSince($0) }
        guard BLEManager.shouldSalvageProbe(pausedForBondLoop: autoReconnectPausedForBondLoop,
                                            connected: state.connected,
                                            intentionalDisconnect: intentionalDisconnect,
                                            secondsSincePauseTripped: since) else { return }
        bondLoopPausedAt = now
        log("Bond-loop pause: one salvage probe (the strap may have been freed since the give-up) - the give-up stays latched")
        connectFromSystem()
    }

    func standingConnectWhilePausedIfDue(now: Date = Date(), justTripped: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let since = justTripped ? nil : self.bondLoopPausedAt.map { now.timeIntervalSince($0) }
            guard BLEManager.shouldStandingConnectWhilePaused(
                pausedForBondLoop: self.autoReconnectPausedForBondLoop,
                connected: self.state.connected,
                intentionalDisconnect: self.intentionalDisconnect,
                secondsSincePauseTripped: since) else {

                if self.autoReconnectPausedForBondLoop, !self.state.connected, !self.intentionalDisconnect,
                   self.standingConnectAt == nil, let since {
                    self.bondLoopParkRetry?.cancel()
                    let retry = DispatchWorkItem { [weak self] in self?.standingConnectWhilePausedIfDue() }
                    self.bondLoopParkRetry = retry
                    DispatchQueue.main.asyncAfter(
                        deadline: .now() + BLEManager.bondLoopSalvageFloorSeconds - since, execute: retry)
                }
                return
            }
            self.bondLoopPausedAt = now
            self.log("Bond-loop pause: parking a standing connect so the strap is claimed the moment it is reachable (#1539) - the give-up stays latched")
            self.issueStandingConnect(whilePausedForBondLoop: true)
        }
    }

    #if DEBUG

    func latchBondLoopPauseForTesting(cause: BondLoopPauseCause) {
        autoReconnectPausedForBondLoop = true
        bondLoopPauseCause = cause
        bondLoopPausedAt = Date()
    }
    #endif

    private func installForegroundSalvageProbe() {
        #if os(iOS) || os(macOS)
        let name = UIApplication.didBecomeActiveNotification
        foregroundSalvageObserver = NotificationCenter.default.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.salvageProbeIfBondLoopPaused() }
        }
        #endif
    }

    public func setPreferredPeripheral(_ uuidString: String?) {
        let resolved = uuidString.flatMap { UUID(uuidString: $0) }

        if resolved != preferredPeripheralUUID {
            pinnedBondRefusals = 0
            if resolved != readoptingTo { readoptingTo = nil }
        }
        preferredPeripheralUUID = resolved
    }

    private func isPreferredPeripheral(_ p: CBPeripheral) -> Bool {
        guard let preferred = preferredPeripheralUUID else { return true }
        return p.identifier == preferred
    }

    private func noteGenuineBond(of p: CBPeripheral) {
        lastBondedPeripheralUUID = p.identifier
        pinnedBondRefusals = 0
        reconcileModelFromLink(p)
        if readoptingTo == p.identifier {
            readoptingTo = nil
            log("Multi-WHOOP (#52): working strap bonded — confirming re-adoption to the registry.")

            connectedPeripheralUUID = nil
            connectedPeripheralUUID = p.identifier.uuidString
        }
    }

    private func readoptWorkingStrap(_ working: UUID, awayFrom stalePin: UUID) {
        log("Multi-WHOOP (#52): pinned strap refused the bond \(pinnedBondRefusals)× but another strap is bonded — handing the pin off to the working strap.")
        preferredPeripheralUUID = working
        pinnedBondRefusals = 0
        readoptingTo = working

        if let p = peripheral, p.identifier == working, p.state == .connected, state.encryptedBond {
            noteGenuineBond(of: p)
        } else if !intentionalDisconnect {
            connect(model: selectedModel)
        }
    }

    public func setActiveDeviceId(_ id: String) {
        guard !id.isEmpty else { return }
        deviceId = id
        collector?.deviceId = id
        backfiller?.deviceId = id

        router.deviceId = id
    }

    public func setWhoopIsActiveDevice(_ active: Bool) {
        guard whoopIsActiveDevice != active else { return }
        whoopIsActiveDevice = active
        log(active
            ? "WHOOP is the active device again — scanning and reconnecting are allowed"
            : "WHOOP is no longer the active device — not scanning or connecting until it is again (#1881)")
    }

    private func whoopConnectAllowed(_ reason: String) -> Bool {
        if whoopIsActiveDevice { return true }

        if let registry = registryStore, let activeId = try? registry.activeDeviceId() {
            let row = (try? registry.all())?.first(where: { $0.id == activeId })
            if row.map(SourceIdentity.isWhoop) ?? true {
                setWhoopIsActiveDevice(true)
                return true
            }
        }
        if lastBlockedConnectReason != reason {
            lastBlockedConnectReason = reason
            log("Not connecting the WHOOP (\(reason)): a different device is active (#1881)")
        }
        return false
    }

    private func adoptSourceIdentity(for peripheral: CBPeripheral) {
        guard let registry = registryStore, let rows = try? registry.all() else { return }
        guard let resolved = SourceIdentity.resolve(address: peripheral.identifier.uuidString,
                                                    rows: rows, currentId: deviceId) else { return }
        log("Attributing this link to \(resolved) — the strap that connected, not the active device (#1881)")
        setActiveDeviceId(resolved)
    }

    public func scanForWhoops() {
        guard central.state == .poweredOn else {
            log("Add-a-WHOOP scan: Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }
        cancelScanFallback()
        isPresentingScan = true
        discoveredWhoops = []
        central.stopScan()

        central.scanForPeripherals(
            withServices: [selectedModel.scanService],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        log("Add-a-WHOOP scan: presenting nearby \(selectedModel.displayName) straps")
    }

    public func stopWhoopScan() {
        guard isPresentingScan else { return }
        isPresentingScan = false
        central.stopScan()
        log("Add-a-WHOOP scan: stopped")
    }

    public func pruneRaw() {
        Task { @MainActor in await collector?.prune() }
    }

    public func storageStats() async -> (decodedRows: Int, rawBatches: Int, rawBytes: Int)? {
        await collector?.storageStats()
    }

    public func captureRawAccel(seconds: TimeInterval = 30) {
        guard !rawCaptureInFlight else {
            log("Raw-accel capture: already in flight — ignoring")
            return
        }
        rawCaptureInFlight = true
        let secs = RawCaptureWindow.clamp(seconds)
        collector?.beginRawCapture(seconds: secs)

        send(.startRawData, payload: [0x01], writeType: .withResponse)
        if selectedModel.deviceFamily == .whoop5 {
            send(.toggleIMUMode, payload: [0x01, 0x01], writeType: .withResponse)
        } else {
            send(.toggleIMUMode, payload: [0x01], writeType: .withResponse)
        }
        log("Raw-accel capture: started for \(secs)s")
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            guard let self else { return }

            if !UserDefaults.standard.bool(forKey: "enableRawCapture") {
                self.send(.stopRawData, payload: [0x01], writeType: .withResponse)
                if self.selectedModel.deviceFamily == .whoop5 {
                    self.send(.toggleIMUMode, payload: [0x01, 0x00], writeType: .withResponse)
                }
            }
            self.rawCaptureInFlight = false
            Task { @MainActor in
                await self.collector?.endRawCapture()
            }
            self.log("Raw-accel capture: stopped + flushed")
        }
    }

    @discardableResult
    public func startGroundTruthRawCapture(sessionId: String) -> Bool {
        guard !rawCaptureInFlight else { return false }
        rawCaptureInFlight = true
        send(.startRawData, payload: [0x01], writeType: .withResponse)
        send(.toggleIMUMode,
             payload: selectedModel.deviceFamily == .whoop5 ? [0x01, 0x01] : [0x01],
             writeType: .withResponse)
        log("Raw-data session: started")
        return true
    }

    public func stopGroundTruthRawCapture() async {
        if rawCaptureInFlight && !UserDefaults.standard.bool(forKey: "enableRawCapture") {
            send(.stopRawData, payload: [0x01], writeType: .withResponse)
            if selectedModel.deviceFamily == .whoop5 {
                send(.toggleIMUMode, payload: [0x01, 0x00], writeType: .withResponse)
            }
        }
        rawCaptureInFlight = false
        rawCaptureStoppedAt = Date()
        log("Raw-data session: stopped + flushed")
    }

    private func stopUnexpectedRealtimeImu(_ frame: [UInt8], isOffload: Bool, now: Date = Date()) {
        guard selectedModel.deviceFamily == .whoop5, !isOffload, frame.count > 8,
              frame[8] == 43 || frame[8] == 51,

              !(frame[8] == 43 && frame.count > 9 && frame[9] == Whoop5Ecg.r17Revision),
              !ecgRecordingHold, !ecgMayBeRunning,
              !rawCaptureInFlight, !UserDefaults.standard.bool(forKey: "enableRawCapture"),
              now.timeIntervalSince(rawCaptureStoppedAt) >= 3,
              now.timeIntervalSince(unexpectedImuStopAt) >= 30 else { return }
        unexpectedImuStopAt = now
        send(.stopRawData, payload: [0x01], writeType: .withResponse)
        send(.toggleIMUMode, payload: [0x01, 0x00], writeType: .withResponse)
        log("Raw IMU fail-safe: unexpected realtime packet type \(frame[8]) while capture was off; stop requested")
    }

    public func groundTruthHistoryCSV(from: Int, to: Int) async -> Data {
        await collector?.historySensorsCSV(from: from, to: to)
            ?? Data("stream,unix_s,v1,v2,v3,v4\n".utf8)
    }

    public func send(_ command: WhoopCommand, payload: [UInt8] = [0x00],
                     writeType: CBCharacteristicWriteType = .withoutResponse) {

        guard state.connected, let p = peripheral, p.state == .connected, let ch = cmdCharacteristic else {
            let reason = state.connected ? "command characteristic unavailable" : "not connected"
            log("send(\(command.label)) ignored — \(reason)")
            return
        }

        if isEcgCommand(command), selectedModel.deviceFamily != .whoop5 {
            log("send(\(command.label)) skipped — MG ECG commands are WHOOP 5/MG only")
            return
        }

        if selectedModel.deviceFamily == .whoop5 {

            guard command == .toggleRealtimeHR || command == .runHapticsPattern
                || command == .setAlarmTime || command == .getAlarmTime
                || command == .runAlarm || command == .disableAlarm

                || command == .rebootStrap

                || command == .getExtendedBatteryInfo

                || command == .getBodyLocationAndStatus

                || ((command == .startFeatureFlagKeyExchange || command == .sendNextFeatureFlag)
                    && featureFlagReport != nil)

                || (command == .abortHistoricalTransmits && (backfilling || ecgAbortOverride))

                || (DeviceConfigReadProbe.isReadOnlyOpcode(command.rawValue) && deviceConfigReport != nil)
                || command == .sendHistoricalData || command == .historicalDataResult
                || command == .setClock || command == .getClock

                || (rawCaptureInFlight && (command == .startRawData
                    || command == .stopRawData || command == .toggleIMUMode))

                || FeatureFlagWriteGate.admitsEnableWrite(opcode: command.rawValue,
                                                          payload: payload,
                                                          deepDataOptIn: PuffinExperiment.deepDataEnabled)

                || FeatureFlagWriteGate.admitsDisableWrite(opcode: command.rawValue,
                                                           payload: payload,
                                                           disableRunInFlight: r22DisableRun != nil)

                || (FeatureFlagWriteGate.isReadBackOpcode(command.rawValue) && r22DisableRun != nil)

                || DeviceConfigWriteGate.admitsSend(opcode: command.rawValue,
                                                    payload: payload,
                                                    ecgGateOptIn: PuffinExperiment.ecgRawDataEnabled,
                                                    isMG: isWhoop5MG,
                                                    broadcastHrOptIn: PuffinExperiment.broadcastHrEnabled)

                || (DeviceConfigWriteGate.isReadBackOpcode(command.rawValue)
                    && (ecgGateReport != nil || broadcastHrGateReport != nil))

                || (isEcgCommand(command) && ecgCommandsAllowed && isWhoop5MG) else {
                log("send(\(command.label)) skipped — no WHOOP 5/MG framing for this command yet")
                return
            }

            let isHaptics = command == .runHapticsPattern
            let puffinCmd: UInt8 = isHaptics ? 0x13 : command.rawValue

            let buzzLoops = payload.count >= 2 ? Int(payload[1]) : 1
            let puffinPayload: [UInt8] = isHaptics
                ? MaverickHaptics.notificationBuzz(loops: buzzLoops) : payload
            seq = seq &+ 1
            let frame = puffinCommandFrame(cmd: puffinCmd, seq: seq, payload: puffinPayload)
            p.writeValue(Data(frame), for: ch, type: writeType)
            let cmdNote = isHaptics ? " cmd=0x13" : ""
            if command == .historicalDataResult {
                historicalAckLogCounter += 1
                if historicalAckLogCounter == 1 || historicalAckLogCounter.isMultiple(of: 25) {
                    log("→ \(command.label) ack #\(historicalAckLogCounter) payload=\(hex(puffinPayload)) (puffin)")
                }
                return
            }
            log("→ \(command.label) payload=\(hex(puffinPayload)) (puffin\(cmdNote))")
            return
        }
        seq = seq &+ 1
        let frame = command.frame(seq: seq, payload: payload)
        p.writeValue(Data(frame), for: ch, type: writeType)
        log("→ \(command.label) payload=\(hex(payload))")
    }

    private func configureCollectorFamily() {
        collector?.family = selectedModel.deviceFamily
        if selectedModel.deviceFamily == .whoop5 {
            let now = Int(Date().timeIntervalSince1970)
            collector?.clockRef = ClockRef(device: now, wall: now)
        } else {
            collector?.clockRef = clockRef
        }
    }

    public func refreshBattery() {
        guard state.connected, let p = peripheral, p.state == .connected else {
            log("refreshBattery ignored — not connected")
            return
        }

        if selectedModel.deviceFamily == .whoop4 {
            send(.getBatteryLevel, payload: [0x00])
            return
        }

        if let batteryCharacteristic {
            if batteryCharacteristic.properties.contains(.read) {
                p.readValue(for: batteryCharacteristic)
                log("Reading standard Battery Level")
            } else {
                log("Battery Level read unavailable; waiting for notifications")
            }
        } else {
            log("Battery Level characteristic unavailable")
        }
    }

    func ackHistoricalChunk(trim: UInt32, endData: [UInt8]) {

        if backfillDrain.ingestOutlivedItsLink {
            log("Backfill: chunk ack (trim=\(trim)) not sent — its END began on a link that has since ended, so the chunk stays on the strap to be re-sent")
            return
        }
        send(.historicalDataResult, payload: [0x01] + endData, writeType: .withResponse)

        state.syncChunksThisSession += 1

        state.lastBackfillChunkAt = ProcessInfo.processInfo.systemUptime
    }

    @discardableResult
    private func beginBackfill() -> Bool {

        if BackfillContinuation.derivesClockCorrelation(selectedModel.deviceFamily) {

            if clockRef == nil && clockRetries < 3 {
                clockRetries += 1
                log("Clock: no correlation yet — re-sending GET_CLOCK (retry \(clockRetries)/3)")
                send(.getClock, payload: [])
                send(.getClock, payload: [0x00])
            } else if clockRef == nil, let newest = strapNewestTs {

                let wall = Int(Date().timeIntervalSince1970)
                let ref = ClockRef(device: newest, wall: wall)
                clockRef = ref
                collector?.clockRef = ref
                backfiller?.clockRef = ref
                log("Clock: GET_CLOCK unresponsive — derived rough correlation from Data Range (device=\(newest) wall=\(wall), offset \(wall - newest)s)")
            }
        }

        guard connectHandshakeDone else {
            log("Backfill: deferred — connect handshake not done yet")
            return false
        }
        guard let backfiller else {

            log("Backfill: store not ready — re-attempting bootstrap, will retry next tick")
            Task { @MainActor in await self.bootstrapStore() }
            return false
        }

        backfiller.begin(family: selectedModel.deviceFamily, continuedAfterRows: consecutiveAutoContinues > 0,
                         strapOffWrist: state.wristEventThisLink == false)
        backfilling = true
        state.backfilling = true
        state.syncChunksThisSession = 0
        state.rejectedFramesThisSession = 0
        state.rejectedFramesUnarchived = 0
        state.decodedChunksThisSession = 0
        state.consoleChunksThisSession = 0
        state.r22FlagsAccepted = 0
        state.deepPacketsThisSession = 0
        historicalAckLogCounter = 0

        send(.sendHistoricalData, payload: [0x00], writeType: .withResponse)
        armBackfillTimeout()
        log("Backfill: session started — historical offload requested")
        return true
    }

    private func routeBackfillFrame(_ frame: [UInt8]) {
        backfillDrain.route(frame)
    }

    func offloadLinkBoundary() {
        backfillDrain.linkEnded()
        backfiller?.linkEnded()
    }

    private func afterBackfillIngest() {
        guard backfilling, backfiller?.isBackfilling == false else { return }
        exitBackfilling(reason: "HISTORY_COMPLETE")
    }

    static func isOffloadFrame(_ frame: [UInt8], family: DeviceFamily) -> Bool {

        let typeIndex = family == .whoop5 ? 8 : 4
        guard frame.count > typeIndex else { return false }
        switch frame[typeIndex] {
        case 47, 48, 49, 50, 56: return true
        default: return false
        }
    }

    static func offloadFrameShowsProgress(_ frame: [UInt8], family: DeviceFamily) -> Bool {
        guard isOffloadFrame(frame, family: family) else { return false }
        return !(family == .whoop4 && frame[4] == 48)
    }

    static let backfillIdleTimeoutSeconds = 60
    private func armBackfillTimeout() {
        backfillTimeout?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.backfiller?.timeoutFired()
            self.exitBackfilling(reason: "timeout")
        }
        backfillTimeout = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(BLEManager.backfillIdleTimeoutSeconds), execute: item)
    }

    public func abortBackfill() {
        guard backfilling else {
            log("Abort sync ignored — no offload in flight")
            return
        }

        if state.connected {

            send(.abortHistoricalTransmits, payload: [0x00], writeType: .withResponse)
            log("Abort sync: ABORT_HISTORICAL_TRANSMITS (20) sent; unacked records stay on the strap")
        } else {
            log("Abort sync: not connected — tearing down the local session only")
        }

        exitBackfilling(reason: "aborted by user")
    }

    private func exitBackfilling(reason: String) {
        guard backfilling else { return }
        backfilling = false
        state.backfilling = false

        lastOffloadFrameAt = Date()
        backfillTimeout?.cancel()
        backfillTimeout = nil
        backfillDrain.dropQueued()
        log("Backfill: session ended — reason=\(reason)"
            + BLEManager.sessionEndedOutcome(reason: reason,
                                             bankedRows: (backfiller?.sessionRowsPersisted ?? 0) > 0))

        if reason == "HISTORY_COMPLETE" { maybeBuzzInactivity() }

        if let bf = backfiller,
           let summary = Backfiller.sessionSummaryLine(rows: bf.sessionRowsPersisted, motion: bf.sessionMotionRows, skinTemp: bf.sessionSkinTempRows, nights: bf.sessionNights) {
            log(summary)

            if let rrLine = bf.sessionRrEmissionLine() { log(rrLine) }

            if let diag = Backfiller.sessionClockDiagLine(nightKeys: bf.sessionNightKeys,
                                                          device: bf.sessionClockDevice,
                                                          wall: bf.sessionClockWall,
                                                          usedIdentityRef: bf.sessionUsedIdentityRef,
                                                          family: bf.family) {
                log(diag)
            }
        }

        if let bf = backfiller,
           let dynLine = bf.sessionDynAccel.logLine(threshold: dynAccelStillThresholdG) {
            log(dynLine)
        }

        if TestCentre.active(.connection), let bf = backfiller {
            let rows = bf.sessionRowsPersisted
            let result: String
            if reason == "timeout" {

                result = rows > 0
                    ? "idle-timeout after rows=\(rows)"
                    : "stalled (idle timeout, rows=0)"
            } else if reason == "HISTORY_COMPLETE" {
                result = rows > 0
                    ? "complete rows=\(rows) nights=\(bf.sessionNights)"
                    : "empty (console only, no sensor records)"
            } else {
                result = "\(reason) rows=\(rows)"
            }
            state.append(log: "offload result=\(result)", domain: .connection)
        }

        if (backfiller?.sessionDroppedImplausible ?? 0) > 0 {
            IntelligenceEngine.requestTimestampReheal()
        }

        let currentTrim = backfiller?.lastAckedTrim
        let trimAdvanced = currentTrim != nil && currentTrim != lastSessionEndTrim
        lastSessionEndTrim = currentTrim

        let wallNowForBanner = Int(Date().timeIntervalSince1970)
        let futureClockBanner = BLEManager.futureDatedStrapBanner(
            strapNewestTs: strapNewestTs, wallNowUnix: wallNowForBanner)
        if futureClockBanner != nil {
            let aheadH = ((strapNewestTs ?? 0) - wallNowForBanner) / 3600
            log("Backfill: the strap's newest banked record is \(aheadH)h AHEAD of the wall clock (#324/#928) - clock set in the future; showing the future-clock banner and importing nothing from this range.")
        }

        let persistedSensorRows = (backfiller?.sessionRowsPersisted ?? 0) > 0
        if persistedSensorRows { consecutiveEmptyOffloads = 0 }
        else if consecutiveAutoContinues == 0 { consecutiveEmptyOffloads += 1 }
        if reason == "HISTORY_COMPLETE" {
            state.lastSyncedAt = Date().timeIntervalSince1970

            let archived = state.rejectedFramesThisSession
            let unarchived = state.rejectedFramesUnarchived

            let banking = BLEManager.classifyCompletedOffload(
                decodedChunks: state.decodedChunksThisSession,
                archivedFrames: archived,
                unarchivedFrames: unarchived,
                consoleChunks: state.consoleChunksThisSession,
                rowsPersisted: backfiller?.sessionRowsPersisted ?? 0)
            let bankedSensorRecords = banking.bankedSensorRecords

            let productiveBurstTail = consecutiveAutoContinues > 0

            let strapOffWrist = backfiller?.strapOffWrist == true
            let sustainedEmpty = productiveBurstTail ? false : emptySyncTracker.recordCompletedSync(
                bankedSensorRecords: bankedSensorRecords, consoleOnly: banking.bankedNothing,
                strapOffWrist: strapOffWrist)
            let bankedNothing = banking.bankedNothing && !productiveBurstTail && (!strapOffWrist || sustainedEmpty)
            if banking.bankedNothing, strapOffWrist, !productiveBurstTail {
                log("Backfill: completed with no sensor history while the strap's last wrist event was WRIST_OFF; not counted as an empty sync (consecutive empty syncs stay \(emptySyncTracker.consecutiveEmptySyncs)).")
            }

            state.sustainedEmptyOffload = sustainedEmpty

            let du = UserDefaults.standard

            let whoOk = LastSyncAttribution.writeHealthPrefKey(peripheralId: peripheral?.identifier.uuidString,
                                                               kind: "lastWriteOkAt")
            let whoStalled = LastSyncAttribution.writeHealthPrefKey(peripheralId: peripheral?.identifier.uuidString,
                                                                    kind: "lastWriteStalledAt")

            if (backfiller?.sessionRowsPersisted ?? 0) > 0 {
                du.set(Date().timeIntervalSince1970, forKey: "sync.lastWriteOkAt")
                if let k = whoOk { du.set(Date().timeIntervalSince1970, forKey: k) }
            }
            if backfiller?.persistStalled == true {
                du.set(Date().timeIntervalSince1970, forKey: "sync.lastWriteStalledAt")
                if let k = whoStalled { du.set(Date().timeIntervalSince1970, forKey: k) }
            }
            if unarchived > 0 {
                state.lastSyncError = "Synced, but \(archived + unarchived) record(s) couldn't be decoded (unrecognised strap firmware layout), and the on-device archive is full - the \(unarchived) newest weren't preserved. Please share a strap log so the layout can be mapped."
            } else if archived > 0 {
                state.lastSyncError = "Synced, but \(archived) record(s) couldn't be decoded (unrecognised strap firmware layout). The raw bytes were saved on this Mac - please share a strap log so the layout can be mapped."
            } else if bankedNothing {

                let detail = state.consoleChunksThisSession >= 3
                    ? "console-only across \(state.consoleChunksThisSession) chunks"
                    : "metadata-only, 0 sensor rows persisted"
                log("Backfill: completed but the strap banked no sensor history (\(detail)); consecutive empty syncs = \(emptySyncTracker.consecutiveEmptySyncs).")

                let wallNowUnix = Int(Date().timeIntervalSince1970)

                let staleNewest: Int? = selectedModel.deviceFamily == .whoop4
                    ? strapNewestTs.flatMap {
                        Backfiller.isStaleNewestRecord(newestUnix: $0, wallNowUnix: wallNowUnix) ? $0 : nil
                    }
                    : nil
                if let newest = staleNewest {
                    log(Backfiller.staleRecordLine(newestUnix: newest, wallNowUnix: wallNowUnix))
                }

                state.lastSyncError = sustainedEmpty
                    ? (staleNewest.map { Backfiller.staleRecordBanner(newestUnix: $0, wallNowUnix: wallNowUnix) }
                        ?? (backfiller?.sawNoFlashCursor == true
                            ? Backfiller.noFlashCursorBanner
                            : Backfiller.noSensorRecordsBanner))
                    : nil
            } else if let futureBanner = futureClockBanner {

                state.lastSyncError = futureBanner
            } else {
                state.lastSyncError = nil
            }

            if selectedModel.deviceFamily == .whoop5, bankedSensorRecords {
                whoop5EmptyOffload.reset()
                state.historySyncExperimental = false
            }

            if let key = LastSyncAttribution.prefKey(peripheralId: peripheral?.identifier.uuidString) {
                UserDefaults.standard.set(state.lastSyncedAt, forKey: key)
            }

            UserDefaults.standard.set(state.lastSyncedAt, forKey: "lastSyncedAt")

        } else if reason == "timeout" {

            let bankedThisOffload = BLEManager.offloadBankedAnything(
                chunks: state.syncChunksThisSession,
                rows: backfiller?.sessionRowsPersisted ?? 0,
                deepPackets: state.deepPacketsThisSession)
            if selectedModel.deviceFamily == .whoop5 {
                let crossed = whoop5EmptyOffload.recordOffload(bankedRecords: bankedThisOffload)
                if whoop5EmptyOffload.historyEmpty {

                    state.historySyncExperimental = true
                    state.lastSyncError = nil
                    if crossed {
                        log("Backfill: WHOOP 5/MG offload empty \(whoop5EmptyOffload.consecutiveEmpty)× — history sync is experimental on 5.0; surfacing 'connected, history experimental' (not a sync error) and backing off the bounce loop.")
                        log("History hold: firmware=\(state.strapFirmware ?? "?") lock=\(state.strapLockStatus ?? "not reported") held=\(StrapHistoryHold.isHeld(historyEmpty: true, firmware: state.strapFirmware, lockStatus: state.strapLockStatus))")
                    }
                } else {

                    state.historySyncExperimental = false
                    state.lastSyncError = nil
                }
            } else {

                state.lastSyncError = BLEManager.timeoutSyncError(futureClockBanner: futureClockBanner,
                                                                  bankedThisOffload: bankedThisOffload)
            }
        }
        checkStrapLiveness()

        if reason == "timeout" || reason == "HISTORY_COMPLETE" {

            maybeAutoContinueBackfill(trimAdvanced: trimAdvanced,
                                      persistedSensorRows: persistedSensorRows)
        }
    }

    private func maybeAutoContinueBackfill(trimAdvanced: Bool, persistedSensorRows: Bool) {

        guard state.connected, state.bonded else { return }
        let newest = strapNewestTs
        let count = consecutiveAutoContinues
        Task { @MainActor in
            let frontier = await collector?.latestHRSampleTs() ?? nil
            let wallNow = Int(Date().timeIntervalSince1970)

            if let n = newest, let f = frontier {
                let pending =
                    !BackfillContinuation.isFutureDatedNewest(n, wallNowUnix: wallNow)
                    && persistedSensorRows
                    && (n - f) > BackfillContinuation.defaultBehindGapSeconds

                if state.historyPendingSync != pending {
                    log(PendingSyncDiagnostic.line(
                        pending: pending, site: PendingSyncDiagnostic.sitePostOffload,
                        newestUnix: n, frontierUnix: f,
                        futureDated: BackfillContinuation.isFutureDatedNewest(n, wallNowUnix: wallNow),
                        persistedRows: persistedSensorRows,
                        thresholdSec: BackfillContinuation.defaultBehindGapSeconds))
                }
                state.historyPendingSync = pending
            }
            let stillConnected = state.connected && state.bonded
            guard BackfillContinuation.shouldAutoContinue(
                stillConnected: stillConnected,
                strapNewestTs: newest,
                ourFrontierTs: frontier,
                wallNowUnix: wallNow,
                persistedSensorRows: persistedSensorRows,
                lastTrimAdvanced: trimAdvanced,
                consecutiveCount: count) else {

                if stillConnected, persistedSensorRows, trimAdvanced,
                   count < BackfillContinuation.defaultMaxAutoContinues,
                   BackfillContinuation.isFutureDatedNewest(newest, wallNowUnix: wallNow) {
                    let aheadH = ((newest ?? wallNow) - wallNow) / 3600
                    log("Backfill: not auto-continuing (#1012) - the strap-reported newest banked record reads \(aheadH)h AHEAD of the wall clock, so the range is future-dated and the strap clock is likely wrong (#928). Stopping after one pass instead of chasing future-dated ranges; the periodic sync keeps draining across connects.")
                }

                if count < BackfillContinuation.defaultMaxAutoContinues {
                    consecutiveAutoContinues = 0
                }
                return
            }

            guard !backfilling else { return }
            consecutiveAutoContinues += 1
            log("Backfill: auto-continuing (#364/#451) — the trim advanced and the strap is still handing over real records (frontier \(frontier.map(String.init) ?? "?"), strap-reported newest \(newest.map(String.init) ?? "?")); re-kicking offload \(consecutiveAutoContinues)/\(BackfillContinuation.defaultMaxAutoContinues) without waiting the 15-min floor.")

            requestSync(.autoContinue)
        }
    }

    private let rejectedHistoryArchive = RawHistoryArchive()

    private func archiveRejectedFrames(_ frames: [[UInt8]], trim: UInt32, family: DeviceFamily) -> Bool {
        switch rejectedHistoryArchive.archive(frames, trim: trim, family: family) {
        case .written(let count):
            state.rejectedFramesThisSession += count
            return true
        case .capReached(let count):

            state.rejectedFramesUnarchived += count
            log("Backfill: rejected-frame archive is FULL — \(count) frame(s) NOT preserved (acking anyway so the offload can finish)")
            return true
        case .failed:
            log("Backfill: rejected-frame archive FAILED — holding ack so the strap re-sends")
            return false
        }
    }

    private func checkStrapLiveness() {
        let strapNewest = strapNewestTs
        Task { @MainActor in
            let frontier = await collector?.latestHRSampleTs()
            let front: Int? = frontier ?? nil
            let now = Date().timeIntervalSince1970
            let stuck = stuckDetector.observe(strapNewestTs: strapNewest,
                                              ourFrontierTs: front,
                                              now: now)
            state.strapNeedsReboot = stuck
            if stuck {
                log("Watchdog: behind + frontier frozen — recovery (exit high-freq + SET_CLOCK)")
                send(.exitHighFreqSync, payload: [0x00])
                sendSetClockBothForms()
            }
        }
    }

    static func shouldRunPeriodicBackfill(connected: Bool, bonded: Bool, backfilling: Bool) -> Bool {
        connected && bonded && !backfilling
    }

    nonisolated static func offloadBankedAnything(chunks: Int, rows: Int, deepPackets: Int) -> Bool {
        chunks > 0 || rows > 0 || deepPackets > 0
    }

    nonisolated static func standardHrNotifyLine(hr: Int, rrCount: Int) -> String {
        let plausibility = (30...220).contains(hr) ? "" : " ignored"
        return "HR notify: \(hr) bpm\(plausibility), rr=\(rrCount)"
    }

    nonisolated static func sessionEndedOutcome(reason: String, bankedRows: Bool) -> String {
        guard reason == "timeout" else { return "" }
        return bankedRows ? " outcome=drained" : " outcome=nothing-banked"
    }

    nonisolated static func timeoutSyncError(futureClockBanner: String?,
                                             bankedThisOffload: Bool) -> String? {
        if let futureClockBanner { return futureClockBanner }
        return bankedThisOffload
            ? nil
            : "Sync interrupted - the strap went quiet. It will retry on the next sync."
    }

    nonisolated static func classifyCompletedOffload(decodedChunks: Int, archivedFrames: Int,
                                                     unarchivedFrames: Int, consoleChunks: Int,
                                                     rowsPersisted: Int)
        -> (bankedSensorRecords: Bool, bankedNothing: Bool) {
        let bankedSensorRecords = decodedChunks > 0 || archivedFrames > 0 || unarchivedFrames > 0
        let bankedNothing = !bankedSensorRecords && (consoleChunks >= 3 || rowsPersisted == 0)
        return (bankedSensorRecords, bankedNothing)
    }

    nonisolated static func futureDatedStrapBanner(strapNewestTs: Int?, wallNowUnix: Int) -> String? {
        guard BackfillContinuation.isFutureDatedNewest(strapNewestTs, wallNowUnix: wallNowUnix) else { return nil }
        return "Synced, but your strap's clock is set in the future - its banked history is dated ahead of "
            + "today, so Noop can't trust those timestamps and didn't import them (importing them would "
            + "misfile your data days or years ahead). Fully charge the strap to 100% and power-cycle it so "
            + "its clock re-syncs, then reconnect."
    }

    public func startRealtime() {
        screenWantsRealtime = true
        state.liveFeedActive = true

        marginalRadio.reset()
        standardHRFallback = false
        state.standardHRMode = nil
        enableLiveNotifications(reason: "start realtime")
        send(.sendR10R11Realtime, payload: [0x01])
        reconcileRealtime()
        realtimeArmedAt = Date()
    }

    public func stopRealtime() {
        screenWantsRealtime = false
        state.liveFeedActive = false

        send(.sendR10R11Realtime, payload: [0x00])
        reconcileRealtime()
    }

    public func setKeepRealtimeForData(_ keep: Bool) {
        keepRealtimeForData = keep
        reconcileRealtime()
    }

    public func setLowBatteryOffloadThrottle(_ thresholdPct: Int) {
        lowBatteryOffloadPct = thresholdPct
    }

    public func setLowRefreshMode(_ enabled: Bool) {
        lowRefreshMode = enabled
    }

    public func setPauseCaptureOnPowerSave(_ enabled: Bool, thresholdPct: Int) {
        pauseCaptureBatteryPct = enabled ? thresholdPct : 0
        reconcileRealtime()
    }

    private func batteryPctAndCharging() -> (pct: Int, charging: Bool) {
        (state.batteryPct.map { Int($0.rounded()) } ?? 100, state.charging == true)
    }

    private func nextBackfillInterval() -> Int {
        let usual = batteryAwareBackfillInterval()

        let wakeWindowOpen = UserDefaults.standard.bool(forKey: "behavior.wakeWindowEnabled")
            && UserDefaults.standard.bool(forKey: "behavior.smartAlarmEnabled")
        return BackgroundWorkPolicy.syncInterval(baseSeconds: usual, lockedFor: PhoneActivity.lockedFor,
                                                 openLikelySoon: PhoneActivity.openLikelySoon,
                                                 needsFreshReadings: wakeWindowOpen, hot: PhoneActivity.hot)
    }

    private func batteryAwareBackfillInterval() -> Int {

        let base = BLEManager.baseBackfillInterval(lowRefresh: lowRefreshMode)

        if selectedModel.deviceFamily == .whoop5 {
            let stretched = BLEManager.whoop5EmptyHistoryBackfillInterval(
                baseSeconds: base,
                lowSeconds: max(base, BLEManager.lowBatteryBackfillIntervalSeconds),
                historyEmpty: whoop5EmptyOffload.historyEmpty)
            if stretched != base { return stretched }
        }
        guard lowBatteryOffloadPct > 0 else { return base }
        let (pct, charging) = batteryPctAndCharging()
        return BLEManager.offloadInterval(
            baseSeconds: base,
            lowSeconds: max(base, BLEManager.lowBatteryBackfillIntervalSeconds),
            batteryPct: pct, charging: charging, thresholdPct: lowBatteryOffloadPct)
    }

    private func continuousCaptureWantsNow(now: Date = Date()) -> Bool {
        guard keepRealtimeForData else { return false }

        if pauseCaptureBatteryPct > 0 {
            let (pct, charging) = batteryPctAndCharging()
            if BLEManager.lowPowerThrottleActive(batteryPct: pct, charging: charging,
                                                 thresholdPct: pauseCaptureBatteryPct) {
                return false
            }
        }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minuteOfDay = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let d = UserDefaults.standard
        return ContinuousHrvSchedule.streamWanted(
            continuousHrv: true,
            overnightOnly: PuffinExperiment.continuousHrvOvernightOnlyEnabled,
            minuteOfDay: minuteOfDay,
            startMin: d.object(forKey: ContinuousHrvSchedule.quietStartKey) as? Int ?? ContinuousHrvSchedule.defaultStartMinutes,
            endMin: d.object(forKey: ContinuousHrvSchedule.quietEndKey) as? Int ?? ContinuousHrvSchedule.defaultEndMinutes)
    }

    private func reconcileRealtime() {
        let want = screenWantsRealtime || continuousCaptureWantsNow()
        wantsRealtime = want
        guard want != realtimeArmed else { return }
        guard selectedModel.deviceFamily == .whoop4 || state.bonded else { return }
        realtimeArmed = want
        send(.toggleRealtimeHR, payload: [want ? 0x01 : 0x00])
    }

    private func noteWhoop5R22Telemetry(_ frame: [UInt8], duringOffload: Bool) {

        guard selectedModel.deviceFamily == .whoop5 else { return }
        guard frame.count > 10 else { return }

        if frame[8] == 0x24, frame[10] == WhoopCommand.setConfig.rawValue, r22DisableRun == nil {
            state.r22FlagsAccepted += 1
            let total = Whoop5Config.enableR22Sequence.count
            if state.r22FlagsAccepted == total {
                log("Deep-data: strap ACCEPTED all \(total)/\(total) R22 flags ✓ — keep it on; watching for deep packets.")
            }
        }
        if frame[8] == 0x2F {
            if duringOffload {

                lastOffloadFrameAt = Date()
                return
            }

            if let last = lastOffloadFrameAt,
               Date().timeIntervalSince(last) < BLEManager.deepPacketLiveCooldownSeconds {
                return
            }

            state.deepPacketsThisSession += 1
            if state.deepPacketsThisSession == 1 {
                log("Deep-data: type-0x2F received outside our offload — this is historical-offload data (another BLE client pulling the strap's history, or a trailing flush), not a live R22 stream (#494).")
            } else if state.deepPacketsThisSession.isMultiple(of: 50) {
                log("Deep-data: \(state.deepPacketsThisSession) type-0x2F historical-offload frames seen outside our session.")
            }
        }
    }

    public func enableWhoop5DeepData() {
        guard selectedModel.deviceFamily == .whoop5 else {
            log("Deep-data: needs a WHOOP 5.0/MG strap selected — ignored."); return
        }
        guard PuffinExperiment.deepDataEnabled else {
            log("Deep-data: the deep-data experiment is off — enable it in Settings → Experimental first."); return
        }
        guard state.connected, state.encryptedBond else {

            log("Deep-data: needs the full encrypted bond, not the live-HR-only link. Close the official WHOOP app, put the strap in pairing mode, and bond it to NOOP first — ignored."); return
        }
        guard state.worn else {
            log("Deep-data: the R22 stream is on-wrist only — put the strap ON, then try again."); return
        }
        state.r22FlagsAccepted = 0
        let frames = Whoop5Config.enableR22Sequence
        log("Deep-data: sending the \(frames.count)-flag enable_r22 sequence (experimental, reversible)…")
        for (i, flag) in frames.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80 * i)) { [weak self] in
                guard let self else { return }
                self.send(.setConfig,
                          payload: [0x01] + Whoop5Config.payloadBody(name: flag.name, value: flag.value),
                          writeType: .withResponse)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80 * frames.count + 200)) { [weak self] in
            self?.log("Deep-data: sequence sent. Keep the strap on, let it sync, then share your strap log — we're looking for new deep records (type-0x2F) to start arriving. To undo it later, use \"Turn deep data back off\" — disableWhoop5DeepData() writes '0' to the same sixteen keys and reads each one back. (#174)")
        }
    }

    private static let r22DisableStepTimeout: TimeInterval = 8

    private var r22DisableRun: R22DisableReport?

    private var r22DisableAwaiting: R22DisableReport.Step?

    private var r22DisableStep = 0

    public func disableWhoop5DeepData() {
        guard selectedModel.deviceFamily == .whoop5 else {
            log("Deep-data disable: needs a WHOOP 5.0/MG strap selected — ignored."); return
        }

        guard state.connected, state.encryptedBond else {
            log("Deep-data disable: needs the full encrypted bond, not the live-HR-only link. Close the official WHOOP app, put the strap in pairing mode, and bond it to NOOP first — ignored."); return
        }
        guard r22DisableRun == nil else {
            log("Deep-data disable: a disable run is already walking its plan — ignored."); return
        }
        r22DisableRun = R22DisableReport()
        state.r22DisableReport = BLEManager.deviceConfigProbeWaiting
        log("Deep-data disable (#174): clearing the \(Whoop5Config.disableR22Sequence.count)-flag R22 sequence — writing '0' via SET_FF_VALUE(120), each verified with GET_FF_VALUE(128). Probing \(R22DisableReport.probeKey) first; the other flags are only written if that one moves.")
        advanceR22Disable()
    }

    private func advanceR22Disable() {
        guard let step = r22DisableRun?.nextStep() else {
            finishR22Disable()
            return
        }
        guard let command = WhoopCommand(rawValue: step.opcode) else {
            log("Deep-data disable: refusing to send unknown opcode \(step.opcode)")
            finishR22Disable()
            return
        }
        let payload: [UInt8]
        if step.isWrite {
            payload = [0x01] + Whoop5Config.payloadBody(name: step.key, value: Whoop5Config.featureFlagOffValue)

            guard FeatureFlagWriteGate.admitsDisableWrite(opcode: step.opcode, payload: payload,
                                                          disableRunInFlight: r22DisableRun != nil) else {
                log("Deep-data disable: refusing to write \(step.key) — not admitted by the feature-flag gate")
                finishR22Disable()
                return
            }
        } else {
            guard FeatureFlagWriteGate.isReadBackOpcode(step.opcode) else {
                log("Deep-data disable: refusing to read with opcode \(step.opcode)")
                finishR22Disable()
                return
            }
            payload = DeviceConfigReadProbe.requestBody(key: step.key)
        }
        r22DisableStep &+= 1
        r22DisableAwaiting = step
        let armed = r22DisableStep
        send(command, payload: payload, writeType: .withResponse)

        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.r22DisableStepTimeout) { [weak self] in
            guard let self, self.r22DisableRun != nil, self.r22DisableStep == armed,
                  self.r22DisableAwaiting != nil else { return }
            self.r22DisableAwaiting = nil
            self.r22DisableRun?.noteTimeout(for: step, seconds: Int(BLEManager.r22DisableStepTimeout))
            self.advanceR22Disable()
        }
    }

    private func finishR22Disable() {
        guard let report = r22DisableRun else { return }
        r22DisableRun = nil
        r22DisableAwaiting = nil

        if report.outcomes.values.contains(where: { $0.isSuccess }) {
            state.r22FlagsAccepted = 0
        }
        let text = report.render()
        log("Deep-data disable (#174):\n\(text)")
        state.r22DisableReport = text
    }

    public func clearR22DisableReport() { state.r22DisableReport = nil }

    private func handleR22DisableResponse(_ frame: [UInt8], isWhoop5: Bool) {
        guard r22DisableRun != nil, let step = r22DisableAwaiting else { return }
        r22DisableAwaiting = nil
        if step.isWrite {

            let resultCode: Int? = frame.count > 12 ? Int(frame[12]) : nil
            r22DisableRun?.noteWriteAck(resultCode: resultCode, for: step)
        } else {
            switch DeviceConfigReadProbe.parse(frame: frame, family: isWhoop5 ? .whoop5 : .whoop4,
                                               expecting: step.opcode) {
            case .success(let r): r22DisableRun?.noteReadBack(r, for: step)
            case .failure(let f): r22DisableRun?.noteReadFailure(f, for: step)
            }
        }
        advanceR22Disable()
    }

    private func abandonR22DisableRun(_ why: String) {
        guard r22DisableRun != nil else { return }
        r22DisableRun?.noteAbandoned(why)
        finishR22Disable()
    }

    public func setBroadcastHr(_ on: Bool) {
        guard state.connected, state.bonded else {
            log("Broadcast HR: connect and bond the strap first — ignored."); return
        }
        if selectedModel.deviceFamily == .whoop4 {
            send(.toggleGenericHRProfile, payload: [on ? 0x01 : 0x00])
            log("Broadcast HR: WHOOP 4 \(on ? "enable" : "disable") command sent (14); effect not confirmed.")
            return
        }
        guard selectedModel.deviceFamily == .whoop5 else {
            log("Broadcast HR: strap family is not known yet — ignored."); return
        }

        guard broadcastHrGateReport == nil, ecgGateReport == nil else {
            log("Broadcast HR: a device-config write is already being verified — ignored."); return
        }
        let payload = [0x01] + Whoop5Config.deviceConfigBody(name: DeviceConfigWriteGate.broadcastHrKey,
                                                             value: DeviceConfigWriteGate.value(on: on))

        guard DeviceConfigWriteGate.admitsSend(opcode: DeviceConfigWriteGate.setDeviceConfigValueCmd,
                                               payload: payload,
                                               ecgGateOptIn: PuffinExperiment.ecgRawDataEnabled,
                                               isMG: isWhoop5MG,
                                               broadcastHrOptIn: PuffinExperiment.broadcastHrEnabled) else {
            log("Broadcast HR: write whoop_live_hr_in_adv_ind_pkt=\(on ? "1" : "0") REFUSED by the 5/MG send gate — strap unchanged.")
            return
        }

        broadcastHrGateReport = BroadcastHrGateReport(on: on)
        log("Broadcast HR: writing \(DeviceConfigWriteGate.broadcastHrKey)='\(DeviceConfigWriteGate.valueString(on: on))' via SET_DEVICE_CONFIG_VALUE(119); the ack is NOT the result — a GET_DEVICE_CONFIG_VALUE(121) read-back follows.")
        send(.setDeviceConfig, payload: payload, writeType: .withResponse)

        broadcastHrGateStep &+= 1
        let armed = broadcastHrGateStep
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
            guard let self, self.broadcastHrGateReport != nil, self.broadcastHrGateStep == armed else { return }
            self.send(.getDeviceConfigValue,
                      payload: DeviceConfigReadProbe.requestBody(key: DeviceConfigWriteGate.broadcastHrKey))
            DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.ecgGateReadBackTimeout) { [weak self] in
                guard let self, self.broadcastHrGateReport != nil, self.broadcastHrGateStep == armed else { return }
                self.broadcastHrGateReport?.noteReadBackTimeout(seconds: Int(BLEManager.ecgGateReadBackTimeout))
                self.finishBroadcastHrWrite()
            }
        }
    }

    private var broadcastHrGateReport: BroadcastHrGateReport?
    private var broadcastHrGateStep = 0

    private func finishBroadcastHrWrite() {
        guard let report = broadcastHrGateReport else { return }
        broadcastHrGateReport = nil
        log("Broadcast HR (#1061):\n\(report.render())")
    }

    private func handleBroadcastHrGateWriteAck(_ frame: [UInt8], cmdOff: Int) {
        guard broadcastHrGateReport != nil else { return }
        let resultIndex = cmdOff + 2
        let code: Int? = frame.count > resultIndex ? Int(frame[resultIndex]) : nil
        broadcastHrGateReport?.noteWriteAck(resultCode: code)
    }

    private func handleBroadcastHrGateReadBack(_ frame: [UInt8], isWhoop5: Bool) {
        guard broadcastHrGateReport != nil else { return }
        let family: DeviceFamily = isWhoop5 ? .whoop5 : .whoop4
        switch DeviceConfigReadProbe.parse(frame: frame, family: family,
                                           expecting: DeviceConfigWriteGate.getDeviceConfigValueCmd) {
        case .success(let r): broadcastHrGateReport?.noteReadBack(r)
        case .failure(let f): broadcastHrGateReport?.noteReadBackFailure(f)
        }
        finishBroadcastHrWrite()
    }

    private static let ecgGateReadBackTimeout: TimeInterval = 8

    private var ecgGateReport: EcgRawDataGateReport?
    private var ecgGateStep = 0

    public func setEcgRawDataGate(_ on: Bool) {
        guard selectedModel.deviceFamily == .whoop5 else {
            log("ECG gate (#891): needs a WHOOP 5/MG strap selected — ignored."); return
        }
        guard PuffinExperiment.ecgRawDataEnabled else {
            log("ECG gate (#891): the experiment is off — enable it in Settings → Experimental first."); return
        }
        let variant = whoop5Variant
        guard variant.isMG else {
            log("ECG gate (#891): the strap has not attested itself an MG over DIS (variant=\(variant.label)) — ignored. A plain WHOOP 5.0 has no ECG electrodes.")
            return
        }

        guard state.connected, state.encryptedBond else {
            log("ECG gate (#891): needs the full encrypted bond, not the live-HR-only link — close the official WHOOP app and pair the strap to NOOP first. Ignored."); return
        }

        guard ecgGateReport == nil, broadcastHrGateReport == nil else {
            log("ECG gate (#891): a device-config write is already being verified — ignored."); return
        }

        ecgGateReport = EcgRawDataGateReport(on: on)
        state.ecgRawDataGate = ecgGateReport
        log("ECG gate (#891): writing \(DeviceConfigWriteGate.ecgRawDataKey)='\(DeviceConfigWriteGate.valueString(on: on))' via SET_DEVICE_CONFIG_VALUE(119) on an attested MG; the write ack will NOT be reported as the result — a GET_DEVICE_CONFIG_VALUE(121) read-back follows.")
        send(.setDeviceConfig, payload: DeviceConfigWriteGate.writePayload(on: on), writeType: .withResponse)

        ecgGateStep &+= 1
        let armed = ecgGateStep
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
            guard let self, self.ecgGateReport != nil, self.ecgGateStep == armed else { return }
            self.send(.getDeviceConfigValue, payload: DeviceConfigWriteGate.readBackPayload())
            DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.ecgGateReadBackTimeout) { [weak self] in
                guard let self, self.ecgGateReport != nil, self.ecgGateStep == armed else { return }
                self.ecgGateReport?.noteReadBackTimeout(seconds: Int(BLEManager.ecgGateReadBackTimeout))
                self.finishEcgGateWrite()
            }
        }
    }

    private func finishEcgGateWrite() {
        guard let report = ecgGateReport else { return }
        ecgGateReport = nil
        state.ecgRawDataGate = report
        log("ECG gate (#891):\n\(report.render())")
    }

    public func clearEcgRawDataGate() { state.ecgRawDataGate = nil }

    private func handleEcgGateWriteAck(_ frame: [UInt8], cmdOff: Int) {
        guard ecgGateReport != nil else { return }
        let resultIndex = cmdOff + 2
        let code: Int? = frame.count > resultIndex ? Int(frame[resultIndex]) : nil
        ecgGateReport?.noteWriteAck(resultCode: code)
        state.ecgRawDataGate = ecgGateReport
    }

    private func handleEcgGateReadBack(_ frame: [UInt8], isWhoop5: Bool) {
        guard ecgGateReport != nil else { return }
        let family: DeviceFamily = isWhoop5 ? .whoop5 : .whoop4
        switch DeviceConfigReadProbe.parse(frame: frame, family: family,
                                           expecting: DeviceConfigWriteGate.getDeviceConfigValueCmd) {
        case .success(let r): ecgGateReport?.noteReadBack(r)
        case .failure(let f): ecgGateReport?.noteReadBackFailure(f)
        }
        finishEcgGateWrite()
    }

    public func requestAdvertisingName() {
        guard selectedModel.deviceFamily == .whoop4 else {
            log("Strap name: WHOOP 4.0 only — ignored on a 5/MG."); return
        }
        guard state.connected else { log("Strap name: not connected — ignored."); return }
        send(.getAdvertisingNameHarvard, payload: [0x00])
    }

    public func renameStrap(_ rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard selectedModel.deviceFamily == .whoop4 else {
            state.renameStatus = "Renaming is WHOOP 4.0 only."
            log("Strap rename: WHOOP 4.0 only — ignored on a 5/MG."); return
        }
        guard state.connected, state.bonded else {
            state.renameStatus = "Connect and pair your strap first."
            log("Strap rename: connect + bond first — ignored."); return
        }
        guard !name.isEmpty else {
            state.renameStatus = "Enter a name first."; return
        }
        state.renameStatus = "Renaming…"
        send(.setAdvertisingNameHarvard,
             payload: WhoopCommand.advertisingNamePayload(name),
             writeType: .withResponse)

        log("Strap rename: wrote advertising name=\(LiveState.logSafeDeviceName(name))")

        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2)) { [weak self] in
            self?.requestAdvertisingName()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(8)) { [weak self] in
            guard let self, self.state.renameStatus == "Renaming…" else { return }
            self.state.renameStatus = "Rename sent - reconnect your strap to confirm the new name."
            self.log("Strap rename: no ack within 8s — firmware may apply it on reboot/reconnect.")
        }
    }

    private var rebootRequestedAt: DispatchTime?
    private var rebootTimeoutWork: DispatchWorkItem?
    private var rebootSettleWork: DispatchWorkItem?

    private func clearRebootState() {
        rebootRequestedAt = nil
        rebootTimeoutWork?.cancel(); rebootTimeoutWork = nil
        rebootSettleWork?.cancel(); rebootSettleWork = nil
        if state.rebootInProgress { state.rebootInProgress = false }
    }

    public func rebootStrap() {

        sendRebootFrame(command: .rebootStrap, payload: [], probe: nil)
    }

    public func rebootProbe(_ variant: RebootProbeVariant) {
        guard selectedModel.deviceFamily == .whoop4 else {
            log("reboot: probe is WHOOP 4.0 only — ignored (family=\(selectedModel.deviceFamily))")
            return
        }
        sendRebootFrame(command: variant.command, payload: variant.payload, probe: variant)
    }

    public static let extendedBatteryProbeWaiting = "__waiting__"
    private static let extendedBatteryProbeTimeout: TimeInterval = 8
    private static let extendedBatteryPrevPayloadKey = "noop.592.prevPayload"

    public static let bodyLocationProbeWaiting = "__waiting__"
    private static let bodyLocationProbeTimeout: TimeInterval = 8
    private static let bodyLocationPrevPayloadKey = "noop.690.prevPayload"

    public func probeExtendedBatteryInfo() {
        guard state.connected else {
            log("Extended-battery probe (#592) ignored — not connected")
            return
        }
        state.extendedBatteryProbe = BLEManager.extendedBatteryProbeWaiting
        log("Extended-battery probe (#592): sending GET_EXTENDED_BATTERY_INFO(98, read-only) on family=\(selectedModel.deviceFamily); the raw COMMAND_RESPONSE is surfaced when it lands")
        send(.getExtendedBatteryInfo)

        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.extendedBatteryProbeTimeout) { [weak self] in
            guard let self, self.state.extendedBatteryProbe == BLEManager.extendedBatteryProbeWaiting else { return }
            let secs = Int(BLEManager.extendedBatteryProbeTimeout)
            let msg = "Extended-battery probe (#592): no COMMAND_RESPONSE for opcode 98 within \(secs)s — the strap served no reply. That silence is evidence AGAINST 98 on this firmware (toward 87); a gated 87 probe is the follow-up. (If a sync/offload was mid-flight the response can be delayed — retry idle.)"
            self.log(msg)
            self.state.extendedBatteryProbe = msg
        }
    }

    public func clearExtendedBatteryProbe() { state.extendedBatteryProbe = nil }

    private func handleExtendedBatteryProbeResponse(_ frame: [UInt8], isWhoop5: Bool) {
        let prev = UserDefaults.standard.string(forKey: BLEManager.extendedBatteryPrevPayloadKey)
        let (text, payHex) = ExtendedBatteryProbe.format(
            frame: frame, cmdOff: isWhoop5 ? 10 : 6, isWhoop5: isWhoop5, prevPayloadHex: prev)
        log("Extended-battery probe (#592):\n\(text)")
        state.extendedBatteryProbe = text
        if let payHex { UserDefaults.standard.set(payHex, forKey: BLEManager.extendedBatteryPrevPayloadKey) }
    }

    public func probeBodyLocationAndStatus() {
        guard state.connected else {
            log("Body-location probe (#690) ignored — not connected")
            return
        }
        state.bodyLocationProbe = BLEManager.bodyLocationProbeWaiting
        log("Body-location probe (#690): sending GET_BODY_LOCATION_AND_STATUS(84, read-only) on family=\(selectedModel.deviceFamily); the raw COMMAND_RESPONSE is surfaced when it lands")
        send(.getBodyLocationAndStatus)

        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.bodyLocationProbeTimeout) { [weak self] in
            guard let self, self.state.bodyLocationProbe == BLEManager.bodyLocationProbeWaiting else { return }
            let secs = Int(BLEManager.bodyLocationProbeTimeout)
            let msg = "Body-location probe (#690): no COMMAND_RESPONSE for opcode 84 within \(secs)s — the strap served no reply (it may not implement 0x54 on this firmware). Retry idle if a sync/offload was mid-flight."
            self.log(msg)
            self.state.bodyLocationProbe = msg
        }
    }

    public func clearBodyLocationProbe() { state.bodyLocationProbe = nil }

    public static let featureFlagProbeWaiting = "__waiting__"

    private static let featureFlagProbeTimeout: TimeInterval = 8

    private var featureFlagReport: FeatureFlagProbeReport?

    private var featureFlagStep = 0

    private var featureFlagAwaiting: UInt8?

    public func probeFeatureFlags() {
        guard state.connected else {
            log("Feature-flag probe (#761) ignored — not connected")
            return
        }

        guard TestCentre.active(.connection) else {
            log("Feature-flag probe (#761) ignored — Test Centre → Connection is off")
            return
        }
        guard featureFlagReport == nil else {
            log("Feature-flag probe (#761) ignored — a probe is already walking the list")
            return
        }
        featureFlagReport = FeatureFlagProbeReport(family: selectedModel.deviceFamily)
        state.featureFlagProbe = BLEManager.featureFlagProbeWaiting
        log("Feature-flag probe (#761): sending START_FF_KEY_EXCHANGE(117, read-only) on family=\(selectedModel.deviceFamily); no value is written (SET_FF_VALUE/120 is never sent from this path)")
        sendFeatureFlagStep(.startFeatureFlagKeyExchange)
    }

    private func sendFeatureFlagStep(_ command: WhoopCommand) {
        featureFlagStep &+= 1
        featureFlagAwaiting = command.rawValue
        let step = featureFlagStep
        send(command, payload: FeatureFlagProbe.requestBody)

        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.featureFlagProbeTimeout) { [weak self] in
            guard let self, self.featureFlagReport != nil, self.featureFlagStep == step,
                  self.featureFlagAwaiting != nil else { return }
            self.featureFlagReport?.noteTimeout(command: Int(command.rawValue),
                                                seconds: Int(BLEManager.featureFlagProbeTimeout))
            self.finishFeatureFlagProbe()
        }
    }

    private func finishFeatureFlagProbe() {
        guard let report = featureFlagReport else { return }
        featureFlagReport = nil
        featureFlagAwaiting = nil
        let text = report.render()
        log("Feature-flag probe (#761):\n\(text)")
        state.featureFlagProbe = text
    }

    public func clearFeatureFlagProbe() { state.featureFlagProbe = nil }

    public static let deviceConfigProbeWaiting = "__waiting__"

    private static let deviceConfigProbeTimeout: TimeInterval = 8

    private var deviceConfigReport: DeviceConfigReadProbeReport?

    private var deviceConfigAwaiting: DeviceConfigReadProbeReport.Step?

    private var deviceConfigStep = 0

    public func probeDeviceConfigValues() {
        guard state.connected else {
            log("Device-config read probe (#103) ignored — not connected")
            return
        }

        guard TestCentre.active(.connection) else {
            log("Device-config read probe (#103) ignored — Test Centre → Connection is off")
            return
        }
        guard deviceConfigReport == nil else {
            log("Device-config read probe (#103) ignored — a probe is already walking its plan")
            return
        }

        let flagKeys = Whoop5Config.enableR22Sequence.map(\.name)
        deviceConfigReport = DeviceConfigReadProbeReport(
            family: selectedModel.deviceFamily,

            knownFlagKeys: flagKeys,
            candidateKeys: DeviceConfigReadProbe.oxygenCandidateKeys)
        state.deviceConfigProbe = BLEManager.deviceConfigProbeWaiting
        log("Device-config read probe (#103): asking for config VALUES via GET_DEVICE_CONFIG_VALUE(121) + GET_FF_VALUE(128) on family=\(selectedModel.deviceFamily); read-only (SET_FF_VALUE/120 and SET_DEVICE_CONFIG_VALUE/119 are never sent from this path)")
        advanceDeviceConfigProbe()
    }

    private func advanceDeviceConfigProbe() {
        guard let step = deviceConfigReport?.nextStep() else {
            finishDeviceConfigProbe()
            return
        }
        guard let command = WhoopCommand(rawValue: step.opcode),
              DeviceConfigReadProbe.isReadOnlyOpcode(step.opcode) else {

            log("Device-config read probe (#103): refusing to send opcode \(step.opcode) — not a read verb")
            finishDeviceConfigProbe()
            return
        }
        deviceConfigStep &+= 1
        deviceConfigAwaiting = step
        let armed = deviceConfigStep
        send(command, payload: DeviceConfigReadProbe.requestBody(key: step.key))

        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.deviceConfigProbeTimeout) { [weak self] in
            guard let self, self.deviceConfigReport != nil, self.deviceConfigStep == armed,
                  self.deviceConfigAwaiting != nil else { return }
            self.deviceConfigAwaiting = nil
            self.deviceConfigReport?.noteTimeout(for: step,
                                                 seconds: Int(BLEManager.deviceConfigProbeTimeout))

            self.advanceDeviceConfigProbe()
        }
    }

    private func finishDeviceConfigProbe() {
        guard let report = deviceConfigReport else { return }
        deviceConfigReport = nil
        deviceConfigAwaiting = nil
        let text = report.render()
        log("Device-config read probe (#103):\n\(text)")
        state.deviceConfigProbe = text
    }

    public func clearDeviceConfigProbe() { state.deviceConfigProbe = nil }

    private func handleDeviceConfigProbeResponse(_ frame: [UInt8], isWhoop5: Bool) {
        guard deviceConfigReport != nil, let step = deviceConfigAwaiting else { return }
        deviceConfigAwaiting = nil
        let family: DeviceFamily = isWhoop5 ? .whoop5 : .whoop4
        switch DeviceConfigReadProbe.parse(frame: frame, family: family, expecting: step.opcode) {
        case .success(let r): deviceConfigReport?.noteReply(r, for: step)
        case .failure(let f): deviceConfigReport?.noteFailure(f, for: step)
        }
        advanceDeviceConfigProbe()
    }

    private func handleFeatureFlagProbeResponse(_ frame: [UInt8], isWhoop5: Bool) {
        guard featureFlagReport != nil, let awaiting = featureFlagAwaiting else { return }
        let family: DeviceFamily = isWhoop5 ? .whoop5 : .whoop4
        featureFlagAwaiting = nil
        if awaiting == WhoopCommand.startFeatureFlagKeyExchange.rawValue {
            switch FeatureFlagProbe.parseStart(frame: frame, family: family) {
            case .success(let r):
                featureFlagReport?.noteStart(r)

                if featureFlagReport?.hasStopped == true {
                    finishFeatureFlagProbe()
                } else {
                    sendFeatureFlagStep(.sendNextFeatureFlag)
                }
            case .failure(let f):

                featureFlagReport?.noteFailure(f, command: Int(awaiting), frame: frame)
                finishFeatureFlagProbe()
            }
            return
        }
        switch FeatureFlagProbe.parseNext(frame: frame, family: family) {
        case .success(let r):
            if featureFlagReport?.noteNext(r) == true {
                sendFeatureFlagStep(.sendNextFeatureFlag)
            } else {
                finishFeatureFlagProbe()
            }
        case .failure(let f):

            featureFlagReport?.noteFailure(f, command: Int(awaiting), frame: frame)
            finishFeatureFlagProbe()
        }
    }

    private func handleBodyLocationProbeResponse(_ frame: [UInt8], isWhoop5: Bool) {
        guard state.bodyLocationProbe == BLEManager.bodyLocationProbeWaiting else { return }
        let prev = UserDefaults.standard.string(forKey: BLEManager.bodyLocationPrevPayloadKey)
        let (text, payHex) = BodyLocationProbe.format(
            frame: frame, cmdOff: isWhoop5 ? 10 : 6, isWhoop5: isWhoop5, prevPayloadHex: prev)
        log("Body-location probe (#690):\n\(text)")
        state.bodyLocationProbe = text
        if let payHex { UserDefaults.standard.set(payHex, forKey: BLEManager.bodyLocationPrevPayloadKey) }
    }

    public static let ecgProbeWaiting = "__waiting__"

    private static let ecgProbeWindow: TimeInterval = 30

    private static let ecgProbeMaxCandidates = 12

    private static let ecgProbeMaxSteps = 12

    private static let ecgProbeRawDumpLimit = 2

    func isEcgCommand(_ command: WhoopCommand) -> Bool {
        command == .selectWrist || command == .toggleLabradorDataGeneration
            || command == .toggleLabradorRawSave || command == .toggleLabradorFiltered
    }

    private var ecgProbeArmed: Bool { ecgProbeDeadline != nil }

    private var ecgAbortOverride = false

    private var ecgStopOverride = false

    var ecgCommandsAllowed: Bool { PuffinExperiment.ecgEnabled || ecgStopOverride || ecgRecordingHold }

    @Published private(set) var ecgMayBeRunning = false {
        didSet {
            guard ecgMayBeRunning != oldValue else { return }
            UserDefaults.standard.set(ecgMayBeRunning, forKey: BLEManager.ecgRunningKey(deviceId))
        }
    }

    nonisolated static func ecgRunningKey(_ deviceId: String) -> String { "noopEcgMayBeRunning.\(deviceId)" }

    private func ecgGatesAllow(requiresOptIn: Bool = true) -> Bool {
        guard !requiresOptIn || PuffinExperiment.ecgEnabled else {
            log("ECG probe: ignored — the Experimental ECG opt-in is off")
            return false
        }
        guard isWhoop5MG else {
            log("ECG probe: ignored — strap is not a positively identified WHOOP MG (variant=\(whoop5Variant.label))")
            return false
        }
        guard state.connected else {
            log("ECG probe: ignored — not connected")
            return false
        }

        guard state.encryptedBond else {
            log("ECG probe: ignored — needs the full encrypted bond, not the live-HR-only link (#1635/#269)")
            return false
        }
        return true
    }

    private func sendEcgCommand(_ command: WhoopCommand, arg: UInt8) {
        let label = "\(command.label)(\(command.rawValue))"

        let requestsData = Whoop5Ecg.requestsRealtimeData(cmd: command.rawValue, arg: arg)
        ecgProbeSteps.append(Whoop5EcgProbe.Step(label: label,
                                                 outcome: .noReply,
                                                 requestsRealtimeData: requestsData))
        log("ECG probe: → \(label) payload=\(hex(Whoop5Ecg.commandPayload(arg: arg)))")
        send(command, payload: Whoop5Ecg.commandPayload(arg: arg))
    }

    public func ecgSelectWrist(_ wrist: Whoop5Ecg.WristSelection) {
        guard ecgGatesAllow() else { return }
        beginEcgProbeRun(clearingSteps: true)
        log("ECG probe: SELECT_WRIST=\(wrist.token) (raw \(wrist.rawValue)) — PERSISTENT strap write")
        sendEcgCommand(.selectWrist, arg: wrist.rawValue)
        scheduleEcgProbeVerdict()
    }

    public func ecgStartCapture() {
        guard ecgGatesAllow() else { return }
        ecgMayBeRunning = true
        beginEcgProbeRun(clearingSteps: true)
        log("ECG probe: starting the ECG turn-on sequence on an MG (experimental, unvalidated instrumentation)")
        sendEcgCommand(.toggleLabradorFiltered, arg: 1)
        sendEcgCommand(.toggleLabradorRawSave, arg: 1)
        ecgSendAbortHistorical()
        sendEcgCommand(.toggleLabradorDataGeneration, arg: Whoop5Ecg.ControlSignal.start.rawValue)
        scheduleEcgProbeVerdict()
    }

    private func ecgSendAbortHistorical() {
        if backfilling {
            log("ECG probe: → ABORT_HISTORICAL_TRANSMITS (20) — an offload is in flight and would compete "
                + "with the realtime trace, so the local session is torn down with it")
            abortBackfill()
            return
        }

        ecgAbortOverride = true
        defer { ecgAbortOverride = false }
        log("ECG probe: → ABORT_HISTORICAL_TRANSMITS (20) — no offload in flight; sent because it is the "
            + "START list's first member, not as a tidy-up")
        send(.abortHistoricalTransmits, payload: [0x00], writeType: .withResponse)
    }

    public func ecgStopCapture(reportsResult: Bool = true) {

        guard ecgGatesAllow(requiresOptIn: false) else {

            if ecgMayBeRunning {
                log("ECG probe: stop could not be sent (needs a connected MG) — the strap may still be "
                    + "streaming, so Stop stays available on the Devices card")
            }
            return
        }
        ecgStopOverride = true
        defer { ecgStopOverride = false }
        if reportsResult { beginEcgProbeRun(clearingSteps: true) } else { ecgProbeSteps = [] }
        log("ECG probe: stopping ECG data generation and both streams")
        sendEcgCommand(.toggleLabradorDataGeneration, arg: Whoop5Ecg.ControlSignal.stop.rawValue)
        sendEcgCommand(.toggleLabradorRawSave, arg: 0)
        sendEcgCommand(.toggleLabradorFiltered, arg: 0)
        ecgMayBeRunning = false
        if reportsResult { scheduleEcgProbeVerdict() }
    }

    public func clearEcgProbe() { state.ecgProbe = nil }

    private(set) var ecgRecordingHold = false

    private(set) var ecgLinkGeneration = 0

    var onEcgPacket: ((LabradorR17) -> Void)?

    var onEcgLinkDown: (() -> Void)?

    var onEcgRecoveryNeeded: (() -> Void)?

    private struct EcgReplyWaiter {
        let id: Int
        let opcode: UInt8
        let resume: (Bool?) -> Void
    }
    private var ecgReplyWaiters: [EcgReplyWaiter] = []
    private var ecgReplyWaiterSeq = 0

    var ecgRecorderReady: Bool { state.connected && state.encryptedBond && isWhoop5MG }

    func setEcgRecordingHold(_ on: Bool) {
        guard ecgRecordingHold != on else { return }
        ecgRecordingHold = on
        log(on ? "ECG recording: link held (syncs wait)" : "ECG recording: link released")
        if on, backfilling { abortBackfill() }
    }

    func setEcgMayBeRunning(_ on: Bool) { ecgMayBeRunning = on }

    func sendEcgAwaited(_ command: WhoopCommand, arg: UInt8, timeout: TimeInterval = 5) async -> Bool? {
        guard isEcgCommand(command), ecgRecordingHold, ecgRecorderReady else { return nil }
        return await awaitEcgReply(opcode: command.rawValue, timeout: timeout) {
            log("ECG recording: → \(command.label)(\(command.rawValue)) arg=\(arg)")
            send(command, payload: Whoop5Ecg.commandPayload(arg: arg), writeType: .withResponse)
        }
    }

    func sendEcgAbortHistoryAwaited(timeout: TimeInterval = 5) async -> Bool? {
        guard ecgRecordingHold, ecgRecorderReady else { return nil }
        return await awaitEcgReply(opcode: WhoopCommand.abortHistoricalTransmits.rawValue, timeout: timeout) {
            ecgAbortOverride = true
            defer { ecgAbortOverride = false }
            log("ECG recording: → ABORT_HISTORICAL_TRANSMITS (20)")
            send(.abortHistoricalTransmits, payload: [0x00], writeType: .withResponse)
        }
    }

    private func awaitEcgReply(opcode: UInt8, timeout: TimeInterval, write: () -> Void) async -> Bool? {
        ecgReplyWaiterSeq &+= 1
        let id = ecgReplyWaiterSeq
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool?, Never>) in
            var resumed = false
            ecgReplyWaiters.append(EcgReplyWaiter(id: id, opcode: opcode) { result in
                guard !resumed else { return }
                resumed = true
                cont.resume(returning: result)
            })
            write()
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, let i = self.ecgReplyWaiters.firstIndex(where: { $0.id == id }) else { return }
                let waiter = self.ecgReplyWaiters.remove(at: i)
                self.log("ECG recording: no reply to opcode \(opcode) in \(Int(timeout)) s")
                waiter.resume(nil)
            }
        }
    }

    private func noteEcgRecordingFrame(_ frame: [UInt8]) {
        guard verifyFrame(frame, family: .whoop5).ok else { return }
        let isReply = frame.count > 12
            && (frame[8] == 0x24 || Int(frame[8]) == PuffinPacketType.puffinCommandResponse)
        if isReply {
            let opcode = frame[10]
            guard let i = ecgReplyWaiters.firstIndex(where: { $0.opcode == opcode }) else { return }
            let waiter = ecgReplyWaiters.remove(at: i)
            let outcome = Whoop5EcgProbe.outcome(frame: frame)
            log("ECG recording: ← opcode \(opcode) \(outcome.map { "\($0)" } ?? "?")")
            waiter.resume(outcome == .success)
            return
        }
        if let packet = Whoop5Ecg.r17FromFrame(frame) { onEcgPacket?(packet) }
    }

    private func endEcgRecordingLink() {
        ecgLinkGeneration &+= 1
        let waiters = ecgReplyWaiters
        ecgReplyWaiters = []
        waiters.forEach { $0.resume(nil) }
        if ecgRecordingHold {
            ecgRecordingHold = false
            onEcgLinkDown?()
        }
    }

    private func beginEcgProbeRun(clearingSteps: Bool) {
        if clearingSteps {
            ecgProbeSteps = []
            ecgProbeCandidates = []
            ecgProbePacketsSeen = 0
        }
        ecgProbeRunToken &+= 1
        ecgProbeDeadline = Date().addingTimeInterval(BLEManager.ecgProbeWindow)
        state.ecgProbe = BLEManager.ecgProbeWaiting
    }

    private func scheduleEcgProbeVerdict() {
        let token = ecgProbeRunToken
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.ecgProbeWindow) { [weak self] in
            guard let self, self.ecgProbeRunToken == token else { return }
            self.ecgProbeDeadline = nil
            let text = Whoop5EcgProbe.report(steps: self.ecgProbeSteps,
                                             ecgPacketsSeen: self.ecgProbePacketsSeen,
                                             candidateFrames: self.ecgProbeCandidates,
                                             windowSeconds: Int(BLEManager.ecgProbeWindow))
            self.log("ECG probe:\n\(text)")
            self.state.ecgProbe = text
        }
    }

    private func noteEcgProbeFrame(_ frame: [UInt8]) {

        guard verifyFrame(frame, family: .whoop5).ok else { return }

        let isCommandResponse = frame.count > 8
            && (frame[8] == 0x24 || Int(frame[8]) == PuffinPacketType.puffinCommandResponse)
        guard frame.count > 10, isCommandResponse else {
            noteEcgProbeCandidate(frame)
            return
        }
        let respCmd = frame[10]
        guard let command = WhoopCommand(rawValue: respCmd), isEcgCommand(command) else {
            noteEcgProbeCandidate(frame)
            return
        }
        let label = "\(command.label)(\(respCmd))"
        let outcome = Whoop5EcgProbe.outcome(frame: frame) ?? .noReply
        let replyHex = frame.map { String(format: "%02x", $0) }.joined()

        if let idx = ecgProbeSteps.firstIndex(where: { $0.label == label && $0.outcome == .noReply }) {

            ecgProbeSteps[idx] = Whoop5EcgProbe.Step(
                label: label,
                outcome: outcome,
                requestsRealtimeData: ecgProbeSteps[idx].requestsRealtimeData,
                replyHex: replyHex)
            log("ECG probe: ← \(label) \(outcome.token)")
        } else if ecgProbeSteps.count < BLEManager.ecgProbeMaxSteps {

            ecgProbeSteps.append(Whoop5EcgProbe.Step(label: label,
                                                     outcome: outcome,
                                                     requestsRealtimeData: false,
                                                     replyHex: replyHex))
            log("ECG probe: ← \(label) \(outcome.token) (unsolicited)")
        }
    }

    private func noteEcgProbeCandidate(_ frame: [UInt8]) {
        guard frame.count >= 12, let packet = Whoop5Ecg.r17FromFrame(frame) else { return }
        ecgProbePacketsSeen += 1
        guard ecgProbeCandidates.count < BLEManager.ecgProbeMaxCandidates else { return }

        let line = String(format: "type=0x%02x len=%d seq=%d samples=%d quality=%d presence=%d "
                          + "progress=%d state=%d hr=%d avgHr=%d var=%d classifierRaw=%d unreadable=0x%02x",
                          Int(packet.packetType), frame.count, Int(packet.sequence),
                          Int(packet.sampleCount), Int(packet.signalQualityRaw),
                          packet.presence ? 1 : 0, Int(packet.progress.raw), Int(packet.classifierState),
                          Int(packet.liveHR), Int(packet.averageHR),
                          Int(packet.variabilityRaw ?? 0), Int(packet.arrhythmiaCheckResultRaw),
                          Int(packet.unreadable.raw))

        let state = [packet.isTerminal ? "terminal" : nil,
                     packet.isInvalid ? "invalid" : nil].compactMap { $0 }
        let notes = (packet.flags.tokens + packet.unreadable.reasons + state).joined(separator: ",")
        let reported = notes.isEmpty ? line : line + " [\(notes)]"
        ecgProbeCandidates.append(reported)
        log("ECG probe: ← candidate \(reported) (unvalidated instrumentation, not a diagnosis)")

        if ecgProbeCandidates.count <= BLEManager.ecgProbeRawDumpLimit {
            log("ECG probe: candidate raw (\(frame.count) B): \(hex(frame))")
        }
    }

    private func sendRebootFrame(command: WhoopCommand, payload: [UInt8], probe: RebootProbeVariant?) {
        let family = selectedModel.deviceFamily
        guard state.connected, state.bonded, let p = peripheral, p.state == .connected else {
            log("reboot: connect + bond first — ignored (connected=\(state.connected) bonded=\(state.bonded))")
            return
        }

        clearRebootState()

        let opcode = Int(command.rawValue)
        let framing = family == .whoop5 ? "puffin-crc16 (verified on 5.0 fw 50.40.1.0)" : "harvard-crc8 (UNVERIFIED on 4.0)"
        let fw = state.strapFirmware ?? "unknown"
        let payloadDesc = payload.isEmpty ? "empty" : payload.map { String(format: "%02x", $0) }.joined()
        if let probe { log("reboot: PROBE \(probe.logTag) — trying an unconfirmed WHOOP 4.0 reboot frame (#235)") }
        log("reboot: request family=\(family) fw=\(fw) connected=true bonded=true")
        log("reboot: sent opcode=\(opcode) framing=\(framing) payload=\(payloadDesc) writeType=withResponse")

        send(command, payload: payload, writeType: .withResponse)
        rebootRequestedAt = .now()

        state.rebootInProgress = true

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.rebootRequestedAt != nil, self.state.connected else { return }
            self.log("reboot: no disconnect within 12s — strap may have ignored the command"
                     + (self.selectedModel.deviceFamily == .whoop5 ? " (5/MG reboot is verified on 5.0 fw 50.40.1.0; if your firmware differs, please share this log on #166)" : " (the WHOOP 4.0 reboot frame is NOT confirmed yet — please share this log on #235)"))
            self.clearRebootState()
        }
        rebootTimeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(12), execute: work)

        let settle = DispatchWorkItem { [weak self] in
            guard let self, self.state.rebootInProgress else { return }
            self.log("reboot: not settled within 60s — clearing the reconnecting state")
            self.clearRebootState()
        }
        rebootSettleWork = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(60), execute: settle)
    }

    private func noteRebootReconnectIfNeeded() {
        guard let t = rebootRequestedAt else { return }
        let s = Double(DispatchTime.now().uptimeNanoseconds &- t.uptimeNanoseconds) / 1_000_000_000
        log(String(format: "reboot: reconnected %.1fs after send — round trip complete", s))
        clearRebootState()
    }

    private func startKeepAlive() {
        keepAliveTimer?.cancel()
        let s = BLEManager.keepAliveIntervalSeconds
        let t = DispatchSource.makeTimerSource(queue: .main)

        t.schedule(deadline: .now() + .seconds(s), repeating: .seconds(s))
        t.setEventHandler { [weak self] in self?.keepAliveFire() }
        t.resume()
        keepAliveTimer = t
    }

    private func keepAliveFire() {

        guard keepAliveMayRun(connected: state.connected, didBond: didBond,
                              bonded: state.bonded, family: selectedModel.deviceFamily) else { return }
        if didBond { enableLiveNotifications(reason: "keepalive") }

        let bounceFuse: TimeInterval =
            selectedModel.deviceFamily == .whoop5 ? 600 : 120
        if Date().timeIntervalSince(lastDataAt) > bounceFuse {
            log("No data for >\(Int(bounceFuse))s — bouncing link to resume streaming")
            if let p = peripheral { central.cancelPeripheralConnection(p) }
            return
        }

        if let p = peripheral,
           Date().timeIntervalSince(lastRssiReadAt ?? .distantPast) >= BLEManager.rssiReadIntervalSeconds {
            lastRssiReadAt = Date()
            p.readRSSI()
        }

        if !didBond, selectedModel.deviceFamily == .whoop5,
           let p = peripheral, let b = batteryCharacteristic, b.properties.contains(.read),
           BLEManager.shouldPollWhoop5Battery(lastReadAt: lastBatteryReadAt,
                                              charging: state.charging == true) {
            p.readValue(for: b)
            lastBatteryReadAt = Date()
            log("Reading 5/MG battery (unbonded keep-alive) (#1953)")
        }
        guard didBond else { return }
        guard !backfilling else { return }
        if selectedModel.deviceFamily == .whoop5, let p = peripheral,
           let hr = heartRateCharacteristic, hr.isNotifying,
           LiveHeartRateResubscribe.shouldRenewSilent(now: Date(), confirmedAt: liveHrConfirmedAt,
                                                      lastValueAt: lastLiveHrValueAt,
                                                      alreadyTried: liveHrRenewalTried) {
            liveHrRenewalTried = true
            renewNotify(hr, on: p, reason: "no heart rate for \(Int(LiveHeartRateResubscribe.silenceSeconds)) s "
                        + "while it reads as notifying")
        }

        let captureWantNow = screenWantsRealtime || continuousCaptureWantsNow()
        if wantsRealtime != captureWantNow, keepRealtimeForData, !screenWantsRealtime {
            if captureWantNow {
                log("Continuous HRV: overnight window opened; arming the realtime stream (#927)")
            } else {
                send(.sendR10R11Realtime, payload: [0x00])
                log("Continuous HRV: overnight window closed; realtime stream disarmed until tonight (#927)")
            }
        }
        reconcileRealtime()

        guard selectedModel.deviceFamily == .whoop4 else { return }

        if wantsRealtime && !standardHRFallback {
            realtimeArmed = true
            send(.sendR10R11Realtime, payload: [0x01])
            send(.toggleRealtimeHR, payload: [0x01])
        }
        keepAliveTick += 1

        if selectedModel.deviceFamily != .whoop5,
           BLEManager.batteryPollDue(tick: keepAliveTick, charging: state.charging == true) {
            send(.getBatteryLevel, payload: [])
        }
    }

    private func startBackfillTimer() {
        backfillTimer?.cancel()

        let interval = nextBackfillInterval()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + .seconds(interval),
                   leeway: .seconds(BLEManager.backfillTimerLeewaySeconds))
        t.setEventHandler { [weak self] in self?.triggerPeriodicBackfill() }
        t.resume()
        backfillTimer = t
    }

    func requestSync(_ trigger: BackfillTrigger) {

        guard !ecgRecordingHold else {
            log("Backfill: \(trigger) waits — an ECG reading holds the link")
            return
        }
        guard BLEManager.shouldRunPeriodicBackfill(
            connected: state.connected, bonded: state.bonded, backfilling: backfilling) else { return }
        let now = Date().timeIntervalSince1970
        let last = UserDefaults.standard.object(forKey: BLEManager.backfillLastAtKey) as? Double

        let clockUntrusted = BackfillContinuation.isFutureDatedNewest(strapNewestTs, wallNowUnix: Int(now))

        let (pct, charging) = batteryPctAndCharging()
        let powerSavingActive = lowRefreshMode || BLEManager.lowPowerThrottleActive(
            batteryPct: pct, charging: charging, thresholdPct: lowBatteryOffloadPct)
        let automaticFloor = powerSavingActive ? TimeInterval(nextBackfillInterval()) : 0
        guard BackfillPolicy.shouldRun(trigger: trigger, now: now, lastBackfillAt: last,

                                       emptyStreak: max(emptySyncTracker.consecutiveEmptySyncs, consecutiveEmptyOffloads),
                                       clockUntrusted: clockUntrusted,
                                       automaticFloorSeconds: automaticFloor) else {
            log("Backfill: \(trigger) skipped (rate-limited; last \(last.map { Int(now - $0) } ?? -1)s ago)")
            return
        }
        if beginBackfill() {
            UserDefaults.standard.set(now, forKey: BLEManager.backfillLastAtKey)
        }
    }

    private func triggerPeriodicBackfill() {
        requestSync(.periodic)
        startBackfillTimer()
    }

    public func syncNow() {
        guard state.connected, state.bonded else {
            log("Sync now: no strap connected — ignored.")
            return
        }
        if backfilling {
            log("Sync now: a sync is already in progress.")
            return
        }
        log("Sync now: manual sync requested by user.")
        requestSync(.manual)
    }

    private var pendingManualSyncRequestedAt: Date? {
        get { (UserDefaults.standard.object(forKey: Self.pendingManualSyncKey) as? Double).map(Date.init(timeIntervalSince1970:)) }
        set {
            if let newValue { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: Self.pendingManualSyncKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.pendingManualSyncKey) }
        }
    }
    static let pendingManualSyncKey = "sync.pendingManualRequestedAt"
    nonisolated static let pendingManualSyncTTL: TimeInterval = 600

    public func armPendingManualSync() {
        pendingManualSyncRequestedAt = Date()
        log("Sync now: requested before the strap link was ready — will run once the connect handshake settles.")
    }

    nonisolated static func connectSyncTrigger(pendingManualRequestedAt: Date?, now: Date,
                                               ttl: TimeInterval = pendingManualSyncTTL) -> BackfillTrigger {
        guard let at = pendingManualRequestedAt, now.timeIntervalSince(at) < ttl, now >= at else { return .connect }
        return .manual
    }

    private func requestConnectSync() {

        if ecgMayBeRunning, isWhoop5MG, state.encryptedBond, let recover = onEcgRecoveryNeeded {
            log("ECG recording: a capture may still be running — stopping it before the sync")
            recover()
            return
        }
        let trigger = Self.connectSyncTrigger(pendingManualRequestedAt: pendingManualSyncRequestedAt, now: Date())
        pendingManualSyncRequestedAt = nil
        if trigger == .manual { log("Sync now: running the sync requested before the link was ready.") }
        requestSync(trigger)
    }

    private static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    private func log(_ s: String) {
        state.append(log: "[\(timestamp())] \(s)")
    }
    private func timestamp() -> String {
        BLEManager.logTimeFormatter.string(from: Date())
    }

    private func emitConnectionBondState(_ detail: String) {
        guard TestCentre.active(.connection) else { return }
        state.append(log: "bondState \(detail)", domain: .connection)
    }
    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func preparePeripheral(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        resetCharacteristics()
    }

    private func discoverPrimaryServices(on p: CBPeripheral) {
        p.discoverServices([
            selectedModel.scanService, BLEManager.heartRateService, BLEManager.batteryService,
            BLEManager.disService,
        ])
    }

    private func resetCharacteristics() {
        cmdCharacteristic = nil
        cmdNotifyCharacteristic = nil
        eventNotifyCharacteristic = nil
        dataNotifyCharacteristic = nil
        heartRateCharacteristic = nil
        batteryCharacteristic = nil
        disSerialCharacteristic = nil
        disHwRevCharacteristic = nil
        disExtraCharacteristics = []
        disRead = false
        disSerial = nil
        disHwRev = nil
        disModelNumber = nil
        disFirmware = nil
        whoop5NotifyCharacteristics.removeAll()
    }

    private func startScan(for model: WhoopModel, allowFallback: Bool) {
        advertisementLogged = false
        cancelScanFallback()
        selectedModel = model
        reassembler = Reassembler(family: model.deviceFamily)
        router.family = model.deviceFamily
        router.deviceId = deviceId
        configureCollectorFamily()
        central.stopScan()
        log("Scanning for \(model.displayName)…")
        let diagnosticServices = [model.scanService] + WhoopGattServiceFamily.unsupportedServiceUUIDStrings
            .map { CBUUID(string: $0) }
        central.scanForPeripherals(
            withServices: diagnosticServices,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        guard allowFallback else { return }
        let fallback = model.fallbackScanModel
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.central.isScanning, !self.state.connected else { return }
            self.log("No \(model.displayName) found yet — trying \(fallback.displayName)")
            self.startScan(for: fallback, allowFallback: true)
        }
        scanFallbackWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + BLEManager.scanFallbackDelaySeconds,
            execute: work
        )
    }

    private func peripheralStateName(_ s: CBPeripheralState) -> String {
        switch s {
        case .disconnected: return "disconnected"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .disconnecting: return "disconnecting"
        @unknown default: return "unknown"
        }
    }

    private func connectRestored(_ p: CBPeripheral, reason: String) {
        guard whoopConnectAllowed("restored/\(reason)") else { return }
        log("Connecting to restored peripheral (\(reason)) — peripheral state=\(peripheralStateName(p.state))")
        central.connect(p, options: nil)
        pendingConnectProbe?.cancel()
        let probe = DispatchWorkItem { [weak self] in
            guard let self, !self.state.connected, self.peripheral?.state != .connected else { return }
            self.log("Still not connected \(Int(BLEManager.pendingConnectProbeSeconds))s after the restored "
                     + "connect (\(reason)) — CoreBluetooth connect has no timeout, so it is still PENDING "
                     + "(no didFailToConnect). The strap is likely out of range, asleep, or bonded elsewhere.")
        }
        pendingConnectProbe = probe
        DispatchQueue.main.asyncAfter(
            deadline: .now() + BLEManager.pendingConnectProbeSeconds, execute: probe)
    }

    private func cancelPendingConnectProbe() {
        pendingConnectProbe?.cancel()
        pendingConnectProbe = nil
    }

    private func cancelScanFallback() {
        scanFallbackWorkItem?.cancel()
        scanFallbackWorkItem = nil
    }

    private func enableLiveNotifications(reason: String) {
        guard let p = peripheral, p.state == .connected else { return }
        let chars = [
            cmdNotifyCharacteristic,
            eventNotifyCharacteristic,
            dataNotifyCharacteristic,
            heartRateCharacteristic,
            batteryCharacteristic,
        ].compactMap { $0 }

        for c in chars where !c.isNotifying || restoreNeedsResubscribe {
            requestNotify(c, on: p, reason: reason)
        }

        if let b = batteryCharacteristic, b.properties.contains(.read),
           selectedModel.deviceFamily != .whoop4,
           BLEManager.shouldPollWhoop5Battery(lastReadAt: lastBatteryReadAt,
                                              charging: state.charging == true) {
            p.readValue(for: b)
            lastBatteryReadAt = Date()
        }

        if !disRead, selectedModel.deviceFamily != .whoop4,
           let serialChar = disSerialCharacteristic, serialChar.properties.contains(.read) {
            disRead = true
            p.readValue(for: serialChar)
            if let c = disHwRevCharacteristic, c.properties.contains(.read) { p.readValue(for: c) }
            readDisExtras(p)
        }
    }

    private func readDisExtras(_ p: CBPeripheral) {
        for c in disExtraCharacteristics where c.properties.contains(.read) {
            p.readValue(for: c)
        }
    }

    private func scheduleUnbondedDisRead() {
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.unbondedDisReadDelay) { [weak self] in
            self?.readDisIdentityUnbonded()
        }
    }

    private func readDisIdentityUnbonded() {

        guard state.connected, let p = peripheral else { return }
        let refused = disRefusedPrefKey(p.identifier.uuidString)
            .map { UserDefaults.standard.bool(forKey: $0) } ?? false
        guard shouldReadDisUnbonded(isWhoop5: selectedModel.deviceFamily == .whoop5,
                                    bonded: didBond,
                                    alreadyReadThisLink: disRead,
                                    previouslyRefused: refused) else { return }
        guard let serialChar = disSerialCharacteristic, serialChar.properties.contains(.read) else {
            log("DIS: serial characteristic unavailable — hardware variant stays unknown")
            return
        }
        log("DIS: trying the identity read on an UNbonded link — unproven, and a refusal is itself the answer to whether DIS needs an encrypted bond (#490)")
        disRead = true
        p.readValue(for: serialChar)
        if let c = disHwRevCharacteristic, c.properties.contains(.read) { p.readValue(for: c) }
        readDisExtras(p)
    }

    private func noteDisReadFailure(_ uuid: CBUUID, _ error: Error) {
        guard BLEManager.disChars.contains(uuid) else { return }
        log(disReadFailureLine(uuid: uuid.uuidString, status: error.localizedDescription))

        guard !didBond else {
            log("DIS: not latching that refusal — the link is bonded, so the failure is not attributable to the strap's unbonded-read policy")
            return
        }
        guard let key = disRefusedPrefKey(peripheral?.identifier.uuidString) else { return }
        UserDefaults.standard.set(true, forKey: key)
    }

    private func noteWhoop5VariantFromDIS() {
        let variant = Whoop5Variant.from(serial: disSerial, hardwareRevision: disHwRev, modelNumber: disModelNumber)
        let prefix = (disSerial?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
            .map { String($0.prefix(3)) } ?? "?"
        log("DIS: serialPrefix=\(prefix) hwRev=\(disHwRev ?? "?") -> variant=\(variant.label)")

        state.whoop5Variant = variant.label
        reconcileModelFromAttestation(variant)
        adoptWhoopSerialIdentity()
    }

    private var adoptableSerial: String? { disSerial ?? harvardSerialConfirmed }

    private func noteHarvardSerial(_ serial: String) {

        guard registryStore != nil else { return }
        guard let confirmed = harvardSerialGate.offer(serial) else { return }
        harvardSerialConfirmed = confirmed
        adoptWhoopSerialIdentity()
    }

    private func adoptWhoopSerialIdentity() {
        guard let rs = registryStore,
              let serialId = WhoopSerialIdentity.adoptedId(serial: adoptableSerial),
              let active = try? rs.all().first(where: { $0.status == .active }),
              WhoopSerialIdentity.mayAdopt(currentId: active.id),
              active.id != serialId
        else { return }
        let currentId = active.id
        Task { @MainActor [weak self] in
            guard let self, let rs = self.registryStore,
                  (try? rs.all().first(where: { $0.status == .active }))?.id == currentId
            else { return }
            guard (try? rs.adoptSerialIdentity(from: currentId, to: serialId)) == true else { return }
            try? rs.setActive(serialId)

            self.setActiveDeviceId(serialId)

            self.log("Adopted stable serial identity (serialPrefix=\(WhoopSerialIdentity.logSafe(serial: self.adoptableSerial))) - history re-pointed off the transient pairing id (#1303)")
            self.onSerialIdentityAdopted?(serialId)
        }
    }

    private func reconcileModelFromAttestation(_ variant: Whoop5Variant) {
        guard variant != .unknown, let rs = registryStore else { return }
        guard let attestingId = peripheral?.identifier.uuidString else {

            log("DIS attestation (variant=\(variant.label)) not applied — the connected strap's id is unknown")
            return
        }

        let devices = (try? rs.all())?.filter { $0.status != .archived } ?? []
        let byId = devices.first { $0.peripheralId?.caseInsensitiveCompare(attestingId) == .orderedSame }

        let soleUnadopted = (devices.count == 1 && devices[0].peripheralId == nil) ? devices[0] : nil
        guard let attesting = byId ?? soleUnadopted else {
            log("DIS attestation (variant=\(variant.label)) not applied — \(devices.count) paired devices"
                + " and none carries this strap's id, so it cannot be attributed")
            return
        }
        guard DeviceFamily.forRegistryDevice(model: attesting.model, brand: attesting.brand) == .whoop4
        else { return }
        try? rs.setModel(attesting.id, model: "WHOOP 5.0 / MG")
        log("Corrected device model \"\(attesting.model ?? "nil")\" → \"WHOOP 5.0 / MG\" from DIS attestation (variant=\(variant.label))")
    }

    private func reconcileModelFromLink(_ p: CBPeripheral) {
        guard selectedModel.deviceFamily == .whoop5, let rs = registryStore else { return }
        let devices = (try? rs.all())?.filter { $0.status != .archived } ?? []
        let id = p.identifier.uuidString
        let byId = devices.first { $0.peripheralId?.caseInsensitiveCompare(id) == .orderedSame }
        let soleUnadopted = (devices.count == 1 && devices[0].peripheralId == nil) ? devices[0] : nil
        guard let row = byId ?? soleUnadopted,
              DeviceFamily.forRegistryDevice(model: row.model, brand: row.brand) == .whoop4 else { return }
        try? rs.setModel(row.id, model: "WHOOP 5.0 / MG")
        log("Corrected device model \"\(row.model ?? "nil")\" → \"WHOOP 5.0 / MG\" from the bonded 5/MG link")
    }

    private func requestNotify(_ c: CBCharacteristic, on p: CBPeripheral, reason: String) {
        guard c.properties.contains(.notify) || c.properties.contains(.indicate) else {
            log("Notify unavailable \(c.uuid) (\(reason))")
            return
        }
        if c.isNotifying {

            if restoreNeedsResubscribe {
                log("Notify re-arming after restore \(c.uuid) (\(reason))")
                p.setNotifyValue(false, for: c)
                p.setNotifyValue(true, for: c)
                return
            }
            log("Notify already active \(c.uuid) (\(reason))")
            return
        }
        p.setNotifyValue(true, for: c)
        log("Notify requested \(c.uuid) (\(reason))")
    }

    private func renewNotify(_ c: CBCharacteristic, on p: CBPeripheral, reason: String) {
        log("Notify renewing \(c.uuid) (\(reason))")
        p.setNotifyValue(false, for: c)
        p.setNotifyValue(true, for: c)
    }

    func armStrapAlarm(at date: Date) {

        let localFmt = DateFormatter()
        localFmt.dateFormat = "EEE HH:mm zzz"
        if selectedModel.deviceFamily == .whoop5 {

            guard PuffinExperiment.isEnabled else {
                log("Alarm: 5/MG firmware alarm needs Protocol probes (Test Centre) — not armed")
                return
            }

            let wakeMs = Int64((date.timeIntervalSince1970 * 1000).rounded())
            send(.setAlarmTime, payload: AlarmPayload.setAlarmRev4(wakeEpochMs: wakeMs))
            recordAlarmArm(sentEpoch: Int(wakeMs / 1000))

            log(commandChannelReady
                ? "Alarm: armed 5/MG rev4 for \(localFmt.string(from: date)) — your local wake time"
                : "Alarm: queued 5/MG rev4 for \(localFmt.string(from: date)) — strap not connected; will send on next connect")
            return
        }

        let epochSec = UInt32(clamping: Int64(date.timeIntervalSince1970))
        sendSetClockBothForms()
        send(.setAlarmTime, payload: WhoopCommand.setAlarmPayload(epochSec: epochSec))
        recordAlarmArm(sentEpoch: Int(epochSec))

        if commandChannelReady {
            log("Alarm: armed for \(localFmt.string(from: date)) — your local wake time (sent as UTC epoch \(epochSec))")
        } else {
            log("Alarm: queued for \(localFmt.string(from: date)) — strap not connected; will send on next connect")
        }

        send(.getAlarmTime, payload: [0x01])
    }

    private func recordAlarmArm(sentEpoch: Int) {
        let d = UserDefaults.standard
        d.set(sentEpoch, forKey: "alarm.lastArmSentEpoch")

        d.set(deviceId, forKey: "alarm.lastArmDeviceId")
        d.set(Date().timeIntervalSince1970, forKey: "alarm.lastArmAt")
        d.set(commandChannelReady, forKey: "alarm.lastArmConnected")

        d.set(strapClockNow - Int(Date().timeIntervalSince1970), forKey: "alarm.lastArmClockSkew")

        d.set(state.heartRate, forKey: "alarm.lastArmHeartRate")
    }

    func disableStrapAlarm() {

        UserDefaults.standard.setIfChanged(0, forKey: "alarm.rejectStreak")

        let willReach = commandChannelReady

        disarmPending = !willReach
        if selectedModel.deviceFamily == .whoop5 {

            send(.disableAlarm, payload: AlarmPayload.disableRev2())
            log(willReach ? "Alarm: disarmed (5/MG rev2)"
                          : "Alarm: disarm NOT sent — not connected; will retry on connect (strap may still be armed)")
            return
        }
        send(.disableAlarm, payload: [0x01])
        log(willReach ? "Alarm: disarmed"
                      : "Alarm: disarm NOT sent — not connected; will retry on connect (strap may still be armed)")
    }

    func getStrapAlarm() {
        send(.getAlarmTime, payload: [0x01])
        log("Alarm: requested current alarm time")
    }

    func buzzStrapOnce() {
        send(.runHapticsPattern, payload: [2, 3, 0, 0, 0], writeType: .withResponse)
        if selectedModel.deviceFamily == .whoop5 {

            log("Buzz: one-shot fired (5/MG maverick buzz, acked)")
            return
        }
        send(.runAlarm, payload: [0x01], writeType: .withResponse)
        log("Buzz: one-shot fired (patternId=2 loops=3 + runAlarm, acked)")
    }

    func buzzStrapEarly(loops: Int, reason: String) {
        send(.runHapticsPattern, payload: [2, UInt8(clamping: max(1, loops)), 0, 0, 0], writeType: .withResponse)
        log("Wake window: early buzz fired — \(reason)")
    }

    public func buzzTimeNow(is24h: Bool = false, at date: Date = Date()) {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: date)
        let pulses = HapticClock.pulses(hour: comps.hour ?? 0, minute: comps.minute ?? 0, is24h: is24h)
        guard !pulses.isEmpty else {
            log("Haptic Clock: nothing to buzz (00:00 in 24h form).")
            return
        }
        log("Haptic Clock: buzzing \(pulses.count) pulses for the current time (\(is24h ? "24h" : "12h")).")

        var offsetMs = 0
        for pulse in pulses {
            let loops = pulse.isLong ? 2 : 1
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(offsetMs)) { [weak self] in

                self?.send(.runHapticsPattern, payload: [2, UInt8(clamping: loops), 0, 0, 0])
            }
            offsetMs += pulse.durationMs + pulse.gapMs
        }
    }

    private func maybeBuzzInactivity() {
        guard InactivityPrefs.isEnabled() else { return }
        Task { @MainActor in
            let nowSec = Int(Date().timeIntervalSince1970)
            let from = nowSec - BLEManager.inactivityLookbackSeconds
            let gravity = await collector?.recentGravity(from: from, to: nowSec) ?? []
            guard !gravity.isEmpty else { return }

            if TestCentre.active(.sleep) { state.recordSleepLiveGravity(gravity) }

            let decision = SedentaryDetector.evaluate(
                gravity, state: InactivityPrefs.loadState(),
                config: InactivityPrefs.loadConfig(),
                worn: state.worn, nowSec: nowSec,
                tzOffsetSec: InactivityPrefs.tzOffsetSec(nowSec))

            InactivityPrefs.saveState(decision.nextState)

            if decision.shouldBuzz {
                send(.runHapticsPattern, payload: [2, UInt8(clamping: decision.buzzLoops), 0, 0, 0])
                let mins = Int((decision.bout?.durationS ?? 0) / 60)
                log("Inactivity: nudged after a \(mins)-min sedentary stretch.")
                AppModel.postInactivity(minutes: mins)
            }
        }
    }

    private func parseStandardHR(_ data: [UInt8]) {
        guard let m = StandardHeartRate.parse(data) else {
            log("HR notify parse failed: \(hex(data))")
            return
        }
        let now = Date()
        if lastStandardHRLogAt.map({ now.timeIntervalSince($0) >= 30 }) ?? true {
            lastStandardHRLogAt = now
            log(BLEManager.standardHrNotifyLine(hr: m.hr, rrCount: m.rr.count))
        }

        let rr = router.family == .whoop5 ? m.rrRawTicks : m.rr

        let readable = LiveHeartRateReadability.isReadable(bpm: m.hr, contact: m.contact)

        if m.contact != lastLoggedHRContact {
            log("HR: skin contact \(m.contact.rawValue) (was \(lastLoggedHRContact?.rawValue ?? "unknown")), \(m.hr) bpm")
            lastLoggedHRContact = m.contact
        }
        if !rr.isEmpty, readable { state.setRRIntervals(rr) }

        if heartRateReadability.clearsShownHeartRate(bpm: m.hr, contact: m.contact), state.heartRate != nil {
            state.clearLiveHeartRate()
            log("HR: \(LiveHeartRateReadability.clearAfter) unreadable samples in a row (last \(m.hr) bpm, "
                + "contact \(m.contact.rawValue)); live heart rate cleared")
        }

        if readable {
            state.noteReadableHeartRate()
            if state.heartRate != m.hr { state.heartRate = m.hr }
        }

        collector?.ingestStandardHR(hr: m.hr, rr: rr, contact: m.contact,
                                    family: router.family,
                                    at: Int(Date().timeIntervalSince1970))
    }
}

extension BLEManager: @preconcurrency CBCentralManagerDelegate {

    enum UnauthorizedAction: Equatable {

        case showRegrantBanner

        case waitForSettle
    }

    static func unauthorizedAction(_ authorization: CBManagerAuthorization) -> UnauthorizedAction {
        switch authorization {
        case .denied, .restricted: return .showRegrantBanner
        default: return .waitForSettle
        }
    }

    static let unauthorizedSettleSeconds = 120

    private func showBluetoothRegrantBanner() {

        state.lastSyncError = "Noop isn't allowed to use Bluetooth. Open iPhone Settings → Noop Aura → Bluetooth — if it's already on, toggle it off and back on, then quit and reopen Noop."
        log("Bluetooth permission not granted (unauthorized) — cannot scan or connect")
        radioStateErrorShown = true
    }

    private func armUnauthorizedSettleDeadline() {
        unauthorizedSettleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.unauthorizedSettleWork = nil
            guard self.central?.state == .unauthorized else { return }
            self.log("Central still unauthorized \(BLEManager.unauthorizedSettleSeconds)s after a granted TCC read — not cold-start settling (#391); treating as a wedged grant (#429) and showing the re-grant banner")
            self.showBluetoothRegrantBanner()
        }
        unauthorizedSettleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(BLEManager.unauthorizedSettleSeconds), execute: work)
    }

    func endLinkForRadioState(_ radio: CBManagerState, peripheralUUID: String?) {
        let cause: String
        switch radio {
        case .poweredOff: cause = "Bluetooth off"
        case .resetting: cause = "Bluetooth resetting"
        default: return
        }
        guard state.connected || linkUpSince != nil else { return }
        endLinkReadouts(ended: cause)
        resetLinkState()
        endEcgRecordingLink()
        linkEndedAtRadioLoss = peripheralUUID
        log("Link ended: \(cause) — torn down at the radio state change")
        if TestCentre.active(.connection) {
            let held = ConnectionTrace.sessionHeldSuffix(
                millis: connSessionStartedAt.map { Int(Date().timeIntervalSince($0) * 1000) } ?? -1)
            state.append(log: "connect down (\(cause)\(held))", domain: .connection)
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log("Central state: \(central.state.rawValue) (5 = poweredOn)")
        bluetoothAuthorization = CBCentralManager.authorization

        unauthorizedSettleWork?.cancel()
        unauthorizedSettleWork = nil
        guard central.state == .poweredOn else {
            endLinkForRadioState(central.state, peripheralUUID: peripheral?.identifier.uuidString)

            switch central.state {
            case .unauthorized:

                switch Self.unauthorizedAction(CBCentralManager.authorization) {
                case .showRegrantBanner:
                    showBluetoothRegrantBanner()
                case .waitForSettle:
                    log("Central reported unauthorized but the Bluetooth grant reads OK — transient cold-start settling (#391); re-grant banner deferred \(Self.unauthorizedSettleSeconds)s")
                    armUnauthorizedSettleDeadline()
                }
            case .poweredOff:
                state.lastSyncError = "Bluetooth is off. Turn it on to connect to your strap."
                log("Bluetooth is off — cannot scan or connect")
                radioStateErrorShown = true
            case .unsupported:
                state.lastSyncError = "This device can't use Bluetooth Low Energy."
                log("Bluetooth LE unsupported on this device")
                radioStateErrorShown = true
            default:
                break
            }
            return
        }

        if radioStateErrorShown {
            state.lastSyncError = nil
            radioStateErrorShown = false
        }

        Task { @MainActor in await bootstrapStore() }
        if let p = restoredPeripheral {
            log("poweredOn with restored peripheral — reconnecting \(p.identifier)")
            if p.state != .connected {
                connectRestored(p, reason: "poweredOn")
            } else {
                discoverPrimaryServices(on: p)
            }
        } else {

            connectFromSystem()
        }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any],
                               rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "unknown"

        let safeName = LiveState.logSafeDeviceName(name)

        if !advertisementLogged, TestCentre.active(.connection) {
            advertisementLogged = true
            let svc = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
                .map { $0.uuidString.lowercased() } ?? []
            var svcLens: [String: Int] = [:]
            if let sd = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
                for (k, v) in sd { svcLens[k.uuidString.lowercased()] = v.count }
            }
            var mfgLens: [Int: Int] = [:]
            if let md = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, md.count >= 2 {
                mfgLens[Int(md[0]) | (Int(md[1]) << 8)] = md.count - 2
            }
            state.append(log: ScanAdvertisementSummary.line(
                flags: nil,
                serviceUuids: svc,
                serviceDataLengths: svcLens,
                manufacturerDataLengths: mfgLens,
                txPower: (advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber)?.intValue,
                localNameLength: ScanAdvertisementSummary.localNameLength(
                    advertisementData[CBAdvertisementDataLocalNameKey] as? String),
                connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? true))
        }
        let advertisedServiceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            .map { $0.uuidString.lowercased() }
        let scanDecision = whoopGattScanDecision(
            selectedServiceUUIDString: selectedModel.scanService.uuidString,
            advertisedServiceUUIDStrings: advertisedServiceUUIDs
        )
        if !scanDecision.shouldConnect {
            if let family = scanDecision.unsupportedFamily {
                log("Discovered \(safeName) (rssi \(RSSI)) — \(family.diagnosticUnsupportedMessage)")
                return
            }
            log("Discovered \(safeName) (rssi \(RSSI)) without \(selectedModel.displayName) service — ignoring")
            return
        }

        if isPresentingScan {
            let uuid = peripheral.identifier.uuidString
            if let i = discoveredWhoops.firstIndex(where: { $0.uuid == uuid }) {
                discoveredWhoops[i] = (uuid: uuid, name: name, rssi: RSSI.intValue)
            } else {
                discoveredWhoops.append((uuid: uuid, name: name, rssi: RSSI.intValue))
            }
            return
        }

        if let preferred = preferredPeripheralUUID, peripheral.identifier != preferred {
            log("Discovered \(safeName) (\(peripheral.identifier)) — not the preferred strap; ignoring")
            return
        }

        cancelScanFallback()
        persistSelectedModel(selectedModel)
        stampSeededModelIfNeeded()
        log("Discovered \(safeName) (rssi \(RSSI)) — connecting")
        central.stopScan()
        preparePeripheral(peripheral)
        central.connect(peripheral, options: nil)
    }

    private func stampSeededModelIfNeeded() {
        guard !modelStamped, let rs = registryStore,
              let stale = try? rs.all().first(where: { $0.status == .active && $0.model == "WHOOP" })
        else { return }
        let correct = selectedModel == .whoop4 ? "WHOOP 4.0" : "WHOOP 5.0 / MG"
        try? rs.setModel(stale.id, model: correct)
        log("Updated device model from \"WHOOP\" to \"\(correct)\" (#716)")
        modelStamped = true
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        cancelScanFallback()
        cancelPendingConnectProbe()
        failedConnectAttempts = 0

        inboundFrames = 0; inboundBytes = 0; cmdChannelFrames = 0

        rssiReads = 0; rssiWorstDbm = nil; rssiSumDbm = 0

        liveHr = 0; liveRr = 0; offloadHr = 0; offloadRr = 0
        offloadGravity = 0; offloadResp = 0; offloadSkinTemp = 0; offloadSpo2 = 0; offloadChunks = 0
        linkUpSince = DispatchTime.now()

        offloadLinkBoundary()
        standingConnectAt = nil
        restoredPeripheral = nil
        if let store = batterySeedStore { Task { await seedBatteryHistory(from: store) } }
        preparePeripheral(peripheral)

        adoptSourceIdentity(for: peripheral)

        state.encryptedBond = false
        state.wristEventThisLink = nil

        connectedPeripheralUUID = peripheral.identifier.uuidString

        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.lastConnectedPeripheralKey)
        state.connected = true
        linkEndedAtRadioLoss = nil

        connectGeneration &+= 1
        if postBondLoop.tripped {
            let gen = connectGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + postBondLoop.quickTimeoutWindow + 1) { [weak self] in

                guard let self, self.state.connected, self.connectGeneration == gen else { return }
                self.postBondLoop.reset()
                self.state.reconnectGuide = nil
            }
        } else {
            state.reconnectGuide = nil
        }
        lastDataAt = Date()
        log("Connected — discovering services")

        connSessionStartedAt = Date()

        if TestCentre.active(.connection) {
            let nowUnix = Int(Date().timeIntervalSince1970)
            let latencyMs = connectAttemptStartedAt.map { Int(Date().timeIntervalSince($0) * 1000) }
            state.append(log: "connect up gen=\(connectGeneration) "
                + "latencyMs=\(latencyMs.map(String.init) ?? "?") uptimeStart=\(nowUnix)", domain: .connection)
        }
        discoverPrimaryServices(on: peripheral)
    }

    private func connErrorToken(_ error: Error?) -> String { BLEManager.bleErrorToken(error) }

    nonisolated static func bleErrorToken(_ error: Error?) -> String {
        guard let error else { return "unknown" }
        if let cb = error as? CBError { return "cbError\(cb.code.rawValue)" }
        if let att = error as? CBATTError { return "cbAttError\(att.code.rawValue)" }
        return "code?"
    }

    nonisolated static func bleErrorSuffix(_ error: Error?) -> String {
        guard error != nil else { return "" }
        return " [\(bleErrorToken(error))]"
    }

    private func recordWhoop5BondRefusal(authRefusal: Bool, peripheralUUID: String) {

        guard bondGiveUp.recordRefusal(
            threshold: giveUpThresholdFor(authRefusal: authRefusal, pauseThreshold: bondGiveUp.giveUpThreshold)
        ) else { return }
        let opaque = BondRefusalGiveUp.opaqueId(fromLocalUUID: peripheralUUID)
        let suppress = giveUpSuppressesHello(authRefusal: authRefusal)
        if suppress {
            HelloSuppressionStore.setSuppressed(peripheralUUID, true)
            log(BondRefusalGiveUp.helloSuppressedEpitaph(refusals: bondGiveUp.refusals, opaqueId: opaque))
        } else {
            autoReconnectPausedForBondLoop = true
            bondLoopPauseCause = .refusedBond
            bondLoopPausedAt = Date()

            standingConnectWhilePausedIfDue(justTripped: true)
            log(BondRefusalGiveUp.epitaphLine(refusals: bondGiveUp.refusals, opaqueId: opaque))
        }

        if suppress {
            state.pairingHint = BondRefusalGiveUp.helloSuppressedHint()
        } else if authRefusal {
            state.pairingHint = BondRefusalGiveUp.pausedHint()
        } else {
            state.pairingHint = BondRefusalGiveUp.pausedHintHandshakeUnanswered()
        }
        if TestCentre.active(.connection) {
            state.append(log: "bond gaveUp refusals=\(bondGiveUp.refusals) id=\(opaque) " +
                (suppress ? "(hello suppressed, staying connected)" : "(auto-reconnect paused)"),
                domain: .connection)
        }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        linkDropped(peripheralUUID: peripheral.identifier.uuidString, error: error)
    }

    func linkDropped(peripheralUUID: String, error: Error?) {
        endEcgRecordingLink()

        if connectedPeripheralUUID == peripheralUUID { connectedPeripheralUUID = nil }

        if let ended = linkEndedAtRadioLoss, ended == peripheralUUID {
            linkEndedAtRadioLoss = nil
            if !intentionalDisconnect {
                log("Disconnected — that link already ended at the radio state change")
                return
            }
        }

        if let t = rebootRequestedAt {
            let ms = Int(Double(DispatchTime.now().uptimeNanoseconds &- t.uptimeNanoseconds) / 1_000_000)
            rebootTimeoutWork?.cancel(); rebootTimeoutWork = nil

            if selectedModel.deviceFamily == .whoop5 {
                log("reboot: link dropped \(ms)ms after send — reboot took effect; awaiting reconnect")
            } else {
                log("reboot: link dropped \(ms)ms after send — but a WHOOP 4.0 reboot isn't confirmed; a dropped link alone isn't proof (a real reboot also switches the sensor light off). Awaiting reconnect")
            }
        }

        let endedReason: String
        if intentionalDisconnect {
            endedReason = "intentional"
        } else if let cb = error as? CBError {
            endedReason = "CBError.\(cb.code)(\(cb.code.rawValue))"
        } else if let error {
            endedReason = "\(error)"
        } else {
            endedReason = "no error reported"
        }
        endLinkReadouts(ended: endedReason)

        let timedOut = !intentionalDisconnect && error != nil
        let sinceArm = realtimeArmedAt.map { Date().timeIntervalSince($0) }
        if marginalRadio.connectionEnded(wasArmed: realtimeArmedAt != nil,
                                         secondsSinceArm: sinceArm,
                                         timedOut: timedOut) {
            standardHRFallback = true
            log("Marginal radio (#80): \(marginalRadio.consecutiveArmTimeouts) arm-then-timeout cycles — next connect uses standard-HR mode (0x2A37 only)")
        }

        let connTimedOut: Bool = (error as? CBError)?.code == .connectionTimeout
        let sinceBond = bondedAt.map { Date().timeIntervalSince($0) }
        if postBondLoop.connectionEnded(wasBonded: bondedAt != nil,
                                        secondsSinceBond: sinceBond,
                                        timedOut: connTimedOut && !intentionalDisconnect) {
            log("Bond-loop (#617): \(postBondLoop.consecutiveBondTimeouts) bond-then-timeout cycles — surfacing the re-pair guide and pausing auto-reconnect")

            autoReconnectPausedForBondLoop = true
            bondLoopPauseCause = .droppedAfterPairing(cycles: postBondLoop.consecutiveBondTimeouts)
            bondLoopPausedAt = Date()

            standingConnectWhilePausedIfDue(justTripped: true)
            if TestCentre.active(.connection) {
                state.append(log: "reconnect paused=bondLoop (#617: \(postBondLoop.consecutiveBondTimeouts) bond-then-timeout cycles)", domain: .connection)
            }
            if state.reconnectGuide == nil {
                state.reconnectGuide = """
                Your strap keeps connecting and then dropping a second later. This is almost always a stale Bluetooth pairing - usually after a WHOOP firmware update, or the official WHOOP app holding the strap. NOOP works fine once it's re-paired:

                1. Quit the official WHOOP app (or turn off Bluetooth on that phone).
                2. Open System Settings → Bluetooth and Forget your WHOOP if it's listed.
                3. Tap the strap repeatedly until its LEDs flash blue (pairing mode).
                4. Come back here and reconnect.
                """
            }
        }

        let helloRefused = countsAsBondRefusal(isAuthRefusalStatus: false,
                                               helloUnacked: clientHelloWriteAt != nil,
                                               alreadyBonded: didBond,
                                               family: selectedModel.deviceFamily)
        resetLinkState()
        if helloRefused {
            recordWhoop5BondRefusal(authRefusal: false, peripheralUUID: peripheralUUID)
        }
        if autoReconnectPausedForBondLoop {

            log("Disconnected\(error.map { ": \($0.localizedDescription)" } ?? "")\(BLEManager.bleErrorSuffix(error)); auto-reconnect paused (\(bondLoopPauseCause.pausedReason); tap Connect once it's free)")

            standingConnectWhilePausedIfDue()
            if TestCentre.active(.connection) {
                state.append(log: "connect down (uptime ends)", domain: .connection)
                state.append(log: "reconnect paused=bondLoop (\(bondLoopPauseCause.pausedReason))", domain: .connection)
            }
        } else if !intentionalDisconnect {
            log("Disconnected\(error.map { " — \($0.localizedDescription)" } ?? "")\(BLEManager.bleErrorSuffix(error))")

            connReconnectCount += 1
            if TestCentre.active(.connection) {
                let reason = (error as? CBError)?.code == .connectionTimeout
                    ? "connectionTimeout" : connErrorToken(error)

                let held = ConnectionTrace.sessionHeldSuffix(
                    millis: connSessionStartedAt.map { Int(Date().timeIntervalSince($0) * 1000) } ?? -1)
                state.append(log: "connect down (uptime ends\(held))", domain: .connection)
                state.append(log: "reconnect n=\(connReconnectCount) reason=\(reason)", domain: .connection)
            }

            scheduleReconnect()
        } else {
            log("Disconnected (intentional)")

            connReconnectCount = 0
            if TestCentre.active(.connection) {
                state.append(log: "connect down (intentional)", domain: .connection)
            }
        }
    }

    private func endLinkReadouts(ended endedReason: String) {

        if let since = linkUpSince {
            let upMs = Int(Double(DispatchTime.now().uptimeNanoseconds &- since.uptimeNanoseconds) / 1_000_000)

            let rssiAgeMs = lastRssiDbm == nil ? nil : lastRssiAt.map {
                Int(Double(DispatchTime.now().uptimeNanoseconds &- $0.uptimeNanoseconds) / 1_000_000)
            }
            log(ConnectionReadout.linkEpitaph(upMillis: upMs, inboundFrames: inboundFrames,
                                              inboundBytes: inboundBytes, cmdChannelFrames: cmdChannelFrames,
                                              realtimeArmed: realtimeArmedAt != nil, ended: endedReason,
                                              rssiDbm: lastRssiDbm, rssiAgeMillis: rssiAgeMs,
                                              rssiReads: rssiReads, rssiWorstDbm: rssiWorstDbm,
                                              rssiSumDbm: rssiSumDbm))

            log(ConnectionReadout.linkBankedSummary(
                liveHr: liveHr, liveRr: liveRr, offloadChunks: offloadChunks,
                offloadHr: offloadHr, offloadRr: offloadRr, offloadGravity: offloadGravity,
                offloadResp: offloadResp, offloadSkinTemp: offloadSkinTemp, offloadSpo2: offloadSpo2,

                offloadSteps: nil))

            if TestCentre.active(.connection), let rejects = router.rejectTally.summaryLine() {
                state.append(log: rejects, domain: .connection)
            }
        }

        inboundFrames = 0; inboundBytes = 0; cmdChannelFrames = 0
        rssiReads = 0; rssiWorstDbm = nil; rssiSumDbm = 0
        liveHr = 0; liveRr = 0; offloadHr = 0; offloadRr = 0
        offloadGravity = 0; offloadResp = 0; offloadSkinTemp = 0; offloadSpo2 = 0; offloadChunks = 0
        linkUpSince = nil

        lastRssiDbm = nil; lastRssiAt = nil; lastRssiReadAt = nil

        reassembler = Reassembler(family: selectedModel.deviceFamily)
        router.resetLinkTally()
    }

    private func resetLinkState() {
        Task { @MainActor in await collector?.flush() }
        bondedAt = nil
        state.connected = false
        state.encryptedBond = false
        state.charging = nil
        state.resetChargeEdges()
        state.batteryMv = nil
        state.strapFirmware = nil
        state.extendedBatteryProbe = nil
        state.bodyLocationProbe = nil
        state.featureFlagProbe = nil

        featureFlagReport = nil
        featureFlagAwaiting = nil
        state.ecgProbe = nil

        ecgProbeDeadline = nil
        ecgProbeRunToken &+= 1
        ecgProbeSteps = []
        ecgProbeCandidates = []
        ecgProbePacketsSeen = 0

        state.whoop5Variant = nil
        state.deviceConfigProbe = nil

        deviceConfigReport = nil
        deviceConfigAwaiting = nil

        abandonR22DisableRun("the strap disconnected mid-run")

        if ecgGateReport != nil {
            ecgGateReport?.noteReadBackTimeout(seconds: Int(BLEManager.ecgGateReadBackTimeout))
            finishEcgGateWrite()
        }

        if broadcastHrGateReport != nil {
            broadcastHrGateReport?.noteReadBackTimeout(seconds: Int(BLEManager.ecgGateReadBackTimeout))
            finishBroadcastHrWrite()
        }
        state.clearBiometrics()
        state.liveFeedActive = false
        didBond = false
        clientHelloWriteAt = nil
        whoop5RealtimeArmed = false

        rawCaptureInFlight = false

        realtimeArmed = false
        whoop5SessionStarted = false
        clockRequested = false
        clockRetries = 0
        connectHandshakeDone = false

        state.historyReady = false
        cmdNotifyConfirmedActive = false
        connectSettledSignaled = false
        restoreNeedsResubscribe = false
        liveHrConfirmedBeforeBond = false
        liveHrConfirmedAt = nil
        lastLiveHrValueAt = nil
        liveHrRenewalTried = false
        realtimeArmedAt = nil

        backfillStarted = false

        consecutiveAutoContinues = 0
        lastSessionEndTrim = nil
        backfilling = false
        state.backfilling = false
        state.historyPendingSync = false
        state.syncChunksThisSession = 0

        state.lastBackfillChunkAt = nil

        state.rejectedFramesThisSession = 0
        state.rejectedFramesUnarchived = 0
        state.decodedChunksThisSession = 0
        state.consoleChunksThisSession = 0
        state.r22FlagsAccepted = 0
        state.deepPacketsThisSession = 0
        lastOffloadFrameAt = nil

        whoop5EmptyOffload.reset()
        state.historySyncExperimental = false
        state.strapLockStatus = nil

        state.pagesBehindAtConnect = nil
        lastBatteryReadAt = nil

        state.sustainedEmptyOffload = false
        backfillTimeout?.cancel()
        backfillTimeout = nil
        offloadLinkBoundary()
        backfillTimer?.cancel()
        backfillTimer = nil
        keepAliveTimer?.cancel()
        keepAliveTimer = nil
        resetCharacteristics()

        Task { @MainActor in await puffinRecorder.flush() }
        puffinEventLog.close()
        puffinDeepBufferLog.close()
        Task { @MainActor in await collector?.flushStandardHR(reason: .disconnect) }
    }

    public func centralManager(_ central: CBCentralManager,
                               didFailToConnect peripheral: CBPeripheral,
                               error: Error?) {
        cancelPendingConnectProbe()
        log("Failed to connect\(error.map { " — \($0.localizedDescription)" } ?? "")\(BLEManager.bleErrorSuffix(error))")

        if TestCentre.active(.connection) {
            let reason: String
            if let cbErr = error as? CBError, cbErr.code == .peerRemovedPairingInformation {
                reason = "peerRemovedPairing"
            } else {
                reason = connErrorToken(error)
            }
            state.append(log: "reconnect n=\(connReconnectCount) failedConnect reason=\(reason)", domain: .connection)
        }

        if let cbErr = error as? CBError, cbErr.code == .peerRemovedPairingInformation {
            state.reconnectGuide = """
            Your strap's Bluetooth pairing was reset - usually by a WHOOP firmware update, or the official WHOOP app reconnecting. NOOP works fine on the new firmware; you just need to re-pair:

            1. Quit the official WHOOP app (or turn off Bluetooth on that phone).
            2. Open System Settings → Bluetooth and Forget “WHOOP MG” if it's listed.
            3. Tap the strap repeatedly until its LEDs flash blue (pairing mode).
            4. Come back here and reconnect.
            """
            return
        }

        if autoReconnectPausedForBondLoop { standingConnectAt = nil }
        standingConnectWhilePausedIfDue()
        scheduleReconnect()
    }

    public func centralManager(_ central: CBCentralManager,
                               willRestoreState dict: [String: Any]) {
        guard let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
              let p = peripherals.first else {
            log("Restore: no peripherals in state dict")
            return
        }
        self.peripheral = p
        self.restoredPeripheral = p
        p.delegate = self
        resetCharacteristics()

        selectedModel = .persisted
        reassembler = Reassembler(family: selectedModel.deviceFamily)
        router.family = selectedModel.deviceFamily
        router.deviceId = deviceId
        configureCollectorFamily()

        let restoredLinkIsUp = p.state == .connected
        if restoredLinkIsUp {
            state.bonded = true
            didBond = true
        }

        if p.state == .connected { connectedPeripheralUUID = p.identifier.uuidString }
        if restoredLinkIsUp {
            state.encryptedBond = true
            noteGenuineBond(of: p)
        }

        clockRequested = false
        clockRetries = 0

        Task { @MainActor in
            await bootstrapStore()

            if let p = self.peripheral ?? self.restoredPeripheral { self.adoptSourceIdentity(for: p) }
        }
        if p.state == .connected {
            state.connected = true
            linkEndedAtRadioLoss = nil

            restoreNeedsResubscribe = true
            log("Restored CONNECTED peripheral \(p.identifier) — re-discovering services")
            discoverPrimaryServices(on: p)
        } else {
            state.connected = false
            log("Restored DISCONNECTED peripheral \(p.identifier) — reconnect on poweredOn")
            if central.state == .poweredOn {
                connectRestored(p, reason: "willRestoreState")
            } else {
                log("Restore: central not poweredOn yet (state=\(central.state.rawValue)) — deferring to poweredOn")
            }
        }
    }
}

extension BLEManager: @preconcurrency CBPeripheralDelegate {

    private func persistSelectedModel(_ model: WhoopModel) {
        let previous = UserDefaults.standard.string(forKey: "selectedWhoopModel")
        UserDefaults.standard.set(model.rawValue, forKey: "selectedWhoopModel")
        guard let previous,
              let previousModel = WhoopModel(rawValue: previous),
              previousModel.deviceFamily != model.deviceFamily else { return }
        PuffinExperiment.resetFiveMGGatedProbes()
        log("Strap family switched (\(previous) → \(model.rawValue)) — reset 5/MG-only experimental toggles to off.")
    }

    public func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard error == nil else { return }
        let rssi = RSSI.intValue
        guard rssiReadingIsUsable(rssi) else {
            log("Signal: RSSI read returned \(rssi) dBm (out of band) — not recorded")
            return
        }

        let stale = peripheral !== self.peripheral
        log("Signal: RSSI \(rssi) dBm" + (stale ? " (from a link that has already ended)" : ""))
        guard !stale else { return }
        lastRssiDbm = rssi
        lastRssiAt = DispatchTime.now()

        rssiReads += 1
        rssiSumDbm += rssi
        rssiWorstDbm = rssiWorstDbm.map { min($0, rssi) } ?? rssi
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            log("Service discovery failed: \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services else { return }
        log("Services discovered: \(services.map { $0.uuid.uuidString }.joined(separator: ", "))")

        if services.contains(where: { $0.uuid == BLEManager.whoop5Service }) {
            persistSelectedModel(.whoop5mg)
        } else if services.contains(where: { $0.uuid == BLEManager.customService }) {
            persistSelectedModel(.whoop4)
        }
        for s in services {
            switch s.uuid {
            case BLEManager.customService:
                peripheral.discoverCharacteristics(
                    [BLEManager.cmdWriteChar, BLEManager.cmdNotifyChar,
                     BLEManager.eventNotifyChar, BLEManager.dataNotifyChar], for: s)
            case BLEManager.heartRateService:
                peripheral.discoverCharacteristics([BLEManager.heartRateChar], for: s)
            case BLEManager.batteryService:
                peripheral.discoverCharacteristics([BLEManager.batteryChar], for: s)
            case BLEManager.disService:

                peripheral.discoverCharacteristics(
                    BLEManager.disChars.map { $0 }, for: s)
            case BLEManager.whoop5Service:

                log("WHOOP 5/MG detected — discovering puffin characteristics (experimental).")
                peripheral.discoverCharacteristics(
                    [BLEManager.whoop5CmdWriteChar] + BLEManager.whoop5NotifyChars, for: s)
            default: break
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didDiscoverCharacteristicsFor service: CBService,
                           error: Error?) {
        if let error {
            log("Characteristic discovery failed for \(service.uuid): \(error.localizedDescription)")
            return
        }
        guard let chars = service.characteristics else { return }

        if TestCentre.active(.connection),
           gattTreeDumpedFor != peripheral.identifier,
           let all = peripheral.services,
           all.allSatisfy({ $0.characteristics != nil }) {
            gattTreeDumpedFor = peripheral.identifier
            let tree: [(String, [(String, UInt)])] = all.map { svc in
                (svc.uuid.uuidString,
                 (svc.characteristics ?? []).map { ($0.uuid.uuidString, $0.properties.rawValue) })
            }
            for line in GattCapability.treeLines(tree) {
                state.append(log: line, domain: .connection)
            }
        }
        for c in chars {
            switch c.uuid {
            case BLEManager.cmdWriteChar:
                cmdCharacteristic = c

                seq = seq &+ 1
                let bondFrame = WhoopCommand.getBatteryLevel.frame(seq: seq, payload: [0x00])
                log("Bonding: confirmed write GET_BATTERY_LEVEL to 61080002")
                peripheral.writeValue(Data(bondFrame), for: c, type: .withResponse)
            case BLEManager.whoop5CmdWriteChar:

                cmdCharacteristic = c

                let helloUserAsked = helloRetryRequested
                helloRetryRequested = false
                let helloSuppressed = HelloSuppressionStore.suppressed(peripheral.identifier.uuidString)
                if !shouldSendClientHello(suppressedForDevice: helloSuppressed, userInitiated: helloUserAsked) {

                    log("WHOOP 5/MG: CLIENT_HELLO suppressed for this strap - it was never acknowledged and the write is what drops the link. Staying on live HR (not fully paired). Some straps have paired again after being put in pairing mode (tap until the LEDs flash blue) (#1635).")
                    state.pairingHint = BondRefusalGiveUp.helloSuppressedHint()

                    scheduleUnbondedDisRead()
                } else if let hello = selectedModel.deviceFamily.clientHello {

                    log("WHOOP 5/MG: writing CLIENT_HELLO to fd4b0002 with response (to trigger bonding, experimental).")
                    state.pairingHint = nil
                    clientHelloWriteAt = Date()
                    peripheral.writeValue(Data(hello), for: c, type: .withResponse)
                }

            case BLEManager.cmdNotifyChar,
                 BLEManager.eventNotifyChar,
                 BLEManager.dataNotifyChar,
                 BLEManager.heartRateChar,
                 BLEManager.batteryChar:
                switch c.uuid {
                case BLEManager.cmdNotifyChar: cmdNotifyCharacteristic = c
                case BLEManager.eventNotifyChar: eventNotifyCharacteristic = c
                case BLEManager.dataNotifyChar: dataNotifyCharacteristic = c
                case BLEManager.heartRateChar: heartRateCharacteristic = c
                case BLEManager.batteryChar:
                    batteryCharacteristic = c
                    if c.properties.contains(.read) {
                        peripheral.readValue(for: c)
                    }
                default: break
                }
                requestNotify(c, on: peripheral, reason: "discovery")
            case BLEManager.disSerialChar, BLEManager.disHwRevChar, BLEManager.disFwRevChar,
                 BLEManager.disManufacturerChar, BLEManager.disModelNumberChar, BLEManager.disSwRevChar:

                if c.uuid == BLEManager.disSerialChar {
                    disSerialCharacteristic = c
                } else if c.uuid != BLEManager.disHwRevChar {

                    if !disExtraCharacteristics.contains(where: { $0.uuid == c.uuid }) {
                        disExtraCharacteristics.append(c)
                    }
                } else {
                    disHwRevCharacteristic = c
                }
            default:

                if BLEManager.whoop5NotifyChars.contains(c.uuid) {
                    whoop5NotifyCharacteristics.append(c)
                }
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didWriteValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        if let error = error {
            log("Confirmed write failed: \(error.localizedDescription)\(BLEManager.bleErrorSuffix(error))")

            if characteristic.uuid == BLEManager.whoop5CmdWriteChar { clientHelloWriteAt = nil }

            let insufficient = BLEManager.isInsufficientAuthError(error)

            if TestCentre.active(.connection) {
                state.append(log: insufficient
                    ? "otherCentral bondWrite refused=insufficient (strap likely held by the WHOOP app or a stale pairing; cannot start a fresh encrypted bond)"
                    : "otherCentral bondWrite failed=\(connErrorToken(error))", domain: .connection)
            }

            if selectedModel.deviceFamily == .whoop5, !didBond, insufficient {
                bondRefusalStreak += 1

                if bondGiveUp.gaveUp {

                    log("WHOOP 5/MG: bond still refused during a paused-state probe (streak \(bondRefusalStreak)) - the give-up stays latched")
                } else if bondRefusalStreak >= 2 {
                    state.pairingHint = "Noop can see your strap but it's refusing to pair - it's likely still bonded to the official WHOOP app, or your phone is holding an old pairing. To fix it: (1) fully close the WHOOP app, (2) on a 5.0/MG, tap the band repeatedly until the LEDs flash blue (pairing mode), (3) if your strap is listed under iPhone Settings → Bluetooth, tap it and choose Forget This Device, then reconnect in Noop."
                    log("WHOOP 5/MG: bond refused \(bondRefusalStreak)× with no successful bond — the strap is refusing the encrypted link (WHOOP app holds it, or a stale iOS pairing). Surfacing pairing-mode + forget-device guidance (#78).")
                } else {
                    log("WHOOP 5/MG: bond write refused (insufficient) — retrying once; will surface pairing-mode guidance if it persists (#78).")
                }

                recordWhoop5BondRefusal(authRefusal: true,
                                        peripheralUUID: peripheral.identifier.uuidString)
            }

            if insufficient, !didBond,
               let pinned = preferredPeripheralUUID, peripheral.identifier == pinned {
                pinnedBondRefusals += 1
                if pinnedBondRefusals >= pinBondRefusalLimit,
                   let working = lastBondedPeripheralUUID, working != pinned {
                    readoptWorkingStrap(working, awayFrom: pinned)
                }
            }
            return
        }

        if selectedModel.deviceFamily == .whoop5 {

            let isHelloChar = characteristic.uuid == BLEManager.whoop5CmdWriteChar
            let helloOutstanding = clientHelloWriteAt != nil

            let helloElapsedMs = clientHelloWriteAt.map { Int(Date().timeIntervalSince($0) * 1000) }

            if isHelloChar { clientHelloWriteAt = nil }
            if !helloOutstanding, !didBond {

                log(ClientHelloOutcome.declinedLine(charUuid: characteristic.uuid.uuidString, status: nil))
            }
            switch ClientHelloOutcome.classify(
                isHelloChar: isHelloChar,
                helloOutstanding: helloOutstanding,
                alreadyBonded: didBond,
                encryptedBond: state.encryptedBond,
                samePeripheralAsBond: lastBondedPeripheralUUID == peripheral.identifier,
                isWhoop5: true
            ) {
            case .firstBond:
                didBond = true

                HelloSuppressionStore.setSuppressed(peripheral.identifier.uuidString, false)
                bondGiveUp.reset()
                state.bonded = true
                state.encryptedBond = true
                bondedAt = Date()
                state.pairingHint = nil
                bondRefusalStreak = 0
                bondGiveUp.reset()
                autoReconnectPausedForBondLoop = false
                bondLoopPausedAt = nil
                noteGenuineBond(of: peripheral)
                emitConnectionBondState("encryptedBond family=whoop5 (CLIENT_HELLO acked)")
                log("WHOOP 5/MG: CLIENT_HELLO acked — link established; subscribing notify chars (experimental).")

                if let elapsed = helloElapsedMs, let timingLine = ClientHelloOutcome.unverifiedBondTimingLine(elapsedMs: elapsed) {
                    log(timingLine)
                }
            case .reprove:

                state.encryptedBond = true
                noteGenuineBond(of: peripheral)
                emitConnectionBondState("encryptedBond family=whoop5 (CLIENT_HELLO acked, re-entered link)")
                log("WHOOP 5/MG: CLIENT_HELLO acked again on a re-entered link — encrypted bond restored.")

                if let elapsed = helloElapsedMs, let timingLine = ClientHelloOutcome.unverifiedBondTimingLine(elapsedMs: elapsed) {
                    log(timingLine)
                }
            case .alreadyProven, .notAnAck:
                break
            }
            for c in whoop5NotifyCharacteristics where !c.isNotifying || restoreNeedsResubscribe {
                requestNotify(c, on: peripheral, reason: "post-bond puffin")
            }
            if liveHrConfirmedBeforeBond, state.encryptedBond,
               let hr = heartRateCharacteristic, hr.isNotifying {
                liveHrConfirmedBeforeBond = false
                renewNotify(hr, on: peripheral,
                            reason: "it was confirmed before the bond was proven on this link")
            }
            enableLiveNotifications(reason: "post-bond 5/MG")

            let realtimeWantNow = screenWantsRealtime || continuousCaptureWantsNow()
            wantsRealtime = realtimeWantNow
            if realtimeWantNow && !whoop5RealtimeArmed {
                whoop5RealtimeArmed = true
                realtimeArmed = true
                log("WHOOP 5/MG: arming realtime HR (puffin TOGGLE_REALTIME_HR)")
                send(.toggleRealtimeHR, payload: [0x01])
            }
            startKeepAlive()

            if !whoop5SessionStarted {
                whoop5SessionStarted = true
                connectHandshakeDone = true
                state.historyReady = true
                log("WHOOP 5/MG: connect handshake done — backfill unblocked")
                noteRebootReconnectIfNeeded()

                if PuffinExperiment.broadcastHrEnabled { setBroadcastHr(true) }

                send(.setClock, payload: SetClockPayload.withSubseconds(epochMs: BLEManager.nowEpochMs()))
                send(.getClock, payload: [])

                log("WHOOP 5/MG: SET_CLOCK + GET_CLOCK sent — awaiting the strap's answer")
                log("WHOOP 5/MG: scheduling first historical offload (connect)")

                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.requestConnectSync() }
                startBackfillTimer()

                if !connectSettledSignaled {
                    connectSettledSignaled = true
                    state.connectSettled &+= 1
                    restoreNeedsResubscribe = false
                }
            }
            return
        }

        switch Whoop4BondAck.classify(didBond: didBond,
                                      encryptedBond: state.encryptedBond,
                                      samePeripheralAsBond: lastBondedPeripheralUUID == peripheral.identifier) {
        case .firstBond:
            didBond = true
            state.bonded = true
            state.encryptedBond = true
            bondedAt = Date()
            noteGenuineBond(of: peripheral)
            emitConnectionBondState("encryptedBond family=whoop4 (confirmed write acked)")
            log("BONDED (confirmed write acknowledged) — custom channels should now flow")
        case .reprove:

            state.encryptedBond = true
            noteGenuineBond(of: peripheral)
            emitConnectionBondState("encryptedBond family=whoop4 (confirmed write acked, re-entered link)")
            log("BONDED again (confirmed write acknowledged on a re-entered link)")
        case .alreadyProven:
            break
        }

        guard !connectHandshakeDone else { return }
        connectHandshakeDone = true
        state.historyReady = true
        noteRebootReconnectIfNeeded()
        backfillStarted = true

        send(.getHelloHarvard)
        send(.getAdvertisingNameHarvard)

        switch selectedModel.deviceFamily {
        case .whoop4: send(.reportVersionInfo)
        case .whoop5: send(.getHello)
        }
        sendSetClockBothForms()
        if clockRef == nil && !clockRequested {
            clockRequested = true

            send(.getClock, payload: [])
            send(.getClock, payload: [0x00])
        }
        send(.sendR10R11Realtime, payload: [0x00])
        send(.getDataRange)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.requestConnectSync() }
        startBackfillTimer()
        startKeepAlive()

        if PuffinExperiment.broadcastHrEnabled { setBroadcastHr(true) }
        enableLiveNotifications(reason: "post-bond")

        let realtimeWantNow = screenWantsRealtime || continuousCaptureWantsNow()
        wantsRealtime = realtimeWantNow
        if realtimeWantNow {
            if standardHRFallback {

                log("Realtime HR: standard-HR mode (low bandwidth) — skipping R10/R11 arm (#80)")
                state.standardHRMode = "Standard HR mode (low bandwidth) - your Bluetooth radio couldn't sustain the full stream; live heart rate via the standard profile."
            } else {
                log("Realtime HR: arming after bond")
                realtimeArmed = true
                send(.sendR10R11Realtime, payload: [0x01])
                send(.toggleRealtimeHR, payload: [0x01])
                realtimeArmedAt = Date()
            }
        }

        maybeSignalConnectSettled()
    }

    private func maybeSignalConnectSettled() {
        guard connectHandshakeDone, cmdNotifyConfirmedActive, !connectSettledSignaled else { return }
        connectSettledSignaled = true
        state.connectSettled &+= 1
        restoreNeedsResubscribe = false
        log("Connect settled: handshake done + cmd-notify confirmed — alarm re-arm (if due) can fire now")
    }

    static func setClockPayload(now: UInt32 = UInt32(Date().timeIntervalSince1970)) -> [UInt8] {
        [UInt8(now & 0xFF), UInt8((now >> 8) & 0xFF),
         UInt8((now >> 16) & 0xFF), UInt8((now >> 24) & 0xFF),
         0, 0, 0, 0]
    }

    static func setClockPayloadLegacy(now: UInt32 = UInt32(Date().timeIntervalSince1970)) -> [UInt8] {
        [UInt8(now & 0xFF), UInt8((now >> 8) & 0xFF),
         UInt8((now >> 16) & 0xFF), UInt8((now >> 24) & 0xFF),
         0, 0, 0, 0, 0]
    }

    func sendSetClockBothForms() {
        switch selectedModel.deviceFamily {
        case .whoop4:
            let now = UInt32(Date().timeIntervalSince1970)
            send(.setClock, payload: BLEManager.setClockPayload(now: now))
            send(.setClock, payload: BLEManager.setClockPayloadLegacy(now: now))
        case .whoop5:
            send(.setClock, payload: SetClockPayload.withSubseconds(epochMs: BLEManager.nowEpochMs()))
        }
    }

    static func nowEpochMs() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    static func dataRangeNewestUnix(from frame: [UInt8],
                                    wallNowUnix: Int = Int(Date().timeIntervalSince1970)) -> Int? {

        DataRange.newestUnix(from: frame, wallNowUnix: wallNowUnix,
                             futureSkewSeconds: BackfillContinuation.defaultFutureSkewSeconds)
    }

    static func dataRangeOldestUnix(from frame: [UInt8]) -> Int? {
        DataRange.oldestUnix(from: frame)
    }

    private func handleDataRangeResponse(_ frame: [UInt8], cmdOff: Int, feedsSync: Bool) {

        let hex = frame.map { String(format: "%02x", $0) }.joined()
        log("Get Data Range raw frame (#451 — for offset analysis): \(hex)")

        if !DataRange.isPendingResponse(frame, cmdOff: cmdOff) {
            if let pages = DataRange.pagesBehind(from: frame, cmdOff: cmdOff) {
                log("Strap backlog pages behind: \(pages) (#689 — GET_DATA_RANGE ring backlog, diagnostic only)")

                state.pagesBehindAtConnect = Int(pages)
            } else {
                log("Strap backlog pages behind: not decodable from this frame (#689 — offsets may have moved; "
                    + "the raw frame above is the input). Diagnostic only, sync is unaffected.")
            }
        }
        if let newest = BLEManager.dataRangeNewestUnix(from: frame) {

            if feedsSync { strapNewestTs = newest }

            let wallNowForSkew = Int(Date().timeIntervalSince1970)
            if newest > wallNowForSkew + BackfillContinuation.defaultFutureSkewSeconds {
                log("Strap newest banked record reads \((newest - wallNowForSkew) / 3600)h AHEAD of the wall clock (implausible; strap clock set in the future, #928). Auto-continue will not trust this range.")
            }

            if feedsSync { backfiller?.sessionNewestUnix = newest }

            let d = ISO8601DateFormatter()
            d.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withSpaceBetweenDateAndTime]
            log("Strap newest banked record: \(d.string(from: Date(timeIntervalSince1970: TimeInterval(newest)))) (from data range)")

            let oldest = BLEManager.dataRangeOldestUnix(from: frame)
            if let oldest, oldest < newest {
                if feedsSync { backfiller?.sessionOldestUnix = oldest }
                let spanDays = (newest - oldest) / 86_400
                log("Strap banked history span: \(d.string(from: Date(timeIntervalSince1970: TimeInterval(oldest)))) → newest (~\(spanDays) day\(spanDays == 1 ? "" : "s") of backlog, drained oldest-first)")
            }

            if feedsSync {
                state.setStrapRange(newestUnix: newest, oldestUnix: (oldest.map { $0 < newest } ?? false) ? oldest : nil)

                if let clockKey = LastSyncAttribution.strapClockPrefKey(peripheralId: peripheral?.identifier.uuidString) {
                    UserDefaults.standard.set(newest, forKey: clockKey)
                }
            }

            if feedsSync {
                let newestForPending = newest
                Task { @MainActor in
                    let frontier = await collector?.latestHRSampleTs() ?? nil
                    if let f = frontier {

                        let wallNowP = Int(Date().timeIntervalSince1970)
                        let pendingAtConnect =
                            !BackfillContinuation.isFutureDatedNewest(newestForPending, wallNowUnix: wallNowP)
                            && (newestForPending - f) > BackfillContinuation.defaultBehindGapSeconds

                        if state.historyPendingSync != pendingAtConnect {
                            log(PendingSyncDiagnostic.line(
                                pending: pendingAtConnect, site: PendingSyncDiagnostic.siteConnect,
                                newestUnix: newestForPending, frontierUnix: f,
                                futureDated: BackfillContinuation.isFutureDatedNewest(
                                    newestForPending, wallNowUnix: wallNowP),
                                persistedRows: nil,
                                thresholdSec: BackfillContinuation.defaultBehindGapSeconds))
                        }
                        state.historyPendingSync = pendingAtConnect
                    }
                }
            }

            if TestCentre.active(.connection) {
                let line = ConnectionTrace.clockDriftLine(
                    oldestUnix: (oldest.map { $0 < newest } ?? false) ? oldest : nil,
                    newestUnix: newest,
                    wallNowUnix: Int(Date().timeIntervalSince1970))
                state.append(log: line, domain: .connection)
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        if let error {

            noteDisReadFailure(characteristic.uuid, error)
            log("Notify update failed for \(characteristic.uuid): \(error.localizedDescription)")
            return
        }
        guard let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        lastDataAt = Date()

        inboundFrames += 1
        inboundBytes += bytes.count
        if characteristic.uuid == BLEManager.cmdNotifyChar { cmdChannelFrames += 1 }

        switch characteristic.uuid {
        case BLEManager.heartRateChar:
            parseStandardHR(bytes)
            lastLiveHrValueAt = Date()
            liveHrRenewalTried = false

            if selectedModel.deviceFamily == .whoop5, !state.bonded {
                state.bonded = true
                log("WHOOP 5/MG: live HR streaming — marking the link established (experimental).")

                startKeepAlive()
            }
        case BLEManager.batteryChar:

            if selectedModel.deviceFamily != .whoop4, let pct = bytes.first {
                state.setBattery(Double(pct))
            }
        case BLEManager.disSerialChar:

            disSerial = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
            noteWhoop5VariantFromDIS()
        case BLEManager.disHwRevChar:
            disHwRev = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
            noteWhoop5VariantFromDIS()
        case BLEManager.disFwRevChar:
            disFirmware = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))

            if shouldPublishDisFirmware(disFirmware: disFirmware, alreadyDecoded: state.strapFirmware) {
                state.strapFirmware = disFirmware

                if let key = FirmwareAttribution.prefKey(peripheralId: peripheral.identifier.uuidString),
                   let fw = disFirmware {
                    UserDefaults.standard.set(fw, forKey: key)
                }

                log("DIS: firmware=\(disFirmware ?? "?") (standard profile, no bond required)")
            } else {
                let shown = (disFirmware?.isEmpty ?? true) ? "?" : (disFirmware ?? "?")
                log("DIS: firmware=\(shown) not published — a decoded value already stands")
            }
        case BLEManager.disModelNumberChar:
            disModelNumber = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
            if let v = disModelNumber, !v.isEmpty { log("DIS: model=\(v)") }
            noteWhoop5VariantFromDIS()
        case BLEManager.disManufacturerChar, BLEManager.disSwRevChar:

            let v = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
            if !v.isEmpty { log("DIS: \(characteristic.uuid.uuidString) = \(v)") }
        case BLEManager.dataNotifyChar,
             BLEManager.cmdNotifyChar,
             BLEManager.eventNotifyChar:

            let completedFrames = reassembler.feed(bytes)
            router.noteReassemblerDrops(reassembler.belowMinimumLengthDrops)
            router.noteReassemblerHeaderDrops(reassembler.headerChecksumDrops)
            for frame in completedFrames {
                if backfilling, BLEManager.isOffloadFrame(frame, family: .whoop4) {

                    router.noteOffloadFrameVerdict(verifyFrame(frame, family: .whoop4))
                    if BLEManager.offloadFrameShowsProgress(frame, family: .whoop4) { armBackfillTimeout() }
                    routeBackfillFrame(frame)

                    router.dispatchLiveGestureIfFresh(frame: frame, now: strapClockNow)

                    router.mirrorStrapConsoleIfPresent(frame: frame)
                    continue
                }

                let parsed = parseFrame(frame, family: .whoop4)
                router.handle(parsed: parsed, frame: frame)

                if frame.count > 6, frame[6] == WhoopCommand.getExtendedBatteryInfo.rawValue {
                    handleExtendedBatteryProbeResponse(frame, isWhoop5: false)
                }

                if frame.count > 6, frame[6] == WhoopCommand.getBodyLocationAndStatus.rawValue {
                    handleBodyLocationProbeResponse(frame, isWhoop5: false)
                }

                if frame.count > 6, frame[6] == WhoopCommand.startFeatureFlagKeyExchange.rawValue
                    || frame[6] == WhoopCommand.sendNextFeatureFlag.rawValue {
                    handleFeatureFlagProbeResponse(frame, isWhoop5: false)
                }

                if frame.count > 6, frame[4] == 0x24, DeviceConfigReadProbe.isReadOnlyOpcode(frame[6]) {
                    handleDeviceConfigProbeResponse(frame, isWhoop5: false)
                }

                if DataRange.acceptsReply(frame, cmdOff: 6, opcode: WhoopCommand.getDataRange.rawValue,
                                          verdictOK: parsed.ok) {
                    handleDataRangeResponse(frame, cmdOff: 6, feedsSync: true)
                }

                if clockRef == nil {

                    if let ref = ClockCorrelation.clockRef(from: parsed, wall: Int(Date().timeIntervalSince1970)) {
                        clockRef = ref
                        collector?.clockRef = ref
                        backfiller?.clockRef = ref
                        log("Clock correlated: device=\(ref.device) wall=\(ref.wall)\(clockRetries > 0 ? " (after retry \(clockRetries))" : "")")

                        if ClockPolicy.shouldSetClock(deviceClock: ref.device, wallNow: ref.wall) {
                            log("Clock drift detected — issuing SET_CLOCK")
                            sendSetClockBothForms()
                        }
                    }
                }
                if !backfilling {

                    collector?.ingest(frame: frame, parsed: parsed)
                }
            }
        default:

            if BLEManager.whoop5NotifyChars.contains(characteristic.uuid) {

                let completedFrames = reassembler.feed(bytes)
                router.noteReassemblerDrops(reassembler.belowMinimumLengthDrops)
                router.noteReassemblerHeaderDrops(reassembler.headerChecksumDrops)
                for frame in completedFrames {
                    let isOffload = backfilling && BLEManager.isOffloadFrame(frame, family: .whoop5)
                    noteWhoop5R22Telemetry(frame, duringOffload: isOffload)

                    puffinEventLog.appendIfEvent(frame: frame, char: characteristic.uuid)

                    puffinDeepBufferLog.appendIfDeepBuffer(frame: frame, char: characteristic.uuid, isOffload: isOffload)
                    stopUnexpectedRealtimeImu(frame, isOffload: isOffload)

                    if isOffload {

                        router.noteOffloadFrameVerdict(verifyFrame(frame, family: .whoop5))
                        armBackfillTimeout()
                        routeBackfillFrame(frame)

                        router.dispatchLiveGestureIfFresh(frame: frame, now: strapClockNow)

                        router.mirrorStrapConsoleIfPresent(frame: frame)
                        continue
                    }
                    router.handle(frame: frame)

                    if frame.count > 10, frame[8] == 0x24, frame[10] == WhoopCommand.getExtendedBatteryInfo.rawValue {
                        handleExtendedBatteryProbeResponse(frame, isWhoop5: true)
                    }

                    if frame.count > 10, frame[8] == 0x24, frame[10] == WhoopCommand.getBodyLocationAndStatus.rawValue {
                        handleBodyLocationProbeResponse(frame, isWhoop5: true)
                    }

                    if frame.count > 10, frame[8] == 0x24,
                       frame[10] == WhoopCommand.startFeatureFlagKeyExchange.rawValue
                        || frame[10] == WhoopCommand.sendNextFeatureFlag.rawValue {
                        handleFeatureFlagProbeResponse(frame, isWhoop5: true)
                    }

                    if frame.count > 10, frame[8] == 0x24,
                       DeviceConfigReadProbe.isReadOnlyOpcode(frame[10]) {
                        handleDeviceConfigProbeResponse(frame, isWhoop5: true)
                    }

                    if frame.count > 10, frame[8] == 0x24,
                       frame[10] == WhoopCommand.setConfig.rawValue
                        || frame[10] == WhoopCommand.getFeatureFlagValue.rawValue {
                        handleR22DisableResponse(frame, isWhoop5: true)
                    }

                    if frame.count > 10, frame[8] == 0x24 {
                        if frame[10] == WhoopCommand.setDeviceConfig.rawValue {
                            handleEcgGateWriteAck(frame, cmdOff: 10)
                            handleBroadcastHrGateWriteAck(frame, cmdOff: 10)
                        } else if frame[10] == WhoopCommand.getDeviceConfigValue.rawValue {
                            handleEcgGateReadBack(frame, isWhoop5: true)
                            handleBroadcastHrGateReadBack(frame, isWhoop5: true)
                        }
                    }

                    if ecgProbeArmed { noteEcgProbeFrame(frame) }
                    if ecgRecordingHold { noteEcgRecordingFrame(frame) }

                    if frame.count > 10, frame[8] == 0x24,
                       DataRange.acceptsReply(frame, cmdOff: 10, opcode: WhoopCommand.getDataRange.rawValue,
                                              verdictOK: parseFrame(frame, family: .whoop5).ok) {

                        handleDataRangeResponse(frame, cmdOff: 10, feedsSync: false)
                    }

                    puffinRecorder.capture(frame: frame, char: characteristic.uuid)
                }
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        if let error = error {
            log("Notify enable failed for \(characteristic.uuid): \(error.localizedDescription)")
        } else {
            log("Notify \(characteristic.isNotifying ? "active" : "off") \(characteristic.uuid)")
            if characteristic.uuid == BLEManager.heartRateChar, characteristic.isNotifying {
                liveHrConfirmedAt = Date()
                if LiveHeartRateResubscribe.confirmedBeforeBond(
                    isNotifying: true, encryptedBond: state.encryptedBond,
                    isWhoop5: selectedModel.deviceFamily == .whoop5) {
                    liveHrConfirmedBeforeBond = true
                }
            }

            if characteristic === cmdNotifyCharacteristic, characteristic.isNotifying {
                cmdNotifyConfirmedActive = true
                maybeSignalConnectSettled()
            }
        }
    }
}
