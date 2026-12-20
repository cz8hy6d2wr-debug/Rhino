import Foundation

public enum MaintenanceModel {

    public struct Day: Equatable, Sendable {
        public let day: String

        public let intakeKcal: Double?

        public let burnKcal: Double?

        public let wornShare: Double?

        public init(day: String, intakeKcal: Double? = nil, burnKcal: Double? = nil, wornShare: Double? = nil) {
            self.day = day; self.intakeKcal = intakeKcal; self.burnKcal = burnKcal; self.wornShare = wornShare
        }
    }

    public enum Start: String, Equatable, Sendable { case strap, profile }

    public enum Stage: String, Equatable, Sendable {

        case starting

        case learning

        case measured
    }

    public struct Estimate: Equatable, Sendable {
        public let kcal: Double

        public let errorKcal: Double
        public let stage: Stage
        public let start: Start
        public let startKcal: Double

        public let scaleKcal: Double?

        public let startShare: Double

        public let wearableKcal: Double?
        public var wearableRatio: Double? {
            guard let scaleKcal, let wearableKcal, wearableKcal > 0 else { return nil }
            return scaleKcal / wearableKcal
        }
        public let trendKgPerWeek: Double?

        public let kcalPerKg: Double
        public let intakeDays: Int
        public let weighIns: Int

        public var low: Double { kcal - errorKcal }
        public var high: Double { kcal + errorKcal }
    }

    public static let windowDays = 56

    public static let minIntakeDays = 7
    public static let minWeighIns = 4
    public static let minSpanDays = 14

    static let minPairDays = 7

    static let wholeDayWorn = 0.95
    static let startStrapError = 0.15
    static let startProfileError = 0.25
    static let underReporting = 0.05
    static let activityFactor = 1.4
    static let fatKcalPerKg = 9_440.0
    static let leanKcalPerKg = 1_816.0
    static let forbesKg = 10.4

    public static func estimate(days: [Day], weighIns: [(day: String, kg: Double)], bodyFatPercent: Double?,
                                profile: UserProfile, today: String) -> Estimate? {
        func back(_ day: String) -> Int? {
            guard day < today, let n = AdaptiveExpenditureEngine.dayCount(from: day, to: today) else { return nil }
            return n - 1
        }
        let recent = days.filter { back($0.day).map { $0 >= 1 && $0 <= windowDays } ?? false }

        let wornDays = recent.filter { ($0.wornShare ?? 0) >= wholeDayWorn && back($0.day).map { $0 <= 28 } == true }
            .compactMap(\.burnKcal).filter { (800...8_000).contains($0) }
        let start: (kcal: Double, error: Double, kind: Start)
        if wornDays.count >= 5 {
            let mean = wornDays.reduce(0, +) / Double(wornDays.count)
            start = (mean, mean * startStrapError, .strap)
        } else if let bmr = Calories.bmrKcalPerDay(profile: profile) {
            let kcal = bmr * activityFactor
            start = (kcal, kcal * startProfileError, .profile)
        } else {
            return nil
        }

        let weights = gated(weighIns.compactMap { w -> (Int, Double)? in
            guard w.kg.isFinite, (25...350).contains(w.kg), let b = back(w.day), b >= 1, b <= windowDays else { return nil }
            return (-b, w.kg)
        })
        let intakeDays = recent.filter { $0.intakeKcal.map { (500...10_000).contains($0) } ?? false }
        let latestKg = weights.last?.1 ?? profile.weightKg
        let rho = kcalPerKg(weightKg: latestKg, bodyFatPercent: bodyFatPercent, profile: profile)
        var scale: (kcal: Double, error: Double, slope: Double)?
        if intakeDays.count >= minIntakeDays, weights.count >= minWeighIns,
           let first = weights.first?.0, let last = weights.last?.0, last - first >= minSpanDays,
           let fit = theilSen(weights) {
            let kcals = intakeDays.compactMap(\.intakeKcal)
            let eaten = kcals.reduce(0, +) / Double(kcals.count)
            let intakeError = standardDeviation(kcals) / sqrt(Double(kcals.count))
            let kcal = eaten - fit.slope * rho
            let error = (pow(fit.slopeError * rho, 2) + pow(intakeError, 2) + pow(eaten * underReporting, 2)).squareRoot()
            if kcal.isFinite, kcal > 800 { scale = (kcal, error, fit.slope) }
        }

        let wearable: Double? = {
            let burns = intakeDays.filter { ($0.wornShare ?? 0) >= wholeDayWorn }.compactMap(\.burnKcal)
                .filter { (800...8_000).contains($0) }
            return burns.count >= minIntakeDays ? burns.reduce(0, +) / Double(burns.count) : nil
        }()

        let startWeight = 1 / (start.error * start.error)
        let scaleWeight = scale.map { 1 / ($0.error * $0.error) } ?? 0
        let total = startWeight + scaleWeight
        let kcal = (start.kcal * startWeight + (scale?.kcal ?? 0) * scaleWeight) / total
        let share = startWeight / total
        let stage: Stage = scale == nil ? .starting : share >= 0.25 ? .learning : .measured
        return Estimate(kcal: kcal, errorKcal: (1 / total).squareRoot(), stage: stage, start: start.kind,
                        startKcal: start.kcal, scaleKcal: scale?.kcal, startShare: share, wearableKcal: wearable,
                        trendKgPerWeek: scale.map { $0.slope * 7 }, kcalPerKg: rho,
                        intakeDays: intakeDays.count, weighIns: weights.count)
    }

