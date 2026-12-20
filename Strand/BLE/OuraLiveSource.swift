import Foundation
import Combine
import CoreBluetooth
import Security
import WhoopProtocol
import WhoopStore
import OuraProtocol
import StrandAnalytics

import UIKit

func ouraAdvertisedLabel(_ advertisedName: String, fallback: String) -> String {
    advertisedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : advertisedName
}

@MainActor
public final class OuraLiveSource: NSObject, ObservableObject {

    public struct DiscoveredRing: Identifiable, Equatable {
        public let id: UUID
        public let name: String
        public let rssi: Int

        public let detectedGen: OuraRingGen?
    }

    public enum AdoptPhase: Equatable, Sendable {
        case idle
        case installingKey
        case streaming
        case failed
    }

    @Published public private(set) var discovered: [DiscoveredRing] = []
    @Published public private(set) var scanning: Bool = false
    @Published public private(set) var batteryPct: Int? = nil

    @Published public private(set) var needsPairing: String? = nil

    @Published public private(set) var adoptPhase: AdoptPhase = .idle

    @Published public private(set) var featureStatuses: [Int: OuraFeatureStatus] = [:]

    public enum LinkPhase: Equatable, Sendable {
        case disconnected
        case connecting
        case authenticating
        case authenticated
    }
    @Published public private(set) var linkPhase: LinkPhase = .disconnected

    private var pendingUserReconnectID: UUID?

    private static let service = CBUUID(string: OuraGatt.serviceUUID)
    private static let writeChar = CBUUID(string: OuraGatt.writeCharacteristicUUID)
    private static let notifyChar = CBUUID(string: OuraGatt.notifyCharacteristicUUID)

    private static let restoreID = "com.openwhoop.ble.oura"

    private static let setAuthKeyRespOp: UInt8 = 0x25

    private static let productInfoResponseOps: Set<UInt8> = [0x18, 0x19]

    nonisolated private static func isPlausibleSerial(_ s: String) -> Bool {
        (8...24).contains(s.count) && s.allSatisfy { $0.isLetter || $0.isNumber }
    }

    nonisolated static func logSafeProductInfo(hex: String, ascii: String,
                                               decoded: String?) -> (hex: String, ascii: String) {
        guard let decoded, isPlausibleSerial(decoded) else { return (hex, ascii) }
        return ("<serial>", OuraSerialIdentity.logSafe(serial: decoded))
    }

    nonisolated static func rawDumpBytes(_ frames: [OuraOuterFrame], appending tail: [UInt8] = []) -> [UInt8] {
        frames.filter { !productInfoResponseOps.contains($0.op) }
              .flatMap { [$0.op, UInt8($0.body.count)] + $0.body }
              + tail
    }

    nonisolated static func rawDumpBytes(fromNotification bytes: [UInt8], frames: [OuraOuterFrame]) -> [UInt8] {
        let consumedLength = frames.reduce(0) { $0 + 2 + $1.body.count }
        var tail: [UInt8] = []
        if consumedLength < bytes.count {
            let remainder = Array(bytes[consumedLength...])
            if let leadOp = remainder.first, !productInfoResponseOps.contains(leadOp) {
                tail = remainder
            }
        }
        return rawDumpBytes(frames, appending: tail)
    }

    private static let cursorDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private func describeCursor(_ cursor: UInt32) -> String {
        guard let driver, let seconds = driver.unixSeconds(forRingTimestamp: cursor) else {
            return "no anchor yet"
        }
        return Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    private let live: LiveState
    private let deviceId: String
    private let persist: (Streams) -> Void

    private let persistSleepSession: (CachedSleepSession) -> Void

    private let onsetKeying: () -> Bool

    private let notifyMaskFull: () -> Bool

    private let allDayLiveHR: () -> Bool

    private let nightBand: () -> NightStandDown.Band?
    private let log: (String) -> Void
    private let onBattery: (Int) -> Void

    private let onModel: (String) -> Void

    private let onSerial: (String) -> Void

    private let ringGen: OuraRingGen

    private let authKey: () -> Data?

    private let feedsLive: Bool

    private let adoptIntent: Bool

    private var driver: OuraDriver?

    private let reassembler = OuraReassembler()

    private let hypnogramAssembler = OuraHypnogramAssembler()

    private var pendingUnanchoredBursts: [OuraHypnogramBurst] = []

    private let wearTracker = OuraWearTracker()
    private var loggedWearState: OuraWearState?

    private var lastLivePulseAt: Date?

    private let wornPulseTimeout: TimeInterval = 40

    private var loggedFirstHR = false

    private var droppedFirstLiveHR = false

    private var loggedFirstTemp = false

    private var loggedFirstSpo2: Set<OuraSpO2Channel> = []

    private var pendingSyncTime: (deviceTimestamp: UInt32, status: UInt8, receivedAt: Int64)?

    private var loggedAnchor = false

    private var loggedTierBKinds: Set<String> = []

    private var loggedFeatureStatuses: Set<Int> = []

    private var manuallyDisabledFeatures: Set<Int> = []

    private var loggedProductInfo: Set<String> = []

    private var greenIbiAmpCount = 0
    private var greenIbiAmpLengths: Set<Int> = []
    private static let greenIbiAmpLogCap = 50

    private var recentSleepWindows049: [(ringTimestamp: UInt32, startOffMin: Int, endOffMin: Int)] = []
    private static let recentSleepWindows049Cap = 16

    private var recentPersistedSessionWindows: [(start: Int, end: Int)] = []
    private static let recentPersistedSessionsCap = 16

    private var activityMETByDay: [String: [Double]] = [:]

    private var lastActivityUtc: Int?
    private var lastActivitySampleCount = 0
    private var activityCadenceObs: [Double] = []

    private let activityEpochSeconds: Double = 60

    private let activityDump: OuraActivityDump?

    private let motionDump: OuraMotionDump?

    private let realStepsDump: OuraRealStepsDump?

    private let rawDump: OuraRawDump?

    private var lastUserInfoRecord: OuraUserInfoRecord?

    private var lastUserInfoWrite: (field: OuraUserInfoField, valueHex: String, at: Date)?

    private static let activityDayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    private var lastPhaseUtc: Int?
    private var lastPhaseCodeCount = 0
    private var phaseCadenceObs: [Double] = []

    private var pendingAnchorEvents: [(event: OuraEvent, ringTimestamp: UInt32)] = []

    private var reachedStreaming = false

    private var liveHRArmedThisSession = false

    private var pendingInstallKey: Data?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?

    private var notifyCharacteristic: CBCharacteristic?

    private var pendingConnectID: UUID?

    private var seenPeripherals: [UUID: CBPeripheral] = [:]

    private var reconnectID: UUID?

    private var intentionalDisconnect = false

    private var failedReconnectAttempts = 0

    nonisolated static let standingConnectAfterAttempts = 3

    nonisolated static let standingConnectRetryFloor: TimeInterval = 30

    nonisolated static let standingConnectFastFailureS: TimeInterval = 2

    private var standingConnectAt: Date?

    enum ReconnectStep: Equatable, Sendable {

        case timedRetry(delay: TimeInterval)

        case standingConnect

        case standingConnectAfter(delay: TimeInterval)
    }

    nonisolated static func reconnectStep(attempt: Int,
                                         secondsSinceStandingConnect: TimeInterval?) -> ReconnectStep {
        guard attempt >= standingConnectAfterAttempts else {
            return .timedRetry(delay: min(60.0, 3.0 * pow(2.0, Double(max(0, attempt - 1)))))
        }

        let since = secondsSinceStandingConnect ?? .greatestFiniteMagnitude

        guard since < standingConnectFastFailureS else { return .standingConnect }
        return .standingConnectAfter(delay: standingConnectRetryFloor - since)
    }

    private func issueStandingConnect(_ id: UUID) {
        guard !intentionalDisconnect, reconnectID == id else { return }

        guard central.state == .poweredOn else {
            pendingConnectID = id
            log("Oura: standing reconnect deferred - Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }
        guard let p = seenPeripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else {

            log("Oura: ring \(id) not cached - scanning instead of leaving a standing connect")
            connect(id)
            return
        }
        seenPeripherals[id] = p
        peripheral = p
        p.delegate = self
        standingConnectAt = Date()
        log("Oura: leaving a STANDING connect outstanding for \(id) - CoreBluetooth will reconnect "
            + "whenever the ring is reachable, including while the app is suspended")
        linkPhase = .connecting
        central.connect(p, options: nil)
    }

    private func scheduleReconnect() {
        guard !intentionalDisconnect, let id = reconnectID else { return }
        failedReconnectAttempts += 1

        switch Self.reconnectStep(attempt: failedReconnectAttempts,
                                  secondsSinceStandingConnect: standingConnectAt.map {
                                      Date().timeIntervalSince($0)
                                  }) {
        case .standingConnect:
            issueStandingConnect(id)

        case .standingConnectAfter(let wait):

            log("Oura: standing connect failed instantly - re-issuing in \(Int(wait))s "
                + "(attempt \(failedReconnectAttempts))")
            standingConnectAt = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, !self.intentionalDisconnect, self.reconnectID == id else { return }
                self.issueStandingConnect(id)
            }

        case .timedRetry(let delay):
            log("Oura: reconnecting in \(Int(delay))s (attempt \(failedReconnectAttempts))")
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, !self.intentionalDisconnect, self.reconnectID == id else { return }
                self.connect(id)
            }
        }
    }

    private var historyCursor: UInt32 = 0

    private var drain = OuraHistoryDrain()

    private var resumeCursorAtFetchStart: UInt32 = 0

    private var previousSyncAnchor: (ringTicks: UInt32, unixSeconds: Int64)?

    private var currentSyncAnchor: (ringTicks: UInt32, unixSeconds: Int64)?

    private var drainStartedAt: Date?

    private var lastRequestCursor: UInt32 = 0

    private var pendingContinuation = false

    private var batchQuietTimer: Timer?
    private let batchQuietInterval: TimeInterval = 1.5

    private var chainedDrainPasses = 0
    private static let maxChainedDrainPasses = 6

    private var chainedDrainTimer: Timer?

    private var historyFetchTimer: Timer?
    private let historyFetchInterval: TimeInterval = 300

    private func fetchHistoryIfIdle() {
        resumeAfterStandDownIfReleased()
        guard let driver, driver.phase == .streaming else { return }

        resumeCursorAtFetchStart = historyCursor
        drainStartedAt = Date()
        drain.reset()
        lastRequestCursor = historyCursor
        pendingContinuation = false
        stopBatchQuietTimer()
        log("Oura: fetching history from cursor \(historyCursor) (\(describeCursor(historyCursor))) [cursor-fix]")
        advance(.startHistoryFetch(cursor: historyCursor))
    }

    private func startHistoryFetchTimer() {
        stopHistoryFetchTimer()
        let t = Timer.scheduledTimer(withTimeInterval: historyFetchInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.fetchHistoryIfIdle() }
        }
        historyFetchTimer = t
    }

