import Foundation

public struct EnergyCalibrationPoint: Equatable, Sendable {
    public let timestamp: Int
    public let whoopKcal: Double
    public let appleWatchKcal: Double
    public let overlapQuality: Double
    public let context: EnergyContext

    public init(timestamp: Int, whoopKcal: Double, appleWatchKcal: Double,
                overlapQuality: Double, context: EnergyContext = .confirmedWorkout) {
        self.timestamp = timestamp
        self.whoopKcal = whoopKcal
        self.appleWatchKcal = appleWatchKcal
        self.overlapQuality = overlapQuality
        self.context = context
    }
}

public struct EnergyCalibrationFit: Equatable, Sendable {

    public static let modelVersion = "watch-reference-v3"
    public let factor: Double
    public let sampleDays: Int
    public let sampleBuckets: Int
    public let coefficientOfVariation: Double
}

public enum EnergyCalibrationEngine {
    public static let minimumDays = 7
    public static let minimumBuckets = 84
    public static let minimumOverlapQuality = 0.70
    public static let factorRange = 0.80...1.20
    public static let maximumCV = 0.20

    public static func fit(points: [EnergyCalibrationPoint], calendar: Calendar = .current)
        -> EnergyCalibrationFit? {
        let usable = points.filter {
            $0.whoopKcal.isFinite && $0.appleWatchKcal.isFinite
                && $0.overlapQuality.isFinite && $0.overlapQuality >= minimumOverlapQuality
                && $0.whoopKcal >= 0.2 && $0.appleWatchKcal >= 0
                && $0.whoopKcal <= 100 && $0.appleWatchKcal <= 100
                && ($0.context == .locomotion || $0.context == .confirmedWorkout)
        }
        guard usable.count >= minimumBuckets else { return nil }
        let days = Set(usable.map {
            calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval($0.timestamp)))
        })
        guard days.count >= minimumDays else { return nil }

        let rawRatios = usable.map { $0.appleWatchKcal / $0.whoopKcal }.sorted()
        let centre = median(rawRatios)
        let deviations = rawRatios.map { abs($0 - centre) }.sorted()
        let mad = median(deviations)

        let trimmed = mad > 0
            ? rawRatios.filter { abs($0 - centre) <= 3 * mad }
            : rawRatios.filter { abs($0 - centre) <= 0.001 }
        guard trimmed.count >= minimumBuckets else { return nil }

        let retained = usable.filter { point in
            let ratio = point.appleWatchKcal / point.whoopKcal
            return mad == 0 ? abs(ratio - centre) <= 0.001 : abs(ratio - centre) <= 3 * mad
        }
        guard retained.count >= minimumBuckets else { return nil }
        var slope = median(trimmed)
        for _ in 0..<8 {
            let residuals = retained.map { abs($0.appleWatchKcal - slope * $0.whoopKcal) }.sorted()
            let delta = max(0.25, 1.5 * median(residuals))
            var numerator = 0.0
            var denominator = 0.0
            for point in retained {
                let residual = abs(point.appleWatchKcal - slope * point.whoopKcal)
                let weight = residual <= delta ? 1.0 : delta / residual
                numerator += weight * point.whoopKcal * point.appleWatchKcal
                denominator += weight * point.whoopKcal * point.whoopKcal
            }
            if denominator > 0 { slope = numerator / denominator }
        }
        let factor = min(factorRange.upperBound, max(factorRange.lowerBound, slope))
        let mean = trimmed.reduce(0, +) / Double(trimmed.count)
        let variance = trimmed.reduce(0) { $0 + pow($1 - mean, 2) } / Double(trimmed.count)
        let cv = mean > 0 ? sqrt(variance) / mean : .infinity
        guard cv.isFinite, cv <= maximumCV else { return nil }
        return .init(factor: factor, sampleDays: days.count, sampleBuckets: retained.count,
                     coefficientOfVariation: cv)
    }

    public static func apply(_ rawWhoopKcal: Double, fit: EnergyCalibrationFit?) -> Double {
        guard rawWhoopKcal.isFinite, rawWhoopKcal >= 0 else { return 0 }
        guard let fit, factorRange.contains(fit.factor) else { return rawWhoopKcal }
        return rawWhoopKcal * fit.factor
    }

    private static func median(_ sorted: [Double]) -> Double {
        guard !sorted.isEmpty else { return .nan }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
