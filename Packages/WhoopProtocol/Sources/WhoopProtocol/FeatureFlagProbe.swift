import Foundation

public enum FeatureFlagProbe {

    public static let startKeyExchangeCmd: UInt8 = 117

    public static let sendNextFlagCmd: UInt8 = 118

    public static let requestBody: [UInt8] = [0x01]

    public static let maxFlags = 128

    public static let maxKeyLength = 32

    public static let startDeviceConfigKeyExchangeCmd: UInt8 = 115

    public static let sendNextDeviceConfigCmd: UInt8 = 116

    public static let maxConsecutiveEmptySlots = 8

    public static let countOvershootAllowance = 4

    public static let maxRawHexBytes = 64

    public struct Namespace: Equatable, Sendable {
        public let startCmd: UInt8
        public let nextCmd: UInt8
        public let startLabel: String
        public let nextLabel: String

        public let title: String

        public let noun: String

        public let entryNoun: String

        public let listHeading: String
        public init(startCmd: UInt8, nextCmd: UInt8, startLabel: String, nextLabel: String,
                    title: String, noun: String, entryNoun: String, listHeading: String) {
            self.startCmd = startCmd
            self.nextCmd = nextCmd
            self.startLabel = startLabel
            self.nextLabel = nextLabel
            self.title = title
            self.noun = noun
            self.entryNoun = entryNoun
            self.listHeading = listHeading
        }
    }

    public static let featureFlagNamespace = Namespace(
        startCmd: startKeyExchangeCmd, nextCmd: sendNextFlagCmd,
        startLabel: "START_FF_KEY_EXCHANGE", nextLabel: "SEND_NEXT_FF",
        title: "FEATURE-FLAG ENUMERATION PROBE", noun: "feature-flag", entryNoun: "flag",
        listHeading: "Flags")

    public static let deviceConfigNamespace = Namespace(
        startCmd: startDeviceConfigKeyExchangeCmd, nextCmd: sendNextDeviceConfigCmd,
        startLabel: "START_DEVICE_CONFIG_KEY_EXCHANGE", nextLabel: "SEND_NEXT_DEVICE_CONFIG",
        title: "DEVICE-CONFIG ENUMERATION PROBE", noun: "device-config", entryNoun: "config key",
        listHeading: "Keys")

    public enum StopCode: String, Equatable, Sendable {

        case endMarker

        case emptySlotCursorParked

        case emptySlotRunCap

        case stepCap

        case announcedCountOvershoot

        case timeout

        case unsupported

        case parseFailure
    }

    public enum ParseFailure: String, Error, Equatable, Sendable {

        case crc

        case envelope

        case wrongCommand

        case truncated
    }

    public struct StartResponse: Equatable, Sendable {

        public let resultCode: Int?

        public let revision: Int

        public let count: Int

        public let record: [UInt8]
        public init(resultCode: Int?, revision: Int, count: Int, record: [UInt8] = []) {
            self.resultCode = resultCode
            self.revision = revision
            self.count = count
            self.record = record
        }

        public var countIsPlausible: Bool { count > 0 && count <= FeatureFlagProbe.maxFlags }

        public var singleByteCount: Int? { record.count >= 2 ? Int(record[1]) : nil }

        public var countHighByte: Int? { record.count >= 3 ? Int(record[2]) : nil }

        public var countReadingsAgree: Bool { countHighByte == 0 }
    }

    public struct NextResponse: Equatable, Sendable {
        public let resultCode: Int?
        public let revision: Int

        public let index: Int

        public let validKey: Bool

        public let key: String?

        public let record: [UInt8]
        public init(resultCode: Int?, revision: Int, index: Int, validKey: Bool, key: String?,
                    record: [UInt8] = []) {
            self.resultCode = resultCode
            self.revision = revision
            self.index = index
            self.validKey = validKey
            self.key = key
            self.record = record
        }

        public var isExhausted: Bool { index == 0xFF }

        public var isEmptySlot: Bool { !validKey && index != 0xFF }

        public var isSkippable: Bool { validKey && index != 0xFF && key == nil }
    }