    private func stopHistoryFetchTimer() {
        historyFetchTimer?.invalidate()
        historyFetchTimer = nil
    }

    private func handleHistorySummary(_ summary: (eventsReceived: UInt8, bytesLeft: UInt32, moreData: Bool)) {

        let elapsed = drainStartedAt.map { Date().timeIntervalSince($0) } ?? 0
        let continueDrain = drain.onSummary(bytesLeft: summary.bytesLeft, moreData: summary.moreData,
                                            elapsedSeconds: elapsed)
        if summary.moreData, !continueDrain {
            let reason = elapsed > OuraHistoryDrain.maxDrainSeconds
                ? "exceeded \(Int(OuraHistoryDrain.maxDrainSeconds))s deadline"
                : "bytes_left stalled"
            log("Oura: history drain force-stopped - \(reason) at bytes_left \(summary.bytesLeft) (guard)")
        }
        guard continueDrain else {

            let deadlineBacklog = summary.moreData && elapsed > OuraHistoryDrain.maxDrainSeconds
            finishDrain(completed: !summary.moreData, resumeBacklog: deadlineBacklog)
            return
        }

        pendingContinuation = true
        restartBatchQuietTimer()
    }

    private func continueDrainAfterQuiet() {
        stopBatchQuietTimer()
        guard pendingContinuation else { return }
        pendingContinuation = false
        guard let driver, driver.phase == .fetchingHistory else { return }
        if let next = drain.continuationCursor(lastRequestCursor: lastRequestCursor) {
            lastRequestCursor = next
            log("Oura: history batch done - continuing from cursor \(next) [\(describeCursor(next))]")
            advance(.historyCursorAdvanced(cursor: next, moreData: true))
        } else {
            log("Oura: history batch made no cursor progress - stopping drain (ring would re-serve)")
            finishDrain(completed: false, resumeBacklog: false)
        }
    }

