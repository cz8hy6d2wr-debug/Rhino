import Foundation
import WhoopProtocol

public enum CoarseWorkoutClass: String, Equatable, Hashable, Sendable, Codable, CaseIterable {
    case walk
    case run
    case strength
    case cycle
    case ski

    case other
}

public struct WorkoutClassFeatures: Equatable, Sendable, Codable {

    public let durationSec: Double

    public let meanHR: Double
    public let peakHR: Int

    public let meanHRRPct: Double?

    public let hrCV: Double

    public let stillFraction: Double
    public let walkFraction: Double
    public let runFraction: Double

    public let tickCoverage: Double

    public let motionVariance: Double

    public let motionCV: Double

    public let kcalPerMin: Double?

    public init(durationSec: Double, meanHR: Double, peakHR: Int, meanHRRPct: Double?, hrCV: Double,
                stillFraction: Double, walkFraction: Double, runFraction: Double, tickCoverage: Double,
                motionVariance: Double, motionCV: Double, kcalPerMin: Double?) {
        self.durationSec = durationSec
        self.meanHR = meanHR; self.peakHR = peakHR; self.meanHRRPct = meanHRRPct; self.hrCV = hrCV
        self.stillFraction = stillFraction; self.walkFraction = walkFraction; self.runFraction = runFraction
        self.tickCoverage = tickCoverage
        self.motionVariance = motionVariance; self.motionCV = motionCV
        self.kcalPerMin = kcalPerMin
    }
}

public struct WorkoutClassPrediction: Equatable, Sendable, Codable {
    public let predictedClass: CoarseWorkoutClass

    public let confidence: Double

    public let scores: [CoarseWorkoutClass: Double]

    public init(predictedClass: CoarseWorkoutClass, confidence: Double, scores: [CoarseWorkoutClass: Double]) {
        self.predictedClass = predictedClass; self.confidence = confidence; self.scores = scores
    }
}

public protocol WorkoutTypeClassifying: Sendable {
    func classify(_ features: WorkoutClassFeatures) -> WorkoutClassPrediction
}

public struct HeuristicWorkoutClassifier: WorkoutTypeClassifying {
    public init() {}
    public func classify(_ features: WorkoutClassFeatures) -> WorkoutClassPrediction {
        WorkoutTypeClassifier.classify(features)
    }
}

public enum WorkoutTypeClassifier {

    public static let minTickCoverage: Double = 0.15

    public static let minPlausibleScore: Double = 0.40

    public static let minMargin: Double = 0.05

    public static func classify(_ features: WorkoutClassFeatures) -> WorkoutClassPrediction {
        let scores = allScores(features)
        let ranked = scores.sorted { $0.value > $1.value }
        guard let top = ranked.first else {
            return WorkoutClassPrediction(predictedClass: .other, confidence: 0, scores: scores)
        }
        let second = ranked.count > 1 ? ranked[1].value : 0.0
        let margin = max(0.0, top.value - second)
        let marginFactor = 0.5 + 0.5 * min(1.0, margin)
        var confidence = top.value * marginFactor

        let hrrKnown = features.meanHRRPct != nil
        let ticksKnown = features.tickCoverage >= minTickCoverage
        var completeness = 0.70
        if hrrKnown { completeness += 0.15 }
        if ticksKnown { completeness += 0.15 }
        confidence = min(1.0, max(0.0, confidence * completeness))

        if top.value < minPlausibleScore || margin < minMargin {
            return WorkoutClassPrediction(predictedClass: .other, confidence: confidence, scores: scores)
        }
        return WorkoutClassPrediction(predictedClass: top.key, confidence: confidence, scores: scores)
    }

    public static func allScores(_ f: WorkoutClassFeatures) -> [CoarseWorkoutClass: Double] {
        [
            .walk: walkScore(f),
            .run: runScore(f),
            .strength: strengthScore(f),
            .cycle: cycleScore(f),
            .ski: skiScore(f),
        ]
    }

