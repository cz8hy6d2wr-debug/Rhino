import Foundation

public enum DataSourceKind: String, Sendable, Codable, Equatable, CaseIterable {
    case appleHealth
    case whoopExport

    case xiaomiBand

    case ouraImport

    case fitbitImport

    case garminImport

    case googleHealthImport

    case samsungImport, withingsImport, zeppImport, polarImport, stravaImport
}

public struct HealthSample: Sendable, Equatable, Hashable {

    public var type: String

    public var value: Double?

    public var valueString: String?

    public var unit: String?

    public var start: Date

    public var end: Date

    public var tzOffsetMin: Int

    public var sourceName: String?

    public init(
        type: String,
        value: Double?,
        valueString: String?,
        unit: String?,
        start: Date,
        end: Date,
        tzOffsetMin: Int,
        sourceName: String?
    ) {
        self.type = type
        self.value = value
        self.valueString = valueString
        self.unit = unit
        self.start = start
        self.end = end
        self.tzOffsetMin = tzOffsetMin
        self.sourceName = sourceName
    }

    public var dedupeKey: String {
        let v = valueString ?? value.map { String($0) } ?? ""
        return "\(type)|\(start.timeIntervalSince1970)|\(end.timeIntervalSince1970)|\(sourceName ?? "")|\(v)"
    }
}

public struct HealthWorkout: Sendable, Equatable {

    public var activityType: String

    public var durationS: Double?

    public var distanceM: Double?

    public var energyKcal: Double?

    public var avgHr: Double?

    public var maxHr: Double?
    public var start: Date
    public var end: Date
    public var tzOffsetMin: Int
    public var sourceName: String?

    public init(
        activityType: String,
        durationS: Double?,
        distanceM: Double?,
        energyKcal: Double?,
        avgHr: Double? = nil,
        maxHr: Double? = nil,
        start: Date,
        end: Date,
        tzOffsetMin: Int,
        sourceName: String?
    ) {
        self.activityType = activityType
        self.durationS = durationS
        self.distanceM = distanceM
        self.energyKcal = energyKcal
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.start = start
        self.end = end
        self.tzOffsetMin = tzOffsetMin
        self.sourceName = sourceName
    }
}

public enum SleepStage: String, Sendable, Equatable, CaseIterable {
    case inBed
    case asleepUnspecified
    case asleepCore
    case asleepDeep
    case asleepREM
    case awake
    case unknown

    public static func from(rawValue raw: String) -> SleepStage {
        switch raw {
        case "HKCategoryValueSleepAnalysisInBed", "InBed", "0":
            return .inBed
        case "HKCategoryValueSleepAnalysisAsleep", "HKCategoryValueSleepAnalysisAsleepUnspecified", "Asleep", "1":
            return .asleepUnspecified
        case "HKCategoryValueSleepAnalysisAsleepCore", "AsleepCore", "3":
            return .asleepCore
        case "HKCategoryValueSleepAnalysisAsleepDeep", "AsleepDeep", "4":
            return .asleepDeep
        case "HKCategoryValueSleepAnalysisAsleepREM", "AsleepREM", "5":
            return .asleepREM
        case "HKCategoryValueSleepAnalysisAwake", "Awake", "2":
            return .awake
        default:
            return .unknown
        }
    }
}

public struct SleepStageInterval: Sendable, Equatable {
    public var stage: SleepStage
    public var start: Date
    public var end: Date
    public var tzOffsetMin: Int
    public var sourceName: String?

    public init(
        stage: SleepStage,
        start: Date,
        end: Date,
        tzOffsetMin: Int,
        sourceName: String?
    ) {
        self.stage = stage
        self.start = start
        self.end = end
        self.tzOffsetMin = tzOffsetMin
        self.sourceName = sourceName
    }
}

public struct WhoopCycleRow: Sendable, Equatable {

    public var cycleStart: Date?
    public var cycleEnd: Date?

    public var tzOffsetMin: Int

    public var recoveryScore: Double?
    public var restingHeartRate: Double?
    public var hrvMs: Double?
    public var skinTempCelsius: Double?
    public var bloodOxygenPct: Double?
    public var dayStrain: Double?
    public var energyKcal: Double?
    public var avgHeartRate: Double?
    public var maxHeartRate: Double?

    public var sleepOnset: Date?
    public var wakeOnset: Date?
    public var sleepPerformancePct: Double?
    public var respiratoryRate: Double?
    public var asleepDurationMin: Double?
    public var inBedDurationMin: Double?
    public var lightSleepDurationMin: Double?
    public var deepSleepDurationMin: Double?
    public var remDurationMin: Double?
    public var awakeDurationMin: Double?
    public var sleepEfficiencyPct: Double?
    public var sleepConsistencyPct: Double?
    public var sleepNeedMin: Double?
    public var sleepDebtMin: Double?