    public static func parseStart(frame: [UInt8], family: DeviceFamily,
                                  expecting: UInt8 = startKeyExchangeCmd)
        -> Result<StartResponse, ParseFailure> {
        switch record(frame: frame, family: family, expecting: expecting) {
        case .failure(let f): return .failure(f)
        case .success(let r):
            guard r.record.count >= 3 else { return .failure(.truncated) }
            let count = Int(r.record[1]) | (Int(r.record[2]) << 8)
            return .success(StartResponse(resultCode: r.resultCode, revision: Int(r.record[0]),
                                          count: count, record: r.record))
        }
    }

    public static func parseNext(frame: [UInt8], family: DeviceFamily,
                                 expecting: UInt8 = sendNextFlagCmd)
        -> Result<NextResponse, ParseFailure> {
        switch record(frame: frame, family: family, expecting: expecting) {
        case .failure(let f): return .failure(f)
        case .success(let r):

            guard r.record.count >= 2 else { return .failure(.truncated) }
            let revision = Int(r.record[0])
            let index = Int(r.record[1])
            let validKey = r.record.count >= 3 ? r.record[2] != 0 : false
            let key = r.record.count >= 4 ? asciiKey(Array(r.record[3...])) : nil
            return .success(NextResponse(resultCode: r.resultCode, revision: revision, index: index,
                                         validKey: validKey, key: key, record: r.record))
        }
    }

    private struct Extracted {
        let record: [UInt8]
        let resultCode: Int?
    }

    private static func record(frame: [UInt8], family: DeviceFamily,
                               expecting: UInt8) -> Result<Extracted, ParseFailure> {

        guard verifyFrame(frame, family: family).ok else { return .failure(.crc) }
        let typeOff = family == .whoop5 ? 8 : 4
        let cmdOff = typeOff + 2
        guard frame.count > cmdOff + 4 else { return .failure(.envelope) }
        guard frame[typeOff] == commandResponseType else { return .failure(.envelope) }
        guard frame[cmdOff] == expecting else { return .failure(.wrongCommand) }
        let payStart = cmdOff + 1
        let payEnd = frame.count - 4
        guard payEnd > payStart else { return .failure(.truncated) }
        let pay = Array(frame[payStart..<payEnd])

        guard pay.count > responseHeaderBytes else { return .failure(.truncated) }
        let resultCode: Int? = family == .whoop5 ? Int(pay[1]) : nil
        return .success(Extracted(record: Array(pay[responseHeaderBytes...]), resultCode: resultCode))
    }

    static let commandResponseType: UInt8 = 36

    static let responseHeaderBytes = 2

    static func asciiKey(_ bytes: [UInt8]) -> String? {
        var out: [UInt8] = []
        for b in bytes {
            if b == 0 { break }
            guard (32...126).contains(b) else { return nil }
            out.append(b)
            if out.count > maxKeyLength { return nil }
        }
        return out.isEmpty ? nil : String(decoding: out, as: UTF8.self)
    }

    public static func hex(_ bytes: [UInt8]) -> String {
        if bytes.isEmpty { return "(empty)" }
        let shown = bytes.prefix(maxRawHexBytes)
        var out = shown.map { String(format: "%02x", $0) }.joined(separator: " ")
        if bytes.count > maxRawHexBytes { out += " … (\(bytes.count) bytes total)" }
        return out
    }

    static func resultLabel(_ code: Int) -> String {
        switch code {
        case 0: return "FAILURE"
        case 1: return "SUCCESS"
        case 2: return "PENDING"
        case 3: return "UNSUPPORTED"
        default: return "result\(code)"
        }
    }
}

public struct FeatureFlagProbeReport: Equatable, Sendable {

    public let family: DeviceFamily

    public let namespace: FeatureFlagProbe.Namespace

    public private(set) var keys: [String] = []

    public private(set) var trace: [String] = []

    public private(set) var steps = 0

    public private(set) var reportedCount: Int?

    public private(set) var reportedCountSingleByte: Int?

    public private(set) var reportedCountHighByte: Int?

    public private(set) var startResult: Int?

    public private(set) var skipped = 0

    public private(set) var emptySlots = 0

    public private(set) var sawEmptySlot = false

    public private(set) var sawEndMarker = false

    public private(set) var endMarkerAlsoCarriedInvalidFlag = false

    public private(set) var repliesAfterFirstEmptySlot = 0

