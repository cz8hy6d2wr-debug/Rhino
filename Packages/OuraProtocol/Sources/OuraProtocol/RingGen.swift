import Foundation

public enum OuraRingGen: String, Sendable, CaseIterable, Codable {
    case gen3
    case gen4
    case gen5

    public var displayName: String {
        switch self {
        case .gen3: return "Oura Ring 3"
        case .gen4: return "Oura Ring 4"
        case .gen5: return "Oura Ring 5"
        }
    }

    public var mtu: Int {
        switch self {
        case .gen3: return OuraGatt.mtuGen3
        case .gen4, .gen5: return OuraGatt.mtuGen45
        }
    }

    public var maxWritePayload: Int { mtu - OuraGatt.attOverhead }

    public var hasExtraNotifyChars: Bool {
        switch self {
        case .gen3, .gen4: return false
        case .gen5: return true
        }
    }

    public var generationNumber: Int {
        switch self {
        case .gen3: return 3
        case .gen4: return 4
        case .gen5: return 5
        }
    }

    public var supportsFeatureMode: Bool { generationNumber > 2 }

    public var capabilities: Set<OuraMetric> {
        switch self {
        case .gen3, .gen4, .gen5:
            return [.hr, .hrv, .spo2, .skinTemp, .sleep]
        }
    }

    public static func recognise(advertisedName: String?) -> OuraRingGen? {
        guard let name = advertisedName?.lowercased() else { return nil }

        guard name.contains("oura") || name.contains("ring") else { return nil }
        if name.contains("horizon") { return .gen3 }

        func gen(after token: String) -> OuraRingGen? {
            guard let r = name.range(of: token) else { return nil }
            switch name[r.upperBound...].drop(while: { $0 == " " }).first {
            case "3": return .gen3
            case "4": return .gen4
            case "5": return .gen5
            default:  return nil
            }
        }
        return gen(after: "gen") ?? gen(after: "ring")
    }

    public static func from(hardwareId: String) -> OuraRingGen? {
        guard let underscore = hardwareId.lastIndex(of: "_") else { return nil }
        let digits = hardwareId[hardwareId.index(after: underscore)...].prefix(while: \.isNumber)
        switch Int(digits) {
        case 3: return .gen3
        case 4: return .gen4
        case 5: return .gen5
        default: return nil
        }
    }

    public static func from(model: String) -> OuraRingGen {
        let m = model.lowercased()
        if m.contains("5") { return .gen5 }
        if m.contains("4") { return .gen4 }
        if m.contains("3") { return .gen3 }
        return .gen3
    }
}

public enum OuraMetric: String, Sendable, CaseIterable, Codable {
    case hr
    case hrv
    case spo2
    case skinTemp
    case sleep
}