    private func finishDrain(completed: Bool, resumeBacklog: Bool) {
        pendingContinuation = false
        stopBatchQuietTimer()
        if let burst = hypnogramAssembler.flush() {
            persistHypnogramBurst(burst)
        }

        let rebootFullPullPending = commitResumeCursor(drainCompleted: completed)
        logActivityEstimateSummary()
        advance(.historyCursorAdvanced(cursor: historyCursor, moreData: false))
        if rebootFullPullPending || resumeBacklog {
            guard chainedDrainPasses < Self.maxChainedDrainPasses else {
                log("Oura: drain pass cap (\(Self.maxChainedDrainPasses)) reached with work remaining - next periodic fetch / reconnect continues from the banked cursor")
                return
            }
            chainedDrainPasses += 1
            let why = rebootFullPullPending
                ? "ring reboot detected - starting the honest full re-pull"
                : "backlog remains after the deadline guard"
            log("Oura: \(why); next drain pass in 5 s (\(chainedDrainPasses)/\(Self.maxChainedDrainPasses))")
            let t = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.fetchHistoryIfIdle() }
            }
            chainedDrainTimer = t
        } else if completed {
            chainedDrainPasses = 0
            noteCompletedOffload()
        }
    }

    private func noteCompletedOffload() {
        guard feedsLive, drain.maxStoredRingTime > 0 else { return }
        let now = Date().timeIntervalSince1970

        log("Oura: offload complete - marking synced so the new history is scored now (not at the next periodic tick)")
        live.lastSyncedAt = now

        UserDefaults.standard.set(now, forKey: "lastSyncedAt")
    }

    private func restartBatchQuietTimer() {
        batchQuietTimer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: batchQuietInterval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.continueDrainAfterQuiet() }
        }
        batchQuietTimer = t
    }

    private func stopBatchQuietTimer() {
        batchQuietTimer?.invalidate()
        batchQuietTimer = nil
    }

    private func commitInterruptedDrainCursor() {
        guard let driver, driver.phase == .fetchingHistory, drain.maxStoredRingTime > 0,
              !drain.sawPreResumeData else { return }
        _ = commitResumeCursor(drainCompleted: false)
    }

    private func commitResumeCursor(drainCompleted: Bool) -> Bool {
        let how = drainCompleted ? "caught up (bytes_left 0)" : "stopped early"
        let resolves = drain.maxStoredRingTime > 0
            && (driver?.unixSeconds(forRingTimestamp: drain.maxStoredRingTime) != nil)
        let anchorConfirmsContinuity = drain.sawPreResumeData && syncAnchorsConfirmContinuity()
        let newCursor = drain.resumeCursorAtDrainEnd(currentCursor: historyCursor, resolvesUnderAnchor: resolves,
                                                      anchorConfirmsContinuity: anchorConfirmsContinuity)
        if drain.sawPreResumeData, !anchorConfirmsContinuity {
            log("Oura: history \(how) but the ring served data older than cursor \(resumeCursorAtFetchStart) - clock reset/seek ignored; next connect does a full pull")
            historyCursor = 0
            OuraHistoryCursorStore.save(0, deviceId: deviceId)
            return true
        }
        if drain.sawPreResumeData {
            log("Oura: history \(how) but the ring served data older than cursor \(resumeCursorAtFetchStart) - the ring's own SyncTime clock never paused across the gap, so this is a second BLE client's serve position, not a reboot (#2097); discarding the stale replay instead of a full re-pull")
        }
        if newCursor != historyCursor {
            historyCursor = newCursor
            OuraHistoryCursorStore.save(newCursor, deviceId: deviceId)
            log("Oura: history \(how) - resume cursor advanced to \(historyCursor) [\(describeCursor(historyCursor))]")
        } else if drain.maxStoredRingTime > historyCursor {
            log("Oura: history \(how) but resume candidate \(drain.maxStoredRingTime) does not resolve under the current anchor - keeping cursor \(historyCursor)")
        } else {
            log("Oura: history \(how) (resume cursor unchanged \(historyCursor) [\(describeCursor(historyCursor))])")
        }
        return false
    }

    private func syncAnchorsConfirmContinuity() -> Bool {
        guard let previous = previousSyncAnchor, let current = currentSyncAnchor else { return false }
        return OuraHistoryDrain.anchorsAreContinuous(previous: previous, current: current)
    }

    nonisolated static func closestSleepWindow049(
        in windows: [(ringTimestamp: UInt32, startOffMin: Int, endOffMin: Int)],
        toRingTimestamp rt: UInt32,
        within tolerance: UInt32
    ) -> (ringTimestamp: UInt32, startOffMin: Int, endOffMin: Int)? {
        var best: (ringTimestamp: UInt32, startOffMin: Int, endOffMin: Int)?
        var bestGap = UInt32.max
        for w in windows {
            let gap = w.ringTimestamp >= rt ? w.ringTimestamp - rt : rt - w.ringTimestamp
            if gap <= tolerance, gap < bestGap {
                bestGap = gap
                best = w
            }
        }
        return best
    }

    enum SleepWindowStashBoundary: Equatable, Sendable {

        case linkBoundary

        case teardown
    }

    nonisolated static func clearsSleepWindowStash(at boundary: SleepWindowStashBoundary) -> Bool {
        boundary == .teardown
    }

    private func persistHypnogramBurst(_ burst: OuraHypnogramBurst) {
        guard let driver, burst.totalCodes > 0 else { return }

        if OuraHistoryDrain.predatesResume(ringTime: burst.lastRingTimestamp, resumeCursorAtFetchStart: resumeCursorAtFetchStart) {
            log("Oura: hypnogram burst (\(burst.totalCodes) codes, written at rt \(burst.lastRingTimestamp)) predates the resume cursor \(resumeCursorAtFetchStart) - a re-serve from a second BLE client's position (#2097), already banked from its own drain; not persisted")
            return
        }

        guard let writeEnd = driver.unixSeconds(forRingTimestamp: burst.lastRingTimestamp) else {
            pendingUnanchoredBursts.append(burst)
            log("Oura: hypnogram burst (\(burst.totalCodes) codes) held - no anchor yet; reconstructs when the 0x42 lands")
            return
        }
        var end = writeEnd
        var sleepStart: Int?

        if let w = Self.closestSleepWindow049(in: recentSleepWindows049, toRingTimestamp: burst.lastRingTimestamp, within: 6_000),
           let eventUtc = driver.unixSeconds(forRingTimestamp: w.ringTimestamp) {
            let sleepEnd = eventUtc - w.endOffMin * 60

            if sleepEnd <= writeEnd, writeEnd - sleepEnd < 6 * 3600 {
                end = sleepEnd
                let fmt = Self.cursorDateFormatter
                log("Oura: hypnogram burst end refined by 0x49 - SleepNet write \(fmt.string(from: Date(timeIntervalSince1970: TimeInterval(writeEnd)))) → true sleep end \(fmt.string(from: Date(timeIntervalSince1970: TimeInterval(sleepEnd)))) (event-\(w.endOffMin) min)")
            }

            let onset = eventUtc - w.startOffMin * 60
            if onset < end, end - onset < 16 * 3600 { sleepStart = onset }
        }
        if burst.hasNonMonotonicRingTimes {

            log("Oura: hypnogram burst has NON-MONOTONIC envelope ring-times (\(burst.records.count) records) - sequence order taken from arrival order")
        }

        let laid = burst.codesWithTimes(endUnixSeconds: end, sleepStartUnixSeconds: sleepStart)

        guard !laid.isEmpty else {
            log("Oura: hypnogram burst entirely unwritten (0xFF) - \(burst.totalCodes) code(s), no stageable sleep; skipped")
            noteStoredHistoryRingTime(burst.lastRingTimestamp)
            return
        }
        if laid.count < burst.totalCodes {

            log("Oura: hypnogram trimmed \(burst.totalCodes - laid.count) code(s) - unwritten (0xFF) and/or pre-onset")
        }
        for code in laid {
            enqueue([.sleepPhase(code.phase)], ts: code.ts)
        }
        noteStoredHistoryRingTime(burst.lastRingTimestamp)
        var mins = [0.0, 0.0, 0.0, 0.0]
        for code in laid { mins[code.phase.stage.rawValue] += 0.5 }
        let fmt = Self.cursorDateFormatter
        let startStr = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(laid.first!.ts)))
        let endStr = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(end)))
        log(String(format: "Oura: hypnogram reconstructed [%@ → %@, anchored] codes=%d deep/light/rem/awake=%.0f/%.0f/%.0f/%.0f min",
                   startStr, endStr, burst.totalCodes, mins[0], mins[1], mins[2], mins[3]))

        if let mapped = OuraSleepSessionMapping.session(fromCodes: laid.map { (ts: $0.ts, stage: $0.phase.stage) }) {

            let session: CachedSleepSession = {
                guard onsetKeying(), let onset = sleepStart,
                      let keyed = SleepSessionDedup.safeKeyedStart(onset: onset, mapped: mapped) else { return mapped }
                return mapped.withStartTs(keyed)
            }()
            let start = session.startTs

            if let prior = recentPersistedSessionWindows.first(where: { start < $0.end && end > $0.start }) {
                let nested = start >= prior.start && end <= prior.end
                let anchor = sleepStart != nil ? "0x49 onset=\(sleepStart!)" : "no 0x49 onset (start derived from burst end)"
                log("Oura: duplicate-gen(#1284) new session [\(start) → \(end)] \(nested ? "NESTED IN" : "OVERLAPS") already-banked [\(prior.start) → \(prior.end)] this connection - \(anchor); PK=(deviceId,startTs) mints a 2nd row")
            }
            recentPersistedSessionWindows.append((start: start, end: end))
            if recentPersistedSessionWindows.count > Self.recentPersistedSessionsCap {
                recentPersistedSessionWindows.removeFirst(recentPersistedSessionWindows.count - Self.recentPersistedSessionsCap)
            }
            persistSleepSession(session)
            let effStr = session.efficiency.map { String(format: "%.0f%%", $0 * 100) } ?? "n/a"

            let persistedStart = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(session.startTs)))
            let persistedEnd = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(session.endTs)))
            let anchorTag = sleepStart != nil ? "0x49-onset" : "no-0x49-onset"
            log("Oura: sleep session persisted [\(persistedStart) → \(persistedEnd)] eff=\(effStr) [\(anchorTag)] → \(deviceId) (ring-provided night; wins merge over computed)")
        }
    }

    private func drainPendingHypnogramBursts() {
        guard !pendingUnanchoredBursts.isEmpty else { return }
        let held = pendingUnanchoredBursts
        pendingUnanchoredBursts.removeAll()
        for burst in held {
            persistHypnogramBurst(burst)
        }
    }

    private func dropUnanchoredHypnogramBursts() {
        guard !pendingUnanchoredBursts.isEmpty else { return }
        let codes = pendingUnanchoredBursts.reduce(0) { $0 + $1.totalCodes }
        log("Oura: dropping \(pendingUnanchoredBursts.count) unanchored hypnogram burst(s) (\(codes) codes) - no anchor this session; cursor did not advance, so they re-arrive next drain")
        pendingUnanchoredBursts.removeAll()
    }

    private func noteStoredHistoryRingTime(_ rt: UInt32) {

        drain.noteStoredRingTime(rt, resumeCursorAtFetchStart: resumeCursorAtFetchStart)
    }

    private func logActivityEstimateSummary() {

        if greenIbiAmpCount > 0 {
            log("Oura: 0x71 green_ibi_amp capture - \(greenIbiAmpCount) record(s) this session, payload lengths \(greenIbiAmpLengths.sorted()) (fixture material, #287)")
        }

        if !phaseCadenceObs.isEmpty {
            let sorted = phaseCadenceObs.sorted()
            log(String(format: "Oura: sleep-phase cadence self-check - median %.1fs/code over %d gaps",
                       sorted[sorted.count / 2], phaseCadenceObs.count))
        }
        guard !activityMETByDay.isEmpty else { return }
        if !activityCadenceObs.isEmpty {
            let sorted = activityCadenceObs.sorted()
            let median = sorted[sorted.count / 2]
            log(String(format: "Oura: activity cadence self-check - median %.1fs/sample over %d gaps (assumed %.0fs)",
                       median, activityCadenceObs.count, activityEpochSeconds))
        }
        for day in activityMETByDay.keys.sorted() {
            let est = OuraActivityEstimator.estimate(metSamples: activityMETByDay[day] ?? [],
                                                     epochSeconds: activityEpochSeconds)
            log(String(format: "Oura: activity estimate day=%@ samples=%d meanMET=%.2f maxMET=%.1f metMin=%.1f activeMin=%.1f [assumed %.0fs/sample, Tier-B est]",
                       day, est.sampleCount, est.meanMET, est.maxMET, est.metMinutes, est.activeMinutes, activityEpochSeconds))
        }
    }

    private var buffer: [(events: [OuraEvent], ts: Int)] = []
    private var lastFlush: Date = .init()
    private let flushCount = 30
    private let flushInterval: TimeInterval = 30

    private var authWatchdogTimer: Timer?

    private var authNonceRequestedAt: Date?

    private var authEscalations = 0

    private var authToggleInFlight = false

    private var silentSessionsInARow = 0

    private var reengageTimer: Timer?
    private let reengageInterval: TimeInterval = 15

    private var screenOffAt: Date?

    private let liveHRSuspendDelay: TimeInterval = 300

    private var liveHRSuspended: Bool {
        Self.shouldSuspendLiveHR(screenOffAt: screenOffAt, now: Date(), delay: liveHRSuspendDelay,
                                 allDay: allDayPolicyNow())
    }

    private func allDayPolicyNow(_ now: Date = Date()) -> AllDayLiveHR {
        guard allDayLiveHR() else { return .off }
        return .on(band: nightBand(), nowSecOfDay: Self.localSecOfDay(now))
    }

    nonisolated static func localSecOfDay(_ now: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        return (c.hour ?? 0) * 3_600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
    }

    enum AllDayLiveHR: Equatable {

        case off

        case on(band: NightStandDown.Band?, nowSecOfDay: Int)
    }

    nonisolated static func shouldSuspendLiveHR(screenOffAt: Date?, now: Date, delay: TimeInterval,
                                                allDay: AllDayLiveHR = .off) -> Bool {
        guard let off = screenOffAt, now.timeIntervalSince(off) >= delay else { return false }
        switch allDay {
        case .off: return true
        case .on(let band, let secOfDay):
            guard let band else { return true }
            return NightStandDown.contains(band, secOfDay: secOfDay)
        }
    }

    nonisolated static func seedScreenOffAt(screenIsDark: Bool, now: Date, delay: TimeInterval) -> Date? {
        guard screenIsDark else { return nil }
        return now.addingTimeInterval(-delay)
    }

    private var loggedLiveHRSuspend = false

    private var loggedUnexpectedLiveHRWhileSuspended = false

    private var screenStateObservers: [NSObjectProtocol] = []

    public init(live: LiveState,
                deviceId: String,
                ringGen: OuraRingGen,
                authKey: @escaping () -> Data?,
                persist: @escaping (Streams) -> Void = { _ in },
                persistSleepSession: @escaping (CachedSleepSession) -> Void = { _ in },
                allDayLiveHR: @escaping () -> Bool = { false },
                nightBand: @escaping () -> NightStandDown.Band? = { nil },
                log: @escaping (String) -> Void = { _ in },
                onBattery: @escaping (Int) -> Void = { _ in },
                onModel: @escaping (String) -> Void = { _ in },
                onSerial: @escaping (String) -> Void = { _ in },
                onsetKeying: @escaping () -> Bool = { false },
                notifyMaskFull: @escaping () -> Bool = { false },
                feedsLive: Bool = true,
                adoptIntent: Bool = false) {
        self.live = live
        self.deviceId = deviceId
        self.ringGen = ringGen
        self.authKey = authKey
        self.persist = persist
        self.persistSleepSession = persistSleepSession
        self.allDayLiveHR = allDayLiveHR
        self.nightBand = nightBand
        self.log = log
        self.onBattery = onBattery
        self.onModel = onModel
        self.onSerial = onSerial
        self.onsetKeying = onsetKeying
        self.notifyMaskFull = notifyMaskFull
        self.feedsLive = feedsLive
        self.adoptIntent = adoptIntent

        self.activityDump = feedsLive && !deviceId.isEmpty ? OuraActivityDump(deviceId: deviceId, log: log) : nil

        self.motionDump = feedsLive && !deviceId.isEmpty ? OuraMotionDump(deviceId: deviceId, log: log) : nil

        self.rawDump = feedsLive && !deviceId.isEmpty ? OuraRawDump(deviceId: deviceId, log: log) : nil

        self.realStepsDump = feedsLive && !deviceId.isEmpty ? OuraRealStepsDump(deviceId: deviceId, log: log) : nil
        super.init()

        if feedsLive && !deviceId.isEmpty {
            self.central = CBCentralManager(delegate: self, queue: nil,
                                            options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreID])
        } else {
            self.central = CBCentralManager(delegate: self, queue: nil)
        }
        installScreenStateObservers()
        seedScreenOffFromLaunchState()
    }

    deinit {
        for token in screenStateObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func installScreenStateObservers() {
        guard feedsLive else { return }
        let center = NotificationCenter.default
        let dark = UIApplication.didEnterBackgroundNotification
        let light = UIApplication.didBecomeActiveNotification
        #if os(iOS) || os(macOS)
        screenStateObservers.append(center.addObserver(forName: dark, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleScreenWentDark() }
        })
        screenStateObservers.append(center.addObserver(forName: light, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleScreenCameBack() }
        })
        #endif
    }

    private func seedScreenOffFromLaunchState() {
        guard feedsLive else { return }
        screenOffAt = Self.seedScreenOffAt(screenIsDark: Self.screenIsDarkNow(),
                                           now: Date(), delay: liveHRSuspendDelay)
    }

    private static func screenIsDarkNow() -> Bool {
        return UIApplication.shared.applicationState == .background
    }

    private func handleScreenWentDark() {
        guard screenOffAt == nil else { return }
        screenOffAt = Date()
    }

    private func handleScreenCameBack() {
        let wasSuspended = loggedLiveHRSuspend
        screenOffAt = nil
        loggedLiveHRSuspend = false
        loggedUnexpectedLiveHRWhileSuspended = false
        guard wasSuspended else { return }
        log("Oura: live-HR re-engage RESUMED - screen on")
        guard reachedStreaming, driver != nil else { return }

        lastLivePulseAt = Date()
        startReengageTimer()
        reengageLiveHR()
    }

    public func scan() {
        discovered.removeAll()
        seenPeripherals.removeAll()
        scanning = true
        needsPairing = nil
        log("Oura: scanning for an Oura ring (service \(OuraGatt.serviceUUID))")
        guard central.state == .poweredOn else {
            log("Oura: Bluetooth not powered on (state=\(central.state.rawValue)) - scan deferred until ready")
            return
        }
        central.scanForPeripherals(withServices: [Self.service],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    public func stopScan() {
        scanning = false
        if central.state == .poweredOn { central.stopScan() }
    }

    public func connect(_ id: UUID) {
        stopScan()
        needsPairing = nil

        reconnectID = id
        intentionalDisconnect = false
        standingConnectAt = nil
        linkPhase = .connecting

        guard central.state == .poweredOn else {
            pendingConnectID = id
            log("Oura: connect to \(id) deferred - Bluetooth not powered on (state=\(central.state.rawValue))")
            return
        }
        let p = seenPeripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let p else {

            pendingConnectID = id
            log("Oura: ring \(id) not cached yet - scanning to find it")
            scan()
            return
        }
        seenPeripherals[id] = p
        peripheral = p
        p.delegate = self
        log("Oura: connecting to \(id)")
        central.connect(p, options: nil)
    }

    public func reconnect() {
        needsPairing = nil
        intentionalDisconnect = false
        failedReconnectAttempts = 0
        if let p = peripheral, p.state == .connected {
            log("Oura: reconnect requested - dropping the current link and connecting again")
            pendingUserReconnectID = reconnectID ?? p.identifier
            central.cancelPeripheralConnection(p)
            return
        }
        guard let id = reconnectID ?? peripheral?.identifier else {
            log("Oura: reconnect requested - no known ring, scanning")
            scan()
            return
        }
        if let p = peripheral, p.state == .connecting {
            central.cancelPeripheralConnection(p)
        }
        log("Oura: reconnect requested")
        connect(id)
    }

    public func stop() {

        intentionalDisconnect = true
        reconnectID = nil
        pendingUserReconnectID = nil
        failedReconnectAttempts = 0
        standingConnectAt = nil
        linkPhase = .disconnected
        stopScan()
        pendingConnectID = nil
        stopReengageTimer()
        stopHistoryFetchTimer()

        disableLiveHR()
        clearAuthWatchdog()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil

        if let burst = hypnogramAssembler.flush() {
            persistHypnogramBurst(burst)
        }
        drainPendingAnchorEvents()
        dropUnanchoredHypnogramBursts()
        commitInterruptedDrainCursor()
        driver?.stop()
        driver = nil
        reassembler.reset()
        wearTracker.reset(); loggedWearState = nil; lastLivePulseAt = nil
        loggedFirstHR = false
        droppedFirstLiveHR = false
        loggedFirstTemp = false
        loggedFirstSpo2.removeAll()
        loggedAnchor = false
        pendingSyncTime = nil
        loggedTierBKinds.removeAll()
        loggedFeatureStatuses.removeAll()
        manuallyDisabledFeatures.removeAll()
        featureStatuses.removeAll()
        loggedProductInfo.removeAll()
        greenIbiAmpCount = 0
        greenIbiAmpLengths.removeAll()
        if Self.clearsSleepWindowStash(at: .teardown) { recentSleepWindows049.removeAll() }
        recentPersistedSessionWindows.removeAll()
        activityMETByDay.removeAll()
        activityCadenceObs.removeAll()
        lastActivityUtc = nil
        lastActivitySampleCount = 0
        phaseCadenceObs.removeAll()
        lastPhaseUtc = nil
        lastPhaseCodeCount = 0
        drain.reset()
        resumeCursorAtFetchStart = 0
        drainStartedAt = nil
        lastRequestCursor = 0
        pendingContinuation = false
        stopBatchQuietTimer()
        chainedDrainPasses = 0
        chainedDrainTimer?.invalidate()
        chainedDrainTimer = nil
        reachedStreaming = false
        liveHRArmedThisSession = false
        pendingInstallKey = nil
        adoptPhase = .idle
        batteryPct = nil
        needsPairing = nil
        flush()
        if feedsLive { live.connected = false; live.streamingLiveHR = false }
    }

    private func write(_ commands: [OuraCommand]) {
        guard let peripheral, let writeCharacteristic else { return }
        let mtuPayload = ringGen.maxWritePayload
        for cmd in commands {
            guard cmd.bytes.count <= mtuPayload else {
                log("Oura: skipping \(cmd.label) - \(cmd.bytes.count)B exceeds the \(mtuPayload)B write window")
                continue
            }
            log("Oura: -> \(cmd.label)")
            peripheral.writeValue(Data(cmd.bytes), for: writeCharacteristic, type: .withoutResponse)
        }
    }

    private func observeUserInfoRecords(in bytes: [UInt8]) {
        for rec in scanOuraUserInfoRecords(tlvBytes: bytes) {
            let changed = lastUserInfoRecord.map { $0.raw != rec.raw } ?? false
            let sinceWrite = lastUserInfoWrite.map {
                " | FIRST 0x5c since our \($0.field.label)=\($0.valueHex) write \(Int(Date().timeIntervalSince($0.at)))s ago"
            } ?? ""
            log("Oura: 0x5c user_information raw=\(rec.rawHex) rt=\(rec.ringTimestamp)"
                + (rec.isFirmwareDefault ? " (FIRMWARE DEFAULTS)" : " (NOT the firmware defaults)")
                + (changed ? " CHANGED from \(lastUserInfoRecord?.rawHex ?? "?")" : "")
                + " | inferred [open_oura-evt]: age=\(rec.ageYears) weight=\(rec.weightKg)kg"
                + " sex=\(rec.sexCode) height=\(rec.heightCm)cm" + sinceWrite)
            lastUserInfoRecord = rec

            if !sinceWrite.isEmpty { lastUserInfoWrite = nil }
        }
    }

    @discardableResult
    func writeUserInfo(field: OuraUserInfoField, value: [UInt8]) -> Bool {
        guard peripheral != nil, writeCharacteristic != nil else {
            log("Oura: 0x20 user-info write SKIPPED - no connected ring / write characteristic")
            return false
        }
        guard let cmd = try? OuraUserInfoWrite.command(field, value: value) else {
            log("Oura: 0x20 user-info write REFUSED - \(value.count)B value, field \(field.label) wants \(field.valueByteCount)B")
            return false
        }
        let valueHex = value.map { String(format: "%02x", $0) }.joined()
        let frameHex = cmd.bytes.map { String(format: "%02x", $0) }.joined()
        log("Oura: 0x20 user-info WRITE field=\(field.label) value=\(valueHex) frame=\(frameHex)"
            + " - EXPERIMENT; last 0x5c seen this connection: \(lastUserInfoRecord?.rawHex ?? "none")")
        lastUserInfoWrite = (field: field, valueHex: valueHex, at: Date())
        write([cmd])
        return true
    }

    @discardableResult
    func writeFeatureMode(feature: UInt8, mode: UInt8) -> Bool {
        guard peripheral != nil, writeCharacteristic != nil else {
            log("Oura: feature-mode write SKIPPED - no connected ring / write characteristic")
            return false
        }
        let cmd = OuraCommands.setFeatureMode(feature, mode: mode)
        let frameHex = cmd.bytes.map { String(format: "%02x", $0) }.joined()
        log("Oura: feature-mode WRITE feature=0x\(String(feature, radix: 16)) mode=\(mode) frame=\(frameHex)"
            + " - EXPERIMENT, unvalidated on NOOP hardware (OURA_PROTOCOL.md s7.5)")
        loggedFeatureStatuses.remove(Int(feature))
        if mode == 0x00 {
            manuallyDisabledFeatures.insert(Int(feature))
        } else {
            manuallyDisabledFeatures.remove(Int(feature))
        }
        write([cmd, OuraCommands.featureReadStatus(feature)])
        return true
    }

    private func advance(_ transition: OuraTransition) {
        guard let driver else { return }
        let commands = driver.nextStep(after: transition)
        write(commands)

        if transition == .ready, driver.phase == .authenticating { armAuthWatchdog() }

        switch driver.phase {
        case .needsKeyInstall:

            if adoptIntent {
                provisionKeyInstall()
            } else {
                announceNeedsPairing(reason: .factoryResetOrNoKey)
            }
        case .authFailed(let status):
            announceNeedsPairing(reason: .authFailed(status))
        case .streaming:
            if !reachedStreaming {
                reachedStreaming = true
                linkPhase = .authenticated
                adoptPhase = .streaming
                pendingInstallKey = nil

                if driver.liveHRWanted { liveHRArmedThisSession = true }
                if !liveHRSuspended {
                    if feedsLive { live.streamingLiveHR = true }
                    log("Oura: live-HR enabled - streaming HR / IBI")
                }
                startReengageTimer()
                startHistoryFetchTimer()

                write([OuraCommands.syncTime(unixSeconds: Int(Date().timeIntervalSince1970))])
                fetchHistoryIfIdle()
                write([OuraCommands.getBattery()])

                write([OuraCommands.spo2ReadStatus(), OuraCommands.realStepsReadStatus()])

                write([OuraCommands.getProductSerial(), OuraCommands.getProductHardware()])
            }
        default:
            break
        }
    }

    private func provisionKeyInstall() {
        guard adoptIntent else { return }
        guard pendingInstallKey == nil else { return }
        guard let driver else { return }
        guard let key = Self.randomInstallKey() else {
            announceNeedsPairing(reason: .installFailed("could not generate a key"))
            return
        }
        guard let cmd = driver.beginKeyInstall(key: [UInt8](key)) else {

            announceNeedsPairing(reason: .installFailed("the install command could not be prepared"))
            return
        }
        pendingInstallKey = key
        adoptPhase = .installingKey
        log("Oura: installing NOOP's key on the reset ring")
        write([cmd])
    }

    private func handleKeyInstallAck(status: UInt8) {
        guard let driver, let key = pendingInstallKey else { return }
        guard status == 0x00 else {
            announceNeedsPairing(reason: .installFailed("the ring did not accept the key (status \(status))"))
            return
        }

        guard OuraKeyStore.save(key, deviceId: deviceId) else {
            announceNeedsPairing(reason: .installFailed("the installed key could not be stored"))
            return
        }
        log("Oura: key installed and stored - re-running auth with the new key")
        pendingInstallKey = nil

        write(driver.keyInstallAcknowledged())
        if driver.phase == .authenticating { armAuthWatchdog() }
    }

    private static func randomInstallKey() -> Data? {
        var bytes = [UInt8](repeating: 0, count: OuraKeyStore.keyLength)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        return Data(bytes)
    }

    private func enqueue(_ events: [OuraEvent], ts: Int) {
        guard !events.isEmpty else { return }
        buffer.append((events: events, ts: ts))
        if buffer.count >= flushCount || Date().timeIntervalSince(lastFlush) >= flushInterval {
            flush()
        }
    }

    private func flush() {
        guard feedsLive, !buffer.isEmpty else { lastFlush = Date(); return }
        for entry in buffer {

            persist(OuraStreamMapping.streams(from: entry.events, at: entry.ts))
        }
        buffer.removeAll()
        lastFlush = Date()
    }

    private func drainPendingAnchorEvents() {
        guard !pendingAnchorEvents.isEmpty, let driver else { return }
        let now = Int(Date().timeIntervalSince1970)
        var stamped: [(event: OuraEvent, ts: Int)] = []
        for pending in pendingAnchorEvents {
            if let ts = driver.unixSeconds(forRingTimestamp: pending.ringTimestamp) {
                stamped.append((event: pending.event, ts: ts))

                if case .ibi = pending.event {} else {
                    noteStoredHistoryRingTime(pending.ringTimestamp)
                }
            } else {
                stamped.append((event: pending.event, ts: now))
            }
        }

        for batch in OuraStreamMapping.batched(stamped) {
            enqueue(batch.events, ts: batch.ts)
        }
        pendingAnchorEvents.removeAll()
    }

    private func ingestHistory(_ events: [OuraEvent]) {
        guard !events.isEmpty else { return }
        for e in events {
            if let rt = e.envelopeRingTimestamp {
                drain.noteSeenRingTime(rt)
            }
        }

        retryPendingSyncTimeAnchor()
        if pendingContinuation { restartBatchQuietTimer() }
        ingest(events)
    }

    private func ingest(_ events: [OuraEvent]) {
        guard !events.isEmpty, let driver else { return }
        let now = Int(Date().timeIntervalSince1970)

        let phases = events.compactMap { e -> OuraSleepPhase? in
            if case .sleepPhase(let v) = e { return v } else { return nil }
        }
        if let firstPhase = phases.first {
            let utc = driver.unixSeconds(forRingTimestamp: firstPhase.ringTimestamp)
            let when = utc.map { Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval($0))) } ?? "no anchor yet"
            var counts = [0, 0, 0, 0]
            for p in phases { counts[p.stage.rawValue] += 1 }
            log("Oura: sleep-phase record [\(when)] codes=\(phases.count) deep/light/rem/awake=\(counts[0])/\(counts[1])/\(counts[2])/\(counts[3])")
            if let utc {
                if let prev = lastPhaseUtc, lastPhaseCodeCount > 0, utc > prev {
                    let perCode = Double(utc - prev) / Double(lastPhaseCodeCount)

                    if perCode >= 5, perCode <= 3600 { phaseCadenceObs.append(perCode) }
                }
                lastPhaseUtc = utc
                lastPhaseCodeCount = phases.count
            }

            if let closed = hypnogramAssembler.feed(ringTimestamp: firstPhase.ringTimestamp, phases: phases) {
                persistHypnogramBurst(closed)
            }
        }

        let hasLiveHR = events.contains { if case .hr = $0 { return true } else { return false } }
        if !hasLiveHR {
            let bankedIbis: [OuraIBI] = events.compactMap { if case .ibi(let v) = $0 { return v } else { return nil } }
            for hr in OuraIbiHr.perRecordMedianHR(bankedIbis) {
                if let ts = driver.unixSeconds(forRingTimestamp: hr.ringTimestamp) {
                    enqueue([.hr(hr)], ts: ts)
                }
            }
        }

        let anchoredBeats: [(event: OuraEvent, ts: Int)] = events.compactMap { e in
            guard case .ibi(let ibi) = e,
                  let ts = driver.unixSeconds(forRingTimestamp: ibi.ringTimestamp) else { return nil }
            return (event: e, ts: ts)
        }
        for batch in OuraStreamMapping.batched(anchoredBeats) {
            enqueue(batch.events, ts: batch.ts)
        }
        for e in events {
            switch e {
            case .hr(let hr):
                guard hr.bpm >= 30, hr.bpm <= 220 else { continue }

                if liveHRSuspended {
                    if !loggedUnexpectedLiveHRWhileSuspended {
                        loggedUnexpectedLiveHRWhileSuspended = true
                        log("Oura: live-HR push arrived while SUSPENDED (\(hr.bpm) bpm) - dhr_disable did not "
                            + "stop the stream, self-healing now")
                    }
                    liveHRArmedThisSession = true
                    startReengageTimer()
                }

                if !droppedFirstLiveHR {
                    droppedFirstLiveHR = true
                    log("Oura: dropping first live HR \(hr.bpm) bpm (settling sample)")
                    continue
                }
                if !loggedFirstHR {
                    loggedFirstHR = true
                    log("Oura: receiving live data - first HR \(hr.bpm) bpm")
                }
                if feedsLive {
                    live.heartRate = hr.bpm
                    live.connected = true

                    lastLivePulseAt = Date()
                    wearTracker.notePulse()
                    publishWearState()
                }
                enqueue([e], ts: now)

            case .ibi(let ibi):
                if feedsLive { live.setRRIntervals([ibi.ibiMs]) }

                if driver.unixSeconds(forRingTimestamp: ibi.ringTimestamp) == nil {
                    pendingAnchorEvents.append((e, ibi.ringTimestamp))
                }

            case .battery(let bat):
                batteryPct = bat.percent

                if feedsLive { live.ouraBatteryPct = bat.percent }
                onBattery(bat.percent)
                log("Oura: battery \(bat.percent)%")
                enqueue([e], ts: now)

            case .temp(let t):
                guard t.celsius >= 20, t.celsius <= 45 else { continue }
                if !loggedFirstTemp {
                    loggedFirstTemp = true
                    log("Oura: first skin temp decoded (last night) - \(String(format: "%.2f", t.celsius))C")
                }
                if let ts = driver.unixSeconds(forRingTimestamp: t.ringTimestamp) {
                    enqueue([e], ts: ts)
                    noteStoredHistoryRingTime(t.ringTimestamp)
                } else {
                    pendingAnchorEvents.append((e, t.ringTimestamp))
                }

            case .spo2(let s):
                if loggedFirstSpo2.insert(s.channel).inserted {
                    log("Oura: " + OuraSpO2Channel.firstDecodedLogLine(value: s.value, unit: s.unit))
                }
                if let ts = driver.unixSeconds(forRingTimestamp: s.ringTimestamp) {
                    enqueue([e], ts: ts)
                    noteStoredHistoryRingTime(s.ringTimestamp)
                } else {
                    pendingAnchorEvents.append((e, s.ringTimestamp))
                }

            case .hrv(let v):
                if let ts = driver.unixSeconds(forRingTimestamp: v.ringTimestamp) {
                    enqueue([e], ts: ts)
                    noteStoredHistoryRingTime(v.ringTimestamp)
                } else {
                    pendingAnchorEvents.append((e, v.ringTimestamp))
                }

            case .sleepPhase:

                break

            case .timeSync(let ts):

                if OuraDriver.isPlausibleAnchorEpoch(ts.epochMs) {
                    if !loggedAnchor {
                        loggedAnchor = true
                        log("Oura: UTC time anchor acquired - history-fetched samples now get their real time")
                    }
                } else {
                    log("Oura: 0x42 time-sync REJECTED - implausible epoch \(ts.epochMs)s (outside the 2020–2035 anchor window); history samples stay unanchored (#91)")
                }

                drainPendingAnchorEvents()
                drainPendingHypnogramBursts()

            case .rtcBeacon(let r):

                if !OuraDriver.isPlausibleAnchorEpoch(Int64(r.unixSeconds)) {
                    log("Oura: 0x85 RTC beacon REJECTED - implausible epoch \(r.unixSeconds)s (outside the 2020–2035 anchor window) (#91)")
                }

            case .tierB(let summary):

                if summary.kind == "green_ibi_amp" {
                    greenIbiAmpCount += 1
                    greenIbiAmpLengths.insert(summary.rawPayload.count)
                    if greenIbiAmpCount <= Self.greenIbiAmpLogCap {
                        let utc = driver.unixSeconds(forRingTimestamp: summary.ringTimestamp)
                        let when = utc.map { Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval($0))) } ?? "no anchor yet"
                        let hex = summary.rawPayload.map { String(format: "%02x", $0) }.joined(separator: " ")
                        var line = "Oura: 0x71 green_ibi_amp #\(greenIbiAmpCount) [\(when)] rt=\(summary.ringTimestamp) len=\(summary.rawPayload.count) raw: \(hex)"

                        if let cand = OuraDecoders.decodeGreenIBIAmpCandidate(payload: summary.rawPayload,
                                                                              ringTimestamp: summary.ringTimestamp) {
                            let ibis = cand.samples.dropFirst().map { String($0.ibiMs) }.joined(separator: ",")
                            let amps = cand.samples.map { String($0.amplitude ?? 0) }.joined(separator: ",")
                            line += " | candidate [ringverse]: shift=\(cand.shift) ibis_ms=[\(ibis)] amps=[\(amps)]"
                        } else {
                            line += " | candidate [ringverse]: GATE FAILED (len != 14 or reserved bit set)"
                        }
                        log(line)
                        if greenIbiAmpCount == Self.greenIbiAmpLogCap {
                            log("Oura: 0x71 log cap (\(Self.greenIbiAmpLogCap)) reached - further records counted, summarized at drain end")
                        }
                    }
                    break
                }

                if summary.tag == 0x49, summary.rawPayload.count >= 4 {
                    let startOff = Int(summary.rawPayload[0]) | (Int(summary.rawPayload[1]) << 8)
                    let endOff = Int(summary.rawPayload[2]) | (Int(summary.rawPayload[3]) << 8)

                    recentSleepWindows049.append((summary.ringTimestamp, startOff, endOff))
                    if recentSleepWindows049.count > Self.recentSleepWindows049Cap {
                        recentSleepWindows049.removeFirst(recentSleepWindows049.count - Self.recentSleepWindows049Cap)
                    }
                    if let utc = driver.unixSeconds(forRingTimestamp: summary.ringTimestamp) {
                        let startStr = Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(utc - startOff * 60)))
                        let endStr = Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(utc - endOff * 60)))
                        log("Oura: 0x49 sleep window candidate [ringverse] \(startStr) -> \(endStr) (event-\(startOff)/-\(endOff) min)")
                    } else {
                        log("Oura: 0x49 sleep window candidate [ringverse] offsets start-\(startOff)min end-\(endOff)min [no anchor yet]")
                    }
                }

                if !loggedTierBKinds.contains(summary.kind) {
                    loggedTierBKinds.insert(summary.kind)
                    let hex = summary.rawPayload.map { String(format: "%02x", $0) }.joined(separator: " ")
                    log("Oura: Tier-B \(summary.kind) seen (tag 0x\(String(summary.tag, radix: 16))) - raw: \(hex)")
                }

            case .activityInfo(let info):

                let utc = driver.unixSeconds(forRingTimestamp: info.ringTimestamp)
                let when = utc.map { Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval($0))) } ?? "no anchor yet"
                log("Oura: activity (Tier-B) [\(when)] state=\(info.state) met=\(info.met)")

                if let utc = utc {
                    activityDump?.record(ringTs: info.ringTimestamp, utc: utc, state: info.state,
                                         secPerSample: Int(activityEpochSeconds), met: info.met)
                }

                if let utc = utc {
                    let dayKey = Self.activityDayFormatter.string(from: Date(timeIntervalSince1970: Double(utc)))
                    activityMETByDay[dayKey, default: []].append(contentsOf: info.met)
                    if let prev = lastActivityUtc, lastActivitySampleCount > 0 {
                        let perSample = Double(utc - prev) / Double(lastActivitySampleCount)

                        if perSample >= 5, perSample <= 600 { activityCadenceObs.append(perSample) }
                    }
                    lastActivityUtc = utc
                    lastActivitySampleCount = info.met.count
                }

            case .realStepsFields(let steps):

                if !loggedTierBKinds.contains("real_steps_fields") {
                    loggedTierBKinds.insert("real_steps_fields")
                    log("Oura: Tier-B real_steps_fields seen (tag 0x\(String(steps.tag, radix: 16))) - first fields: \(steps.fields)")
                }
                if let utc = driver.unixSeconds(forRingTimestamp: steps.ringTimestamp) {
                    realStepsDump?.record(tag: steps.tag, ringTs: steps.ringTimestamp, utc: utc, fields: steps.fields)
                }

            case .sleepPeriodInfo(let info):

                let periodWhen = driver.unixSeconds(forRingTimestamp: info.ringTimestamp)
                    .map { Self.cursorDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval($0))) }
                    ?? "no anchor yet"
                log("Oura: sleep_period (Tier-B) [\(periodWhen)] hr=\(info.averageHrBpm) "
                    + "trend=\(info.hrTrend) breath=\(info.breathsPerMin) "
                    + "breathV=\(info.breathVariability) motion=\(info.motionCount) state=\(info.sleepState)")
                if let ts = driver.unixSeconds(forRingTimestamp: info.ringTimestamp) {
                    enqueue([e], ts: ts)
                    noteStoredHistoryRingTime(info.ringTimestamp)
                } else {
                    pendingAnchorEvents.append((e, info.ringTimestamp))
                }

            case .state(let s):

                if feedsLive {
                    wearTracker.note(state: s)
                    publishWearState()
                }

            case .motionEvent(let m):

                if let ts = driver.unixSeconds(forRingTimestamp: m.ringTimestamp) {
                    motionDump?.record(ringTs: m.ringTimestamp, utc: ts, orientation: m.orientation,
                                       motionSeconds: m.motionSeconds, x: m.avgX, y: m.avgY, z: m.avgZ,
                                       lowIntensity: m.lowIntensity, highIntensity: m.highIntensity)
                    enqueue([e], ts: ts)
                    noteStoredHistoryRingTime(m.ringTimestamp)
                } else {
                    pendingAnchorEvents.append((e, m.ringTimestamp))
                }

            default:
                break
            }
        }
    }

    private func publishWearState() {
        let s = wearTracker.current
        if feedsLive { live.ouraWearState = s }
        if s != loggedWearState {
            loggedWearState = s
            switch s {
            case .worn:     log("Oura: ring WORN - live HR streaming")
            case .charging: log("Oura: ring NOT WORN - on charger (HR/IBI paused until removed)")
            case .off:      log("Oura: ring NOT WORN - no live HR (removed / off charger)")
            case .unknown:  break
            }
        }
    }

    private func logFeatureStatus(_ st: OuraFeatureStatus) {
        featureStatuses[st.feature] = st
        guard loggedFeatureStatuses.insert(st.feature).inserted else { return }
        let name: String
        switch UInt8(truncatingIfNeeded: st.feature) {
        case OuraCommands.featureSpO2:      name = "SpO2 (0x04)"
        case OuraCommands.featureRealSteps: name = "real_steps (0x0b)"
        case OuraCommands.featureDaytimeHR: name = "daytime-HR (0x02)"
        case OuraCommands.featureExerciseHR: name = "exercise-HR (0x03)"
        case OuraCommands.featureCvaPpg:     name = "cva-ppg (0x0d)"
        default:                            name = "0x\(String(st.feature, radix: 16))"
        }

        let off = st.mode == 0 && st.status == 0 && st.state == 0
        let gate: String
        if off && manuallyDisabledFeatures.contains(st.feature) {
            gate = " - OFF (matches the manual disable just sent this connection; not evidence of a cloud gate either way)"
        } else if off {
            gate = " - INACTIVE (server-gated off; the cloud never enabled it, not emitted offline)"
        } else {
            gate = ""
        }

        log("Oura: feature status \(name) mode=\(st.mode) (\(Self.featureModeName(st.mode))) status=\(st.status) state=\(st.state) subscription=\(st.subscription) (\(Self.subscriptionName(st.subscription)))\(gate)")
    }

    private static func featureModeName(_ m: Int) -> String {
        switch m {
        case 0: return "off"; case 1: return "automatic"; case 2: return "requested"; case 3: return "connected_live"
        default: return "?"
        }
    }

    private static func subscriptionName(_ s: Int) -> String {
        switch s {
        case 0: return "off"; case 1: return "state"; case 2: return "latest"; case 4: return "feature_data"
        default: return "?"
        }
    }

    private static let authToggleGap: TimeInterval = 2.5

    private func armAuthWatchdog() {
        authWatchdogTimer?.invalidate()
        authNonceRequestedAt = Date()
        let t = Timer.scheduledTimer(withTimeInterval: OuraAuthWatchdog.nonceTimeout, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.authWatchdogFired() }
        }
        authWatchdogTimer = t
    }

    private func clearAuthWatchdog() {
        authWatchdogTimer?.invalidate()
        authWatchdogTimer = nil
        authNonceRequestedAt = nil
    }

    private func resendAuthNonce() {
        guard let driver, let cmd = driver.authNonceRetryCommand() else { clearAuthWatchdog(); return }
        write([cmd])
        armAuthWatchdog()
    }

    private func authWatchdogFired() {
        authWatchdogTimer = nil

        guard let driver, driver.phase == .authenticating, let requestedAt = authNonceRequestedAt,
              let p = peripheral else {
            clearAuthWatchdog()
            return
        }
        let elapsed = Date().timeIntervalSince(requestedAt)
        let silent = "Oura: no auth nonce \(Int(elapsed))s after get_nonce - ring silent on the notify channel "
            + "(canSendWriteWithoutResponse=\(p.canSendWriteWithoutResponse))"
        switch OuraAuthWatchdog.step(secondsSinceNonceRequest: elapsed, attempt: authEscalations) {
        case .wait:

            let remaining = max(0.5, OuraAuthWatchdog.nonceTimeout - elapsed)
            let t = Timer.scheduledTimer(withTimeInterval: remaining, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.authWatchdogFired() }
            }
            authWatchdogTimer = t
        case .resendNonce:
            authEscalations = 1
            log(silent + " - re-sending get_nonce (1/3)")
            resendAuthNonce()
        case .toggleNotify:
            authEscalations = 2
            guard let nc = notifyCharacteristic else {

                log(silent + " - no notify characteristic to toggle, dropping the link (3/3)")
                authEscalations = 3
                clearAuthWatchdog()
                central.cancelPeripheralConnection(p)
                return
            }
            log(silent + " - toggling the notify subscription and re-sending get_nonce (2/3)")
            authToggleInFlight = true
            p.setNotifyValue(false, for: nc)

            armAuthWatchdog()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.authToggleGap) { [weak self] in
                guard let self, self.authToggleInFlight, let p = self.peripheral,
                      let nc = self.notifyCharacteristic else { return }
                p.setNotifyValue(true, for: nc)
            }
        case .dropLink:
            authEscalations = 3
            silentSessionsInARow += 1
            log(silent + " - dropping the link; the ordinary reconnect takes over (3/3, silent session "
                + "\(silentSessionsInARow) in a row)")
            clearAuthWatchdog()
            authToggleInFlight = false

            central.cancelPeripheralConnection(p)
        }
    }

    private func startReengageTimer() {
        stopReengageTimer()
        guard !liveHRSuspended else {
            logLiveHRSuspendOnce()
            disableLiveHR()
            return
        }
        let t = Timer.scheduledTimer(withTimeInterval: reengageInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reengageLiveHR() }
        }
        reengageTimer = t
    }

    private func stopReengageTimer() {
        reengageTimer?.invalidate()
        reengageTimer = nil
    }

    private func logLiveHRSuspendOnce() {
        guard !loggedLiveHRSuspend else { return }
        loggedLiveHRSuspend = true
        let why: String
        switch allDayPolicyNow() {
        case .off: why = ""
        case .on(let band, _):
            why = band.map { " inside the night stand-down \(NightStandDown.describe($0)) (all-day HR on)" }
                ?? " (all-day HR on, but no learned sleep schedule yet - screen rule applies)"
        }
        log("Oura: live-HR re-engage SUSPENDED - screen off \(Int(liveHRSuspendDelay / 60)) min\(why), leaving the "
            + "ring free to run its own night suite (history fetch continues every \(Int(historyFetchInterval))s)")
    }

    private func resumeAfterStandDownIfReleased() {
        guard loggedLiveHRSuspend, reengageTimer == nil, !liveHRSuspended else { return }
        loggedLiveHRSuspend = false
        loggedUnexpectedLiveHRWhileSuspended = false
        let now = Date()
        let at = NightStandDown.describeSecOfDay(Self.localSecOfDay(now))
        let why: String
        switch allDayPolicyNow(now) {
        case .off: why = "all-day HR turned off"
        case .on(let band, _):
            why = band.map { "night stand-down \(NightStandDown.describe($0)) ended at \(at) (all-day HR on)" }
                ?? "no learned sleep schedule at \(at) (all-day HR on)"
        }
        guard reachedStreaming, driver != nil else {
            log("Oura: live-HR re-engage RESUMED - \(why), screen still off; no live link, the next "
                + "connect arms it")
            return
        }
        log("Oura: live-HR re-engage RESUMED - \(why), screen still off; re-arming the hold now")
        lastLivePulseAt = now
        startReengageTimer()
        reengageLiveHR()
    }

    private func disableLiveHR() {
        guard let driver, driver.phase == .streaming, liveHRArmedThisSession else { return }
        write([OuraCommands.liveHRDisable(), OuraCommands.liveHRUnsubscribe()])
        liveHRArmedThisSession = false
        if feedsLive { live.streamingLiveHR = false }
    }

    private func reengageLiveHR() {

        if liveHRSuspended {
            stopReengageTimer()
            logLiveHRSuspendOnce()
            disableLiveHR()
            return
        }
        guard let driver, reachedStreaming, driver.phase != .fetchingHistory else { return }
        write(driver.reengageLiveHRCommands())
        liveHRArmedThisSession = true

        if feedsLive, let last = lastLivePulseAt, Date().timeIntervalSince(last) > wornPulseTimeout {
            wearTracker.noteLivePulseTimeout()
            publishWearState()
        }
    }

    private enum NeedsPairingReason {
        case factoryResetOrNoKey
        case authFailed(OuraAuthStatus)
        case installFailed(String)
    }

    private func announceNeedsPairing(reason: NeedsPairingReason) {

        pendingInstallKey = nil
        adoptPhase = .failed

        intentionalDisconnect = true
        reconnectID = nil
        failedReconnectAttempts = 0
        standingConnectAt = nil
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        guard needsPairing == nil else { return }
        let detail: String
        switch reason {
        case .factoryResetOrNoKey:
            detail = "NOOP needs the ring's install key to read it live, and that pairing handshake isn't set up yet."
        case .authFailed(let status):
            detail = "The ring rejected the pairing handshake (status \(status.rawValue))."
        case .installFailed(let why):
            detail = "NOOP couldn't take over this ring (\(why))."
        }
        let recovery = " The ring isn't bricked: re-pair it in the Oura app to recover it."
        let msg = detail + " Live data isn't available - export from the Oura app and import the file instead." + recovery
        needsPairing = msg
        log("Oura: \(msg)")
        stopReengageTimer()
        stopHistoryFetchTimer()
        if feedsLive { live.connected = false; live.streamingLiveHR = false }
    }

}

