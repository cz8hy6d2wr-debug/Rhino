import Foundation

public enum OuraTransition: Equatable, Sendable {

    case ready

    case nonceReceived([UInt8])

    case authCompleted(OuraAuthStatus)

    case enableAckReceived

    case startHistoryFetch(cursor: UInt32)

    case historyCursorAdvanced(cursor: UInt32, moreData: Bool)
}

public enum OuraDriverPhase: Equatable, Sendable {
    case idle
    case authenticating
    case enablingLiveHR
    case streaming
    case fetchingHistory
    case needsKeyInstall
    case installingKey
    case authFailed(OuraAuthStatus)
    case stopped
}

public final class OuraDriver {
    public let ringGen: OuraRingGen

    private let authKey: [UInt8]?

    public let allowTierB: Bool

    public let allowKeyInstall: Bool

    public let notificationMask: UInt8

    public private(set) var phase: OuraDriverPhase = .idle

    private var liveHREnableStep = 0

    public var liveHRWanted = true

    private var lastRingTimestamp: UInt32 = 0

    private var anchorUtcMs: Int64?
    private var anchorRingTime: UInt32?

    private var installedKey: [UInt8]?

    private var effectiveKey: [UInt8]? { installedKey ?? authKey }

    private let nowMsProvider: () -> Int64

    public init(ringGen: OuraRingGen, authKey: [UInt8]?, allowTierB: Bool = false,
                allowKeyInstall: Bool = false,
                notificationMask: UInt8 = OuraCommands.notificationMaskDefault,
                nowMsProvider: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.ringGen = ringGen
        self.authKey = authKey
        self.allowTierB = allowTierB
        self.allowKeyInstall = allowKeyInstall
        self.notificationMask = notificationMask
        self.nowMsProvider = nowMsProvider
    }

    public func nextStep(after transition: OuraTransition) -> [OuraCommand] {
        switch transition {
        case .ready:

            guard effectiveKey != nil else {
                phase = .needsKeyInstall
                return []
            }
            phase = .authenticating

            return [OuraCommands.enableAllNotifications(mask: notificationMask),
                    OuraCommand(label: "get_nonce", bytes: OuraAuth.getAuthNonceCommand())]

        case .nonceReceived(let nonce):
            guard let key = effectiveKey else {
                phase = .needsKeyInstall
                return []
            }

            guard let cmd = try? OuraAuth.authenticateCommand(nonce: nonce, key: key) else {
                phase = .authFailed(.authError)
                return []
            }
            return [OuraCommand(label: "submit_proof", bytes: cmd)]

        case .authCompleted(let status):
            switch status {
            case .success:

                guard liveHRWanted else {
                    phase = .streaming
                    return []
                }
                phase = .enablingLiveHR
                liveHREnableStep = 0

                return [OuraCommands.liveHREnableSequence()[0]]
            case .inFactoryReset:

                phase = .needsKeyInstall
                return []
            case .authError, .notOriginalDevice:
                phase = .authFailed(status)
                return []
            }

        case .enableAckReceived:
            guard phase == .enablingLiveHR else { return [] }
            liveHREnableStep += 1
            let seq = OuraCommands.liveHREnableSequence()
            if liveHREnableStep < seq.count {
                return [seq[liveHREnableStep]]
            }

            phase = .streaming
            return []

        case .startHistoryFetch(let cursor):
            phase = .fetchingHistory

            return [OuraCommands.flushBuffer(),
                    OuraCommands.getEvents(cursor: cursor, maxEvents: 255)]

        case .historyCursorAdvanced(let cursor, let moreData):
            guard moreData else {
                phase = .streaming
                return []
            }

            return [OuraCommands.getEvents(cursor: cursor, maxEvents: 255)]
        }
    }

    public func reengageLiveHRCommands() -> [OuraCommand] {
        [OuraCommands.liveHREnable(), OuraCommands.liveHRSubscribe()]
    }

    public func beginKeyInstall(key: [UInt8]) -> OuraCommand? {
        guard allowKeyInstall, phase == .needsKeyInstall else { return nil }
        guard let cmd = try? OuraDangerousCommands.installKey(key) else { return nil }
        installedKey = key
        phase = .installingKey
        return cmd
    }

    public func keyInstallAcknowledged() -> [OuraCommand] {
        guard phase == .installingKey, installedKey != nil else { return [] }
        phase = .authenticating
        return [OuraCommands.enableAllNotifications(mask: notificationMask),
                OuraCommand(label: "get_nonce", bytes: OuraAuth.getAuthNonceCommand())]
    }

    public func authNonceRetryCommand() -> OuraCommand? {
        guard phase == .authenticating else { return nil }
        return OuraCommand(label: "get_nonce", bytes: OuraAuth.getAuthNonceCommand())
    }

