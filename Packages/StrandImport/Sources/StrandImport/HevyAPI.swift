import Foundation

public enum HevyAPI {

    public enum MuscleGroup: String, Sendable, CaseIterable {
        case abdominals
        case shoulders
        case biceps
        case triceps
        case forearms
        case quadriceps
        case hamstrings
        case calves
        case glutes
        case abductors
        case adductors
        case lats
        case upperBack = "upper_back"
        case traps
        case lowerBack = "lower_back"
        case chest
        case cardio
        case neck
        case fullBody = "full_body"
        case other
    }

    public struct Page<Element: Sendable>: Sendable {
        public let items: [Element]
        public let page: Int
        public let pageCount: Int

        public let skipped: Int

        public var hasMore: Bool { page < pageCount }
    }

    public struct ExerciseTemplate: Sendable, Equatable {
        public let id: String
        public let title: String
        public let type: String?
        public let primaryMuscleGroup: MuscleGroup?
        public let secondaryMuscleGroups: [MuscleGroup]
        public let equipment: String?
        public let isCustom: Bool
    }

    public struct BodyMeasurement: Sendable, Equatable {
        public let date: String
        public let weightKg: Double?
        public let fatPercent: Double?
        public let leanMassKg: Double?

        public var circumferencesCm: [String: Double] = [:]

        public var isEmpty: Bool { weightKg == nil && fatPercent == nil && leanMassKg == nil && circumferencesCm.isEmpty }

        public static let circumferenceFields = ["neck_cm", "shoulder_cm", "chest_cm", "left_bicep_cm", "right_bicep_cm",
                                                 "left_forearm_cm", "right_forearm_cm", "abdomen", "waist", "hips",
                                                 "left_thigh", "right_thigh", "left_calf", "right_calf"]
    }

    public struct UserInfo: Sendable, Equatable {
        public let id: String
        public let name: String?
        public let url: String?
    }

    public enum WorkoutEvent: Sendable {
        case updated(id: String, session: LiftingSession)
        case deleted(id: String, deletedAt: Date?)

        public var workoutID: String {
            switch self {
            case let .updated(id, _): return id
            case let .deleted(id, _): return id
            }
        }
    }

    public static func parseWorkoutEvents(data: Data, zone: TimeZone = .current) -> Page<WorkoutEvent> {

        parsePage(data, key: "events") { (dict: [String: Any]) -> WorkoutEvent? in
            switch (dict["type"] as? String)?.lowercased() {
            case "updated":
                guard let w = dict["workout"] as? [String: Any],
                      let id = w["id"] as? String, !id.isEmpty,
                      let acc = LiftingImporter.hevyAccumulator(from: w, zone: zone),
                      let session = acc.session else { return nil }
                return .updated(id: id, session: session)
            case "deleted":
                guard let id = dict["id"] as? String, !id.isEmpty else { return nil }
                return .deleted(id: id,
                                deletedAt: (dict["deleted_at"] as? String)
                                    .flatMap { LiftingImporter.parseDate($0, zone: zone) })
            default:
                return nil
            }
        }
    }

    public static func parseExerciseTemplates(data: Data) -> Page<ExerciseTemplate> {
        parsePage(data, key: "exercise_templates") { dict in
            guard let id = dict["id"] as? String, !id.isEmpty,
                  let title = dict["title"] as? String, !title.isEmpty else { return nil }
            let secondary = ((dict["secondary_muscle_groups"] as? [Any]) ?? [])
                .compactMap { $0 as? String }
                .compactMap { MuscleGroup(rawValue: $0.lowercased()) }
            return ExerciseTemplate(
                id: id,
                title: title,
                type: dict["type"] as? String,
                primaryMuscleGroup: (dict["primary_muscle_group"] as? String)
                    .flatMap { MuscleGroup(rawValue: $0.lowercased()) },
                secondaryMuscleGroups: secondary,
                equipment: dict["equipment"] as? String,
                isCustom: (dict["is_custom"] as? Bool) ?? false
            )
        }
    }

