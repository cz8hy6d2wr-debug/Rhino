import Foundation

public enum FeatureFlagWriteGate {

    public static let setFeatureFlagValueCmd: UInt8 = 120

    public static let setDeviceConfigValueCmd: UInt8 = 119

    public static let getFeatureFlagValueCmd: UInt8 = 128

    public static var r22Keys: [String] { Whoop5Config.enableR22Sequence.map(\.name) }

    public static func enableValue(for key: String) -> UInt8? {
        Whoop5Config.enableR22Sequence.first { $0.name == key }?.value
    }

    public static func isEnableValue(_ value: UInt8, for key: String) -> Bool {
        guard let on = enableValue(for: key) else { return false }
        return value == on
    }

    public static func isOffValue(_ value: UInt8, for key: String) -> Bool {
        guard enableValue(for: key) != nil else { return false }
        return value == Whoop5Config.featureFlagOffValue
    }

    public static let nameFieldBytes = 32

    public static let bodyBytes = 40

    public static func keyAndValue(inSendPayload payload: [UInt8]) -> (key: String, value: UInt8)? {
        guard payload.count >= 1 + bodyBytes, payload[0] == 0x01 else { return nil }
        let field = Array(payload[1..<(1 + nameFieldBytes)])
        var name: [UInt8] = []
        for b in field {
            if b == 0 { break }
            guard (0x20...0x7E).contains(b) else { return nil }
            name.append(b)
        }
        guard !name.isEmpty else { return nil }

        for i in name.count..<field.count where field[i] != 0 { return nil }
        return (String(decoding: name, as: UTF8.self), payload[1 + nameFieldBytes])
    }

    public static func admitsEnableWrite(opcode: UInt8, payload: [UInt8], deepDataOptIn: Bool) -> Bool {
        guard deepDataOptIn else { return false }
        guard opcode == setFeatureFlagValueCmd else { return false }
        guard let (key, value) = keyAndValue(inSendPayload: payload) else { return false }
        return isEnableValue(value, for: key)
    }

    public static func admitsDisableWrite(opcode: UInt8, payload: [UInt8], disableRunInFlight: Bool) -> Bool {
        guard disableRunInFlight else { return false }
        guard opcode == setFeatureFlagValueCmd else { return false }
        guard let (key, value) = keyAndValue(inSendPayload: payload) else { return false }
        return isOffValue(value, for: key)
    }

    public static func isReadBackOpcode(_ opcode: UInt8) -> Bool { opcode == getFeatureFlagValueCmd }
}

public struct R22DisableReport: Equatable, Sendable {

    public static let probeKey = "enable_sig12"

    public enum Stage: String, Equatable, Sendable {

        case probeWrite

        case probeRead

        case clearWrite

        case verifyRead
    }

    public struct Step: Equatable, Sendable {
        public let opcode: UInt8
        public let key: String
        public let stage: Stage
        public init(opcode: UInt8, key: String, stage: Stage) {
            self.opcode = opcode
            self.key = key
            self.stage = stage
        }

        public var isWrite: Bool { stage == .probeWrite || stage == .clearWrite }
    }

    public enum KeyOutcome: String, Equatable, Sendable {

        case cleared

        case unset

        case unchanged

        case notClaimed

        case silent

        case undecodable

        case skipped

        public var isSuccess: Bool { self == .cleared || self == .unset }
    }

    public enum Verdict: String, Equatable, Sendable {

        case pending

        case allCleared

        case partial

        case offValueRejected

        case probeInconclusive

        case probeUnavailable

        case abandoned
    }

    public struct Reading: Equatable, Sendable {
        public let key: String
        public let stage: Stage

        public let value: UInt8?
        public let resultCode: Int?
        public let recordHex: String
        public let outcome: KeyOutcome
        public init(key: String, stage: Stage, value: UInt8?, resultCode: Int?,
                    recordHex: String, outcome: KeyOutcome) {
            self.key = key
            self.stage = stage
            self.value = value
            self.resultCode = resultCode
            self.recordHex = recordHex
            self.outcome = outcome
        }
    }

    public let keys: [String]

    private var cursor = 0
    private var plan: [Step] = []
    private var planBuilt = false

    public private(set) var outcomes: [String: KeyOutcome] = [:]
    public private(set) var readings: [Reading] = []
    public private(set) var writeAcks: [String: Int] = [:]
    public private(set) var trace: [String] = []
    public private(set) var verdict: Verdict = .pending

    public private(set) var probePassed = false

    private var stopped = false

    public init(keys: [String] = Whoop5Config.enableR22Sequence.map(\.name)) {
        self.keys = keys
        trace.append("R22 disable: writing '0' (0x30) to \(keys.count) feature flags via SET_FF_VALUE(120), "
                     + "each verified with GET_FF_VALUE(128). The write acks are recorded and NOT trusted.")
        trace.append("Probe first: \(R22DisableReport.probeKey) is written and read back alone; the other "
                     + "\(max(0, keys.count - 1)) are only written if the strap stops reporting the old value.")
    }