extension OuraLiveSource: @preconcurrency CBCentralManagerDelegate {

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
              let p = peripherals.first else {
            log("Oura restore: no peripherals in restore state")
            return
        }
        let id = p.identifier
        seenPeripherals[id] = p
        peripheral = p
        p.delegate = self
        reconnectID = id
        intentionalDisconnect = false
        if p.state == .connected {

            log("Oura restore: peripheral \(id) still connected — resuming session")
            centralManager(central, didConnect: p)
        } else if central.state == .poweredOn {
            log("Oura restore: peripheral \(id) disconnected — reconnecting")
            central.connect(p, options: nil)
        } else {

            pendingConnectID = id
            log("Oura restore: peripheral \(id) disconnected, central not poweredOn — deferring to poweredOn")
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:

            let parked = pendingConnectID
            let held = parked.flatMap { seenPeripherals[$0] }
            let fresh = held == nil
                ? parked.flatMap { central.retrievePeripherals(withIdentifiers: [$0]).first }
                : nil
            switch PendingConnect.replay(isPending: parked != nil,
                                         isHeld: held != nil,
                                         didRetrieve: fresh != nil,
                                         isScanning: scanning) {
            case .connect:
                if let id = parked, let p = held ?? fresh {
                    pendingConnectID = nil
                    seenPeripherals[id] = p
                    peripheral = p
                    p.delegate = self
                    log("Oura: connecting to \(id) - targeted (the radio was not up when it was asked for)")
                    central.connect(p, options: nil)
                }
            case .scan:
                central.scanForPeripherals(withServices: [Self.service],
                                           options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            case .discover:

                if let id = parked { log("Oura: \(id) is not resolvable yet - discovering to find it") }
                scan()
            case .idle:
                break
            }
        default:

            if feedsLive { live.connected = false; live.streamingLiveHR = false }
        }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any],
                               rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? ""

