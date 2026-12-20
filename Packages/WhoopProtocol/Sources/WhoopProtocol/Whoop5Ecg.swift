import Foundation

public enum EcgSignalQuality: UInt8, Equatable, Sendable, CaseIterable {
    case unknown = 0
    case low = 1
    case medium = 2
    case high = 3

    public var label: String {
        switch self {
        case .unknown: return "unknown"
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        }
    }
}

public enum EcgArrhythmiaCheckResult: UInt8, Equatable, Sendable, CaseIterable {
    case notComplete = 0
    case normalSinusRhythm = 1
    case signalUnreadable = 2
    case bradycardia = 3
    case afibDetected = 4
    case tachycardia = 5
    case inconclusive = 6

    public var token: String {
        switch self {
        case .notComplete: return "notComplete"
        case .normalSinusRhythm: return "normalSinusRhythm"
        case .signalUnreadable: return "signalUnreadable"
        case .bradycardia: return "bradycardia"
        case .afibDetected: return "afibDetected"
        case .tachycardia: return "tachycardia"
        case .inconclusive: return "inconclusive"
        }
    }
}

public enum EcgArrhythmiaCheckStatus: UInt8, Equatable, Sendable, CaseIterable {
    case notRunning = 0
    case inProgress = 1
    case checkComplete = 2

    public var token: String {
        switch self {
        case .notRunning: return "notRunning"
        case .inProgress: return "inProgress"
        case .checkComplete: return "checkComplete"
        }
    }
}

public enum EcgHeartKeyProgress: Equatable, Sendable {
    case percent(UInt8)
    case unmapped(UInt8)

    public init(raw: UInt8) {
        self = raw <= 100 ? .percent(raw) : .unmapped(raw)
    }

    public var raw: UInt8 {
        switch self {
        case .percent(let v), .unmapped(let v): return v
        }
    }

    public var percentValue: UInt8? {
        if case .percent(let v) = self { return v }
        return nil
    }
}

public struct EcgStatusHeader: Equatable, Sendable {
    public let signalQuality: EcgSignalQuality

    public let signalQualityRaw: UInt8
    public let statusFlags: UInt8
    public let heartKeyStarted: Bool
    public let heartKeyIsRunning: Bool
    public let heartKeyIsStoppedAndComplete: Bool
    public let heartKeyLeadsAreOn: Bool
    public let heartKeyArrhythmiaCheckResult: EcgArrhythmiaCheckResult?

    public let heartKeyArrhythmiaCheckResultRaw: UInt8
    public let heartKeyArrhythmiaCheckStatus: EcgArrhythmiaCheckStatus?
    public let heartKeyArrhythmiaCheckStatusRaw: UInt8
    public let heartKeyProgress: EcgHeartKeyProgress
    public let heartKeyUnreadableReason: UInt8
    public let heartKeyAverageHR: UInt8
    public let heartKeyHR: UInt8
    public let heartKeyHRV: UInt16
    public let heartKeyStressScore: UInt8
    public let numberOfECGSamples: UInt16

    public init?(payload: [UInt8]) {
        guard payload.count >= Whoop5Ecg.headerLength else { return nil }
        let q = payload[0]
        signalQualityRaw = q
        signalQuality = EcgSignalQuality(rawValue: q) ?? .unknown
        statusFlags = payload[1]
        heartKeyStarted = payload[2] != 0
        heartKeyIsRunning = payload[3] != 0
        heartKeyIsStoppedAndComplete = payload[4] != 0
        heartKeyLeadsAreOn = payload[5] != 0
        heartKeyArrhythmiaCheckResultRaw = payload[6]
        heartKeyArrhythmiaCheckResult = EcgArrhythmiaCheckResult(rawValue: payload[6])
        heartKeyArrhythmiaCheckStatusRaw = payload[7]
        heartKeyArrhythmiaCheckStatus = EcgArrhythmiaCheckStatus(rawValue: payload[7])
        heartKeyProgress = EcgHeartKeyProgress(raw: payload[8])
        heartKeyUnreadableReason = payload[9]
        heartKeyAverageHR = payload[10]
        heartKeyHR = payload[11]
        heartKeyHRV = UInt16(payload[12]) | (UInt16(payload[13]) << 8)
        heartKeyStressScore = payload[14]
        numberOfECGSamples = UInt16(payload[15]) | (UInt16(payload[16]) << 8)
    }
}