    public func stop() {
        phase = .stopped
        liveHREnableStep = 0
        lastRingTimestamp = 0
        installedKey = nil
        anchorUtcMs = nil
        anchorRingTime = nil
    }

    public func unixSeconds(forRingTimestamp rt: UInt32) -> Int? {
        guard let anchorUtcMs, let anchorRingTime else { return nil }
        let deltaTicks = Int64(rt) - Int64(anchorRingTime)
        let ms = anchorUtcMs + deltaTicks * 100

        let seconds = ms / 1000
        let nowSeconds = nowMsProvider() / 1000
        guard seconds >= Self.minPlausibleEpochSeconds,
              seconds <= nowSeconds + Self.sampleFutureToleranceSeconds else { return nil }
        return Int(seconds)
    }

    public static let syncTimeAnchorWindowTicks: Int64 = 38_880_000

    public static let syncTimeAnchorAdjacencyTicks: Int64 = 36_000

    public static func syncTimeAnchorCandidate(responseValue: UInt32, lowerBoundTicks: UInt32) -> UInt32? {
        guard lowerBoundTicks > 0 else { return nil }
        let lower = Int64(lowerBoundTicks)
        let floor = lower - syncTimeAnchorAdjacencyTicks
        let upper = lower + syncTimeAnchorWindowTicks
        let ticks = Int64(responseValue)
        let secondsX10 = Int64(responseValue) * 10
        func plausible(_ v: Int64) -> Bool { v >= floor && v <= upper && v <= Int64(UInt32.max) }
        func adjacent(_ v: Int64) -> Bool { abs(v - lower) <= syncTimeAnchorAdjacencyTicks }
        switch (plausible(ticks), plausible(secondsX10)) {
        case (true, false):
            return UInt32(ticks)
        case (false, true):
            return adjacent(secondsX10) ? UInt32(secondsX10) : nil
        case (true, true):
            if adjacent(ticks), !adjacent(secondsX10) { return UInt32(ticks) }
            if adjacent(secondsX10), !adjacent(ticks) { return UInt32(secondsX10) }
            return nil
        case (false, false):
            return nil
        }
    }

    public func adoptSyncTimeAnchor(ringTimestamp rt: UInt32, unixSeconds: Int64) -> Bool {
        guard let ms = Self.plausibleAnchorMs(fromEpochSeconds: unixSeconds) else { return false }
        anchorUtcMs = ms
        anchorRingTime = rt
        return true
    }

    private static let minPlausibleEpochSeconds: Int64 = 1_577_836_800
    private static let maxPlausibleEpochSeconds: Int64 = 2_051_222_400

    private static let sampleFutureToleranceSeconds: Int64 = 300

    private static func plausibleAnchorMs(fromEpochSeconds seconds: Int64) -> Int64? {
        guard seconds >= minPlausibleEpochSeconds, seconds <= maxPlausibleEpochSeconds else { return nil }
        return seconds * 1000
    }

    public static func isPlausibleAnchorEpoch(_ seconds: Int64) -> Bool {
        plausibleAnchorMs(fromEpochSeconds: seconds) != nil
    }