        let detectedGen = OuraRingGen.recognise(advertisedName: name)
        let id = peripheral.identifier
        let firstSight = seenPeripherals[id] == nil
        seenPeripherals[id] = peripheral
        if firstSight { log("Oura: found \(ouraAdvertisedLabel(name, fallback: "Oura ring")) (\(id)) rssi \(RSSI.intValue)") }
        let ring = DiscoveredRing(id: id,
                                  name: ouraAdvertisedLabel(name, fallback: "Oura"),
                                  rssi: RSSI.intValue,
                                  detectedGen: detectedGen)
        if let idx = discovered.firstIndex(where: { $0.id == id }) {
            discovered[idx] = ring
        } else {
            discovered.append(ring)
        }

        if pendingConnectID == id {
            pendingConnectID = nil
            connect(id)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("Oura: connected - discovering services")
        linkPhase = .authenticating
        failedReconnectAttempts = 0
        standingConnectAt = nil
        peripheral.delegate = self

        let notificationMask = notifyMaskFull() ? OuraCommands.notificationMaskFull : OuraCommands.notificationMaskDefault
        if notificationMask != OuraCommands.notificationMaskDefault {
            log("Oura: SetNotification mask \(String(format: "%02x", notificationMask)) this session (packed-notification A/B, Test Centre) - default is \(String(format: "%02x", OuraCommands.notificationMaskDefault))")
        }
        driver = OuraDriver(ringGen: ringGen,
                            authKey: authKey().map { [UInt8]($0) },
                            allowTierB: true,
                            allowKeyInstall: adoptIntent,
                            notificationMask: notificationMask)
        reachedStreaming = false
        clearAuthWatchdog()
        authEscalations = 0
        authToggleInFlight = false
        liveHRArmedThisSession = false
        loggedFirstHR = false
        droppedFirstLiveHR = false
        loggedFirstTemp = false
        loggedFirstSpo2.removeAll()
        loggedAnchor = false
        pendingSyncTime = nil
        loggedTierBKinds.removeAll()
        loggedFeatureStatuses.removeAll()
        manuallyDisabledFeatures.removeAll()
        loggedProductInfo.removeAll()
        greenIbiAmpCount = 0
        greenIbiAmpLengths.removeAll()

        if Self.clearsSleepWindowStash(at: .linkBoundary) { recentSleepWindows049.removeAll() }
        recentPersistedSessionWindows.removeAll()
        pendingAnchorEvents.removeAll()
        hypnogramAssembler.reset()
        pendingUnanchoredBursts.removeAll()
        pendingInstallKey = nil
        adoptPhase = .idle
        reassembler.reset()
        wearTracker.reset(); loggedWearState = nil; lastLivePulseAt = nil

        drain.reset()
        resumeCursorAtFetchStart = 0
        drainStartedAt = nil
        lastRequestCursor = 0
        pendingContinuation = false
        stopBatchQuietTimer()
        chainedDrainPasses = 0
        chainedDrainTimer?.invalidate()
        chainedDrainTimer = nil

        let loadedCursor = OuraHistoryCursorStore.read(deviceId: deviceId)
        historyCursor = OuraHistoryDrain.sanitizeLoadedCursor(loadedCursor)
        if historyCursor != loadedCursor {
            log("Oura: persisted resume cursor \(loadedCursor) exceeds the plausibility ceiling (pre-fix garbage) - full pull")
            OuraHistoryCursorStore.save(0, deviceId: deviceId)
        }

        previousSyncAnchor = OuraSyncAnchorStore.read(deviceId: deviceId)
        currentSyncAnchor = nil
        peripheral.discoverServices([Self.service])
    }

