import Foundation

public enum DeviceConfigReadProbe {

    public static let getDeviceConfigValueCmd: UInt8 = 121

    public static let getFeatureFlagValueCmd: UInt8 = 128

    public static let setDeviceConfigValueCmd: UInt8 = 119

    public static let setFeatureFlagValueCmd: UInt8 = 120

    public static let readOnlyOpcodes: Set<UInt8> = [getDeviceConfigValueCmd, getFeatureFlagValueCmd]

    public static let writeOpcodes: Set<UInt8> = [setDeviceConfigValueCmd, setFeatureFlagValueCmd]

    public static func isReadOnlyOpcode(_ opcode: UInt8) -> Bool { readOnlyOpcodes.contains(opcode) }

    public static let nameFieldBytes = 32

    public static let maxSteps = 64

    public static let deviceConfigDiscoveryKey = "whoop_live_hr_in_adv_ind_pkt"

    public static func knownFlagKeys(for family: DeviceFamily) -> [String] {
        let existing = Whoop5Config.enableR22Sequence.map(\.name)
        guard family == .whoop5 else { return existing }
        return existing + [
            "enable_r22_v9_packets",
            "enable_frizzle_burst_mode",
            "ir_1x_enable",
            "enable_rocky2",
        ]
    }

    public static let oxygenCandidateKeys: [String] = [
        "enable_spo2",
        "enable_spo2_packets",
        "spo2_enable",
        "enable_blood_oxygen",
        "blood_oxygen_enable",
        "enable_pulse_ox",
        "enable_oxygen_packets",
        "spo2_subscription_enabled",
    ]

    public static func requestBody(key: String) -> [UInt8] {
        var body = [UInt8](repeating: 0, count: nameFieldBytes)
        let bytes = Array(key.utf8)
        for i in 0..<min(nameFieldBytes, bytes.count) { body[i] = bytes[i] }
        return [0x01] + body
    }

    public enum ParseFailure: String, Error, Equatable, Sendable {

        case crc

        case envelope

        case wrongCommand

        case truncated
    }

    public struct ValueResponse: Equatable, Sendable {

        public let resultCode: Int?

        public let record: [UInt8]

        public init(resultCode: Int?, record: [UInt8]) {
            self.resultCode = resultCode
            self.record = record
        }

        public var isUnsupported: Bool { resultCode == 3 }

        public var isFailure: Bool { resultCode == 0 }

        public var recordHex: String { DeviceConfigReadProbe.hex(record) }

        public func echoOffset(of key: String) -> Int? {
            let needle = Array(key.utf8)
            guard !needle.isEmpty, needle.count <= DeviceConfigReadProbe.nameFieldBytes else { return nil }
            let field = DeviceConfigReadProbe.nameFieldBytes
            guard record.count >= field else { return nil }
            for start in 0...(record.count - field) {
                var matched = true
                for i in 0..<needle.count where record[start + i] != needle[i] { matched = false; break }
                guard matched else { continue }

                var padded = true
                for i in needle.count..<field where record[start + i] != 0 { padded = false; break }
                if padded { return start }
            }
            return nil
        }

        public func value(for key: String) -> UInt8? {
            guard let off = echoOffset(of: key) else { return nil }
            let valueIndex = off + DeviceConfigReadProbe.nameFieldBytes
            guard valueIndex < record.count else { return nil }
            guard valueIndex + 1 == record.count || record[valueIndex + 1] == 0 else { return nil }
            return record[valueIndex]
        }
    }

    public static func parse(frame: [UInt8], family: DeviceFamily,
                             expecting: UInt8) -> Result<ValueResponse, ParseFailure> {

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
        return .success(ValueResponse(resultCode: resultCode, record: Array(pay[responseHeaderBytes...])))
    }

    static let commandResponseType: UInt8 = 36

    static let responseHeaderBytes = 2

