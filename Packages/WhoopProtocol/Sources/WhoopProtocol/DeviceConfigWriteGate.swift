import Foundation

public enum DeviceConfigWriteGate {

    public static let setDeviceConfigValueCmd: UInt8 = 119

    public static let setFeatureFlagValueCmd: UInt8 = 120

    public static let getDeviceConfigValueCmd: UInt8 = 121

    public static let ecgRawDataKey = "enable_raw_data_w_ecg"

    public static let broadcastHrKey = "whoop_live_hr_in_adv_ind_pkt"

    public static let outOfScopeKeys: [String] = [
        "sigproc_wear_detect",
        "enable_rfid",
        "max_collection_backlog",
        "cont_collection_mode",
        "whoop_live_2_hrm_devices",
    ]

    public static let enumeratedKeys: [String] = [
        "sigproc_wear_detect",
        "enable_rfid",
        "max_collection_backlog",
        "cont_collection_mode",
        broadcastHrKey,
        "whoop_live_2_hrm_devices",
        ecgRawDataKey,
    ]

    public static let enabledValue: UInt8 = 0x31

    public static let disabledValue: UInt8 = 0x30

    public static func value(on: Bool) -> UInt8 { on ? enabledValue : disabledValue }

    public static func valueString(on: Bool) -> String { on ? "1" : "0" }

    public static let nameFieldBytes = 32

    public static func keyName(inSendPayload payload: [UInt8]) -> String? {
        guard payload.count >= 1 + nameFieldBytes, payload[0] == 0x01 else { return nil }
        let field = Array(payload[1..<(1 + nameFieldBytes)])
        var name: [UInt8] = []
        for b in field {
            if b == 0 { break }
            guard (0x20...0x7E).contains(b) else { return nil }
            name.append(b)
        }
        guard !name.isEmpty else { return nil }

        for i in name.count..<field.count where field[i] != 0 { return nil }
        return String(decoding: name, as: UTF8.self)
    }

    public static func valueByte(inSendPayload payload: [UInt8]) -> UInt8? {
        guard payload.count > 1 + nameFieldBytes, payload[0] == 0x01 else { return nil }
        return payload[1 + nameFieldBytes]
    }

    public static func isWritableKey(_ key: String,
                                     ecgGateOptIn: Bool,
                                     isMG: Bool,
                                     broadcastHrOptIn: Bool) -> Bool {
        switch key {
        case ecgRawDataKey:  return ecgGateOptIn && isMG
        case broadcastHrKey: return broadcastHrOptIn
        default:             return false
        }
    }

    public static func admitsSend(opcode: UInt8,
                                  payload: [UInt8],
                                  ecgGateOptIn: Bool,
                                  isMG: Bool,
                                  broadcastHrOptIn: Bool) -> Bool {
        guard opcode == setDeviceConfigValueCmd else { return false }
        guard let key = keyName(inSendPayload: payload) else { return false }

        if key == broadcastHrKey, valueByte(inSendPayload: payload) == disabledValue { return true }
        return isWritableKey(key, ecgGateOptIn: ecgGateOptIn, isMG: isMG, broadcastHrOptIn: broadcastHrOptIn)
    }

    public static func isReadBackOpcode(_ opcode: UInt8) -> Bool { opcode == getDeviceConfigValueCmd }

    public static func writePayload(on: Bool) -> [UInt8] {
        [0x01] + Whoop5Config.deviceConfigBody(name: ecgRawDataKey, value: value(on: on))
    }

    public static func readBackPayload() -> [UInt8] {
        DeviceConfigReadProbe.requestBody(key: ecgRawDataKey)
    }
}

public struct EcgRawDataGateReport: Equatable, Sendable {

    public enum Verdict: String, Equatable, Sendable {

        case confirmed

        case unchanged

        case notClaimed

        case refused

        case silent

        case undecodable

        case pending
    }

    public let requested: String

    public private(set) var writeResultCode: Int?

    public private(set) var storedValue: String?

    public private(set) var readBackResultCode: Int?

    public private(set) var readBackRecordHex: String?

    public private(set) var trace: [String] = []

    public private(set) var verdict: Verdict = .pending

    public init(on: Bool) {
        self.requested = DeviceConfigWriteGate.valueString(on: on)
        trace.append("SET_DEVICE_CONFIG_VALUE(119) key=\"\(DeviceConfigWriteGate.ecgRawDataKey)\" value='\(requested)' sent")
    }