    public func centralManager(_ central: CBCentralManager,
                               didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("Oura: WARNING failed to connect - \(error?.localizedDescription ?? "unknown error")")
        linkPhase = .disconnected
        if feedsLive { live.connected = false; live.streamingLiveHR = false }

        if let cbErr = error as? CBError, cbErr.code == .peerRemovedPairingInformation {
            announceNeedsPairing(reason: .factoryResetOrNoKey)
            return
        }

        scheduleReconnect()
    }

    public func centralManager(_ central: CBCentralManager,
                               didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if let error = error {
            log("Oura: disconnected - \(error.localizedDescription)")
        } else {
            log("Oura: disconnected (clean)")
        }
        stopReengageTimer()
        stopHistoryFetchTimer()
        stopBatchQuietTimer()
        pendingContinuation = false
        chainedDrainPasses = 0
        chainedDrainTimer?.invalidate()
        chainedDrainTimer = nil

        if let burst = hypnogramAssembler.flush() {
            persistHypnogramBurst(burst)
        }
        drainPendingAnchorEvents()
        dropUnanchoredHypnogramBursts()
        commitInterruptedDrainCursor()
        driver?.stop()
        driver = nil
        clearAuthWatchdog()
        authToggleInFlight = false
        reassembler.reset()
        wearTracker.reset(); loggedWearState = nil; lastLivePulseAt = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        loggedFirstHR = false
        droppedFirstLiveHR = false
        loggedFirstTemp = false
        loggedFirstSpo2.removeAll()
        loggedAnchor = false
        pendingSyncTime = nil
        loggedTierBKinds.removeAll()
        loggedFeatureStatuses.removeAll()
        manuallyDisabledFeatures.removeAll()
        loggedProductInfo.removeAll()
        greenIbiAmpCount = 0
        greenIbiAmpLengths.removeAll()

        if Self.clearsSleepWindowStash(at: .linkBoundary) { recentSleepWindows049.removeAll() }
        recentPersistedSessionWindows.removeAll()
        activityMETByDay.removeAll()
        activityCadenceObs.removeAll()
        lastActivityUtc = nil
        lastActivitySampleCount = 0
        phaseCadenceObs.removeAll()
        lastPhaseUtc = nil
        lastPhaseCodeCount = 0
        reachedStreaming = false
        liveHRArmedThisSession = false
        pendingInstallKey = nil

        if adoptPhase == .installingKey { adoptPhase = .failed }
        batteryPct = nil
        flush()
        if feedsLive { live.connected = false; live.streamingLiveHR = false }
        if self.peripheral?.identifier == peripheral.identifier { self.peripheral = nil }
        linkPhase = .disconnected

        if let id = pendingUserReconnectID {
            pendingUserReconnectID = nil
            connect(id)
            return
        }

        scheduleReconnect()
    }
}

