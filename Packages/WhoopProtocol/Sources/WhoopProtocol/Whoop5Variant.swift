import Foundation

public enum Whoop5Variant: String, Sendable, CaseIterable {

    case mg

    case fiveZero

    case unknown

    public var label: String {
        switch self {
        case .mg: return "MG"
        case .fiveZero: return "5.0"
        case .unknown: return "—"
        }
    }

    public var isMG: Bool { self == .mg }

    static let mgSerialPrefix = "5AM"

    static let fiveZeroSerialPrefix = "5AG"

    static let fiveZeroHardwareIDToken = "WG50"

    static let modelNumberMG = "MG"

    public static func from(
        serial: String?,
        hardwareRevision: String? = nil,
        modelNumber: String? = nil
    ) -> Whoop5Variant {

        if (modelNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == modelNumberMG {
            return .mg
        }
        let hw = (hardwareRevision ?? "").uppercased()
        var s = (serial ?? "").uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("WHOOP ") { s = String(s.dropFirst("WHOOP ".count)) }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        let hwSaysFiveZero = hw.contains(fiveZeroHardwareIDToken)
        let serialSaysMG = s.hasPrefix(mgSerialPrefix)

        if hwSaysFiveZero && serialSaysMG { return .unknown }
        if hwSaysFiveZero { return .fiveZero }
        if serialSaysMG { return .mg }
        if s.hasPrefix(fiveZeroSerialPrefix) { return .fiveZero }
        return .unknown
    }
}