    public static func kcalPerKg(weightKg: Double, bodyFatPercent: Double?, profile: UserProfile) -> Double {
        let fatPercent: Double = {
            if let bodyFatPercent, (3...70).contains(bodyFatPercent) { return bodyFatPercent }
            let heightM = profile.heightCm / 100
            guard heightM > 0.5, weightKg > 0 else { return 25 }
            let bmi = weightKg / (heightM * heightM)
            let male: Double = profile.sex == "male" ? 1 : profile.sex == "female" ? 0 : 0.5
            return min(60, max(5, 1.2 * bmi + 0.23 * max(18, profile.age) - 10.8 * male - 5.4))
        }()
        let fatMass = weightKg * fatPercent / 100
        let fatShare = fatMass / (fatMass + forbesKg)
        return fatShare * fatKcalPerKg + (1 - fatShare) * leanKcalPerKg
    }

    static func gated(_ points: [(Int, Double)]) -> [(Int, Double)] {
        var byDay: [Int: Double] = [:]
        for p in points { byDay[p.0] = p.1 }
        var smoothed: Double?
        var kept: [(Int, Double)] = []
        for (day, kg) in byDay.sorted(by: { $0.key < $1.key }) {
            let centre = smoothed ?? kg
            if abs(kg - centre) <= max(3, centre * 0.04) { kept.append((day, kg)) }
            smoothed = 0.25 * kg + 0.75 * centre
        }
        return kept
    }

    static func theilSen(_ points: [(Int, Double)]) -> (slope: Double, slopeError: Double)? {
        var slopes: [Double] = []
        for i in points.indices {
            for j in points.indices where j > i && points[j].0 - points[i].0 >= minPairDays {
                slopes.append((points[j].1 - points[i].1) / Double(points[j].0 - points[i].0))
            }
        }
        guard let slope = median(slopes),
              let intercept = median(points.map { $0.1 - slope * Double($0.0) }) else { return nil }
        let residuals = points.map { $0.1 - (intercept + slope * Double($0.0)) }
        let spread = 1.4826 * (median(residuals.map { abs($0) }) ?? 0)
        let meanDay = points.reduce(0.0) { $0 + Double($1.0) } / Double(points.count)
        let sxx = points.reduce(0.0) { $0 + pow(Double($1.0) - meanDay, 2) }
        guard sxx > 0 else { return nil }

        return (slope, max(spread, 0.2) / sxx.squareRoot())
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted(), m = s.count / 2
        return s.count.isMultiple(of: 2) ? (s[m - 1] + s[m]) / 2 : s[m]
    }

    static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)).squareRoot()
    }
}
