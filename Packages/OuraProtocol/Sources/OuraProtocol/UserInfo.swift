import Foundation

public enum OuraUserInfoField: UInt8, CaseIterable, Sendable {
    case gender = 0x02
    case height = 0x03
    case weight = 0x04
    case dateOfBirth = 0x05
    case unit = 0x06

    public var valueByteCount: Int {
        switch self {
        case .gender, .unit: return 2
        case .height, .weight: return 3
        case .dateOfBirth: return 9
        }
    }

    public var label: String {
        switch self {
        case .gender: return "gender"
        case .height: return "height"
        case .weight: return "weight"
        case .dateOfBirth: return "dob"
        case .unit: return "unit"
        }
    }
}

public struct OuraUserInfoAck: Equatable, Sendable {
    public let field: OuraUserInfoField
    public let result: UInt8
    public var isSuccess: Bool { result == 0 }
    public init(field: OuraUserInfoField, result: UInt8) { self.field = field; self.result = result }
}

public enum OuraUserInfoWrite {

    public static func command(_ field: OuraUserInfoField, value: [UInt8]) throws -> OuraCommand {
        guard value.count == field.valueByteCount else {
            throw OuraUserInfoError.wrongValueWidth(field: field,
                                                   expected: field.valueByteCount,
                                                   got: value.count)
        }
        let len = UInt8(1 + value.count)
        return OuraCommand(label: "EXPERIMENT_set_user_\(field.label)",
                           bytes: [0x20, len, field.rawValue] + value)
    }

    public static func clear(_ field: OuraUserInfoField) -> OuraCommand {

        (try? command(field, value: [UInt8](repeating: 0, count: field.valueByteCount)))
            ?? OuraCommand(label: "EXPERIMENT_set_user_\(field.label)", bytes: [])
    }

    public static func encodeLE(_ value: UInt32, width: Int) throws -> [UInt8] {
        let maxValue: UInt64 = (UInt64(1) << (8 * UInt64(width))) - 1
        guard UInt64(value) <= maxValue else {
            throw OuraUserInfoError.valueOutOfRange(value: value, width: width)
        }
        return (0..<width).map { UInt8((value >> (8 * UInt32($0))) & 0xFF) }
    }

    public static func height(cm: UInt32) throws -> OuraCommand {
        try command(.height, value: try encodeLE(cm, width: OuraUserInfoField.height.valueByteCount))
    }

    public static func weight(kg: UInt32) throws -> OuraCommand {
        try command(.weight, value: try encodeLE(kg, width: OuraUserInfoField.weight.valueByteCount))
    }

    public static func gender(_ code: UInt8) throws -> OuraCommand {
        try command(.gender, value: try encodeLE(UInt32(code), width: OuraUserInfoField.gender.valueByteCount))
    }

    public static func genderCode(forSex sex: String) -> UInt8 {
        switch sex.lowercased() {
        case "male": return 0
        case "female": return 1
        default: return 2
        }
    }

    public static func dateOfBirthCommand(year: Int, month: Int, day: Int) -> OuraCommand? { nil }
}

public enum OuraUserInfoError: Error, Equatable, Sendable {
    case wrongValueWidth(field: OuraUserInfoField, expected: Int, got: Int)
    case valueOutOfRange(value: UInt32, width: Int)
}

public func parseOuraUserInfoAck(_ bytes: [UInt8]) -> OuraUserInfoAck? {
    guard bytes.count == 4, bytes[0] == 0x21, bytes[1] == 0x02,
          let field = OuraUserInfoField(rawValue: bytes[2]) else { return nil }
    return OuraUserInfoAck(field: field, result: bytes[3])
}

public struct OuraUserInfoRecord: Equatable, Sendable {
    public let ringTimestamp: UInt32
    public let ageYears: UInt8
    public let weightKg: UInt8
    public let sexCode: UInt8
    public let heightCm: UInt8

    public let raw: [UInt8]

    public init(ringTimestamp: UInt32, raw: [UInt8]) {
        self.ringTimestamp = ringTimestamp
        self.raw = raw
        self.ageYears  = raw.count > 0 ? raw[0] : 0
        self.weightKg  = raw.count > 1 ? raw[1] : 0
        self.sexCode   = raw.count > 2 ? raw[2] : 0
        self.heightCm  = raw.count > 3 ? raw[3] : 0
    }

    public static let firmwareDefaults: [UInt8] = [0x28, 0x4B, 0x02, 0xB0]
    public var isFirmwareDefault: Bool { raw == Self.firmwareDefaults }

    public var rawHex: String { raw.map { String(format: "%02x", $0) }.joined() }
}

public let ouraUserInfoTag: UInt8 = 0x5C

public func scanOuraUserInfoRecords(tlvBytes: [UInt8]) -> [OuraUserInfoRecord] {
    var out: [OuraUserInfoRecord] = []
    var i = 0
    while i + 2 <= tlvBytes.count {
        let tag = tlvBytes[i]
        let len = Int(tlvBytes[i + 1])
        let end = i + 2 + len
        guard end <= tlvBytes.count else { break }
        if tag == ouraUserInfoTag, len >= 4 {
            let rt = UInt32(tlvBytes[i + 2]) | UInt32(tlvBytes[i + 3]) << 8
                   | UInt32(tlvBytes[i + 4]) << 16 | UInt32(tlvBytes[i + 5]) << 24
            out.append(OuraUserInfoRecord(ringTimestamp: rt, raw: Array(tlvBytes[(i + 6)..<end])))
        }
        i = end
    }
    return out
}