    public mutating func nextStep() -> Step? {
        if plan.isEmpty && !planBuilt {
            planBuilt = true
            guard keys.contains(R22DisableReport.probeKey) else {

                stopped = true
                for key in keys { outcomes[key] = .skipped }
                verdict = .probeUnavailable
                trace.append("REFUSED: the key list does not contain the probe key "
                             + "\(R22DisableReport.probeKey), so '0' cannot be tested on one flag before the "
                             + "other \(max(0, keys.count - 1)) are written. Nothing was sent.")
                return nil
            }
            plan = [
                Step(opcode: FeatureFlagWriteGate.setFeatureFlagValueCmd,
                     key: R22DisableReport.probeKey, stage: .probeWrite),
                Step(opcode: FeatureFlagWriteGate.getFeatureFlagValueCmd,
                     key: R22DisableReport.probeKey, stage: .probeRead),
            ]
        }
        if stopped { return nil }
        if cursor >= plan.count {

            if probePassed && !plan.contains(where: { $0.stage == .clearWrite }) {
                let rest = keys.filter { $0 != R22DisableReport.probeKey }
                plan += rest.map { Step(opcode: FeatureFlagWriteGate.setFeatureFlagValueCmd, key: $0, stage: .clearWrite) }
                plan += keys.map { Step(opcode: FeatureFlagWriteGate.getFeatureFlagValueCmd, key: $0, stage: .verifyRead) }
            } else {
                return nil
            }
        }
        guard cursor < plan.count else { return nil }
        let step = plan[cursor]
        cursor += 1
        return step
    }

    public mutating func noteWriteAck(resultCode: Int?, for step: Step) {
        if let resultCode { writeAcks[step.key] = resultCode }
        let label = resultCode.map { "\(FeatureFlagProbe.resultLabel($0))(\($0))" } ?? "(unlabelled)"
        trace.append("SET_FF_VALUE(120) \(step.key)='0' → ack \(label) — recorded, not proof")
    }

    public mutating func noteReadBack(_ r: DeviceConfigReadProbe.ValueResponse, for step: Step) {
        let value = r.value(for: step.key)
        let outcome: KeyOutcome
        if r.isUnsupported {
            outcome = .unchanged
        } else if r.isFailure {
            outcome = .unset
        } else if let value {
            outcome = value == Whoop5Config.featureFlagOffValue ? .cleared : .unchanged
        } else {
            outcome = .notClaimed
        }
        record(Reading(key: step.key, stage: step.stage, value: value, resultCode: r.resultCode,
                       recordHex: r.recordHex, outcome: outcome), for: step)
    }

    public mutating func noteReadFailure(_ f: DeviceConfigReadProbe.ParseFailure, for step: Step) {
        let why: String
        switch f {
        case .crc:          why = "CRC failed — frame rejected (never decoded)"
        case .envelope:     why = "not a COMMAND_RESPONSE envelope"
        case .wrongCommand: why = "COMMAND_RESPONSE for a different command"
        case .truncated:    why = "record too short to hold a response"
        }
        trace.append("GET_FF_VALUE(128) \(step.key) → reply not decoded: \(why)")
        record(Reading(key: step.key, stage: step.stage, value: nil, resultCode: nil,
                       recordHex: "(undecodable)", outcome: .undecodable), for: step)
    }

    public mutating func noteTimeout(for step: Step, seconds: Int) {
        trace.append("\(step.isWrite ? "SET_FF_VALUE(120)" : "GET_FF_VALUE(128)") \(step.key) → no COMMAND_RESPONSE within \(seconds)s")
        guard !step.isWrite else { return }
        record(Reading(key: step.key, stage: step.stage, value: nil, resultCode: nil,
                       recordHex: "(no reply)", outcome: .silent), for: step)
    }

    public mutating func noteAbandoned(_ why: String) {
        trace.append("Run abandoned: \(why)")
        stopped = true
        for key in keys where outcomes[key] == nil { outcomes[key] = .skipped }
        verdict = .abandoned
    }

