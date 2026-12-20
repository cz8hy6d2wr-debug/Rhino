import Foundation

public struct AdaptiveExpenditureDay: Equatable, Sendable {
    public let day: String
    public let caloriesIn: Double?
    public let weightKg: Double?

    public init(day: String, caloriesIn: Double? = nil, weightKg: Double? = nil) {
        self.day = day; self.caloriesIn = caloriesIn; self.weightKg = weightKg
    }
}

public enum AdaptiveExpenditureConfidence: String, Equatable, Sendable {
    case building, moderate, high
}

public struct AdaptiveExpenditureEstimate: Equatable, Sendable {
    public let estimatedDailyKcal: Double
    public let lowerKcal: Double
    public let upperKcal: Double
    public let meanIntakeKcal: Double
    public let weightSlopeKgPerDay: Double
    public let intakeDays: Int
    public let weightReadings: Int
    public let windowDays: Int
    public let confidence: AdaptiveExpenditureConfidence

    public init(estimatedDailyKcal: Double, lowerKcal: Double, upperKcal: Double, meanIntakeKcal: Double,
                weightSlopeKgPerDay: Double, intakeDays: Int, weightReadings: Int, windowDays: Int,
                confidence: AdaptiveExpenditureConfidence) {
        self.estimatedDailyKcal = estimatedDailyKcal; self.lowerKcal = lowerKcal; self.upperKcal = upperKcal
        self.meanIntakeKcal = meanIntakeKcal; self.weightSlopeKgPerDay = weightSlopeKgPerDay
        self.intakeDays = intakeDays; self.weightReadings = weightReadings; self.windowDays = windowDays
        self.confidence = confidence
    }
}

public enum AdaptiveExpenditureEngine {

    public static let kcalPerKg = 7_700.0

    public static let minWindowDays = 21
    public static let maxWindowDays = 42

    public static let minIntakeDays = 14
    public static let minIntakeCoverage = 0.70
    public static let minWeightReadings = 6

    public static func estimate(days: [AdaptiveExpenditureDay]) -> AdaptiveExpenditureEstimate? {
        let ordered = days.sorted { $0.day < $1.day }
        guard let first = ordered.first?.day, let last = ordered.last?.day,
              let span = dayCount(from: first, to: last), span >= minWindowDays else { return nil }
        let window = min(span, maxWindowDays)

        let recent = ordered.filter { d in
            guard let back = dayCount(from: d.day, to: last) else { return false }

            return back <= window
        }

        let intake = recent.compactMap { $0.caloriesIn }.filter { $0 > 0 }
        let weights = recent.compactMap { d -> (Int, Double)? in
            guard let w = d.weightKg, w > 0, let i = dayCount(from: first, to: d.day) else { return nil }
            return (i, w)
        }
        guard intake.count >= minIntakeDays,
              min(1.0, Double(intake.count) / Double(window)) >= minIntakeCoverage,
              Set(weights.map { $0.0 }).count >= minWeightReadings,
              let slope = leastSquaresSlope(weights) else { return nil }

        let meanIntake = intake.reduce(0, +) / Double(intake.count)

        let estimate = meanIntake - slope * kcalPerKg

        let waterKcalPerDay = (0.5 * kcalPerKg) / Double(window)

        let coverage = min(1.0, Double(intake.count) / Double(window))
        let intakeUncertainty = meanIntake * 0.10 * (1.0 - coverage) + meanIntake * 0.05
        let margin = waterKcalPerDay + intakeUncertainty

        let weightDays = Set(weights.map { $0.0 }).count
        let confidence: AdaptiveExpenditureConfidence
        if window >= 28 && coverage >= 0.90 && weightDays >= 12 { confidence = .high }
        else if window >= 21 && coverage >= 0.80 { confidence = .moderate }
        else { confidence = .building }

        return AdaptiveExpenditureEstimate(
            estimatedDailyKcal: estimate,
            lowerKcal: estimate - margin, upperKcal: estimate + margin,
            meanIntakeKcal: meanIntake, weightSlopeKgPerDay: slope,
            intakeDays: min(intake.count, window), weightReadings: weightDays, windowDays: window,
            confidence: confidence)
    }

    static func leastSquaresSlope(_ points: [(Int, Double)]) -> Double? {
        let n = Double(points.count)
        guard n >= 2 else { return nil }
        let meanX = points.reduce(0.0) { $0 + Double($1.0) } / n
        let meanY = points.reduce(0.0) { $0 + $1.1 } / n
        var num = 0.0, den = 0.0
        for (x, y) in points {
            let dx = Double(x) - meanX
            num += dx * (y - meanY); den += dx * dx
        }
        guard den > 0 else { return nil }
        return num / den
    }

    static func dayCount(from: String, to: String) -> Int? {
        let a = AnalyticsEngine.dayStartUtcSeconds(from)
        let b = AnalyticsEngine.dayStartUtcSeconds(to)
        guard a > 0, b > 0 else { return nil }
        return (b - a) / 86_400 + 1
    }
}