public struct EcgLabradorFlags: Equatable, Sendable {
    public let raw: UInt8
    public init(raw: UInt8) { self.raw = raw }

    public var enteringStateOne: Bool { raw & 0x01 != 0 }

    public var currentStateOne: Bool { raw & 0x02 != 0 }

    public var stateTransitionOneToTwo: Bool { raw & 0x04 != 0 }

    public var presence: Bool { raw & 0x08 != 0 }

    public var tokens: [String] {
        var out = [String]()
        if enteringStateOne { out.append("entering_state_1") }
        if currentStateOne { out.append("state_1") }
        if stateTransitionOneToTwo { out.append("transition_1_2") }
        if presence { out.append("presence") }
        let unknown = raw & ~0x0F
        if unknown != 0 { out.append(String(format: "unknown_bits_0x%02x", Int(unknown))) }
        return out
    }
}

public struct EcgUnreadableMask: Equatable, Sendable {
    public let raw: UInt8
    public init(raw: UInt8) { self.raw = raw }

    public var lowAmplitude: Bool { raw & 0x01 != 0 }
    public var significantNoise: Bool { raw & 0x02 != 0 }
    public var unstableSignal: Bool { raw & 0x04 != 0 }
    public var notEnoughData: Bool { raw & 0x08 != 0 }

    public var reasons: [String] {
        var out = [String]()
        if lowAmplitude { out.append("low_amplitude") }
        if significantNoise { out.append("significant_noise") }
        if unstableSignal { out.append("unstable_signal") }
        if notEnoughData { out.append("not_enough_data") }
        let unknown = raw & ~0x0F
        if unknown != 0 { out.append(String(format: "unknown_bits_0x%02x", Int(unknown))) }
        return out
    }
}

public struct LabradorR17: Equatable, Sendable {

    public let packetType: UInt8

    public let headerSecondary: UInt8
    public let sequence: UInt32
    public let strapSeconds: UInt32
    public let subseconds: UInt16
    public let signalQuality: EcgSignalQuality
    public let signalQualityRaw: UInt8
    public let flags: EcgLabradorFlags

    public let arrhythmiaCheckResult: EcgArrhythmiaCheckResult?
    public let arrhythmiaCheckResultRaw: UInt8
    public let classifierState: UInt8
    public let progress: EcgHeartKeyProgress
    public let unreadable: EcgUnreadableMask
    public let averageHR: UInt8
    public let liveHR: UInt8

    public let variabilityRaw: UInt16?
    public let reserved: UInt8
    public let sampleCount: UInt16
    public let samples: [Int16]

    public let tail: [UInt8]

    public init(packetType: UInt8, headerSecondary: UInt8, sequence: UInt32, strapSeconds: UInt32,
                subseconds: UInt16, signalQuality: EcgSignalQuality, signalQualityRaw: UInt8,
                flags: EcgLabradorFlags, arrhythmiaCheckResult: EcgArrhythmiaCheckResult?,
                arrhythmiaCheckResultRaw: UInt8, classifierState: UInt8, progress: EcgHeartKeyProgress,
                unreadable: EcgUnreadableMask, averageHR: UInt8, liveHR: UInt8, variabilityRaw: UInt16?,
                reserved: UInt8, sampleCount: UInt16, samples: [Int16], tail: [UInt8]) {
        self.packetType = packetType
        self.headerSecondary = headerSecondary
        self.sequence = sequence
        self.strapSeconds = strapSeconds
        self.subseconds = subseconds
        self.signalQuality = signalQuality
        self.signalQualityRaw = signalQualityRaw
        self.flags = flags
        self.arrhythmiaCheckResult = arrhythmiaCheckResult
        self.arrhythmiaCheckResultRaw = arrhythmiaCheckResultRaw
        self.classifierState = classifierState
        self.progress = progress
        self.unreadable = unreadable
        self.averageHR = averageHR
        self.liveHR = liveHR
        self.variabilityRaw = variabilityRaw
        self.reserved = reserved
        self.sampleCount = sampleCount
        self.samples = samples
        self.tail = tail
    }