    public private(set) var keysAfterFirstEmptySlot = 0

    public private(set) var validEntriesAfterFirstEmptySlot = 0

    public private(set) var repliesPastAnnouncedCount = 0

    public private(set) var stopReason: String?

    public private(set) var stopCode: FeatureFlagProbe.StopCode?

    public var hasStopped: Bool { stopCode != nil }

    private var lastIndex: Int?

    private var consecutiveEmptySlots = 0

    public init(family: DeviceFamily,
                namespace: FeatureFlagProbe.Namespace = FeatureFlagProbe.featureFlagNamespace) {
        self.family = family
        self.namespace = namespace
    }

    public mutating func noteStart(_ r: FeatureFlagProbe.StartResponse) {
        reportedCount = r.count
        reportedCountSingleByte = r.singleByteCount
        reportedCountHighByte = r.countHighByte
        startResult = r.resultCode
        var line = "\(namespace.startLabel)(\(namespace.startCmd)) → revision=\(r.revision) count=\(r.count)"
        if let c = r.resultCode { line += " result=\(FeatureFlagProbe.resultLabel(c))(\(c))" }
        line += " raw=\(FeatureFlagProbe.hex(r.record))"
        if !r.countIsPlausible {
            line += "  ⚠︎ count outside 1…\(FeatureFlagProbe.maxFlags) — treated as unknown, the walk still stops on the strap's own end marker"
        }
        trace.append(line)
        if let c = r.resultCode, c == 3 {
            stopReason = "strap refused \(namespace.startLabel)(\(namespace.startCmd)) with UNSUPPORTED(3)"
            stopCode = .unsupported
        }
    }

    @discardableResult
    public mutating func noteNext(_ r: FeatureFlagProbe.NextResponse) -> Bool {
        steps += 1
        if sawEmptySlot { repliesAfterFirstEmptySlot += 1 }
        var line = "\(namespace.nextLabel)(\(namespace.nextCmd)) → index=\(r.index) validKey=\(r.validKey)"
        if let k = r.key { line += " key=\"\(k)\"" }
        if let c = r.resultCode { line += " result=\(FeatureFlagProbe.resultLabel(c))(\(c))" }
        line += " raw=\(FeatureFlagProbe.hex(r.record))"
        trace.append(line)

        if let c = r.resultCode, c == 3 {
            stopReason = "strap refused \(namespace.nextLabel)(\(namespace.nextCmd)) with UNSUPPORTED(3)"
            stopCode = .unsupported
            return false
        }

        if r.isExhausted {
            sawEndMarker = true
            if !r.validKey {
                endMarkerAlsoCarriedInvalidFlag = true
                trace[trace.count - 1] += "  (index=0xFF AND validKey=0 on the same reply — both terminator conditions at once)"
            }
            stopReason = "cursor exhausted (index 0xFF)"
            stopCode = .endMarker
            return false
        }

        if r.isEmptySlot {
            let parked = (lastIndex == r.index)
            lastIndex = r.index
            emptySlots += 1
            consecutiveEmptySlots += 1
            let runLength = consecutiveEmptySlots
            sawEmptySlot = true
            trace[trace.count - 1] += "  (validKey=0 without the 0xFF marker — treated as an EMPTY SLOT, walk continues)"
            if parked {

                stopReason = "validKey=0 repeated at index \(r.index) without advancing — the cursor is "
                    + "parked, so on this firmware validKey=0 IS a terminator"
                stopCode = .emptySlotCursorParked
                return false
            }
            if runLength >= FeatureFlagProbe.maxConsecutiveEmptySlots {
                stopReason = "\(runLength) consecutive validKey=0 replies (cap "
                    + "\(FeatureFlagProbe.maxConsecutiveEmptySlots)) — a CLIENT-side bound, not the strap's"
                stopCode = .emptySlotRunCap
                return false
            }
        } else {
            lastIndex = r.index
            consecutiveEmptySlots = 0
            if sawEmptySlot { validEntriesAfterFirstEmptySlot += 1 }
            if r.isSkippable {

                skipped += 1
                trace[trace.count - 1] += "  (name did not decode — skipped, walk continues)"
            }
            if let k = r.key, !keys.contains(k) {
                keys.append(k)
                if sawEmptySlot { keysAfterFirstEmptySlot += 1 }
            }
        }

        if steps >= FeatureFlagProbe.maxFlags {
            stopReason = "safety cap of \(FeatureFlagProbe.maxFlags) replies reached"
            stopCode = .stepCap
            return false
        }

        if let count = reportedCount, count > 0, count <= FeatureFlagProbe.maxFlags {
            if steps > count { repliesPastAnnouncedCount = steps - count }
            if steps >= count + FeatureFlagProbe.countOvershootAllowance {
                stopReason = "walked the \(count) entries the strap announced plus "
                    + "\(FeatureFlagProbe.countOvershootAllowance) more — a CLIENT-side bound; the strap "
                    + "never sent an end marker, so the list is not known to end here"
                stopCode = .announcedCountOvershoot
                return false
            }
        }
        return true
    }

