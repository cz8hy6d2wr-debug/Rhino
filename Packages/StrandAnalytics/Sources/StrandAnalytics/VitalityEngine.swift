import Foundation

public enum VitalityEngine {

    static let lnHazardPerYear = 0.6931471805599453 / 8.0

    static let overlapShrink = 0.75

    static let minBodyAge = 20.0, maxBodyAge = 90.0
    static let vitalityPerYear = 2.5

    public struct Inputs: Equatable, Sendable {
        public var chronoAge: Double
        public var restingHR: Double?
        public var restingHRNorm: Double?
        public var vo2max: Double?
        public var expectedVO2max: Double?
        public var sleepHours: Double?
        public var sleepConsistency: Double?
        public var rmssd: Double?
        public var rmssdNorm: Double?
        public var steps: Double?

        public var waistToHeight: Double?

        public var bodyFatPercent: Double?
        public var bodyFatReference: Double?

        public var nightsObserved: Int?

        public var exerciseMinutesPerWeek: Double?

        public var strengthMinutesPerWeek: Double?

        public var alcoholGramsPerWeek: Double?

        public var foodScore: Double?

        public var smoking: Smoking?

        public var confidence: [String: Double] = [:]

        public var bloodAge: Double?
        public var bloodFreshness: Double?
        public init(chronoAge: Double, restingHR: Double? = nil, restingHRNorm: Double? = nil, vo2max: Double? = nil,
                    expectedVO2max: Double? = nil, sleepHours: Double? = nil,
                    sleepConsistency: Double? = nil, rmssd: Double? = nil,
                    rmssdNorm: Double? = nil, steps: Double? = nil, nightsObserved: Int? = nil,
                    waistToHeight: Double? = nil, bodyFatPercent: Double? = nil, bodyFatReference: Double? = nil,
                    exerciseMinutesPerWeek: Double? = nil, strengthMinutesPerWeek: Double? = nil,
                    alcoholGramsPerWeek: Double? = nil, bloodAge: Double? = nil, bloodFreshness: Double? = nil,
                    foodScore: Double? = nil, smoking: Smoking? = nil) {
            self.chronoAge = chronoAge; self.restingHR = restingHR; self.restingHRNorm = restingHRNorm
            self.vo2max = vo2max
            self.expectedVO2max = expectedVO2max; self.sleepHours = sleepHours
            self.sleepConsistency = sleepConsistency; self.rmssd = rmssd
            self.rmssdNorm = rmssdNorm; self.steps = steps
            self.nightsObserved = nightsObserved
            self.waistToHeight = waistToHeight
            self.bodyFatPercent = bodyFatPercent
            self.bodyFatReference = bodyFatReference
            self.exerciseMinutesPerWeek = exerciseMinutesPerWeek
            self.strengthMinutesPerWeek = strengthMinutesPerWeek
            self.alcoholGramsPerWeek = alcoholGramsPerWeek
            self.bloodAge = bloodAge
            self.bloodFreshness = bloodFreshness
            self.foodScore = foodScore
            self.smoking = smoking
        }
    }

    public struct Contribution: Equatable, Sendable {
        public let key: String
        public let label: String
        public let lnHazard: Double
        public init(key: String, label: String, lnHazard: Double) {
            self.key = key; self.label = label; self.lnHazard = lnHazard
        }
    }

    public struct Result: Equatable, Sendable {
        public let vitality: Double
        public let bodyAge: Double
        public let chronoAge: Double
        public let deltaYears: Double
        public let bandYears: Double
        public let contributions: [Contribution]
        public let factorsUsed: Int

        public let bloodYears: Double

        public let confidence: Double
        public init(vitality: Double, bodyAge: Double, chronoAge: Double, deltaYears: Double,
                    bandYears: Double, contributions: [Contribution], factorsUsed: Int, bloodYears: Double = 0,
                    confidence: Double = 1) {
            self.vitality = vitality; self.bodyAge = bodyAge; self.chronoAge = chronoAge
            self.deltaYears = deltaYears; self.bandYears = bandYears
            self.contributions = contributions; self.factorsUsed = factorsUsed
            self.bloodYears = bloodYears
            self.confidence = confidence
        }
    }

    public static let minFactors = 3

    public static let waistToHeightReference = 0.5

    public static let optionalBodyKeys: Set<String> = ["waist", "bodyfat", "exercise", "strength", "alcohol", "nutrition", "smoking"]

    public enum Smoking: String, CaseIterable, Sendable {
        case never, quitBefore35, quit35to44, quit45to54, quit55Plus, current, vapeOnly
        public var yearsLost: Double {
            switch self {
            case .never, .quitBefore35, .vapeOnly: 0
            case .quit35to44: 1
            case .quit45to54: 4
            case .quit55Plus: 6
            case .current: 10
            }
        }
    }

    public static func nutritionLnHazard(score s: Double) -> Double {
        (50 - min(max(s, 10), 90)) / 80 * log(1 / 0.80)
    }

