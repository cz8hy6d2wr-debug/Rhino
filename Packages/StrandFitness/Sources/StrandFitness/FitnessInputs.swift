import Foundation

public struct FitnessHeartRateSample: Equatable, Sendable {
    public let ts: Double
    public let bpm: Double

    public init(ts: Double, bpm: Double) {
        self.ts = ts
        self.bpm = bpm
    }
}

public struct FitnessPhysiology: Equatable, Sendable {
    public enum Sex: String, Sendable { case male, female, unspecified }

    public var restingHeartRate: Double
    public var maxHeartRate: Double
    public var sex: Sex
    public var bodyMassKg: Double?

    public init(restingHeartRate: Double, maxHeartRate: Double, sex: Sex = .unspecified, bodyMassKg: Double? = nil) {
        self.restingHeartRate = restingHeartRate
        self.maxHeartRate = maxHeartRate
        self.sex = sex
        self.bodyMassKg = bodyMassKg
    }

    public func reserveFraction(_ bpm: Double) -> Double {
        let span = maxHeartRate - restingHeartRate
        return span > 0 ? (bpm - restingHeartRate) / span : 0
    }
}

public enum FitnessCardioKind: String, Sendable, CaseIterable {
    case running, cycling, rowing, walking, hiking, swimming, elliptical, stairs, mixed, other
}

public struct FitnessCardioSession: Equatable, Sendable {
    public let id: String
    public let start: Date
    public let durationS: Double
    public let kind: FitnessCardioKind
    public let activeEnergyKcal: Double?

    public let heartRate: [FitnessHeartRateSample]
    public let averageHeartRate: Double?

    public init(id: String, start: Date, durationS: Double, kind: FitnessCardioKind,
                activeEnergyKcal: Double? = nil, heartRate: [FitnessHeartRateSample] = [],
                averageHeartRate: Double? = nil) {
        self.id = id
        self.start = start
        self.durationS = max(0, durationS)
        self.kind = kind
        self.activeEnergyKcal = activeEnergyKcal
        self.heartRate = heartRate
        self.averageHeartRate = averageHeartRate
    }

    public var end: Date { start.addingTimeInterval(durationS) }
}

public struct FitnessStrengthSet: Equatable, Sendable {
    public let date: Date
    public let exerciseId: String
    public let primaryMuscleId: String?
    public let secondaryMuscleIds: [String]
    public let weightKg: Double?
    public let reps: Int?
    public let durationS: Double?

    public let includesBodyweight: Bool

    public let reportedRepsInReserve: Double?

    public init(date: Date, exerciseId: String, primaryMuscleId: String?, secondaryMuscleIds: [String] = [],
                weightKg: Double? = nil, reps: Int? = nil, durationS: Double? = nil,
                includesBodyweight: Bool = false, reportedRepsInReserve: Double? = nil) {
        self.date = date
        self.exerciseId = exerciseId
        self.primaryMuscleId = primaryMuscleId
        self.secondaryMuscleIds = secondaryMuscleIds
        self.weightKg = weightKg
        self.reps = reps
        self.durationS = durationS
        self.includesBodyweight = includesBodyweight
        self.reportedRepsInReserve = reportedRepsInReserve
    }
}