extension OuraLiveSource: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("Oura: WARNING service discovery failed - \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services else {
            log("Oura: services discovered but the list was empty")
            return
        }
        guard let svc = services.first(where: { $0.uuid == Self.service }) else {
            log("Oura: Oura service NOT FOUND - this ring may not expose the expected GATT layout")
            return
        }
        log("Oura: Oura service found - discovering characteristics")

        let charUUIDs = OuraGatt.characteristicUUIDs(for: ringGen).map { CBUUID(string: $0) }
        peripheral.discoverCharacteristics(charUUIDs, for: svc)
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("Oura: WARNING characteristic discovery failed - \(error.localizedDescription)")
            return
        }
        guard let chars = service.characteristics else {
            log("Oura: characteristics discovered but the list was empty")
            return
        }
        if let wc = chars.first(where: { $0.uuid == Self.writeChar }) {
            writeCharacteristic = wc
            log("Oura: write characteristic found")
        } else {
            log("Oura: write characteristic NOT FOUND - cannot drive the ring")
        }
        if let nc = chars.first(where: { $0.uuid == Self.notifyChar }) {
            notifyCharacteristic = nc
            log("Oura: notify characteristic found - enabling notifications")
            peripheral.setNotifyValue(true, for: nc)
        } else {
            log("Oura: notify characteristic NOT FOUND - cannot read the ring")
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard characteristic.uuid == Self.notifyChar else { return }
        if let error = error {
            log("Oura: WARNING enabling notifications FAILED - \(error.localizedDescription) - ring will send no data")
            return
        }

        if authToggleInFlight {
            guard characteristic.isNotifying else {
                log("Oura: notifications disabled for the auth toggle - re-enabling in \(Self.authToggleGap)s")
                return
            }
            authToggleInFlight = false
            log("Oura: notifications re-enabled (isNotifying=true) after the auth toggle - re-sending get_nonce")
            resendAuthNonce()
            return
        }
        log("Oura: notifications enabled (isNotifying=\(characteristic.isNotifying)) - beginning auth")

        advance(.ready)
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value, characteristic.uuid == Self.notifyChar else { return }
        let bytes = [UInt8](value)

        guard let driver else { return }
        let frames = OuraFraming.parseOuterFrames(bytes)

        if pendingInstallKey != nil,
           let ackFrame = frames.first(where: { $0.op == Self.setAuthKeyRespOp }) {
            handleKeyInstallAck(status: ackFrame.body.first ?? 0xFF)
            return
        }

        if let summaryFrame = frames.first(where: { $0.op == OuraFraming.getEventsResponseOp }) {
            let hex = summaryFrame.body.map { String(format: "%02x", $0) }.joined(separator: " ")
            log("Oura: GetEvents summary raw body (\(summaryFrame.body.count)B) - \(hex)")
            if let summary = OuraFraming.parseGetEventsResponse(summaryFrame.body) {
                handleHistorySummary(summary)
            }
        }

        if let syncFrame = frames.first(where: { $0.op == OuraFraming.syncTimeResponseOp }),
           let resp = OuraFraming.parseSyncTimeResponse(syncFrame.body) {
            handleSyncTimeResponse(resp)
        }

        if let ackFrame = frames.first(where: { $0.op == 0x21 }),
           let ack = parseOuraUserInfoAck([ackFrame.op, UInt8(ackFrame.body.count)] + ackFrame.body) {
            let sent = lastUserInfoWrite.map { " (we wrote \($0.field.label)=\($0.valueHex) \(Int(Date().timeIntervalSince($0.at)))s ago)" } ?? " (no 0x20 write recorded this connection)"
            log("Oura: 0x20 user-info ACK field=\(ack.field.label) result=\(ack.result)"
                + (ack.isSuccess ? " (accepted)" : " (REFUSED)") + sent
                + " - ring accepted the write only; whether 0x5c changes is a separate read")
        }

        if let batteryFrame = frames.first(where: { $0.op == OuraFraming.batteryResponseOp }),
           let battery = OuraDecoders.decodeBattery(batteryFrame.body) {
            ingest([.battery(battery)])
        }

        for frame in frames where Self.productInfoResponseOps.contains(frame.op) {
            let hex = frame.body.map { String(format: "%02x", $0) }.joined(separator: " ")
            guard loggedProductInfo.insert("\(frame.op):\(hex)").inserted else { continue }
            let ascii = String(bytes: frame.body.map { (0x20...0x7e).contains($0) ? $0 : 0x2e }, encoding: .ascii) ?? ""

            let decoded = OuraDecoders.productInfoString(frame.body)
            let safe = Self.logSafeProductInfo(hex: hex, ascii: ascii, decoded: decoded)
            log("Oura: product-info reply op=0x\(String(format: "%02x", frame.op)) (\(frame.body.count)B) raw: \(safe.hex) | ascii: \(safe.ascii)")

            if let str = decoded {
                if let gen = OuraRingGen.from(hardwareId: str) {
                    if gen != ringGen {
                        log("Oura: generation from hardware id \(str) is \(gen.displayName) (was \(ringGen.displayName)) - correcting model")
                        onModel(gen.displayName)
                    }
                } else if Self.isPlausibleSerial(str) {
                    onSerial(str)
                }
            }
        }
        if frames.contains(where: { $0.op == OuraFraming.secureSessionOp }) {
            for frame in frames where frame.op == OuraFraming.secureSessionOp {
                guard let secure = OuraFraming.parseSecureFrame(frame) else { continue }
                handleSecure(driver.handleSecureFrame(secure))
            }

            let nonSecureFrames = frames.filter { $0.op != OuraFraming.secureSessionOp && $0.op != Self.setAuthKeyRespOp }
            let tlvBytes = nonSecureFrames.flatMap { [$0.op, UInt8($0.body.count)] + $0.body }
            if !tlvBytes.isEmpty {
                let dumpBytes = Self.rawDumpBytes(nonSecureFrames)
                if !dumpBytes.isEmpty {
                    rawDump?.record(bytes: dumpBytes)
                }
                observeUserInfoRecords(in: tlvBytes)
                ingestHistory(driver.ingest(notification: tlvBytes, reassembler: reassembler))
            }
            return
        }

        let dumpBytes = Self.rawDumpBytes(fromNotification: bytes, frames: frames)
        if !dumpBytes.isEmpty {
            rawDump?.record(bytes: dumpBytes)
        }
        observeUserInfoRecords(in: bytes)
        ingestHistory(driver.ingest(notification: bytes, reassembler: reassembler))
    }

    private var syncTimeAnchorLowerBound: UInt32 {
        max(historyCursor, drain.maxSeenRingTime)
    }

    private func adoptSyncTimeAnchor(deviceTimestamp: UInt32, status: UInt8, receivedAt: Int64, source: String) -> Bool {
        guard let driver else { return false }
        guard let rt = OuraDriver.syncTimeAnchorCandidate(responseValue: deviceTimestamp,
                                                          lowerBoundTicks: syncTimeAnchorLowerBound),
              driver.adoptSyncTimeAnchor(ringTimestamp: rt, unixSeconds: receivedAt) else { return false }
        let unit = rt == deviceTimestamp ? "ticks" : "seconds x10"
        let raw = String(format: "0x%08x", deviceTimestamp)
        if !loggedAnchor {
            loggedAnchor = true
            log("Oura: UTC anchor from SyncTime response (0x13) \(source) - device rt \(rt) [\(unit), raw \(raw), status \(status)] = its receipt time; no 0x42 needed this session")
        }

        currentSyncAnchor = (ringTicks: rt, unixSeconds: receivedAt)
        OuraSyncAnchorStore.save(ringTicks: rt, unixSeconds: receivedAt, deviceId: deviceId)
        drainPendingAnchorEvents()
        drainPendingHypnogramBursts()
        return true
    }

    private func handleSyncTimeResponse(_ resp: (deviceTimestamp: UInt32, status: UInt8)) {
        let now = Int64(Date().timeIntervalSince1970)
        if adoptSyncTimeAnchor(deviceTimestamp: resp.deviceTimestamp, status: resp.status,
                               receivedAt: now, source: "at connect") { return }
        pendingSyncTime = (resp.deviceTimestamp, resp.status, now)
        let raw = String(format: "0x%08x", resp.deviceTimestamp)
        log("Oura: SyncTime response (0x13) raw \(raw) status \(resp.status) - no unambiguous tick reading vs ring-time floor \(syncTimeAnchorLowerBound); parked, retrying as history lands (investigation)")
    }

    private func retryPendingSyncTimeAnchor() {
        guard let parked = pendingSyncTime, drain.maxSeenRingTime > 0 else { return }
        if adoptSyncTimeAnchor(deviceTimestamp: parked.deviceTimestamp, status: parked.status,
                               receivedAt: parked.receivedAt, source: "resolved against history") {
            pendingSyncTime = nil
        }
    }

    private func handleSecure(_ routing: OuraDriver.SecureRouting) {
        switch routing {
        case .nonce(let nonce):
            clearAuthWatchdog()
            silentSessionsInARow = 0
            log("Oura: auth nonce received - submitting proof")
            advance(.nonceReceived(nonce))
        case .authStatus(let status):
            if status.isSuccess {

                let wanted = !liveHRSuspended
                driver?.liveHRWanted = wanted

                var inBand = ""
                var policy = ""
                switch allDayPolicyNow() {
                case .off:
                    break
                case .on(let band?, let sec):
                    let span = NightStandDown.describe(band)
                    inBand = ", night stand-down \(span)"
                    let side = NightStandDown.contains(band, secOfDay: sec) ? "inside" : "outside"
                    policy = " (all-day HR on, \(side) night stand-down \(span))"
                case .on(nil, _):
                    policy = " (all-day HR on, no learned sleep schedule yet - screen rule applies)"
                }
                log(wanted ? "Oura: auth OK - enabling live HR\(policy)"
                           : "Oura: auth OK - live HR suspended (screen off\(inBand)), daytime HR left untouched")
            } else {
                log("Oura: WARNING auth status \(status.rawValue)")
            }
            advance(.authCompleted(status))
        case .enableAck:
            advance(.enableAckReceived)
        case .featureStatus(let st):
            logFeatureStatus(st)
        case .liveHRPush(let body):
            guard let driver else { return }
            ingest(driver.ingestLiveHRPush(body: body))
        case .unhandled:
            break
        }
    }
}

