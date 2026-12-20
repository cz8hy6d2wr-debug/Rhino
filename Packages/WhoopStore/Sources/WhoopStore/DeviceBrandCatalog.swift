import Foundation

public struct DeviceBrandSpec: Sendable, Equatable {

    public let brand: String

    public let nameTokens: [String]

    public let sourceKind: SourceKind

    public let idPrefix: String

    public let canStreamLiveHR: Bool

    public let isExperimentalTier: Bool

    public init(brand: String, nameTokens: [String], sourceKind: SourceKind, idPrefix: String,
                canStreamLiveHR: Bool, isExperimentalTier: Bool) {
        self.brand = brand
        self.nameTokens = nameTokens
        self.sourceKind = sourceKind
        self.idPrefix = idPrefix
        self.canStreamLiveHR = canStreamLiveHR
        self.isExperimentalTier = isExperimentalTier
    }
}

public enum DeviceBrandCatalog {

    public static let all: [DeviceBrandSpec] = [

        DeviceBrandSpec(brand: "Mi Band", nameTokens: ["mi band", "miband", "smart band", "xiaomi"],
                        sourceKind: .huami, idPrefix: "huami", canStreamLiveHR: true, isExperimentalTier: true),
        DeviceBrandSpec(brand: "Amazfit", nameTokens: ["amazfit", "zepp", "helio", "huami"],
                        sourceKind: .huami, idPrefix: "huami", canStreamLiveHR: true, isExperimentalTier: true),
        DeviceBrandSpec(brand: "Garmin",
                        nameTokens: ["garmin", "forerunner", "fenix", "vivoactive", "venu", "instinct", "epix", "vivosmart", "hrm"],
                        sourceKind: .liveBLE, idPrefix: "garmin", canStreamLiveHR: true, isExperimentalTier: true),
        DeviceBrandSpec(brand: "Oura", nameTokens: ["oura"],
                        sourceKind: .oura, idPrefix: "oura", canStreamLiveHR: false, isExperimentalTier: true),

        DeviceBrandSpec(brand: "Polar", nameTokens: ["polar"],
                        sourceKind: .liveBLE, idPrefix: "strap", canStreamLiveHR: true, isExperimentalTier: false),
        DeviceBrandSpec(brand: "Wahoo", nameTokens: ["wahoo", "tickr"],
                        sourceKind: .liveBLE, idPrefix: "strap", canStreamLiveHR: true, isExperimentalTier: false),
        DeviceBrandSpec(brand: "Coospo", nameTokens: ["coospo"],
                        sourceKind: .liveBLE, idPrefix: "strap", canStreamLiveHR: true, isExperimentalTier: false),
        DeviceBrandSpec(brand: "Scosche", nameTokens: ["scosche", "rhythm"],
                        sourceKind: .liveBLE, idPrefix: "strap", canStreamLiveHR: true, isExperimentalTier: false),
        DeviceBrandSpec(brand: "Magene", nameTokens: ["magene"],
                        sourceKind: .liveBLE, idPrefix: "strap", canStreamLiveHR: true, isExperimentalTier: false),
    ]

    public static func spec(forAdvertisedName name: String) -> DeviceBrandSpec? {
        let n = name.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        return all.first { spec in spec.nameTokens.contains { n.contains($0) } }
    }

    public static func spec(forBrand brand: String) -> DeviceBrandSpec? {
        all.first { $0.brand == brand }
    }

    public static func isOura(_ deviceId: String) -> Bool {
        all.first { deviceId.hasPrefix($0.idPrefix + "-") }?.sourceKind == .oura
    }
}