    static func hex(_ bytes: [UInt8]) -> String {
        let shown = bytes.prefix(maxHexBytes)
        var out = shown.map { String(format: "%02x", $0) }.joined(separator: " ")
        if bytes.count > maxHexBytes { out += " … (\(bytes.count) bytes)" }
        return out.isEmpty ? "(empty)" : out
    }

    static let maxHexBytes = 48

    static func padded(_ s: String, to width: Int) -> String {
        s.count >= width ? s : s + String(repeating: " ", count: width - s.count)
    }

    static func valueLabel(_ v: UInt8) -> String {
        (32...126).contains(v) ? "'\(Character(UnicodeScalar(v)))' (0x\(String(format: "%02x", v)))"
                               : "0x\(String(format: "%02x", v))"
    }
}

public struct DeviceConfigReadProbeReport: Equatable, Sendable {

    public enum Group: String, Equatable, Sendable {

        case discovery

        case knownFlag

        case candidate
    }

    public struct Step: Equatable, Sendable {
        public let opcode: UInt8
        public let key: String
        public let group: Group
        public init(opcode: UInt8, key: String, group: Group) {
            self.opcode = opcode
            self.key = key
            self.group = group
        }
    }

    public enum VerbStatus: String, Equatable, Sendable {
        case untried

        case answered

        case unsupported

        case silent

        case undecodable
    }

    public struct Reading: Equatable, Sendable {
        public let group: Group
        public let opcode: UInt8
        public let key: String

        public let value: UInt8?
        public let resultCode: Int?
        public let recordHex: String
        public init(group: Group, opcode: UInt8, key: String, value: UInt8?,
                    resultCode: Int?, recordHex: String) {
            self.group = group
            self.opcode = opcode
            self.key = key
            self.value = value
            self.resultCode = resultCode
            self.recordHex = recordHex
        }
    }

    public let family: DeviceFamily

    public let knownFlagKeys: [String]

    public let candidateKeys: [String]

    public private(set) var featureFlagVerb: VerbStatus = .untried

    public private(set) var deviceConfigVerb: VerbStatus = .untried

    public private(set) var readings: [Reading] = []

    public private(set) var trace: [String] = []

    public private(set) var steps = 0

    public private(set) var stopReason: String?

    private var silenceWindow: [UInt8: Int] = [:]

    private var phase = 0
    private var cursor = 0

    private var attempted: Set<String> = []

    public init(family: DeviceFamily, knownFlagKeys: [String], candidateKeys: [String]) {
        self.family = family
        self.knownFlagKeys = knownFlagKeys
        self.candidateKeys = candidateKeys
    }

    public mutating func nextStep() -> Step? {
        guard steps < DeviceConfigReadProbe.maxSteps else {
            stopReason = stopReason ?? "safety cap of \(DeviceConfigReadProbe.maxSteps) round-trips reached"
            phase = 3
            return nil
        }
        while phase < 3 {
            if let step = stepInCurrentPhase() {
                cursor += 1
                let id = "\(step.opcode):\(step.key)"
                if attempted.contains(id) { continue }
                attempted.insert(id)
                steps += 1
                return step
            }
            phase += 1
            cursor = 0
        }
        return nil
    }

    private func stepInCurrentPhase() -> Step? {
        switch phase {
        case 0:

            let plan: [Step] = [
                Step(opcode: DeviceConfigReadProbe.getFeatureFlagValueCmd,
                     key: knownFlagKeys.first ?? DeviceConfigReadProbe.deviceConfigDiscoveryKey,
                     group: .discovery),
                Step(opcode: DeviceConfigReadProbe.getDeviceConfigValueCmd,
                     key: DeviceConfigReadProbe.deviceConfigDiscoveryKey,
                     group: .discovery),
            ]
            guard cursor < plan.count else { return nil }
            return plan[cursor]
        case 1:

            guard let verb = verbForFlags(), cursor < knownFlagKeys.count else { return nil }
            return Step(opcode: verb, key: knownFlagKeys[cursor], group: .knownFlag)
        case 2:

            guard let verb = verbForCandidates(), cursor < candidateKeys.count else { return nil }
            return Step(opcode: verb, key: candidateKeys[cursor], group: .candidate)
        default:
            return nil
        }
    }

