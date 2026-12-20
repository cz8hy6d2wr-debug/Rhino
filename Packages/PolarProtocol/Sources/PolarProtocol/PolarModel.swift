import Foundation

public enum PolarModel: String, Sendable, Equatable, CaseIterable {

    case h10

    case h9

    case oh1

    case veritySense

    case unknown

    public var pmdStreams: Set<PolarPmdMeasurement> {
        switch self {
        case .h10:         return [.ecg, .acc]
        case .h9:          return []
        case .oh1:         return [.ppg, .ppi, .acc]
        case .veritySense: return [.ppg, .ppi, .acc, .gyro]
        case .unknown:     return []
        }
    }

    public var hrvPmdStream: PolarPmdMeasurement? {
        pmdStreams.contains(.ppi) ? .ppi : nil
    }

    public static func from(advertisedName name: String?) -> PolarModel {
        guard let raw = name?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .unknown
        }
        let n = raw.lowercased()
        guard n.hasPrefix("polar ") else { return .unknown }

        if n.hasPrefix("polar h10") { return .h10 }
        if n.hasPrefix("polar h9") { return .h9 }
        if n.hasPrefix("polar oh1") { return .oh1 }
        if n.hasPrefix("polar sense") { return .veritySense }
        return .unknown
    }

    public static func isPolar(advertisedName name: String?) -> Bool {
        guard let n = name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return false }
        return n.hasPrefix("polar ")
    }

    public var displayLabel: String {
        switch self {
        case .h10:         return "H10"
        case .h9:          return "H9"
        case .oh1:         return "OH1"
        case .veritySense: return "Verity Sense"
        case .unknown:     return "(unrecognised model)"
        }
    }

    public var pmdDebugSummary: String {
        let streams: String
        if pmdStreams.isEmpty {
            streams = (self == .unknown) ? "PMD unknown (probe)" : "no PMD service"
        } else {
            streams = "PMD " + pmdStreams.sorted { $0.rawValue < $1.rawValue }.map(\.label).joined(separator: ",")
        }
        return "\(streams); \(hrvPmdStream == nil ? "HRV via standard R-R" : "HRV via PMD PPI")"
    }

    public static func debugIdentification(advertisedName name: String?) -> String? {
        guard isPolar(advertisedName: name) else { return nil }
        let model = from(advertisedName: name)
        return "Polar \(model.displayLabel) identified — \(model.pmdDebugSummary)"
    }
}