    public init() {
        self.cycleStart = nil
        self.cycleEnd = nil
        self.tzOffsetMin = 0
    }
}

public struct WhoopSleepRow: Sendable, Equatable {
    public var cycleStart: Date?
    public var sleepOnset: Date?
    public var wakeOnset: Date?
    public var tzOffsetMin: Int
    public var isNap: Bool

    public var sleepPerformancePct: Double?
    public var respiratoryRate: Double?
    public var asleepDurationMin: Double?
    public var inBedDurationMin: Double?
    public var lightSleepDurationMin: Double?
    public var deepSleepDurationMin: Double?
    public var remDurationMin: Double?
    public var awakeDurationMin: Double?
    public var sleepEfficiencyPct: Double?
    public var sleepConsistencyPct: Double?
    public var sleepNeedMin: Double?
    public var sleepDebtMin: Double?

    public init() {
        self.cycleStart = nil
        self.sleepOnset = nil
        self.wakeOnset = nil
        self.tzOffsetMin = 0
        self.isNap = false
    }
}

public struct WhoopWorkoutRow: Sendable, Equatable {
    public var cycleStart: Date?
    public var workoutStart: Date?
    public var workoutEnd: Date?
    public var tzOffsetMin: Int

    public var activityName: String?
    public var activityStrain: Double?
    public var energyKcal: Double?
    public var avgHeartRate: Double?
    public var maxHeartRate: Double?

    public var hrZone1Pct: Double?
    public var hrZone2Pct: Double?
    public var hrZone3Pct: Double?
    public var hrZone4Pct: Double?
    public var hrZone5Pct: Double?

    public var distanceMeters: Double?
    public var altitudeGainMeters: Double?
    public var altitudeChangeMeters: Double?

    public init() {
        self.cycleStart = nil
        self.workoutStart = nil
        self.workoutEnd = nil
        self.tzOffsetMin = 0
    }
}

public struct WhoopJournalRow: Sendable, Equatable {
    public var cycleStart: Date?
    public var tzOffsetMin: Int
    public var question: String?
    public var answer: String?
    public var notes: String?

    public init() {
        self.cycleStart = nil
        self.tzOffsetMin = 0
    }
}

public enum XiaomiSleepStage: String, Sendable, Equatable, CaseIterable {
    case awake
    case light
    case deep
    case rem
    case awakeInBed
    case unknown

    public static func from(state: Int) -> XiaomiSleepStage {
        switch state {
        case 1: return .awake
        case 2: return .light
        case 3: return .deep
        case 4: return .rem
        case 5: return .awakeInBed
        default: return .unknown
        }
    }

    public static func deepLightReversed(deepMin: Double?, lightMin: Double?,
                                         items: [(state: Int, seconds: Int)]) -> Bool? {
        guard let deepMin, let lightMin else { return nil }
        let two = Double(items.filter { $0.state == 2 }.reduce(0) { $0 + $1.seconds }) / 60
        let three = Double(items.filter { $0.state == 3 }.reduce(0) { $0 + $1.seconds }) / 60
        let asDocumented = abs(three - deepMin) + abs(two - lightMin)
        let reversed = abs(two - deepMin) + abs(three - lightMin)
        return asDocumented == reversed ? nil : reversed < asDocumented
    }
}

public struct XiaomiSleepStageInterval: Sendable, Equatable {
    public var stage: XiaomiSleepStage
    public var start: Date
    public var end: Date

    public init(stage: XiaomiSleepStage, start: Date, end: Date) {
        self.stage = stage
        self.start = start
        self.end = end
    }
}

public struct XiaomiSleepSession: Sendable, Equatable {
    public var bedtime: Date
    public var wakeTime: Date
    public var deepMin: Double?
    public var lightMin: Double?
    public var remMin: Double?
    public var awakeMin: Double?
    public var avgHr: Int?
    public var minHr: Int?
    public var maxHr: Int?
    public var awakeCount: Int?
    public var sleepScore: Int?
    public var stages: [XiaomiSleepStageInterval]

    public init(
        bedtime: Date,
        wakeTime: Date,
        deepMin: Double? = nil,
        lightMin: Double? = nil,
        remMin: Double? = nil,
        awakeMin: Double? = nil,
        avgHr: Int? = nil,
        minHr: Int? = nil,
        maxHr: Int? = nil,
        awakeCount: Int? = nil,
        sleepScore: Int? = nil,
        stages: [XiaomiSleepStageInterval] = []
    ) {
        self.bedtime = bedtime
        self.wakeTime = wakeTime
        self.deepMin = deepMin
        self.lightMin = lightMin
        self.remMin = remMin
        self.awakeMin = awakeMin
        self.avgHr = avgHr
        self.minHr = minHr
        self.maxHr = maxHr
        self.awakeCount = awakeCount
        self.sleepScore = sleepScore
        self.stages = stages
    }
}