    public func ingest(record: OuraRecord) -> [OuraEvent] {
        lastRingTimestamp = record.ringTimestamp
        guard let tag = OuraEventTag(rawValue: record.type) else {

            return []
        }

        if tag.tier == .tierB && !allowTierB {
            return []
        }
        switch tag {

        case .ibiAmplitude:
            return (OuraDecoders.decodeIBIAmplitude(record) ?? []).map { OuraEvent.ibi($0) }
        case .greenIbiQuality:
            return (OuraDecoders.decodeGreenIBIQuality(record) ?? []).map { OuraEvent.ibi($0) }
        case .spo2IbiAmplitude:
            return (OuraDecoders.decodeSpO2IBI(record) ?? []).map { OuraEvent.ibi($0) }
        case .ibi:

            return (OuraDecoders.decodeIBIAmplitude(record, channel: .ibiBare) ?? []).map { OuraEvent.ibi($0) }

        case .hrvRmssd:
            return (OuraDecoders.decodeHRV(record) ?? []).map { OuraEvent.hrv($0) }

        case .spo2PerSample:
            return (OuraDecoders.decodeSpO2PerSample(record) ?? []).map { OuraEvent.spo2($0) }
        case .spo2Stable:
            if let s = OuraDecoders.decodeSpO2Stable(record) { return [.spo2(s)] }
            return []
        case .spo2Dc:
            return (OuraDecoders.decodeSpO2DC(record) ?? []).map { OuraEvent.spo2($0) }

        case .temp:
            return (OuraDecoders.decodeTemp(record) ?? []).map { OuraEvent.temp($0) }
        case .tempPeriod:
            if let t = OuraDecoders.decodeTempPeriod(record) { return [.temp(t)] }
            return []
        case .sleepTemp:
            return (OuraDecoders.decodeSleepTemp(record) ?? []).map { OuraEvent.temp($0) }

        case .motionPeriod:
            return (OuraDecoders.decodeMotionPeriod(record) ?? []).map { OuraEvent.motion($0) }
        case .motion:

            return OuraDecoders.decodeMotionEvents(record).map { [OuraEvent.motionEvent($0)] } ?? []

        case .sleepPhaseB, .sleepPhase, .sleepPhaseAlt:
            return (OuraDecoders.decodeSleepPhase(record) ?? []).map { OuraEvent.sleepPhase($0) }

        case .timeSync:

            guard let ts = OuraDecoders.decodeTimeSync(record) else { return [] }

            if let ms = Self.plausibleAnchorMs(fromEpochSeconds: ts.epochMs) {
                anchorUtcMs = ms
                anchorRingTime = ts.ringTimestamp
            }
            return [.timeSync(ts)]
        case .rtcBeacon:

            guard let r = OuraDecoders.decodeRtcBeacon(record) else { return [] }
            if anchorUtcMs == nil, let ms = Self.plausibleAnchorMs(fromEpochSeconds: Int64(r.unixSeconds)) {
                anchorUtcMs = ms
                anchorRingTime = r.ringTimestamp
            }
            return [.rtcBeacon(r)]
        case .stateChange, .wearEvent:
            if let s = OuraDecoders.decodeState(record) { return [.state(s)] }
            return []
        case .debugText:
            if let t = OuraDecoders.decodeDebugText(record) {
                return [.debugText(ringTimestamp: record.ringTimestamp, text: t)]
            }
            return []
        case .ringStart:

            return []

        case .greenIbiAmp:

            return [.tierB(OuraTierBSummary(tag: record.type, ringTimestamp: record.ringTimestamp,
                                            rawPayload: record.payload, kind: "green_ibi_amp"))]
        case .sleepSummary1, .sleepSummaryC, .sleepSummaryD, .sleepSummaryE, .sleepSummaryF:
            return [.tierB(OuraTierBSummary(tag: record.type, ringTimestamp: record.ringTimestamp,
                                            rawPayload: record.payload, kind: "sleep_summary"))]
        case .activityInfo:

            guard let info = OuraDecoders.decodeActivityInfo(record) else { return [] }
            return [.activityInfo(info)]
        case .activitySummary1, .activitySummary2:
            return [.tierB(OuraTierBSummary(tag: record.type, ringTimestamp: record.ringTimestamp,
                                            rawPayload: record.payload, kind: "activity"))]
        case .realSteps1, .realSteps2:

            guard let fields = OuraDecoders.decodeRealStepsFields(record) else { return [] }
            return [.realStepsFields(fields)]
        case .sleepPeriodInfo:

            guard let info = OuraDecoders.decodeSleepPeriodInfo(record) else { return [] }
            return [.sleepPeriodInfo(info)]
        case .spo2Smoothed:
            return [.tierB(OuraTierBSummary(tag: record.type, ringTimestamp: record.ringTimestamp,
                                            rawPayload: record.payload, kind: "spo2_smoothed"))]
        }
    }

    public func ingest(notification value: [UInt8], reassembler: OuraReassembler) -> [OuraEvent] {
        var out: [OuraEvent] = []
        for rec in reassembler.feed(value) {
            out.append(contentsOf: ingest(record: rec))
        }
        return out
    }

    public func ingestLiveHRPush(body: [UInt8]) -> [OuraEvent] {
        guard let hr = OuraDecoders.decodeLiveHRPush(body, ringTimestamp: lastRingTimestamp) else {
            return []
        }

        return [.hr(hr), .ibi(OuraIBI(ringTimestamp: lastRingTimestamp, ibiMs: hr.ibiMs))]
    }

    public func handleSecureFrame(_ frame: OuraSecureFrame) -> SecureRouting {
        if let nonce = OuraAuth.nonce(from: frame) {
            return .nonce(nonce)
        }
        if let status = OuraAuth.authStatus(from: frame) {
            return .authStatus(status)
        }

        if frame.subop == 0x28 {
            return .liveHRPush(frame.subBody)
        }

        if frame.subop == 0x21 {

            if let st = OuraDecoders.decodeFeatureStatus(frame.subBody),
               st.feature != Int(OuraCommands.featureDaytimeHR) {
                return .featureStatus(st)
            }
            return .enableAck
        }
        if frame.subop == 0x23 || frame.subop == 0x27 {
            return .enableAck
        }
        return .unhandled
    }

    public enum SecureRouting: Equatable {
        case nonce([UInt8])
        case authStatus(OuraAuthStatus)
        case liveHRPush([UInt8])
        case enableAck
        case featureStatus(OuraFeatureStatus)
        case unhandled
    }
}