    public var presence: Bool { flags.presence }

    public var isTerminal: Bool { progress.raw == 100 || classifierState == 2 }

    public var isInvalid: Bool { progress.raw == 255 }

}

public struct RawLabradorPacket: Equatable, Sendable {
    public let header: EcgStatusHeader

    public let rawECGDataRaw: [UInt8]
    public let numberOfLeadsOffSamples: UInt8
    public let leadsOffIRaw: [UInt16]
    public let leadsOffQRaw: [UInt16]
    public let padding: [UInt8]

    public var bytesPerSample: Int? {
        let n = Int(header.numberOfECGSamples)
        guard n > 0 else { return nil }
        return rawECGDataRaw.count / n
    }

    public init(header: EcgStatusHeader, rawECGDataRaw: [UInt8], numberOfLeadsOffSamples: UInt8,
                leadsOffIRaw: [UInt16], leadsOffQRaw: [UInt16], padding: [UInt8]) {
        self.header = header
        self.rawECGDataRaw = rawECGDataRaw
        self.numberOfLeadsOffSamples = numberOfLeadsOffSamples
        self.leadsOffIRaw = leadsOffIRaw
        self.leadsOffQRaw = leadsOffQRaw
        self.padding = padding
    }
}

public enum Whoop5Ecg {

    public static let headerLength = 17

    public static let puffinPayloadStart = 11

    public static let defaultMaxPadding = 3

    public static let selectWristCmd: UInt8 = 123

    public static let mainControlEcgDataGenerationCmd: UInt8 = 124

    public static let toggleSaveRawEcgCmd: UInt8 = 125

    public static let toggleRealtimeFilteredEcgCmd: UInt8 = 139

    public static let commandRevision: UInt8 = 0x01

    public enum WristSelection: UInt8, Equatable, Sendable, CaseIterable {
        case right = 1
        case left = 2

        public var token: String { self == .right ? "right" : "left" }
    }

    public enum ControlSignal: UInt8, Equatable, Sendable, CaseIterable {
        case stop = 1
        case start = 2

        public var token: String {
            switch self {
            case .stop: return "stop"
            case .start: return "start"
            }
        }
    }

    public static func commandPayload(arg: UInt8) -> [UInt8] { [commandRevision, arg] }

    public static func selectWristPayload(_ wrist: WristSelection) -> [UInt8] {
        commandPayload(arg: wrist.rawValue)
    }

    public static func togglePayload(on: Bool) -> [UInt8] {
        commandPayload(arg: on ? 1 : 0)
    }

    public static func controlPayload(_ signal: ControlSignal) -> [UInt8] {
        commandPayload(arg: signal.rawValue)
    }

    public static func commandFrame(cmd: UInt8, arg: UInt8, seq: UInt8) -> [UInt8] {
        puffinCommandFrame(cmd: cmd, seq: seq, payload: commandPayload(arg: arg))
    }

    public static func selectWristFrame(_ wrist: WristSelection, seq: UInt8) -> [UInt8] {
        commandFrame(cmd: selectWristCmd, arg: wrist.rawValue, seq: seq)
    }

    public static func toggleRealtimeFilteredEcgFrame(on: Bool, seq: UInt8) -> [UInt8] {
        commandFrame(cmd: toggleRealtimeFilteredEcgCmd, arg: on ? 1 : 0, seq: seq)
    }

    public static func toggleSaveRawEcgFrame(on: Bool, seq: UInt8) -> [UInt8] {
        commandFrame(cmd: toggleSaveRawEcgCmd, arg: on ? 1 : 0, seq: seq)
    }