    public mutating func noteWriteAck(resultCode: Int?) {
        writeResultCode = resultCode
        let label = resultCode.map { "\(FeatureFlagProbe.resultLabel($0))(\($0))" } ?? "(unlabelled)"
        trace.append("write ack → result=\(label) — recorded, not treated as proof; the read-back below is the proof")
    }

    public mutating func noteReadBack(_ r: DeviceConfigReadProbe.ValueResponse) {
        readBackResultCode = r.resultCode
        readBackRecordHex = r.recordHex

        let stored = r.value(for: DeviceConfigWriteGate.ecgRawDataKey)
            .flatMap { (0x20...0x7E).contains($0) ? String(UnicodeScalar($0)) : nil }
        storedValue = stored
        var line = "GET_DEVICE_CONFIG_VALUE(121) key=\"\(DeviceConfigWriteGate.ecgRawDataKey)\""
        if let c = r.resultCode { line += " → result=\(FeatureFlagProbe.resultLabel(c))(\(c))" } else { line += " →" }
        if let stored { line += " value='\(stored)'" }
        line += " record=[\(r.recordHex)]"
        trace.append(line)

        if r.isUnsupported || r.isFailure {
            verdict = .refused
        } else if let stored {
            verdict = stored == requested ? .confirmed : .unchanged
        } else {
            verdict = .notClaimed
        }
    }

    public mutating func noteReadBackFailure(_ f: DeviceConfigReadProbe.ParseFailure) {
        let why: String
        switch f {
        case .crc:          why = "CRC failed — frame rejected (never decoded)"
        case .envelope:     why = "not a COMMAND_RESPONSE envelope"
        case .wrongCommand: why = "COMMAND_RESPONSE for a different command"
        case .truncated:    why = "record too short to hold a response"
        }
        trace.append("read-back reply not decoded: \(why)")
        verdict = .undecodable
    }

    public mutating func noteReadBackTimeout(seconds: Int) {
        trace.append("GET_DEVICE_CONFIG_VALUE(121) → no COMMAND_RESPONSE within \(seconds)s")
        verdict = .silent
    }

    public var summary: String {
        switch verdict {
        case .confirmed:
            return "Strap now reports \(DeviceConfigWriteGate.ecgRawDataKey)='\(requested)' (read back, not just acked)."
        case .unchanged:
            return "Write did NOT take: asked for '\(requested)', strap still reports '\(storedValue ?? "?")'."
        case .notClaimed:
            return "Strap answered the read-back but did not echo the key, so no value is claimed."
        case .refused:
            return "Strap refused the read-back for this key — the stored value is unknown."
        case .silent:
            return "No reply to the read-back — the stored value is unknown."
        case .undecodable:
            return "The read-back reply did not decode — the stored value is unknown."
        case .pending:
            return "Waiting for the read-back…"
        }
    }

    public func render() -> String {
        var sb = "#891 ECG RAW-DATA GATE — WHOOP MG\n"
        sb += "Key: \(DeviceConfigWriteGate.ecgRawDataKey) (the strap's own 115/116 enumeration listed it)\n"
        sb += "Wrote '\(requested)' via SET_DEVICE_CONFIG_VALUE(119), then read it back with "
        sb += "GET_DEVICE_CONFIG_VALUE(121). SET_FF_VALUE(120) is never sent from this path, and no other "
        sb += "device-config key is writable from it.\n"
        sb += "\nVerdict: \(verdict.rawValue) — \(summary)\n"
        sb += "\nExchange:\n"
        for line in trace { sb += "  " + line + "\n" }
        sb += "\nWhether this gate actually produces ECG data is UNKNOWN. If it now reads '1' and a "
        sb += "TOGGLE_LABRADOR listen still yields zero packets, that is a real result for #891 — please "
        sb += "share this report there either way.\n"
        return sb
    }
}

public struct BroadcastHrGateReport: Equatable, Sendable {

    public enum Verdict: String, Equatable, Sendable {
        case confirmed, unchanged, notClaimed, refused, silent, undecodable, pending
    }

    public let requested: String
    public private(set) var writeResultCode: Int?
    public private(set) var storedValue: String?
    public private(set) var readBackResultCode: Int?
    public private(set) var readBackRecordHex: String?
    public private(set) var trace: [String] = []
    public private(set) var verdict: Verdict = .pending