    public mutating func noteFailure(_ f: FeatureFlagProbe.ParseFailure, command: Int,
                                     frame: [UInt8] = []) {
        let why: String
        switch f {
        case .crc:          why = "CRC failed — frame rejected (never decoded)"
        case .envelope:     why = "not a COMMAND_RESPONSE envelope"
        case .wrongCommand: why = "COMMAND_RESPONSE for a different command"
        case .truncated:    why = "record too short for the documented layout"
        }
        var line = "cmd \(command) reply not decoded: \(why)"
        if !frame.isEmpty { line += " raw frame=\(FeatureFlagProbe.hex(frame))" }
        trace.append(line)
        if stopReason == nil {
            stopReason = why
            stopCode = .parseFailure
        }
    }

    public mutating func noteTimeout(command: Int, seconds: Int) {
        trace.append("no COMMAND_RESPONSE for opcode \(command) within \(seconds)s")
        if stopReason == nil {
            stopReason = "strap served no reply to opcode \(command) within \(seconds)s"
            stopCode = .timeout
        }
    }

    public var terminatorFinding: String {
        if sawEmptySlot && (validEntriesAfterFirstEmptySlot > 0 || sawEndMarker) {
            var s = "DECISIVE — validKey=0 is an EMPTY/RETIRED SLOT on this firmware, not the end of the "
            s += "list: the strap served \(repliesAfterFirstEmptySlot) further repl(ies) after the first "
            s += "validKey=0"
            if validEntriesAfterFirstEmptySlot > 0 {
                s += ", \(validEntriesAfterFirstEmptySlot) of them flagged validKey=1"
            }
            if keysAfterFirstEmptySlot > 0 { s += ", naming \(keysAfterFirstEmptySlot) more key(s)" }
            if sawEndMarker { s += ", and ended on the index=0xFF marker" }
            s += ". A walk that stopped on validKey=0 would have been truncated here."
            return s
        }
        if stopCode == .emptySlotCursorParked {

            return "DECISIVE — validKey=0 is a TERMINATOR on this firmware: the next request returned the "
                + "same index with validKey=0 again, so the cursor does not advance past it, so this walk "
                + "cannot see anything beyond. Whether the list truly ends here is not separable from a "
                + "firmware whose cursor parks on an empty slot."
        }
        if sawEmptySlot {
            return "INCONCLUSIVE — validKey=0 was served and the walk continued past it, but a client-side "
                + "bound ended the run before the strap did. Nothing here separates 'end of list' from "
                + "'empty slot'."
        }
        if sawEndMarker && endMarkerAlsoCarriedInvalidFlag {
            return "AMBIGUOUS — the walk ended on a reply carrying index=0xFF AND validKey=0 together, so "
                + "both terminator conditions fired at once and this run cannot say which one the firmware "
                + "meant."
        }
        if sawEndMarker {
            return "index=0xFF ended the walk with validKey still true on the same reply, so the 0xFF "
                + "marker alone terminates. validKey=0 was never served, so it is untested here."
        }
        return "NO TERMINATOR OBSERVED — neither validKey=0 nor index=0xFF was served in \(steps) "
            + "repl(ies); the walk ended on a CLIENT-side bound, so the strap's list is not known to end "
            + "where this report stops."
    }