public enum OuraKeyStore {
    private static let service = "com.noop.oura.installkey"

    public static let keyLength = 16

    private static func baseQuery(deviceId: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: deviceId,
        ]
    }

    @discardableResult
    public static func save(_ key: Data, deviceId: String) -> Bool {
        guard key.count == keyLength else { return false }
        SecItemDelete(baseQuery(deviceId: deviceId) as CFDictionary)
        var attrs = baseQuery(deviceId: deviceId)
        attrs[kSecValueData as String] = key
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    public static func read(deviceId: String) -> Data? {
        var query = baseQuery(deviceId: deviceId)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data, data.count == keyLength else { return nil }
        return data
    }

    public static func clear(deviceId: String) {
        SecItemDelete(baseQuery(deviceId: deviceId) as CFDictionary)
    }
}

enum OuraHistoryCursorStore {
    private static func key(deviceId: String) -> String { "com.noop.oura.historyCursor.\(deviceId)" }

    static func read(deviceId: String) -> UInt32 {
        let raw = UserDefaults.standard.object(forKey: key(deviceId: deviceId)) as? Int ?? 0
        return UInt32(clamping: raw)
    }

    static func save(_ cursor: UInt32, deviceId: String) {
        UserDefaults.standard.set(Int(cursor), forKey: key(deviceId: deviceId))
    }
}

enum OuraSyncAnchorStore {
    private static func ticksKey(deviceId: String) -> String { "com.noop.oura.syncAnchorTicks.\(deviceId)" }
    private static func secondsKey(deviceId: String) -> String { "com.noop.oura.syncAnchorSeconds.\(deviceId)" }

    static func read(deviceId: String) -> (ringTicks: UInt32, unixSeconds: Int64)? {
        let defaults = UserDefaults.standard
        guard let ticksRaw = defaults.object(forKey: ticksKey(deviceId: deviceId)) as? Int,
              let secondsRaw = defaults.object(forKey: secondsKey(deviceId: deviceId)) as? Int else {
            return nil
        }
        return (ringTicks: UInt32(clamping: ticksRaw), unixSeconds: Int64(secondsRaw))
    }

    static func save(ringTicks: UInt32, unixSeconds: Int64, deviceId: String) {
        let defaults = UserDefaults.standard
        defaults.set(Int(ringTicks), forKey: ticksKey(deviceId: deviceId))
        defaults.set(Int(unixSeconds), forKey: secondsKey(deviceId: deviceId))
    }
}
