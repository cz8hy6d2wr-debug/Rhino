import Foundation
import SuperAgeCore
import WhoopStore

public enum BioAge {

    public typealias DomainResult = SuperAgeCore.FitnessAgeResult

    public struct PhoneMetrics: Equatable, Sendable {
        public var vo2Max: Double?
        public var systolicBloodPressure: Double?
        public var diastolicBloodPressure: Double?
        public var bloodGlucose: Double?
        public var walkingHeartRateAverage: Double?
        public var bodyFatPercentage: Double?
        public var leanBodyMass: Double?
        public var flightsClimbed: Double?
        public var standHours: Double?
        public var sixMinuteWalkTestDistance: Double?
        public var stairAscentSpeed: Double?
        public var stairDescentSpeed: Double?
        public var walkingSteadiness: Double?
        public var walkingAsymmetry: Double?
        public var walkingDoubleSupport: Double?
        public var timeInDaylight: Double?

        public init(
            vo2Max: Double? = nil,
            systolicBloodPressure: Double? = nil,
            diastolicBloodPressure: Double? = nil,
            bloodGlucose: Double? = nil,
            walkingHeartRateAverage: Double? = nil,
            bodyFatPercentage: Double? = nil,
            leanBodyMass: Double? = nil,
            flightsClimbed: Double? = nil,
            standHours: Double? = nil,
            sixMinuteWalkTestDistance: Double? = nil,
            stairAscentSpeed: Double? = nil,
            stairDescentSpeed: Double? = nil,
            walkingSteadiness: Double? = nil,
            walkingAsymmetry: Double? = nil,
            walkingDoubleSupport: Double? = nil,
            timeInDaylight: Double? = nil
        ) {
            self.vo2Max = vo2Max
            self.systolicBloodPressure = systolicBloodPressure
            self.diastolicBloodPressure = diastolicBloodPressure
            self.bloodGlucose = bloodGlucose
            self.walkingHeartRateAverage = walkingHeartRateAverage
            self.bodyFatPercentage = bodyFatPercentage
            self.leanBodyMass = leanBodyMass
            self.flightsClimbed = flightsClimbed
            self.standHours = standHours
            self.sixMinuteWalkTestDistance = sixMinuteWalkTestDistance
            self.stairAscentSpeed = stairAscentSpeed
            self.stairDescentSpeed = stairDescentSpeed
            self.walkingSteadiness = walkingSteadiness
            self.walkingAsymmetry = walkingAsymmetry
            self.walkingDoubleSupport = walkingDoubleSupport
            self.timeInDaylight = timeInDaylight
        }
    }

    public struct Body: Equatable, Sendable {
        public var heightCm: Double?
        public var weightKg: Double?

        public var isSmoker: Bool?

        public init(heightCm: Double? = nil, weightKg: Double? = nil, isSmoker: Bool? = nil) {
            self.heightCm = heightCm
            self.weightKg = weightKg
            self.isSmoker = isSmoker
        }
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    public static func bmi(heightCm: Double?, weightKg: Double?) -> Double? {
        guard let heightCm, let weightKg, heightCm > 0, weightKg > 0 else { return nil }
        let metres = heightCm / 100
        return weightKg / (metres * metres)
    }

    public static func exerciseMinutes(zoneMinutesPerDay: [Double]?) -> Double? {
        guard let zoneMinutesPerDay, zoneMinutesPerDay.count >= 5 else { return nil }
        let atOrAboveZone2 = zoneMinutesPerDay.dropFirst().reduce(0, +)
        return atOrAboveZone2 > 0 ? atOrAboveZone2 : nil
    }

    public static func metrics(
        days: [DailyMetric],
        restScores: [Double] = [],
        exerciseMinutesPerDay: Double? = nil,
        body: Body = Body(),
        phone: PhoneMetrics = PhoneMetrics()
    ) -> FitnessAgeMetrics {
        let sleepHours = days.compactMap { $0.totalSleepMin }.filter { $0 > 0 }.map { $0 / 60 }

        return FitnessAgeMetrics(
            restingHeartRate: median(days.compactMap { $0.restingHr }.map(Double.init)),

            vo2Max: phone.vo2Max,

            heartRateVariability: median(days.compactMap { $0.avgSdnn }),
            respiratoryRate: median(days.compactMap { $0.respRateBpm }),
            systolicBloodPressure: phone.systolicBloodPressure,
            diastolicBloodPressure: phone.diastolicBloodPressure,
            oxygenSaturation: median(days.compactMap { $0.spo2Pct }),
            walkingHeartRateAverage: phone.walkingHeartRateAverage,
            stepCount: mean(days.compactMap { $0.steps }.map(Double.init)),
            activeEnergy: mean(days.compactMap { $0.activeKcalEst }),
            exerciseTime: exerciseMinutesPerDay,
            flightsClimbed: phone.flightsClimbed,
            sixMinuteWalkTestDistance: phone.sixMinuteWalkTestDistance,
            standHours: phone.standHours,
            stairAscentSpeed: phone.stairAscentSpeed,
            stairDescentSpeed: phone.stairDescentSpeed,
            sleepHours: median(sleepHours),
            sleepScore: median(restScores).map { Int($0.rounded()) },

            sleepingWristTemperatureDeviation: median(days.compactMap { $0.skinTempDevC }),
            bodyFatPercentage: phone.bodyFatPercentage,
            leanBodyMass: phone.leanBodyMass,
            height: body.heightCm,
            bodyMassIndex: bmi(heightCm: body.heightCm, weightKg: body.weightKg),
            bloodGlucose: phone.bloodGlucose,
            walkingSteadiness: phone.walkingSteadiness,
            walkingAsymmetry: phone.walkingAsymmetry,
            walkingDoubleSupport: phone.walkingDoubleSupport,
            isSmoker: body.isSmoker,
            timeInDaylight: phone.timeInDaylight
        )
    }

    public static func biologicalSex(_ sex: String) -> FitnessAgeBiologicalSex {
        switch sex.lowercased() {
        case "male":      return .male
        case "female":    return .female
        case "intersex":  return .intersex
        default:          return .unknown
        }
    }

    public static func score(
        chronologicalAge: Int,
        sex: String,
        days: [DailyMetric],
        restScores: [Double] = [],
        exerciseMinutesPerDay: Double? = nil,
        body: Body = Body(),
        phone: PhoneMetrics = PhoneMetrics()
    ) -> DomainResult? {
        let profile = FitnessAgeProfile(
            chronologicalAge: chronologicalAge,
            biologicalSex: biologicalSex(sex)
        )
        guard profile.isValidForCalculation else { return nil }
        let result = FitnessAgeCalculator().calculate(FitnessAgeInput(
            profile: profile,
            metrics: metrics(days: days, restScores: restScores,
                             exerciseMinutesPerDay: exerciseMinutesPerDay, body: body, phone: phone)
        ))

        guard result.metricsUsed > 0 else { return nil }
        return result
    }
}
