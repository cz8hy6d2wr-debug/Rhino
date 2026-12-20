import Foundation
import WhoopStore

public enum ExperimentalBrand: String, CaseIterable, Sendable, Equatable {

    case amazfit

    case miBand

    case garmin

    case oura

    public static func recognise(name: String) -> ExperimentalBrand? {
        guard let spec = DeviceBrandCatalog.spec(forAdvertisedName: name), spec.isExperimentalTier else {
            return nil
        }
        return ExperimentalBrand(displayBrand: spec.brand)
    }

    public var displayBrand: String {
        switch self {
        case .amazfit: return "Amazfit"
        case .miBand:  return "Mi Band"
        case .garmin:  return "Garmin"
        case .oura:    return "Oura"
        }
    }

    public var canStreamLiveHR: Bool {
        DeviceBrandCatalog.spec(forBrand: displayBrand)?.canStreamLiveHR ?? false
    }

    public var sourceKind: SourceKind {
        DeviceBrandCatalog.spec(forBrand: displayBrand)?.sourceKind ?? .liveBLE
    }

    public var idPrefix: String {
        DeviceBrandCatalog.spec(forBrand: displayBrand)?.idPrefix ?? "strap"
    }

    private init?(displayBrand brand: String) {
        switch brand {
        case "Amazfit": self = .amazfit
        case "Mi Band": self = .miBand
        case "Garmin":  self = .garmin
        case "Oura":    self = .oura
        default:        return nil
        }
    }
}
