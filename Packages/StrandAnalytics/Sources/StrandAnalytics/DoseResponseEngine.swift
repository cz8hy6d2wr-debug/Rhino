import Foundation

public struct DoseResponse: Equatable, Sendable {

    public let behavior: DosedBehavior

    public let outcome: String

    public let perUnit: Double

    public let userSlope: Double?

    public let priorSlope: Double

    public let weight: Double

    public let nUser: Int

    public let priorDominated: Bool

    public let contradictsPrior: Bool

    public let confidence: ScoreConfidence

    public let curve: [DoseCurvePoint]

    public init(behavior: DosedBehavior, outcome: String, perUnit: Double,
                userSlope: Double?, priorSlope: Double, weight: Double, nUser: Int,
                priorDominated: Bool, contradictsPrior: Bool,
                confidence: ScoreConfidence, curve: [DoseCurvePoint]) {
        self.behavior = behavior
        self.outcome = outcome
        self.perUnit = perUnit
        self.userSlope = userSlope
        self.priorSlope = priorSlope
        self.weight = weight
        self.nUser = nUser
        self.priorDominated = priorDominated
        self.contradictsPrior = contradictsPrior
        self.confidence = confidence
        self.curve = curve
    }

    public func delta(fromDose: Int, toDose: Int) -> Double {
        Double(toDose - fromDose) * perUnit
    }

    public func sentence() -> String {
        let mag = DoseResponseEngine.round1(abs(perUnit))
        let dir = perUnit <= 0 ? "lower" : "higher"
        if priorDominated {
            return "Each extra unit typically lines up with about \(mag) \(outcome) \(dir) "
                + " - typical patterns, not yet yours (n=\(nUser))."
        }
        if contradictsPrior {
            return "In your data so far, this doesn't move your \(outcome) the way it typically "
                + "does (n=\(nUser))."
        }
        return "Each extra unit tends to line up with about \(mag) \(outcome) \(dir) for you "
            + "(n=\(nUser))."
    }
}

public struct DoseCurvePoint: Equatable, Sendable {
    public let dose: Int
    public let outcomeDelta: Double
    public init(dose: Int, outcomeDelta: Double) {
        self.dose = dose
        self.outcomeDelta = outcomeDelta
    }
}

public enum DoseResponseEngine {

    public static let shrinkageK: Double = 8.0

    public static let minDoseDays: Int = 5

    public static let solidDoseDays: Int = 12

    public static let maxCurveDose: Int = 3

    public static func estimate(behavior: DosedBehavior,
                                doseByDay: [String: Int],
                                outcomeByDay: [String: Double]) -> DoseResponse? {
        let outcome = DoseResponsePriors.defaultOutcome(for: behavior)
        return estimate(behavior: behavior, outcome: outcome,
                        doseByDay: doseByDay, outcomeByDay: outcomeByDay)
    }

    public static func estimate(behavior: DosedBehavior,
                                outcome: String,
                                doseByDay: [String: Int],
                                outcomeByDay: [String: Double]) -> DoseResponse? {
        guard let prior = DoseResponsePriors.prior(for: behavior, outcome: outcome) else { return nil }

        var pairs: [(Double, Double)] = []

        for day in doseByDay.keys.sorted() {
            let dose = doseByDay[day]!
            guard let d1 = CorrelationEngine.shiftDay(day, by: 1),
                  let outVal = outcomeByDay[d1] else { continue }
            pairs.append((Double(dose), outVal))
        }
        let nUser = pairs.count

        let userSlope = CorrelationEngine.pearson(pairs)?.slope

        let w = Double(nUser) / (Double(nUser) + shrinkageK)

        let blended: Double
        if let us = userSlope {
            blended = w * us + (1.0 - w) * prior.slopePerUnit
        } else {
            blended = prior.slopePerUnit
        }
        let perUnit = clamp(blended, prior.clampLow, prior.clampHigh)

        let priorDominated = nUser < minDoseDays

        let contradicts: Bool
        if let us = userSlope, nUser >= minDoseDays {
            contradicts = !sameSign(us, prior.slopePerUnit)
        } else {
            contradicts = false
        }

        let confidence = confidenceFor(nUser: nUser)

        var curve: [DoseCurvePoint] = []
        for dose in 0...maxCurveDose {
            curve.append(DoseCurvePoint(dose: dose, outcomeDelta: Double(dose) * perUnit + 0.0))
        }

        return DoseResponse(behavior: behavior, outcome: outcome, perUnit: perUnit,
                            userSlope: userSlope, priorSlope: prior.slopePerUnit,
                            weight: w, nUser: nUser, priorDominated: priorDominated,
                            contradictsPrior: contradicts, confidence: confidence, curve: curve)
    }

    static func confidenceFor(nUser: Int) -> ScoreConfidence {
        if nUser < minDoseDays { return .calibrating }
        return nUser >= solidDoseDays ? .solid : .building
    }

    static func sameSign(_ a: Double, _ b: Double) -> Bool {
        if a > 0 && b > 0 { return true }
        if a < 0 && b < 0 { return true }
        if a == 0 && b == 0 { return true }
        return false
    }

    static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        Swift.min(Swift.max(x, lo), hi)
    }

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
}
