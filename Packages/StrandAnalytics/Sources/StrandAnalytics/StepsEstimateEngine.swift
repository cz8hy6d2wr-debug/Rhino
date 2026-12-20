import Foundation
import WhoopProtocol

public enum StepsEstimateEngine {

    public static let minCalibrationDays = 3

    public static let goodCalibrationDays = 14

    public static let minMotionForFit = 1.0

    public static let maxDailySteps = 60_000

    public struct CalibrationPoint: Equatable {
        public let motion: Double
        public let steps: Double
        public init(motion: Double, steps: Double) { self.motion = motion; self.steps = steps }
    }

    public struct Calibration: Equatable {

        public let coefficient: Double

        public let sampleDays: Int

        public let confidence: Double

        public let manual: Bool
        public init(coefficient: Double, sampleDays: Int, confidence: Double, manual: Bool) {
            self.coefficient = coefficient; self.sampleDays = sampleDays
            self.confidence = confidence; self.manual = manual
        }
    }

    public enum ConfidenceTier: String, Equatable {
        case low, medium, high

        public static func from(_ confidence: Double) -> ConfidenceTier {
            if confidence < 0.34 { return .low }
            if confidence < 0.67 { return .medium }
            return .high
        }

        public var word: String {
            switch self {
            case .low: return "low confidence"
            case .medium: return "medium confidence"
            case .high: return "high confidence"
            }
        }
    }

    public enum CalibrationStatus: Equatable {

        case manual(coefficient: Double, sampleDays: Int)

        case calibrated(coefficient: Double, sampleDays: Int, confidence: Double)

        case needsMoreDays(have: Int, need: Int)

        public var canEstimate: Bool {
            switch self {
            case .manual, .calibrated: return true
            case .needsMoreDays: return false
            }
        }

        public var headline: String {
            switch self {
            case .manual:
                return "Calibrated by hand"
            case let .calibrated(_, sampleDays, _):
                return "Estimated from \(sampleDays) day\(sampleDays == 1 ? "" : "s") your phone also counted"
            case let .needsMoreDays(have, need):

                if have == 0 {
                    return "Connect your phone's step count to estimate steps"
                }
                let more = Swift.max(0, need - have)
                return "Need \(more) more day\(more == 1 ? "" : "s") where your phone also counted steps"
            }
        }

        public var confidenceTier: ConfidenceTier {
            switch self {
            case .manual: return .high
            case let .calibrated(_, _, confidence): return ConfidenceTier.from(confidence)
            case .needsMoreDays: return .low
            }
        }

        public var coefficient: Double? {
            switch self {
            case let .manual(k, _): return k
            case let .calibrated(k, _, _): return k
            case .needsMoreDays: return nil
            }
        }

        public var detail: String {
            switch self {
            case let .manual(k, _):
                return "manual k=\(StepsEstimateEngine.formatK(k))"
            case let .calibrated(k, sampleDays, confidence):
                let tier = ConfidenceTier.from(confidence)
                return "k=\(StepsEstimateEngine.formatK(k)) from \(sampleDays) day\(sampleDays == 1 ? "" : "s"), \(tier.word)"
            case let .needsMoreDays(have, need):
                return "calibrating: \(Swift.min(have, need))/\(need) days"
            }
        }
    }

    static func formatK(_ k: Double) -> String {
        String(format: "%.1f", k)
    }

    public static func status(_ points: [CalibrationPoint], manualOverride: Double? = nil) -> CalibrationStatus {
        let usableDays = points.filter(isUsableCalibrationPoint).count
        if let k = manualOverride, k > 0 {
            return .manual(coefficient: k, sampleDays: usableDays)
        }
        guard let cal = calibrate(points), usableDays >= minCalibrationDays else {
            return .needsMoreDays(have: usableDays, need: minCalibrationDays)
        }
        return .calibrated(coefficient: cal.coefficient, sampleDays: cal.sampleDays, confidence: cal.confidence)
    }

    public static func dayMotionIntensity(_ grav: [GravitySample]) -> Double {
        guard grav.count > 1 else { return 0 }
        var total = 0.0
        var prev = grav[0]
        for i in 1..<grav.count {
            let r = grav[i]
            let dx = prev.x - r.x, dy = prev.y - r.y, dz = prev.z - r.z
            total += (dx * dx + dy * dy + dz * dz).squareRoot()
            prev = r
        }
        return total
    }

    public static func calibrate(_ points: [CalibrationPoint], manualOverride: Double? = nil) -> Calibration? {
        let usable = points.filter(isUsableCalibrationPoint)
        if let k = manualOverride, k > 0 {
            return Calibration(coefficient: k, sampleDays: usable.count, confidence: 1.0, manual: true)
        }

        let weighted = usable
            .map { (ratio: $0.steps / $0.motion, weight: $0.motion) }
        guard weighted.count >= minCalibrationDays else { return nil }
        let ratios = weighted.map { $0.ratio }
        let weights = weighted.map { $0.weight }
        let k = weightedMedian(ratios, weights: weights)
        guard k > 0 else { return nil }

        let sizeTerm = min(1.0, Double(weighted.count) / Double(goodCalibrationDays))
        let mad = weightedMedian(ratios.map { abs($0 - k) }, weights: weights)
        let spread = k > 0 ? mad / k : 1.0
        let tightness = max(0.0, 1.0 - spread)
        let confidence = (0.5 * sizeTerm + 0.5 * tightness).clampedUnit
        return Calibration(coefficient: k, sampleDays: weighted.count, confidence: confidence, manual: false)
    }

    public static func estimate(motion: Double, calibration: Calibration) -> Int? {
        guard motion >= minMotionForFit, calibration.coefficient > 0 else { return nil }
        let raw = motion * calibration.coefficient
        return Int(raw.rounded()).clamped(0, maxDailySteps)
    }

    static func isUsableCalibrationPoint(_ point: CalibrationPoint) -> Bool {
        point.motion >= minMotionForFit && point.steps > 0
    }

    static func median(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted(); let n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    static func weightedMedian(_ xs: [Double], weights: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        guard weights.count == xs.count else { return median(xs) }
        let order = xs.indices.sorted { xs[$0] < xs[$1] }
        let total = weights.reduce(0, +)
        guard total > 0 else { return median(xs) }
        let half = total / 2
        var cum = 0.0
        for (pos, idx) in order.enumerated() {
            let w = max(0.0, weights[idx])
            cum += w
            if cum > half { return xs[idx] }
            if cum == half {

                let next = pos + 1 < order.count ? order[pos + 1] : idx
                return (xs[idx] + xs[next]) / 2
            }
        }
        return xs[order[order.count - 1]]
    }
}

private extension Double {
    var clampedUnit: Double { Swift.max(0.0, Swift.min(1.0, self)) }
}
private extension Int {
    func clamped(_ lo: Int, _ hi: Int) -> Int { Swift.max(lo, Swift.min(hi, self)) }
}