    public static func parseBodyMeasurements(data: Data) -> Page<BodyMeasurement> {
        parsePage(data, key: "body_measurements") { dict in
            guard let date = (dict["date"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !date.isEmpty else { return nil }
            var entry = BodyMeasurement(
                date: date,
                weightKg: positive(dict["weight_kg"]),
                fatPercent: LiftingImporter.jsonDouble(dict["fat_percent"]),
                leanMassKg: positive(dict["lean_mass_kg"])
            )
            for field in BodyMeasurement.circumferenceFields {
                if let cm = positive(dict[field]) { entry.circumferencesCm[field] = cm }
            }
            return entry.isEmpty ? nil : entry
        }
    }

    public static func parseWorkoutCount(data: Data) -> Int? {
        guard let root = object(data), let n = LiftingImporter.jsonDouble(root["workout_count"]),
              n >= 0, n < 1e9 else { return nil }
        return Int(n)
    }

    public static func parseUserInfo(data: Data) -> UserInfo? {
        guard let root = object(data) else { return nil }

        let dict = (root["data"] as? [String: Any]) ?? root
        guard let id = dict["id"] as? String, !id.isEmpty else { return nil }
        return UserInfo(id: id, name: dict["name"] as? String, url: dict["url"] as? String)
    }

    public struct WorkoutSet: Sendable, Equatable {
        public let index: Int
        public let type: String
        public let weightKg: Double?
        public let reps: Int?
        public let distanceMeters: Double?
        public let durationSeconds: Double?
        public let rpe: Double?
        public var isWarmup: Bool { type == "warmup" }
    }

    public struct WorkoutExercise: Sendable, Equatable {
        public let index: Int
        public let title: String
        public let templateId: String?
        public let supersetId: Int?
        public let notes: String?
        public let sets: [WorkoutSet]
    }

    public struct Workout: Sendable, Equatable {
        public let id: String
        public let title: String
        public let description: String?
        public let routineId: String?
        public let start: Date
        public let end: Date
        public let updatedAt: Date?
        public let exercises: [WorkoutExercise]
    }

    public enum WorkoutChange: Sendable, Equatable {
        case updated(Workout)
        case deleted(id: String)
    }

    public static func parseWorkouts(data: Data, zone: TimeZone = .current) -> Page<Workout> {
        parsePage(data, key: "workouts") { workout(from: $0, zone: zone) }
    }

    public static func parseWorkoutChanges(data: Data, zone: TimeZone = .current) -> Page<WorkoutChange> {
        parsePage(data, key: "events") { (dict: [String: Any]) -> WorkoutChange? in
            switch (dict["type"] as? String)?.lowercased() {
            case "updated":
                return (dict["workout"] as? [String: Any]).flatMap { workout(from: $0, zone: zone) }.map { .updated($0) }
            case "deleted":
                guard let id = dict["id"] as? String, !id.isEmpty else { return nil }
                return .deleted(id: id)
            default:
                return nil
            }
        }
    }

    public static func workout(from w: [String: Any], zone: TimeZone) -> Workout? {
        guard let id = w["id"] as? String, !id.isEmpty,
              let start = (w["start_time"] as? String).flatMap({ LiftingImporter.parseDate($0, zone: zone) }),
              let end = (w["end_time"] as? String).flatMap({ LiftingImporter.parseDate($0, zone: zone) }),
              end >= start else { return nil }
        let exercises = ((w["exercises"] as? [Any]) ?? []).enumerated().compactMap { offset, raw -> WorkoutExercise? in
            guard let e = raw as? [String: Any],
                  let title = (e["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { return nil }
            let sets = ((e["sets"] as? [Any]) ?? []).enumerated().compactMap { i, rawSet -> WorkoutSet? in
                guard let s = rawSet as? [String: Any] else { return nil }
                return WorkoutSet(
                    index: index(s["index"], fallback: i),
                    type: ((s["type"] as? String) ?? "normal").lowercased(),
                    weightKg: LiftingImporter.jsonDouble(s["weight_kg"]).flatMap { $0 >= 0 && $0 < 2_000 ? $0 : nil },
                    reps: LiftingImporter.boundedReps(LiftingImporter.jsonDouble(s["reps"])),
                    distanceMeters: positive(s["distance_meters"]),
                    durationSeconds: positive(s["duration_seconds"]),
                    rpe: LiftingImporter.jsonDouble(s["rpe"]).flatMap { (1...10).contains($0) ? $0 : nil })
            }
            return WorkoutExercise(index: index(e["index"], fallback: offset), title: title,
                                   templateId: e["exercise_template_id"] as? String,
                                   supersetId: LiftingImporter.jsonDouble(e["superset_id"]).map { Int($0) },
                                   notes: (e["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                   sets: sets.sorted { $0.index < $1.index })
        }
        return Workout(id: id, title: (w["title"] as? String) ?? "Workout",
                       description: (w["description"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                       routineId: w["routine_id"] as? String, start: start, end: end,
                       updatedAt: (w["updated_at"] as? String).flatMap { LiftingImporter.parseDate($0, zone: zone) },
                       exercises: exercises.sorted { $0.index < $1.index })
    }

    public struct RoutineSet: Sendable, Equatable {
        public let type: String
        public let weightKg: Double?
        public let reps: Int?
        public let repRangeLow: Int?
        public let repRangeHigh: Int?
        public let durationSeconds: Double?
    }

    public struct RoutineExercise: Sendable, Equatable {
        public let index: Int
        public let title: String
        public let templateId: String?
        public let restSeconds: Int?
        public let notes: String?
        public let sets: [RoutineSet]
    }

    public struct Routine: Sendable, Equatable {
        public let id: String
        public let title: String
        public let exercises: [RoutineExercise]
    }

    public static func parseRoutines(data: Data) -> Page<Routine> {
        parsePage(data, key: "routines") { r in
            guard let id = r["id"] as? String, !id.isEmpty else { return nil }
            let exercises = ((r["exercises"] as? [Any]) ?? []).enumerated().compactMap { offset, raw -> RoutineExercise? in
                guard let e = raw as? [String: Any], let title = e["title"] as? String, !title.isEmpty else { return nil }
                let sets = ((e["sets"] as? [Any]) ?? []).compactMap { $0 as? [String: Any] }.map { s -> RoutineSet in
                    let range = s["rep_range"] as? [String: Any]
                    return RoutineSet(type: ((s["type"] as? String) ?? "normal").lowercased(),
                                      weightKg: positive(s["weight_kg"]),
                                      reps: LiftingImporter.boundedReps(LiftingImporter.jsonDouble(s["reps"])),
                                      repRangeLow: LiftingImporter.boundedReps(LiftingImporter.jsonDouble(range?["start"])),
                                      repRangeHigh: LiftingImporter.boundedReps(LiftingImporter.jsonDouble(range?["end"])),
                                      durationSeconds: positive(s["duration_seconds"]))
                }
                return RoutineExercise(index: index(e["index"], fallback: offset), title: title,
                                       templateId: e["exercise_template_id"] as? String,
                                       restSeconds: LiftingImporter.jsonDouble(e["rest_seconds"]).map { Int($0) },
                                       notes: (e["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                       sets: sets)
            }
            return Routine(id: id, title: (r["title"] as? String) ?? "Routine",
                           exercises: exercises.sorted { $0.index < $1.index })
        }
    }

    public struct OutgoingSet: Sendable, Equatable {
        public let type: String
        public let weightKg: Double?
        public let reps: Int?
        public let durationSeconds: Int?
        public let rpe: Double?
        public init(type: String, weightKg: Double?, reps: Int?, durationSeconds: Int?, rpe: Double?) {
            self.type = type; self.weightKg = weightKg; self.reps = reps
            self.durationSeconds = durationSeconds; self.rpe = rpe
        }
    }

    public struct OutgoingExercise: Sendable, Equatable {
        public let templateId: String
        public let notes: String?
        public let sets: [OutgoingSet]
        public init(templateId: String, notes: String?, sets: [OutgoingSet]) {
            self.templateId = templateId; self.notes = notes; self.sets = sets
        }
    }

    public static func workoutBody(title: String, description: String?, start: Date, end: Date,
                                   exercises: [OutgoingExercise]) -> Data? {
        let iso = ISO8601DateFormatter()
        let allowed: [Double] = [6, 7, 7.5, 8, 8.5, 9, 9.5, 10]
        let body: [String: Any] = [
            "workout": [
                "title": title,
                "description": description as Any,
                "start_time": iso.string(from: start),
                "end_time": iso.string(from: end),
                "is_private": false,
                "exercises": exercises.map { e -> [String: Any] in
                    [
                        "exercise_template_id": e.templateId,
                        "notes": e.notes as Any,
                        "sets": e.sets.map { s -> [String: Any] in
                            var out: [String: Any] = ["type": s.type]
                            if let w = s.weightKg { out["weight_kg"] = w }
                            if let r = s.reps { out["reps"] = r }
                            if let d = s.durationSeconds { out["duration_seconds"] = d }
                            if let rpe = s.rpe, let snapped = allowed.min(by: { abs($0 - rpe) < abs($1 - rpe) }),
                               abs(snapped - rpe) <= 0.25 { out["rpe"] = snapped }
                            return out
                        }
                    ]
                }
            ]
        ]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    public static func equipmentFirst(_ title: String) -> String {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard t.hasSuffix(")"), let open = t.lastIndex(of: "(") else { return t }
        let equipment = t[t.index(after: open)..<t.index(before: t.endIndex)].trimmingCharacters(in: .whitespaces)
        let name = t[..<open].trimmingCharacters(in: .whitespaces)
        guard !equipment.isEmpty, !name.isEmpty else { return t }
        return "\(equipment) \(name)"
    }

    private static func index(_ any: Any?, fallback: Int) -> Int {
        guard let d = LiftingImporter.jsonDouble(any), d >= 0, d < 1e5 else { return fallback }
        return Int(d)
    }

    public static func parsePagination(data: Data) -> (page: Int, pageCount: Int)? {
        guard let root = object(data) else { return nil }
        return (pageNumber(root["page"], fallback: 1), pageNumber(root["page_count"], fallback: 1))
    }

    private static func object(_ data: Data) -> [String: Any]? {

        try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data)) as? [String: Any]
    }

    private static func parsePage<Element>(
        _ data: Data,
        key: String,
        element: ([String: Any]) -> Element?
    ) -> Page<Element> {
        let root = try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data))
        let raw: [Any]
        var page = 1
        var pageCount = 1
        if let dict = root as? [String: Any] {
            raw = (dict[key] as? [Any]) ?? []
            page = pageNumber(dict["page"], fallback: 1)
            pageCount = pageNumber(dict["page_count"], fallback: 1)
        } else if let list = root as? [Any] {
            raw = list
        } else {
            raw = []
        }

        var items: [Element] = []
        var skipped = 0
        for entry in raw {
            guard let dict = entry as? [String: Any], let parsed = element(dict) else {
                skipped += 1
                continue
            }
            items.append(parsed)
        }
        return Page(items: items, page: page, pageCount: pageCount, skipped: skipped)
    }

    private static func pageNumber(_ any: Any?, fallback: Int) -> Int {
        guard let d = LiftingImporter.jsonDouble(any), d >= 1, d < 1e7 else { return fallback }
        return Int(d)
    }

    private static func positive(_ any: Any?) -> Double? {
        guard let d = LiftingImporter.jsonDouble(any), d > 0 else { return nil }
        return d
    }
}