    public static func mainControlEcgDataGenerationFrame(_ signal: ControlSignal, seq: UInt8) -> [UInt8] {
        commandFrame(cmd: mainControlEcgDataGenerationCmd, arg: signal.rawValue, seq: seq)
    }

    public static func requestsRealtimeData(cmd: UInt8, arg: UInt8) -> Bool {
        switch cmd {
        case toggleRealtimeFilteredEcgCmd:
            return arg != 0
        case mainControlEcgDataGenerationCmd:

            return arg == ControlSignal.start.rawValue
        default:
            return false
        }
    }

    public static func parseR17(inner: [UInt8], allowStored: Bool = false) -> LabradorR17? {
        guard inner.count >= r17FixedLength else { return nil }
        let type = inner[0]
        guard type == rawRecordType || (allowStored && type == storedRecordType) else { return nil }
        guard inner[1] == r17Revision else { return nil }
        let count = Int(u16le(inner, 24))
        guard count <= r17MaxSamples else { return nil }
        let end = r17SampleStart + count * 2
        guard inner.count >= end else { return nil }

        var samples = [Int16]()
        samples.reserveCapacity(count)
        for i in 0..<count {
            let off = r17SampleStart + i * 2
            samples.append(Int16(bitPattern: u16le(inner, off)))
        }
        let variability = u16le(inner, 21)
        let quality = inner[13]
        return LabradorR17(
            packetType: type,
            headerSecondary: inner[2],
            sequence: u32le(inner, 3),
            strapSeconds: u32le(inner, 7),
            subseconds: u16le(inner, 11),
            signalQuality: EcgSignalQuality(rawValue: quality) ?? .unknown,
            signalQualityRaw: quality,
            flags: EcgLabradorFlags(raw: inner[14]),
            arrhythmiaCheckResult: EcgArrhythmiaCheckResult(rawValue: inner[15]),
            arrhythmiaCheckResultRaw: inner[15],
            classifierState: inner[16],
            progress: EcgHeartKeyProgress(raw: inner[17]),
            unreadable: EcgUnreadableMask(raw: inner[18]),
            averageHR: inner[19],
            liveHR: inner[20],
            variabilityRaw: variability == r17VariabilityUnavailable ? nil : variability,
            reserved: inner[23],
            sampleCount: UInt16(count),
            samples: samples,
            tail: Array(inner[end...]))
    }