    public init(on: Bool) {
        self.requested = DeviceConfigWriteGate.valueString(on: on)
        trace.append("SET_DEVICE_CONFIG_VALUE(119) key=\"\(DeviceConfigWriteGate.broadcastHrKey)\" value='\(requested)' sent")
    }

    public mutating func noteWriteAck(resultCode: Int?) {
        writeResultCode = resultCode
        let label = resultCode.map { "\(FeatureFlagProbe.resultLabel($0))(\($0))" } ?? "(unlabelled)"
        trace.append("write ack → result=\(label) — recorded, not treated as proof; the read-back below is the proof")
    }

    public mutating func noteReadBack(_ r: DeviceConfigReadProbe.ValueResponse) {
        readBackResultCode = r.resultCode
        readBackRecordHex = r.recordHex
        let stored = r.value(for: DeviceConfigWriteGate.broadcastHrKey)
            .flatMap { (0x20...0x7E).contains($0) ? String(UnicodeScalar($0)) : nil }
        storedValue = stored
        var line = "GET_DEVICE_CONFIG_VALUE(121) key=\"\(DeviceConfigWriteGate.broadcastHrKey)\""
        if let c = r.resultCode { line += " → result=\(FeatureFlagProbe.resultLabel(c))(\(c))" } else { line += " →" }
        if let stored { line += " value='\(stored)'" }
        line += " record=[\(r.recordHex)]"
        trace.append(line)

        if r.isUnsupported || r.isFailure {
            verdict = .refused
        } else if let stored {
            verdict = stored == requested ? .confirmed : .unchanged
        } else {
            verdict = .notClaimed
        }
    }

    public mutating func noteReadBackFailure(_ f: DeviceConfigReadProbe.ParseFailure) {
        let why: String
        switch f {
        case .crc:          why = "CRC failed — frame rejected (never decoded)"
        case .envelope:     why = "not a COMMAND_RESPONSE envelope"
        case .wrongCommand: why = "COMMAND_RESPONSE for a different command"
        case .truncated:    why = "record too short to hold a response"
        }
        trace.append("read-back reply not decoded: \(why)")
        verdict = .undecodable
    }

    public mutating func noteReadBackTimeout(seconds: Int) {
        trace.append("GET_DEVICE_CONFIG_VALUE(121) → no COMMAND_RESPONSE within \(seconds)s")
        verdict = .silent
    }

    public var summary: String {
        switch verdict {
        case .confirmed:
            return "Strap now reports \(DeviceConfigWriteGate.broadcastHrKey)='\(requested)' (read back, not just acked)."
        case .unchanged:
            return "Write did NOT take: asked for '\(requested)', strap still reports '\(storedValue ?? "?")'."
        case .notClaimed:
            return "Strap answered the read-back but did not echo the key, so no value is claimed."
        case .refused:
            return "Strap refused the read-back for this key — the stored value is unknown."
        case .silent:
            return "No reply to the read-back — the stored value is unknown."
        case .undecodable:
            return "The read-back reply did not decode — the stored value is unknown."
        case .pending:
            return "Waiting for the read-back…"
        }
    }

    public func render() -> String {
        var sb = "#1061 BROADCAST-HR FLAG — WHOOP 5/MG\n"
        sb += "Key: \(DeviceConfigWriteGate.broadcastHrKey) (makes the strap advertise its HR as a standard 0x180D sensor)\n"
        sb += "Wrote '\(requested)' via SET_DEVICE_CONFIG_VALUE(119), then read it back with "
        sb += "GET_DEVICE_CONFIG_VALUE(121). The write ack is never trusted; only the read-back decides.\n"
        sb += "\nVerdict: \(verdict.rawValue) — \(summary)\n"
        sb += "\nExchange:\n"
        for line in trace { sb += "  " + line + "\n" }
        sb += "\nNOTE: a CONFIRMED read-back means the FLAG is stored, NOT that the strap advertises 0x180D — "
        sb += "some firmware (e.g. 50.36.x) stores it but doesn't advertise. If it reads '1' here yet no "
        sb += "watch/nRF-Connect scan shows 0x180D while disconnected, that is a firmware result for #1061.\n"
        return sb
    }
}
