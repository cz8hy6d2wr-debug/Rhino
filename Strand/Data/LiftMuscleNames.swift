import Foundation
import WhoopStore

extension LiftMuscle {

    var displayName: String {
        switch self {

        case .chest:       return String(localized: "Chest")
        case .frontDelts:  return String(localized: "Front delts")
        case .sideDelts:   return String(localized: "Side delts")
        case .rearDelts:   return String(localized: "Rear delts")
        case .triceps:     return String(localized: "Triceps")

        case .lats:        return String(localized: "Lats")
        case .upperBack:   return String(localized: "Upper back")
        case .traps:       return String(localized: "Traps")
        case .biceps:      return String(localized: "Biceps")
        case .forearms:    return String(localized: "Forearms")

        case .quads:       return String(localized: "Quads")
        case .hamstrings:  return String(localized: "Hamstrings")
        case .glutes:      return String(localized: "Glutes")
        case .adductors:   return String(localized: "Adductors")
        case .abductors:   return String(localized: "Abductors")
        case .calves:      return String(localized: "Calves")

        case .abs:         return String(localized: "Abs")
        case .obliques:    return String(localized: "Obliques")
        case .lowerBack:   return String(localized: "Lower back")
        case .neck:        return String(localized: "Neck")
        }
    }
}

extension LiftMuscle.Region {

    var displayName: String {
        switch self {
        case .push:  return String(localized: "Push muscles")
        case .pull:  return String(localized: "Pull muscles")
        case .legs:  return String(localized: "Leg muscles")
        case .trunk: return String(localized: "Trunk muscles")
        }
    }
}

enum LiftMuscleSummary {

    static func line(primary: LiftMuscle?, secondaries: [LiftMuscle]) -> String {
        guard let primary else { return String(localized: "Not classified") }
        let secondary = secondaries.filter { $0 != primary }
        guard !secondary.isEmpty else { return primary.displayName }
        let joined = secondary.map(\.displayName).joined(separator: ", ")
        return "\(primary.displayName) · \(joined)"
    }
}
