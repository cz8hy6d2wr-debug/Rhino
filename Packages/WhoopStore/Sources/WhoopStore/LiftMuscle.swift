import Foundation

public enum LiftMuscle: String, CaseIterable, Codable, Sendable {

    case chest
    case frontDelts
    case sideDelts
    case rearDelts
    case triceps

    case lats
    case upperBack
    case traps
    case biceps
    case forearms

    case quads
    case hamstrings
    case glutes
    case adductors
    case abductors
    case calves

    case abs
    case obliques
    case lowerBack
    case neck

    public enum Region: String, CaseIterable, Sendable {
        case push, pull, legs, trunk
    }

    public var region: Region {
        switch self {
        case .chest, .frontDelts, .sideDelts, .rearDelts, .triceps:
            return .push
        case .lats, .upperBack, .traps, .biceps, .forearms:
            return .pull
        case .quads, .hamstrings, .glutes, .adductors, .abductors, .calves:
            return .legs
        case .abs, .obliques, .lowerBack, .neck:
            return .trunk
        }
    }

    public static var ordered: [LiftMuscle] { allCases }

    public static func inRegion(_ region: Region) -> [LiftMuscle] {
        allCases.filter { $0.region == region }
    }

    public static let directSetCredit: Double = 1.0
    public static let indirectSetCredit: Double = 0.5

    public static func encodeList(_ muscles: [LiftMuscle], excluding primary: LiftMuscle? = nil) -> String? {
        var seen = Set<LiftMuscle>()
        if let primary { seen.insert(primary) }
        var kept: [LiftMuscle] = []
        for m in muscles where !seen.contains(m) {
            seen.insert(m)
            kept.append(m)
        }
        return kept.isEmpty ? nil : kept.map(\.rawValue).joined(separator: ",")
    }

    public static func decodeList(_ stored: String?) -> [LiftMuscle] {
        guard let stored, !stored.isEmpty else { return [] }
        return stored.split(separator: ",").compactMap { LiftMuscle(rawValue: String($0)) }
    }
}