    static func rampUp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        guard hi > lo else { return x >= hi ? 1 : 0 }
        return min(1, max(0, (x - lo) / (hi - lo)))
    }

    static func rampDown(_ x: Double, _ lo: Double, _ hi: Double) -> Double { 1 - rampUp(x, lo, hi) }

    static func plateau(_ x: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        min(rampUp(x, a, b), rampDown(x, c, d))
    }

    static func tickReliability(_ f: WorkoutClassFeatures) -> Double {
        rampUp(f.tickCoverage, minTickCoverage * 0.3, minTickCoverage)
    }

    static func gaitAbsenceScore(_ f: WorkoutClassFeatures) -> Double {
        guard f.tickCoverage >= minTickCoverage else { return 0.5 }
        return rampUp(f.stillFraction, 0.40, 0.75)
    }

    static func runScore(_ f: WorkoutClassFeatures) -> Double {
        let tick = rampUp(f.runFraction, 0.15, 0.55)
        let hr = rampUp(f.meanHRRPct ?? 55, 45, 75)
        let motion = plateau(f.motionVariance, 0.05, 0.10, 0.35, 0.60)
        let smooth = rampDown(f.hrCV, 0.05, 0.12)
        let tickWeighted = 0.55 * tick + 0.25 * hr + 0.15 * motion + 0.05 * smooth
        let fallback = 0.45 * hr + 0.35 * motion + 0.20 * smooth
        let rel = tickReliability(f)
        return tickWeighted * rel + fallback * (1 - rel)
    }

    static func walkScore(_ f: WorkoutClassFeatures) -> Double {
        let tick = rampUp(f.walkFraction, 0.15, 0.55)
        let hr = plateau(f.meanHRRPct ?? 30, 5, 15, 35, 55)
        let motion = plateau(f.motionVariance, 0.005, 0.02, 0.07, 0.12)
        let tickWeighted = 0.60 * tick + 0.25 * hr + 0.15 * motion
        let fallback = 0.55 * hr + 0.45 * motion
        let rel = tickReliability(f)
        return tickWeighted * rel + fallback * (1 - rel)
    }

    static func strengthScore(_ f: WorkoutClassFeatures) -> Double {
        let noGait = gaitAbsenceScore(f)
        let bursty = rampUp(f.hrCV, 0.06, 0.16)
        let hr = plateau(f.meanHRRPct ?? 45, 15, 30, 80, 100)
        let lowBurnRate = rampDown(f.kcalPerMin ?? 6, 6, 11)
        let lowMotion = rampDown(f.motionVariance, 0.05, 0.15)

        return 0.45 * bursty + 0.20 * noGait + 0.20 * lowMotion + 0.10 * hr + 0.05 * lowBurnRate
    }

    static func cycleScore(_ f: WorkoutClassFeatures) -> Double {
        let noGait = gaitAbsenceScore(f)
        let smooth = rampDown(f.hrCV, 0.04, 0.10)
        let hr = rampUp(f.meanHRRPct ?? 55, 35, 65)
        let stablePosture = rampDown(f.motionVariance, 0.02, 0.08)
        return 0.30 * noGait + 0.30 * smooth + 0.25 * hr + 0.15 * stablePosture
    }

    static func skiScore(_ f: WorkoutClassFeatures) -> Double {
        let noGait = gaitAbsenceScore(f)
        let variablePosture = plateau(f.motionVariance, 0.06, 0.14, 0.45, 0.70)
        let hr = plateau(f.meanHRRPct ?? 45, 20, 35, 85, 100)
        let intermittent = plateau(f.hrCV, 0.05, 0.09, 0.20, 0.32)
        return 0.30 * noGait + 0.30 * variablePosture + 0.20 * hr + 0.20 * intermittent
    }
}

public enum WorkoutTypeFeatureExtractor {

    public static func extract(hr: [HRSample], gravity: [GravitySample], steps: [StepSample],
                               start: Int, end: Int,
                               restingHR: Double? = nil, maxHR: Double? = nil,
                               caloriesKcal: Double? = nil) -> WorkoutClassFeatures? {
        guard end > start else { return nil }
        let hrWindow = hr.filter { $0.ts >= start && $0.ts <= end }.sorted { $0.ts < $1.ts }
        guard !hrWindow.isEmpty else { return nil }

        let durationSec = Double(end - start)
        let bpms = hrWindow.map { Double($0.bpm) }
        let meanHR = mean(bpms)
        let peakHR = hrWindow.map { $0.bpm }.max() ?? Int(meanHR.rounded())
        let hrCV = meanHR > 0 ? stddev(bpms) / meanHR : 0

        let restHR = restingHR ?? WorkoutDetector.deriveRestingHR(hrWindow.map { (ts: $0.ts, bpm: Double($0.bpm)) })
        let effMaxHR: Double? = maxHR ?? {
            let (est, _) = StrainScorer.estimateHRmax(bpms, age: nil)
            return est > 0 ? est : nil
        }()
        var meanHRRPct: Double? = nil
        if let m = effMaxHR, m > restHR {
            let hrReserve = m - restHR
            meanHRRPct = mean(bpms.map { StrainScorer.pctHRR($0, restingHR: restHR, hrReserve: hrReserve) })
        }

        let intensitySeries = WorkoutDetector.activitySeries(gravity)
            .filter { $0.ts >= start && $0.ts <= end }
            .map { $0.intensity }
        let motionMean = mean(intensitySeries)
        let motionVariance = variance(intensitySeries)
        let motionCV = motionMean > 0 ? stddev(intensitySeries) / motionMean : 0

        let stepsWindow = steps.filter { $0.ts >= start && $0.ts <= end }
        let validTicks = stepsWindow.compactMap { $0.activityClass }
        let tickCoverage = min(1.0, Double(validTicks.count) / max(1.0, durationSec))
        var stillFraction = 0.0, walkFraction = 0.0, runFraction = 0.0
        if !validTicks.isEmpty {
            let n = Double(validTicks.count)
            stillFraction = Double(validTicks.filter { $0 == 0 }.count) / n
            walkFraction = Double(validTicks.filter { $0 == 1 }.count) / n
            runFraction = Double(validTicks.filter { $0 == 2 }.count) / n
        }

        let kcalPerMin = caloriesKcal.map { $0 / (durationSec / 60.0) }

        return WorkoutClassFeatures(
            durationSec: durationSec, meanHR: meanHR, peakHR: peakHR, meanHRRPct: meanHRRPct, hrCV: hrCV,
            stillFraction: stillFraction, walkFraction: walkFraction, runFraction: runFraction,
            tickCoverage: tickCoverage, motionVariance: motionVariance, motionCV: motionCV,
            kcalPerMin: kcalPerMin)
    }

    static func mean(_ xs: [Double]) -> Double { xs.isEmpty ? 0 : xs.reduce(0, +) / Double(xs.count) }

    static func variance(_ xs: [Double]) -> Double {
        guard xs.count > 1 else { return 0 }
        let m = mean(xs)
        return xs.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(xs.count)
    }

    static func stddev(_ xs: [Double]) -> Double { variance(xs).squareRoot() }
}
