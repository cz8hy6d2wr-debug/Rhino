import Foundation

public enum DosedBehavior: String, Equatable, Sendable, Codable, CaseIterable {

    case alcohol

    case caffeine
}

public struct DoseResponsePrior: Equatable, Sendable {

    public let behavior: DosedBehavior

    public let outcome: String

    public let slopePerUnit: Double

    public let clampLow: Double

    public let clampHigh: Double

    public init(behavior: DosedBehavior, outcome: String, slopePerUnit: Double,
                clampLow: Double, clampHigh: Double) {
        self.behavior = behavior
        self.outcome = outcome
        self.slopePerUnit = slopePerUnit
        self.clampLow = clampLow
        self.clampHigh = clampHigh
    }
}

public enum DoseResponsePriors {

    public static func defaultOutcome(for behavior: DosedBehavior) -> String {
        switch behavior {
        case .alcohol: return "Charge"
        case .caffeine: return "HRV"
        }
    }

    static let table: [DoseResponsePrior] = [
        DoseResponsePrior(behavior: .alcohol, outcome: "Charge",
                          slopePerUnit: -5.0, clampLow: -15.0, clampHigh: 2.0),
        DoseResponsePrior(behavior: .caffeine, outcome: "HRV",
                          slopePerUnit: -4.0, clampLow: -20.0, clampHigh: 4.0),
    ]

    public static func prior(for behavior: DosedBehavior, outcome: String) -> DoseResponsePrior? {
        table.first { $0.behavior == behavior && $0.outcome == outcome }
    }

    public static func prior(for behavior: DosedBehavior) -> DoseResponsePrior? {
        prior(for: behavior, outcome: defaultOutcome(for: behavior))
    }
}