    private mutating func record(_ reading: Reading, for step: Step) {
        readings.append(reading)
        var line = "GET_FF_VALUE(128) \(step.key)"
        if let c = reading.resultCode { line += " → result=\(FeatureFlagProbe.resultLabel(c))(\(c))" } else { line += " →" }
        if let v = reading.value { line += " value=\(DeviceConfigReadProbe.valueLabel(v))" }
        line += " record=[\(reading.recordHex)] ⇒ \(reading.outcome.rawValue)"
        trace.append(line)

        outcomes[step.key] = reading.outcome

        if step.stage == .probeRead {
            probePassed = reading.outcome.isSuccess
            if !probePassed {
                stopped = true
                for key in keys where key != step.key { outcomes[key] = .skipped }

                verdict = reading.outcome == .unchanged ? .offValueRejected : .probeInconclusive
                trace.append(probeStopExplanation(reading.outcome))
            } else {
                trace.append("Probe passed (\(reading.outcome.rawValue)) — '0' moves a feature flag on this "
                             + "firmware. Clearing the remaining \(max(0, keys.count - 1)).")
            }
        }

        if !stopped, outcomes.count == keys.count, readings.contains(where: { $0.stage == .verifyRead }) {
            let cleared = keys.filter { outcomes[$0]?.isSuccess == true }.count
            verdict = cleared == keys.count ? .allCleared : .partial
        }
    }

    private func probeStopExplanation(_ outcome: KeyOutcome) -> String {
        switch outcome {
        case .unchanged:
            return "STOPPED: the strap still reports the old value for \(R22DisableReport.probeKey), so "
                 + "'0' (0x30) is NOT how this firmware clears a feature flag. The other \(max(0, keys.count - 1)) "
                 + "flags were left untouched. This is a real finding — please share this report on #174."
        case .notClaimed:
            return "STOPPED: the strap answered but did not echo \(R22DisableReport.probeKey), so no value "
                 + "can be claimed either way. Nothing further was written."
        case .silent, .undecodable:
            return "STOPPED: no usable read-back for \(R22DisableReport.probeKey), so whether the write "
                 + "landed is unknown. Nothing further was written."
        default:
            return "STOPPED before clearing the remaining flags."
        }
    }

    public var summary: String {
        let cleared = keys.filter { outcomes[$0]?.isSuccess == true }.count
        switch verdict {
        case .pending:          return "Clearing R22 flags…"
        case .allCleared:       return "All \(keys.count) R22 flags cleared on the strap (read back, not just acked)."
        case .partial:          return "\(cleared) of \(keys.count) R22 flags cleared — the rest did not take."
        case .offValueRejected: return "The strap refused '0' for \(R22DisableReport.probeKey); the other flags were left alone."
        case .probeInconclusive: return "No usable read-back for \(R22DisableReport.probeKey) — nothing further was written."
        case .probeUnavailable: return "Refused to run: \(R22DisableReport.probeKey) is not in the key list, so the off value could not be probed first. Nothing was sent."
        case .abandoned:        return "Disable run interrupted — \(cleared) of \(keys.count) flags confirmed cleared."
        }
    }

    public func render() -> String {
        var sb = "#174 R22 DEEP-DATA DISABLE — WHOOP 5/MG\n"
        sb += "Wrote '0' (0x30) via SET_FF_VALUE(120) and read every key back with GET_FF_VALUE(128).\n"
        sb += "The write acks are recorded and NOT treated as proof: on this firmware a SUCCESS result byte\n"
        sb += "does not establish that state changed. Only the read-back is reported as state.\n"
        sb += "\nVerdict: \(verdict.rawValue) — \(summary)\n"
        sb += "\nPer key:\n"
        for key in keys {
            let outcome = outcomes[key] ?? .skipped
            let reading = readings.last { $0.key == key && $0.stage == .verifyRead }
                ?? readings.last { $0.key == key }
            let was = Whoop5Config.enableR22Sequence.first { $0.name == key }
                .map { DeviceConfigReadProbe.valueLabel($0.value) } ?? "?"
            let now = reading?.value.map { DeviceConfigReadProbe.valueLabel($0) }
                ?? (outcome == .unset ? "(no stored value)" : "(not claimed)")
            sb += "  \(DeviceConfigReadProbe.padded(key, to: 30)) enable wrote \(was) → now \(now)  [\(outcome.rawValue)]\n"
        }
        sb += "\nExchange:\n"
        for line in trace { sb += "  " + line + "\n" }
        sb += "\n" + R22DisableReport.caveats
        return sb
    }

    public static let caveats = """
    What this does and does not establish:
      • '0' as the off value is INFERRED. It is the confirmed off value in the device-config namespace
        (SET_DEVICE_CONFIG_VALUE/119, hardware-validated on the Broadcast-HR flag, #181) and that namespace
        shares this one's whole wire idiom — but no feature flag had ever been observed holding '0' before
        this run. The read-back above is what turns that inference into a measurement.
      • A cleared flag is not the same as reverted BEHAVIOUR. This reports what the strap STORES. Whether
        the deep records actually stop is a separate question, answered by wearing the strap and watching
        the type-0x2F deep-buffer capture stop, not by this report.
      • This does not restore a snapshot. NOOP never read these values before first writing them, so the
        strap's pre-NOOP state is unknown. The honest claim is "cleared the flags NOOP set".
      • disable_pip_r26_packets inverts: clearing it is expected to let PIP R26 packets flow AGAIN. That is
        the pre-R22 behaviour and is intended.
    """
}