    public static func alcoholLnHazard(gramsPerWeek g: Double) -> Double {
        piecewise(max(0, g), [(100, 0), (150, 0.5 * lnHazardPerYear), (275, 1.5 * lnHazardPerYear),
                              (400, 4.5 * lnHazardPerYear)])
    }

    public static func bloodWeight(age: Double) -> Double { clamp(0.3 + 0.02 * (age - 30), 0.3, 0.7) }

    public static func bloodFreshness(days: Double) -> Double {
        days <= 90 ? 1 : days <= 181 ? 0.75 : days <= 273 ? 0.5 : days <= 365 ? 0.25 : 0
    }

    private static func piecewise(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.0 {
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return last.1
    }

    public static func exerciseLnHazard(minutesPerWeek m: Double) -> Double {
        piecewise(max(0, m), [(0, log(1 / 0.79)), (150, 0), (450, log(0.92))])
    }

    public static func strengthLnHazard(minutesPerWeek m: Double) -> Double {
        piecewise(max(0, m), [(0, 0), (30, log(0.85)), (130, log(0.85)), (240, log(0.95))])
    }

    public static func bodyFatReference(sex: String) -> Double? {
        switch sex { case "male": 25; case "female": 35; default: nil }
    }

    public static let minNights = 4

    public static let calibrationNights = 14
    public static let bandYears = 5.0

    public static func ageEffectYears(for contribution: Contribution) -> Double {
        contribution.lnHazard * overlapShrink / lnHazardPerYear
    }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }

    public static let seatedToNightRestingHR = 17.7

    public static func restingHRNorm(forAge age: Double, sex: String) -> Double {
        let male: [(Double, Double)] = [(24, 54.3), (35, 54.4), (45, 54.0), (55, 53.2), (65, 51.8), (75, 49.9), (82, 48.3)]
        let female: [(Double, Double)] = [(24, 61.3), (35, 58.7), (45, 56.6), (55, 54.9), (65, 53.4), (75, 52.3), (82, 51.7)]
        func interpolate(_ anchors: [(Double, Double)]) -> Double {
            if age <= anchors[0].0 { return anchors[0].1 }
            if age >= anchors[anchors.count - 1].0 { return anchors[anchors.count - 1].1 }
            for i in 1..<anchors.count where age <= anchors[i].0 {
                let (a0, v0) = anchors[i - 1]; let (a1, v1) = anchors[i]
                return v0 + (v1 - v0) * (age - a0) / (a1 - a0)
            }
            return anchors[anchors.count - 1].1
        }
        switch sex.lowercased() {
        case "male":   return interpolate(male)
        case "female": return interpolate(female)
        default:       return (interpolate(male) + interpolate(female)) / 2
        }
    }

    public static func rmssdNorm(forAge age: Double) -> Double {
        let anchors: [(Double, Double)] = [(20, 47), (30, 40), (40, 33), (50, 29), (60, 25), (70, 22), (80, 20)]
        if age <= anchors[0].0 { return anchors[0].1 }
        if age >= anchors[anchors.count - 1].0 { return anchors[anchors.count - 1].1 }
        for i in 1..<anchors.count where age <= anchors[i].0 {
            let (a0, v0) = anchors[i - 1]; let (a1, v1) = anchors[i]
            return v0 + (v1 - v0) * (age - a0) / (a1 - a0)
        }
        return anchors[anchors.count - 1].1
    }

    public static func vo2maxNorm(forAge age: Double, sex: String) -> Double {
        let male: [(Double, Double)] = [(25, 48.0), (35, 42.4), (45, 38.4), (55, 33.8), (65, 29.1), (75, 24.3)]
        let female: [(Double, Double)] = [(25, 37.6), (35, 33.6), (45, 30.2), (55, 26.7), (65, 23.4), (75, 20.0)]
        func interpolate(_ anchors: [(Double, Double)]) -> Double {
            if age <= anchors[0].0 { return anchors[0].1 }
            if age >= anchors[anchors.count - 1].0 { return anchors[anchors.count - 1].1 }
            for i in 1..<anchors.count where age <= anchors[i].0 {
                let (a0, v0) = anchors[i - 1]; let (a1, v1) = anchors[i]
                return v0 + (v1 - v0) * (age - a0) / (a1 - a0)
            }
            return anchors[anchors.count - 1].1
        }
        switch sex.lowercased() {
        case "male":   return interpolate(male)
        case "female": return interpolate(female)
        default:       return (interpolate(male) + interpolate(female)) / 2
        }
    }

    public static func sleepConsistency(nightlyHours: [Double]) -> Double? {
        let xs = nightlyHours.filter { $0 > 0 }
        guard xs.count >= 3 else { return nil }
        let mean = xs.reduce(0, +) / Double(xs.count)
        guard mean > 0 else { return nil }
        let variance = xs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(xs.count)
        let cv = variance.squareRoot() / mean
        return clamp(1 - cv, 0, 1)
    }