    public var countFinding: String? {
        guard let count = reportedCount else { return nil }
        var s = "u16 LE read = \(count)"
        if let single = reportedCountSingleByte, let high = reportedCountHighByte {
            s += "; single-byte read = \(single) (high byte "
                + String(format: "0x%02x", high) + ")"
            s += high == 0
                ? " — the two readings AGREE, so this reply does not establish the field's width"
                : " — the two readings DISAGREE; the walk uses the u16 value and plausibility-checks it"
        }
        s += ". Keys yielded: \(keys.count)"
        if skipped > 0 { s += " (+\(skipped) undecodable)" }
        if emptySlots > 0 { s += " (+\(emptySlots) empty slot(s))" }
        let accounted = keys.count + skipped + emptySlots
        if accounted != count {
            s += " — MISMATCH against the announced \(count)"
        }
        if repliesPastAnnouncedCount > 0 {
            s += ". The strap kept answering \(repliesPastAnnouncedCount) repl(ies) past its own announced "
                + "count."
        }
        return s
    }

    public func render() -> String {
        let fam = family == .whoop5 ? "WHOOP 5/MG" : "WHOOP 4.0"
        var sb = "#761 \(namespace.title) — \(fam)\n"
        sb += "Read-only: \(namespace.startLabel)(\(namespace.startCmd)) + "
        sb += "\(namespace.nextLabel)(\(namespace.nextCmd)). No value is written; "
        sb += "SET_FF_VALUE(120) and SET_DEVICE_CONFIG_VALUE(119) are never sent from this path.\n"
        sb += "\nVerdict: \(verdict)\n"
        if let stopReason { sb += "Stopped: \(stopReason)\n" }
        if let stopCode { sb += "Stop code: \(stopCode.rawValue)\n" }
        sb += "Terminator: \(terminatorFinding)\n"
        if let countFinding { sb += "Announced count: \(countFinding)\n" }
        sb += "\n\(namespace.listHeading) reported by the strap (\(keys.count)"
        if let reportedCount { sb += " of \(reportedCount) announced" }
        if skipped > 0 { sb += ", \(skipped) name(s) did not decode and were skipped" }
        if emptySlots > 0 { sb += ", \(emptySlots) validKey=0 slot(s) stepped over" }
        sb += "):\n"
        if keys.isEmpty {
            sb += "  (none)\n"
        } else {
            for (i, k) in keys.enumerated() { sb += String(format: "  %2d. ", i + 1) + k + "\n" }
        }
        sb += "\nExchange:\n"
        for line in trace { sb += "  " + line + "\n" }
        return sb
    }

    private var announcedFlags: String {
        let n = reportedCount ?? 0
        let plausible = n > 0 && n <= FeatureFlagProbe.maxFlags
        return plausible ? "\(n) \(namespace.entryNoun)(s)" : "an implausible \(n) \(namespace.entryNoun)(s)"
    }

    public var verdict: String {
        if let startResult, startResult == 3 {
            return "opcode \(namespace.startCmd) REJECTED by firmware (UNSUPPORTED) — this strap does not serve the enumerate verb"
        }
        if keys.isEmpty && reportedCount == nil {
            return "no usable reply — the enumerate path is unconfirmed on this firmware"
        }

        if keys.isEmpty && skipped > 0 {
            return "strap named \(skipped) \(namespace.entryNoun)(s), none of which decoded as printable ASCII within "
                + "\(FeatureFlagProbe.maxKeyLength) chars — this is our parser rejecting them, NOT the "
                + "strap serving blanks; see the trace for the raw replies"
        }

        if keys.isEmpty && steps == 0 {

            return "strap announced \(announcedFlags); no \(namespace.nextLabel)(\(namespace.nextCmd)) "
                + "reply was decoded — the key list was never read (inconclusive)"
        }
        if keys.isEmpty {

            return "strap announced \(announcedFlags) but named none"
        }
        var s = "enumerated \(keys.count) \(namespace.noun) key name(s)"
        if skipped > 0 { s += "; \(skipped) further name(s) did not decode" }

        if stopCode == .stepCap || stopCode == .announcedCountOvershoot || stopCode == .emptySlotRunCap {
            s += " — INCOMPLETE: the walk ended on a client-side bound, not on the strap's own end marker"
        }
        return s
    }
}
