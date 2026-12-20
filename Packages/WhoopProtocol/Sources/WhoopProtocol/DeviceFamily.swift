import Foundation

public enum DeviceFamily: String, Sendable, CaseIterable {

    case whoop4

    case whoop5
}

public enum HeaderCRCKind: String, Sendable, CaseIterable {

    case crc8

    case crc16Modbus
}

public enum WhoopGattServiceFamily: String, Sendable, CaseIterable {
    case whoop4
    case maverickGooseFD4B
    case puffin1150
    case monument
    case symphony

    public var displayName: String {
        switch self {
        case .whoop4: return "WHOOP 4.0"
        case .maverickGooseFD4B: return "WHOOP 5.0 / MG fd4b (Maverick/Goose)"
        case .puffin1150: return "WHOOP PUFFIN service 1150"
        case .monument: return "WHOOP MONUMENT"
        case .symphony: return "WHOOP SYMPHONY"
        }
    }

    public var serviceUUIDString: String {
        switch self {
        case .whoop4: return "61080001-8d6d-82b8-614a-1c8cb0f8dcc6"
        case .maverickGooseFD4B: return "fd4b0001-cce1-4033-93ce-002d5875f58a"
        case .puffin1150: return "11500001-6215-11ee-8c99-0242ac120002"
        case .monument: return "8a580001-2fe8-4796-9267-b87a2b0c8234"
        case .symphony: return "59830001-5955-419b-bb8d-c8262926af23"
        }
    }

    public var characteristicUUIDStrings: [String] {
        switch self {
        case .whoop4: return DeviceFamily.whoop4.characteristicUUIDStrings
        case .maverickGooseFD4B: return DeviceFamily.whoop5.characteristicUUIDStrings
        case .puffin1150:
            return Self.unsupportedCharacteristicUUIDStrings(
                prefix: "1150", suffix: "6215-11ee-8c99-0242ac120002")
        case .monument:
            return Self.unsupportedCharacteristicUUIDStrings(
                prefix: "8a58", suffix: "2fe8-4796-9267-b87a2b0c8234")
        case .symphony:
            return Self.unsupportedCharacteristicUUIDStrings(
                prefix: "5983", suffix: "5955-419b-bb8d-c8262926af23")
        }
    }

    public var connectableDeviceFamily: DeviceFamily? {
        switch self {
        case .whoop4: return .whoop4
        case .maverickGooseFD4B: return .whoop5
        case .puffin1150, .monument, .symphony: return nil
        }
    }

    public var isConnectable: Bool { connectableDeviceFamily != nil }

    public var diagnosticUnsupportedMessage: String {
        "\(displayName) detected but unsupported; NOOP will not connect or send commands."
    }

    public static var unsupportedFamilies: [WhoopGattServiceFamily] {
        allCases.filter { !$0.isConnectable }
    }

    public static var unsupportedServiceUUIDStrings: [String] {
        unsupportedFamilies.map(\.serviceUUIDString)
    }

    public static func forServiceUUIDString(_ uuid: String?) -> WhoopGattServiceFamily? {
        guard let normalized = uuid?.lowercased() else { return nil }
        return allCases.first { $0.serviceUUIDString == normalized }
    }

    public static func firstUnsupported(in serviceUUIDStrings: [String]) -> WhoopGattServiceFamily? {
        serviceUUIDStrings.compactMap { forServiceUUIDString($0) }.first { !$0.isConnectable }
    }

    private static func unsupportedCharacteristicUUIDStrings(prefix: String, suffix: String) -> [String] {
        ["0002", "0003", "0004", "0005", "0007"].map { "\(prefix)\($0)-\(suffix)" }
    }
}

public struct WhoopGattScanDecision: Equatable, Sendable {
    public var shouldConnect: Bool
    public var unsupportedFamily: WhoopGattServiceFamily?

    public init(shouldConnect: Bool, unsupportedFamily: WhoopGattServiceFamily? = nil) {
        self.shouldConnect = shouldConnect
        self.unsupportedFamily = unsupportedFamily
    }
}