    public static func contributions(_ inputs: Inputs) -> [Contribution] {
        var out: [Contribution] = []
        if let rhr = inputs.restingHR, let ref = inputs.restingHRNorm {
            out.append(Contribution(key: "rhr", label: "Resting heart rate",
                                    lnHazard: ((rhr - ref) / 10) * 0.100))
        }
        if let vo2 = inputs.vo2max, let exp = inputs.expectedVO2max, exp > 0 {

            out.append(Contribution(key: "vo2max", label: "Cardio fitness",
                                    lnHazard: clamp((exp - vo2) / 3.5, -4, 4) * 0.130))
        }
        if let sh = inputs.sleepHours {
            let dev = max(0, abs(sh - 7.5) - 0.5)
            out.append(Contribution(key: "sleep", label: "Sleep duration",
                                    lnHazard: clamp(dev, 0, 3) * 0.110))
        }
        if let c = inputs.sleepConsistency {
            out.append(Contribution(key: "consistency", label: "Sleep regularity",
                                    lnHazard: (0.75 - clamp(c, 0, 1)) * 0.450))
        }
        if let h = inputs.rmssd, let norm = inputs.rmssdNorm, norm > 0 {
            out.append(Contribution(key: "hrv", label: "Heart-rate variability",
                                    lnHazard: clamp((norm - h) / norm, -1, 1) * 0.160))
        }
        if let w = inputs.waistToHeight, w > 0 {
            out.append(Contribution(key: "waist", label: "Waist to height",
                                    lnHazard: clamp((w - waistToHeightReference) / 0.1, 0, 3) * log(1.24)))
        }
        if inputs.waistToHeight == nil, inputs.chronoAge < 60,
           let bf = inputs.bodyFatPercent, let ref = inputs.bodyFatReference, bf > 0 {
            out.append(Contribution(key: "bodyfat", label: "Body fat",
                                    lnHazard: clamp((bf - ref) / 10, 0, 2) * log(1.11)))
        }
        if let m = inputs.exerciseMinutesPerWeek {
            out.append(Contribution(key: "exercise", label: "Exercise minutes", lnHazard: exerciseLnHazard(minutesPerWeek: m)))
        }
        if let m = inputs.strengthMinutesPerWeek {
            out.append(Contribution(key: "strength", label: "Strength training", lnHazard: strengthLnHazard(minutesPerWeek: m)))
        }
        if let g = inputs.alcoholGramsPerWeek {
            out.append(Contribution(key: "alcohol", label: "Alcohol", lnHazard: alcoholLnHazard(gramsPerWeek: g)))
        }
        if let s = inputs.smoking {
            out.append(Contribution(key: "smoking", label: "Smoking", lnHazard: s.yearsLost * lnHazardPerYear))
        }
        if let s = inputs.foodScore {
            out.append(Contribution(key: "nutrition", label: "Nutrition", lnHazard: nutritionLnHazard(score: s)))
        }
        if let s = inputs.steps {

            let deficit = (7000 - clamp(s, 0, 11000)) / 1000
            out.append(Contribution(key: "steps", label: "Daily steps",
                                    lnHazard: clamp(deficit, -4, 4) * 0.064))
        }

        return out.map { c in
            guard let k = inputs.confidence[c.key] else { return c }
            return Contribution(key: c.key, label: c.label, lnHazard: c.lnHazard * min(max(k, 0), 1))
        }
    }

    public static func compute(_ inputs: Inputs) -> Result? {
        guard inputs.chronoAge > 0 else { return nil }
        let contribs = contributions(inputs)
        guard contribs.filter({ !optionalBodyKeys.contains($0.key) }).count >= minFactors else { return nil }
        if let n = inputs.nightsObserved, n < minNights { return nil }
        let sumLn = contribs.reduce(0) { $0 + $1.lnHazard } * overlapShrink
        let known = contribs.map { min(max(inputs.confidence[$0.key] ?? 1, 0), 1) }
        let meanConfidence = known.isEmpty ? 1 : known.reduce(0, +) / Double(known.count)
        let deltaAge = sumLn / lnHazardPerYear
        let wearable = clamp(inputs.chronoAge + deltaAge, minBodyAge, maxBodyAge)

        var bodyAge = wearable
        if let blood = inputs.bloodAge, let fresh = inputs.bloodFreshness, fresh > 0 {

            let wB = bloodWeight(age: inputs.chronoAge) * min(fresh, 1)
            let wW = (1 - bloodWeight(age: inputs.chronoAge)) * max(meanConfidence, 0.05)
            bodyAge = clamp((wearable * wW + blood * wB) / (wW + wB), minBodyAge, maxBodyAge)
        }
        let delta = inputs.chronoAge - bodyAge
        let vitality = clamp(50 + delta * vitalityPerYear, 0, 100)
        return Result(vitality: vitality, bodyAge: bodyAge, chronoAge: inputs.chronoAge,
                      deltaYears: delta, bandYears: bandYears, contributions: contribs,
                      factorsUsed: contribs.count, bloodYears: bodyAge - wearable, confidence: meanConfidence)
    }
}