public struct XiaomiDailyRow: Sendable, Equatable {
    public var day: String
    public var dayStart: Date

    public var steps: Int?
    public var distanceM: Double?
    public var activeKcal: Double?
    public var intensityMin: Double?
    public var standCount: Int?

    public var restingHr: Int?
    public var avgHr: Int?
    public var minHr: Int?
    public var maxHr: Int?

    public var totalSleepMin: Double?
    public var deepMin: Double?
    public var lightMin: Double?
    public var remMin: Double?
    public var awakeMin: Double?
    public var sleepScore: Int?

    public var avgStress: Int?
    public var avgSpo2: Double?
    public var vitality: Int?

    public init(day: String, dayStart: Date) {
        self.day = day
        self.dayStart = dayStart
    }
}

public struct XiaomiImportResult: Sendable, Equatable {
    public var days: [XiaomiDailyRow]
    public var sleeps: [XiaomiSleepSession]
    public var summary: ImportSummary

    public init(days: [XiaomiDailyRow], sleeps: [XiaomiSleepSession], summary: ImportSummary) {
        self.days = days
        self.sleeps = sleeps
        self.summary = summary
    }
}

public enum WearableBrand: String, Sendable, Equatable, CaseIterable {
    case oura
    case fitbit
    case garmin
    case googleHealth
    case samsung, withings, zepp, polar, strava
    case xiaomi

    public var sourceId: String {
        switch self {
        case .oura:   return "oura-import"
        case .fitbit: return "fitbit-import"
        case .garmin: return "garmin-import"
        case .googleHealth: return "google-health-import"
        case .samsung: return "samsung-import"
        case .withings: return "withings-import"
        case .zepp: return "zepp-import"
        case .polar: return "polar-import"
        case .strava: return "strava-import"
        case .xiaomi: return "xiaomi-band"
        }
    }

    public var displayName: String {
        switch self {
        case .oura:   return "Oura"
        case .fitbit: return "Fitbit"
        case .garmin: return "Garmin"
        case .googleHealth: return "Google Health"
        case .samsung: return "Samsung Health"
        case .withings: return "Withings"
        case .zepp: return "Zepp"
        case .polar: return "Polar"
        case .strava: return "Strava"
        case .xiaomi: return "Mi Fitness"
        }
    }

    public var dataSourceKind: DataSourceKind {
        switch self {
        case .oura:   return .ouraImport
        case .fitbit: return .fitbitImport
        case .garmin: return .garminImport
        case .googleHealth: return .googleHealthImport
        case .samsung: return .samsungImport
        case .withings: return .withingsImport
        case .zepp: return .zeppImport
        case .polar: return .polarImport
        case .strava: return .stravaImport
        case .xiaomi: return .xiaomiBand
        }
    }
}

public struct WearableSleepStageInterval: Sendable, Equatable {

    public var stage: String
    public var start: Date
    public var end: Date

    public init(stage: String, start: Date, end: Date) {
        self.stage = stage
        self.start = start
        self.end = end
    }
}

public struct WearableSleepSession: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var deepMin: Double?
    public var lightMin: Double?
    public var remMin: Double?
    public var awakeMin: Double?
    public var totalSleepMin: Double?
    public var efficiencyPct: Double?
    public var avgHr: Int?
    public var lowestHr: Int?
    public var avgHrvMs: Double?
    public var respRateBpm: Double?
    public var sleepScore: Int?
    public var stages: [WearableSleepStageInterval]

    public init(
        start: Date,
        end: Date,
        deepMin: Double? = nil,
        lightMin: Double? = nil,
        remMin: Double? = nil,
        awakeMin: Double? = nil,
        totalSleepMin: Double? = nil,
        efficiencyPct: Double? = nil,
        avgHr: Int? = nil,
        lowestHr: Int? = nil,
        avgHrvMs: Double? = nil,
        respRateBpm: Double? = nil,
        sleepScore: Int? = nil,
        stages: [WearableSleepStageInterval] = []
    ) {
        self.start = start
        self.end = end
        self.deepMin = deepMin
        self.lightMin = lightMin
        self.remMin = remMin
        self.awakeMin = awakeMin
        self.totalSleepMin = totalSleepMin
        self.efficiencyPct = efficiencyPct
        self.avgHr = avgHr
        self.lowestHr = lowestHr
        self.avgHrvMs = avgHrvMs
        self.respRateBpm = respRateBpm
        self.sleepScore = sleepScore
        self.stages = stages
    }
}