    private static func u16le(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func u32le(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    public static func r17FromFrame(_ frame: [UInt8], allowStored: Bool = false) -> LabradorR17? {

        guard let inner = innerPayload(frame, payloadStart: rawTypeOffset) else { return nil }
        return parseR17(inner: inner, allowStored: allowStored)
    }

    public static func decodeRaw(payload: [UInt8], bytesPerSample: Int) -> RawLabradorPacket? {
        guard bytesPerSample > 0, let header = EcgStatusHeader(payload: payload) else { return nil }
        let n = Int(header.numberOfECGSamples)

        let (blobLength, mulOverflow) = n.multipliedReportingOverflow(by: bytesPerSample)
        guard !mulOverflow else { return nil }
        let (rawEnd, addOverflow) = headerLength.addingReportingOverflow(blobLength)
        guard !addOverflow else { return nil }

        guard rawEnd >= headerLength, rawEnd < payload.count else { return nil }
        let leadsOffCount = Int(payload[rawEnd])
        let iStart = rawEnd + 1
        let qStart = iStart + leadsOffCount * 2
        let qEnd = qStart + leadsOffCount * 2
        guard qEnd <= payload.count else { return nil }

        var leadsOffI = [UInt16]()
        var leadsOffQ = [UInt16]()
        leadsOffI.reserveCapacity(leadsOffCount)
        leadsOffQ.reserveCapacity(leadsOffCount)
        for i in 0..<leadsOffCount {
            let io = iStart + i * 2
            let qo = qStart + i * 2
            leadsOffI.append(UInt16(payload[io]) | (UInt16(payload[io + 1]) << 8))
            leadsOffQ.append(UInt16(payload[qo]) | (UInt16(payload[qo + 1]) << 8))
        }
        return RawLabradorPacket(header: header,
                                 rawECGDataRaw: Array(payload[headerLength..<rawEnd]),
                                 numberOfLeadsOffSamples: payload[rawEnd],
                                 leadsOffIRaw: leadsOffI,
                                 leadsOffQRaw: leadsOffQ,
                                 padding: Array(payload[qEnd...]))
    }

    public static func rawBytesPerSampleCandidates(payload: [UInt8],
                                                   widths: [Int] = [1, 2, 3, 4],
                                                   maxPadding: Int = defaultMaxPadding) -> [Int] {
        widths.filter { width in
            guard let packet = decodeRaw(payload: payload, bytesPerSample: width) else { return false }
            return packet.padding.count <= maxPadding
        }
    }

    public static func decodeRaw(payload: [UInt8],
                                 widths: [Int] = [1, 2, 3, 4],
                                 maxPadding: Int = defaultMaxPadding) -> RawLabradorPacket? {
        let candidates = rawBytesPerSampleCandidates(payload: payload, widths: widths, maxPadding: maxPadding)
        guard candidates.count == 1 else { return nil }
        return decodeRaw(payload: payload, bytesPerSample: candidates[0])
    }

    public static func decodeRawFrame(_ frame: [UInt8], bytesPerSample: Int,
                                      payloadStart: Int = puffinPayloadStart) -> RawLabradorPacket? {
        guard let payload = innerPayload(frame, payloadStart: payloadStart) else { return nil }
        return decodeRaw(payload: payload, bytesPerSample: bytesPerSample)
    }

    public static let rawRecordLength = 240

    public static let rawTypeOffset = 8

    public static let rawRecordType: UInt8 = 43

    public static let storedRecordType: UInt8 = 47

    public static let r17Revision: UInt8 = 17

    public static let r17FixedLength = 26

    public static let r17SampleStart = 26

    public static let r17MaxSamples = 100

    public static let r17VariabilityUnavailable: UInt16 = 0xffff

    public static let rawBodyStart = 24

    public static let rawWaveformStart = 34

    public static let rawBodyEnd = 236

    public static let samplesPerRawRecord = (rawBodyEnd - rawWaveformStart) / 2

    public static let rawBodyActiveNonZeroBytes = 20

    public static func isRealtimeRawRecord(_ frame: [UInt8]) -> Bool {
        frame.count == rawRecordLength && frame[rawTypeOffset] == rawRecordType
    }

    public static func realtimeRawSamples(_ frame: [UInt8]) -> [Int]? {
        guard isRealtimeRawRecord(frame) else { return nil }
        var out = [Int]()
        out.reserveCapacity(samplesPerRawRecord)
        var i = rawWaveformStart
        while i + 1 < rawBodyEnd {
            let raw = Int(frame[i]) | (Int(frame[i + 1]) << 8)
            out.append(raw >= 0x8000 ? raw - 0x10000 : raw)
            i += 2
        }
        return out
    }

    public static func realtimeRawBodyNonZeroBytes(_ frame: [UInt8]) -> Int? {
        guard isRealtimeRawRecord(frame) else { return nil }
        var n = 0
        for i in rawBodyStart..<rawBodyEnd where frame[i] != 0 { n += 1 }
        return n
    }

    public static func realtimeRawSignalPresent(_ frame: [UInt8]) -> Bool? {
        guard let n = realtimeRawBodyNonZeroBytes(frame) else { return nil }
        return n > rawBodyActiveNonZeroBytes
    }

    public static func innerPayload(_ frame: [UInt8], payloadStart: Int = puffinPayloadStart) -> [UInt8]? {
        let check = verifyFrame(frame, family: .whoop5)
        guard check.ok, let declaredLength = check.length else { return nil }
        let payloadEnd = declaredLength + 8 - 4
        guard payloadStart >= 0, payloadEnd <= frame.count, payloadStart < payloadEnd else { return nil }
        return Array(frame[payloadStart..<payloadEnd])
    }
}