    private func verbForFlags() -> UInt8? {
        if featureFlagVerb == .answered { return DeviceConfigReadProbe.getFeatureFlagValueCmd }
        if deviceConfigVerb == .answered { return DeviceConfigReadProbe.getDeviceConfigValueCmd }
        return nil
    }

    private func verbForCandidates() -> UInt8? {
        if deviceConfigVerb == .answered { return DeviceConfigReadProbe.getDeviceConfigValueCmd }
        if featureFlagVerb == .answered { return DeviceConfigReadProbe.getFeatureFlagValueCmd }
        return nil
    }

    public mutating func noteReply(_ r: DeviceConfigReadProbe.ValueResponse, for step: Step) {
        setStatus(r.isUnsupported ? .unsupported : .answered, for: step.opcode)

        let value = r.resultCode == nil || r.resultCode == 1 ? r.value(for: step.key) : nil
        readings.append(Reading(group: step.group, opcode: step.opcode, key: step.key, value: value,
                                resultCode: r.resultCode, recordHex: r.recordHex))
        var line = "\(DeviceConfigReadProbeReport.opcodeLabel(step.opcode)) key=\"\(step.key)\""
        if let c = r.resultCode { line += " → result=\(FeatureFlagProbe.resultLabel(c))(\(c))" } else { line += " →" }
        if let v = value { line += " value=\(DeviceConfigReadProbe.valueLabel(v))" }
        line += " record=[\(r.recordHex)]"
        trace.append(line)
    }

    public mutating func noteFailure(_ f: DeviceConfigReadProbe.ParseFailure, for step: Step) {
        let why: String
        switch f {
        case .crc:          why = "CRC failed — frame rejected (never decoded)"
        case .envelope:     why = "not a COMMAND_RESPONSE envelope"
        case .wrongCommand: why = "COMMAND_RESPONSE for a different command"
        case .truncated:    why = "record too short to hold a response"
        }
        setStatus(.undecodable, for: step.opcode)
        trace.append("\(DeviceConfigReadProbeReport.opcodeLabel(step.opcode)) key=\"\(step.key)\" reply not decoded: \(why)")
        stopReason = stopReason ?? why
    }

    public mutating func noteTimeout(for step: Step, seconds: Int) {
        silenceWindow[step.opcode] = seconds
        setStatus(.silent, for: step.opcode)
        trace.append("\(DeviceConfigReadProbeReport.opcodeLabel(step.opcode)) key=\"\(step.key)\" → no COMMAND_RESPONSE within \(seconds)s")
    }

    private mutating func setStatus(_ s: VerbStatus, for opcode: UInt8) {
        if opcode == DeviceConfigReadProbe.getFeatureFlagValueCmd {
            if featureFlagVerb == .untried || featureFlagVerb == .answered { featureFlagVerb = s }
        } else if opcode == DeviceConfigReadProbe.getDeviceConfigValueCmd {
            if deviceConfigVerb == .untried || deviceConfigVerb == .answered { deviceConfigVerb = s }
        }
    }

    static func opcodeLabel(_ opcode: UInt8) -> String {
        opcode == DeviceConfigReadProbe.getDeviceConfigValueCmd
            ? "GET_DEVICE_CONFIG_VALUE(121)" : "GET_FF_VALUE(128)"
    }

    private func outcome(_ status: VerbStatus, for opcode: UInt8) -> String {
        switch status {
        case .untried:     return "not asked"
        case .answered:    return "answered"
        case .unsupported: return "refused by firmware (UNSUPPORTED)"
        case .silent:
            guard let seconds = silenceWindow[opcode] else { return "served no reply — unconfirmed" }
            return "served no reply in \(seconds)s — unconfirmed"
        case .undecodable: return "replied but the frame did not decode — unconfirmed"
        }
    }