public struct WearableDailyRow: Sendable, Equatable {
    public var day: String
    public var avgHr: Int? = nil
    public var maxHr: Int? = nil
    public var weightKg: Double? = nil

    public var steps: Int?
    public var distanceM: Double?
    public var activeKcal: Double?
    public var totalKcal: Double?

    public var restingHr: Int?
    public var avgHrvMs: Double?
    public var respRateBpm: Double?
    public var skinTempDevC: Double?
    public var spo2Pct: Double?
    public var avgStress: Int?
    public var vo2max: Double?

    public var totalSleepMin: Double?
    public var deepMin: Double?
    public var lightMin: Double?
    public var remMin: Double?
    public var awakeMin: Double?
    public var efficiencyPct: Double?

    public var readinessScore: Int?
    public var sleepScore: Int?

    public init(day: String) {
        self.day = day
    }
}

public struct WearableWorkout: Sendable, Equatable {
    public var sport: String
    public var start: Date
    public var end: Date
    public var energyKcal: Double?
    public var avgHr: Int?
    public var maxHr: Int?
    public var distanceM: Double?
    public var steps: Int?
}

public struct WearableHeartPoint: Sendable, Equatable {
    public var ts: Int
    public var bpm: Int
}

public struct WearableImportResult: Sendable, Equatable {
    public var brand: WearableBrand
    public var days: [WearableDailyRow]
    public var sleeps: [WearableSleepSession]
    public var summary: ImportSummary
    public var workouts: [WearableWorkout]
    public var heartRate: [WearableHeartPoint]

    public init(brand: WearableBrand, days: [WearableDailyRow], sleeps: [WearableSleepSession], summary: ImportSummary,
                workouts: [WearableWorkout] = [], heartRate: [WearableHeartPoint] = []) {
        self.brand = brand
        self.days = days
        self.sleeps = sleeps
        self.summary = summary
        self.workouts = workouts
        self.heartRate = heartRate
    }
}

public struct ImportSummary: Sendable, Equatable {
    public var sourceKind: DataSourceKind
    public var recordCount: Int
    public var earliest: Date?
    public var latest: Date?

    public var countsByCategory: [String: Int]

    public var skippedSpans: Int

    public init(
        sourceKind: DataSourceKind,
        recordCount: Int,
        earliest: Date?,
        latest: Date?,
        countsByCategory: [String: Int],
        skippedSpans: Int = 0
    ) {
        self.sourceKind = sourceKind
        self.recordCount = recordCount
        self.earliest = earliest
        self.latest = latest
        self.countsByCategory = countsByCategory
        self.skippedSpans = skippedSpans
    }
}

public struct AppleHealthImportResult: Sendable, Equatable {
    public var samples: [HealthSample]
    public var workouts: [HealthWorkout]
    public var sleepIntervals: [SleepStageInterval]
    public var summary: ImportSummary

    public var sampleDailies: [AppleDailyAggregate]

    public init(
        samples: [HealthSample],
        workouts: [HealthWorkout],
        sleepIntervals: [SleepStageInterval],
        summary: ImportSummary,
        sampleDailies: [AppleDailyAggregate] = []
    ) {
        self.samples = samples
        self.workouts = workouts
        self.sleepIntervals = sleepIntervals
        self.summary = summary
        self.sampleDailies = sampleDailies
    }
}

public struct WhoopImportResult: Sendable, Equatable {
    public var cycles: [WhoopCycleRow]
    public var sleeps: [WhoopSleepRow]
    public var workouts: [WhoopWorkoutRow]
    public var journal: [WhoopJournalRow]
    public var summary: ImportSummary

    public init(
        cycles: [WhoopCycleRow],
        sleeps: [WhoopSleepRow],
        workouts: [WhoopWorkoutRow],
        journal: [WhoopJournalRow],
        summary: ImportSummary
    ) {
        self.cycles = cycles
        self.sleeps = sleeps
        self.workouts = workouts
        self.journal = journal
        self.summary = summary
    }
}

public enum ImportError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    case fileNotFound(String)
    case notAZipOrFolder(String)
    case missingEntry(String)
    case xmlParseFailed(String)
    case emptyExport(String)

    public var description: String {
        switch self {
        case .fileNotFound(let p):    return "File not found: \(p)"
        case .notAZipOrFolder(let p): return "Expected a folder or .zip: \(p)"
        case .missingEntry(let e):    return "Required entry not found: \(e)"
        case .xmlParseFailed(let m):  return "XML parse failed: \(m)"
        case .emptyExport(let m):     return "Export contained no usable data: \(m)"
        }
    }

    public var errorDescription: String? { description }
}