public func whoopGattScanDecision(
    selectedServiceUUIDString: String,
    advertisedServiceUUIDStrings: [String]
) -> WhoopGattScanDecision {
    let advertised = Set(advertisedServiceUUIDStrings.map { $0.lowercased() })
    if advertised.isEmpty || advertised.contains(selectedServiceUUIDString.lowercased()) {
        return WhoopGattScanDecision(shouldConnect: true)
    }
    return WhoopGattScanDecision(
        shouldConnect: false,
        unsupportedFamily: WhoopGattServiceFamily.firstUnsupported(in: Array(advertised))
    )
}

public extension DeviceFamily {

    static func confirmedRegistryFamily(model: String?, brand: String?) -> DeviceFamily? {
        if let brand, !brand.isEmpty, brand.caseInsensitiveCompare("WHOOP") != .orderedSame { return nil }
        switch model?.lowercased() {
        case "4.0", "whoop 4.0": return .whoop4
        case "5.0", "5.0 mg", "whoop 5.0", "whoop 5.0 / mg", "mg", "whoop5": return .whoop5
        default: return nil
        }
    }

    static func forRegistryModel(_ model: String?) -> DeviceFamily {
        switch model {
        case "4.0", "WHOOP 4.0": return .whoop4
        default: return .whoop5
        }
    }

    static func forRegistryDevice(model: String?, brand: String?) -> DeviceFamily? {
        if let brand, !brand.isEmpty, brand.caseInsensitiveCompare("WHOOP") != .orderedSame {
            return nil
        }
        return forRegistryModel(model)
    }

    static func isWhoop5Registry(model: String?, brand: String?) -> Bool {
        forRegistryDevice(model: model, brand: brand) == .whoop5
    }

    var headerCRCKind: HeaderCRCKind {
        switch self {
        case .whoop4: return .crc8
        case .whoop5: return .crc16Modbus
        }
    }

    var serviceUUIDString: String {
        switch self {
        case .whoop4: return "61080001-8d6d-82b8-614a-1c8cb0f8dcc6"
        case .whoop5: return "fd4b0001-cce1-4033-93ce-002d5875f58a"
        }
    }

    var characteristicUUIDStrings: [String] {
        switch self {
        case .whoop4:
            return [
                "61080002-8d6d-82b8-614a-1c8cb0f8dcc6",
                "61080003-8d6d-82b8-614a-1c8cb0f8dcc6",
                "61080004-8d6d-82b8-614a-1c8cb0f8dcc6",
                "61080005-8d6d-82b8-614a-1c8cb0f8dcc6",
            ]
        case .whoop5:
            return [
                "fd4b0002-cce1-4033-93ce-002d5875f58a",
                "fd4b0003-cce1-4033-93ce-002d5875f58a",
                "fd4b0004-cce1-4033-93ce-002d5875f58a",
                "fd4b0005-cce1-4033-93ce-002d5875f58a",
                "fd4b0007-cce1-4033-93ce-002d5875f58a",
            ]
        }
    }

    var commandCharacteristicUUIDString: String {
        switch self {
        case .whoop4: return "61080002-8d6d-82b8-614a-1c8cb0f8dcc6"
        case .whoop5: return "fd4b0002-cce1-4033-93ce-002d5875f58a"
        }
    }

    var clientHello: [UInt8]? {
        switch self {
        case .whoop4:
            return nil
        case .whoop5:
            return DeviceFamily.whoop5ClientHello
        }
    }

    static let whoop5ClientHello: [UInt8] = [
        0xAA, 0x01, 0x08, 0x00, 0x00, 0x01, 0xE6, 0x71,
        0x23, 0x01, 0x91, 0x01, 0x36, 0x3E, 0x5C, 0x8D,
    ]
}

public enum PuffinPacketType {

    public static let puffinCommandResponse: Int = 38

    public static let puffinMetadata: Int = 56
}

public func canonicalTypeName(_ t: Int, schema: Schema) -> String {
    switch t {
    case PuffinPacketType.puffinCommandResponse: return "COMMAND_RESPONSE"
    case PuffinPacketType.puffinMetadata: return "METADATA"
    default: return schema.typeName(t)
    }
}
