import Foundation

public enum StrengthDataSource: String, Codable, Sendable, CaseIterable {
    case noopNative = "noop_native"
    case hevyAPI = "hevy_api"
    case hevyCSV = "hevy_csv"
    case liftosaur
    case fitNotes = "fitnotes"
    case strong
    case imported
    case manual
}

public struct StrengthExerciseMapping: Equatable, Codable, Sendable {
    public let normalizedTitle: String
    public let displayTitle: String
    public let primaryMuscleGroup: HevyMuscleGroup
    public let secondaryMuscleGroups: [HevyMuscleGroup]

    public init(normalizedTitle: String, displayTitle: String, primaryMuscleGroup: HevyMuscleGroup,
                secondaryMuscleGroups: [HevyMuscleGroup]) {
        self.normalizedTitle = normalizedTitle
        self.displayTitle = displayTitle
        self.primaryMuscleGroup = primaryMuscleGroup
        self.secondaryMuscleGroups = secondaryMuscleGroups
    }
}

public enum HevySetType: String, Codable, Sendable, CaseIterable {
    case normal, warmup, dropset, failure
    case restPause = "rest_pause"
    case amrap

    case other

    public static func parse(_ raw: String?) -> HevySetType {
        guard let raw = raw?.lowercased() else { return .other }
        return HevySetType(rawValue: raw) ?? .other
    }

    public var countsAsWork: Bool { self != .warmup }
}

public enum HevyMuscleGroup: String, Codable, Sendable, CaseIterable {
    case abdominals, shoulders, biceps, triceps, forearms, quadriceps, hamstrings, calves
    case glutes, abductors, adductors, lats, upperBack = "upper_back", traps
    case lowerBack = "lower_back", chest, cardio, neck, fullBody = "full_body", other
    case serratus, obliques, hipFlexors = "hip_flexors", shins

    public static func parse(_ raw: String?) -> HevyMuscleGroup {
        guard let raw = raw?.lowercased() else { return .other }
        return HevyMuscleGroup(rawValue: raw) ?? .other
    }

    public static let hevyGroups: [HevyMuscleGroup] = allCases.filter {
        ![.serratus, .obliques, .hipFlexors, .shins].contains($0)
    }

    public static func forTrainingMuscle(_ id: String?) -> HevyMuscleGroup {
        switch id {
        case "chest", "upper_chest", "lower_chest": return .chest
        case "front_delts", "side_delts", "rear_delts", "rotator_cuff", "shoulders": return .shoulders
        case "serratus": return .serratus
        case "triceps": return .triceps
        case "biceps": return .biceps
        case "forearms": return .forearms
        case "lats": return .lats
        case "upper_back", "rhomboids": return .upperBack
        case "traps", "upper_traps", "lower_traps": return .traps
        case "neck": return .neck
        case "lower_back": return .lowerBack
        case "abdominals", "upper_abs", "lower_abs", "core": return .abdominals
        case "obliques": return .obliques
        case "quadriceps", "inner_quadriceps", "outer_quadriceps": return .quadriceps
        case "hamstrings": return .hamstrings
        case "glutes": return .glutes
        case "abductors": return .abductors
        case "adductors": return .adductors
        case "hip_flexors": return .hipFlexors
        case "calves": return .calves
        case "tibialis": return .shins
        default: return .other
        }
    }

    public var trainingMuscleIds: [String] {
        switch self {
        case .abdominals: return ["abdominals"]
        case .shoulders: return ["front_delts", "side_delts", "rear_delts"]
        case .biceps: return ["biceps"]
        case .triceps: return ["triceps"]
        case .forearms: return ["forearms"]
        case .quadriceps: return ["quadriceps"]
        case .hamstrings: return ["hamstrings"]
        case .calves: return ["calves"]
        case .glutes: return ["glutes"]
        case .abductors: return ["abductors"]
        case .adductors: return ["adductors"]
        case .lats: return ["lats"]
        case .upperBack: return ["upper_back"]
        case .traps: return ["traps"]
        case .lowerBack: return ["lower_back"]
        case .chest: return ["chest"]
        case .neck: return ["neck"]
        case .serratus: return ["serratus"]
        case .obliques: return ["obliques"]
        case .hipFlexors: return ["hip_flexors"]
        case .shins: return ["tibialis"]
        case .cardio, .fullBody, .other: return []
        }
    }

