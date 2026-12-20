import Foundation

enum FoodTrust: Equatable {
    case verified, label, ai, own

    static func of(source: String) -> FoodTrust {
        switch source {
        case "usda", "bls", "dish": return .verified
        case "off", "usda-branded", "label": return .label
        case "svea": return .ai
        default: return .own
        }
    }

    var title: String? {
        switch self {
        case .verified: return String(localized: "Verified")
        case .label: return String(localized: "From the label")
        case .ai: return String(localized: "AI estimate")
        case .own: return nil
        }
    }
}