    public var verdict: String {
        let answered = [featureFlagVerb, deviceConfigVerb].filter { $0 == .answered }.count
        if answered == 0 {
            if featureFlagVerb == .unsupported && deviceConfigVerb == .unsupported {
                return "neither GET_FF_VALUE(128) nor GET_DEVICE_CONFIG_VALUE(121) is served by this "
                    + "firmware — rejected as UNSUPPORTED"
            }
            let ff = outcome(featureFlagVerb, for: DeviceConfigReadProbe.getFeatureFlagValueCmd)
            let dc = outcome(deviceConfigVerb, for: DeviceConfigReadProbe.getDeviceConfigValueCmd)
            return "no read verb answered — GET_FF_VALUE(128) \(ff); GET_DEVICE_CONFIG_VALUE(121) \(dc)"
        }
        let named = readings.filter { $0.value != nil }.count
        if named == 0 {

            if readings.allSatisfy({ $0.resultCode != nil && $0.resultCode != 1 }) {
                return "\(answered) of 2 read verbs answered, but no reply reported success; no value is claimed"
            }
            return "\(answered) of 2 read verbs answered, but no successful reply carried a verified key/value pair; no value is claimed"
        }
        return "\(answered) of 2 read verbs answered; read \(named) config value(s)"
    }

    public func render() -> String {
        let fam = family == .whoop5 ? "WHOOP 5/MG" : "WHOOP 4.0"
        var sb = "#103 DEVICE-CONFIG READ PROBE — \(fam)\n"
        sb += "Read-only: GET_DEVICE_CONFIG_VALUE(121) + GET_FF_VALUE(128). No value is written; "
        sb += "SET_DEVICE_CONFIG_VALUE(119) and SET_FF_VALUE(120) are never sent from this path.\n"
        sb += "Follow-up to the #761 enumeration probe: that one asked for key NAMES, this asks for VALUES.\n"
        sb += "\nVerdict: \(verdict)\n"
        if let stopReason { sb += "Stopped: \(stopReason)\n" }

        sb += "\nRead verbs:\n"
        sb += "  " + DeviceConfigReadProbe.padded("GET_FF_VALUE(128)", to: 30) + featureFlagVerb.rawValue + "\n"
        sb += "  " + DeviceConfigReadProbe.padded("GET_DEVICE_CONFIG_VALUE(121)", to: 30) + deviceConfigVerb.rawValue + "\n"

        sb += section(.discovery,
                      title: "Discovery — one round-trip per verb against a key it should know",
                      empty: "(none — no reply was decoded)")
        let writeNames = Set(Whoop5Config.enableR22Sequence.map(\.name))
        let flagTitle = knownFlagKeys.allSatisfy(writeNames.contains)
            ? "Known feature-flag values (names NOOP already writes; values never read before)"
            : "Known feature-flag values (includes names observed in strap enumeration)"
        sb += section(.knownFlag,
                      title: flagTitle,
                      empty: "(none — the verb that would carry them did not answer)")
        sb += section(.candidate,
                      title: "Candidate oxygen keys — GUESSES, never observed on a wire or in any table",
                      empty: "(none — the verb that would carry them did not answer)")

        sb += "\nExchange:\n"
        for line in trace { sb += "  " + line + "\n" }
        return sb
    }

    private func section(_ group: Group, title: String, empty: String) -> String {
        let rows = readings.filter { $0.group == group }
        var sb = "\n\(title) (\(rows.count)):\n"
        if rows.isEmpty {
            sb += "  " + empty + "\n"
            return sb
        }
        for (i, r) in rows.enumerated() {
            var line = String(format: "  %2d. ", i + 1) + DeviceConfigReadProbe.padded(r.key, to: 32)
            if let v = r.value {
                line += "= " + DeviceConfigReadProbe.valueLabel(v)
            } else if let c = r.resultCode {
                line += "— no value (result=\(FeatureFlagProbe.resultLabel(c))(\(c)))"
            } else {
                line += "— no value (the reply did not echo the key)"
            }
            sb += line + "\n"
        }
        return sb
    }
}