    public var label: String {
        switch self {
        case .upperBack:  return "Upper back"
        case .lowerBack:  return "Lower back"
        case .fullBody:   return "Full body"
        case .hipFlexors: return "Hip flexors"
        default:          return rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
}

public enum HevyEquipment: String, Codable, Sendable, CaseIterable {
    case none, barbell, dumbbell, kettlebell, machine, plate
    case resistanceBand = "resistance_band", suspension, other

    public static func parse(_ raw: String?) -> HevyEquipment {
        guard let raw = raw?.lowercased() else { return .other }
        return HevyEquipment(rawValue: raw) ?? .other
    }
}

public struct HevySet: Equatable, Codable, Sendable {

    public let index: Int
    public let type: HevySetType
    public let weightKg: Double?
    public let reps: Int?
    public let distanceM: Double?
    public let durationS: Double?

    public let rpe: Double?

    public let customMetric: Double?

    public let clusterId: String?
    public let parentSetId: String?
    public let segmentIndex: Int?

    public init(index: Int, type: HevySetType, weightKg: Double?, reps: Int?,
                distanceM: Double?, durationS: Double?, rpe: Double?, customMetric: Double?,
                clusterId: String? = nil, parentSetId: String? = nil, segmentIndex: Int? = nil) {
        self.index = index
        self.type = type
        self.weightKg = weightKg
        self.reps = reps
        self.distanceM = distanceM
        self.durationS = durationS
        self.rpe = rpe
        self.customMetric = customMetric
        self.clusterId = clusterId
        self.parentSetId = parentSetId
        self.segmentIndex = segmentIndex
    }

    public var isTechniqueSegment: Bool { parentSetId != nil }

    public var volumeLoadKg: Double? {
        guard type.countsAsWork, let w = weightKg, w > 0, let r = reps, r > 0 else { return nil }
        return w * Double(r)
    }
}

public struct HevyExercise: Equatable, Codable, Sendable {

    public let index: Int
    public let title: String

    public let templateId: String?

    public let supersetId: Int?
    public let notes: String?
    public let sets: [HevySet]

    public init(index: Int, title: String, templateId: String?, supersetId: Int?,
                notes: String?, sets: [HevySet]) {
        self.index = index
        self.title = title
        self.templateId = templateId
        self.supersetId = supersetId
        self.notes = notes
        self.sets = sets
    }

    public var workingSets: [HevySet] { sets.filter { $0.type.countsAsWork } }
}

public struct HevyWorkout: Equatable, Codable, Sendable {
    public let id: String
    public let title: String

    public let routineId: String?

    public let notes: String?

    public let startTs: Int
    public let endTs: Int

    public let updatedAtTs: Int
    public let createdAtTs: Int
    public let exercises: [HevyExercise]
    public let source: StrengthDataSource

    public init(id: String, title: String, routineId: String?, notes: String?,
                startTs: Int, endTs: Int, updatedAtTs: Int, createdAtTs: Int,
                exercises: [HevyExercise], source: StrengthDataSource = .hevyAPI) {
        self.id = id
        self.title = title
        self.routineId = routineId
        self.notes = notes
        self.startTs = startTs
        self.endTs = endTs
        self.updatedAtTs = updatedAtTs
        self.createdAtTs = createdAtTs
        self.exercises = exercises
        self.source = source
    }

    public var durationS: Double? {
        let d = Double(endTs - startTs)
        return d > 0 ? d : nil
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, routineId, notes, startTs, endTs, updatedAtTs, createdAtTs, exercises, source
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        routineId = try values.decodeIfPresent(String.self, forKey: .routineId)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        startTs = try values.decode(Int.self, forKey: .startTs)
        endTs = try values.decode(Int.self, forKey: .endTs)
        updatedAtTs = try values.decode(Int.self, forKey: .updatedAtTs)
        createdAtTs = try values.decode(Int.self, forKey: .createdAtTs)
        exercises = try values.decode([HevyExercise].self, forKey: .exercises)
        source = try values.decodeIfPresent(StrengthDataSource.self, forKey: .source) ?? .hevyAPI
    }
}

public struct HevyExerciseTemplate: Equatable, Codable, Sendable {
    public let id: String
    public let title: String

    public let type: String
    public let primaryMuscleGroup: HevyMuscleGroup

    public let secondaryMuscleGroups: [HevyMuscleGroup]
    public let equipment: HevyEquipment
    public let isCustom: Bool

    public init(id: String, title: String, type: String, primaryMuscleGroup: HevyMuscleGroup,
                secondaryMuscleGroups: [HevyMuscleGroup], equipment: HevyEquipment, isCustom: Bool) {
        self.id = id
        self.title = title
        self.type = type
        self.primaryMuscleGroup = primaryMuscleGroup
        self.secondaryMuscleGroups = secondaryMuscleGroups
        self.equipment = equipment
        self.isCustom = isCustom
    }

    public var isWeightAndReps: Bool { type.lowercased() == "weight_reps" }
}

public struct HevyRoutine: Equatable, Codable, Sendable {
    public let id: String
    public let title: String
    public let folderId: Int?
    public let notes: String?
    public let updatedAtTs: Int
    public let exercises: [HevyExercise]
    public let rawJSON: String

    public init(id: String, title: String, folderId: Int?, notes: String?,
                updatedAtTs: Int, exercises: [HevyExercise], rawJSON: String) {
        self.id = id
        self.title = title
        self.folderId = folderId
        self.notes = notes
        self.updatedAtTs = updatedAtTs
        self.exercises = exercises
        self.rawJSON = rawJSON
    }
}

public enum HevyWorkoutEvent: Equatable, Sendable {
    case updated(HevyWorkout)
    case deleted(id: String, atTs: Int)

    public var timestamp: Int {
        switch self {
        case .updated(let w):    return w.updatedAtTs
        case .deleted(_, let t): return t
        }
    }
}
