import Foundation
import WhoopStore
import StrandTraining

enum LiftSessionPersistence {

    struct Snapshot: Codable, Equatable {
        var startSec: Int
        var programId: String?
        var programName: String?

        var plan: [PlanItem]
        var stage: StageBox
        var sets: [RecordedSet]
        var stageStartedAt: Int

        var isPaused: Bool?
        var pausedAt: Int?
        var totalPausedSec: Int?

        var pendingValues: [PendingValue]?
        var pendingWarmups: [SlotBox]?

        var setKinds: [SlotKind]? = nil

        struct SlotKind: Codable, Equatable {
            var exerciseIndex: Int
            var setIndex: Int
            var kind: String
        }

        struct PendingValue: Codable, Equatable {
            var exerciseIndex: Int
            var setIndex: Int
            var weightKg: Double?
            var reps: Int?
            var rpe: Double?
        }

        struct SlotBox: Codable, Equatable {
            var exerciseIndex: Int
            var setIndex: Int
        }

        struct PlanItem: Codable, Equatable {
            var exercise: String
            var primaryMuscle: String?
            var secondaryMuscles: [String]
            var targetSets: Int
            var restSec: Int
            var targetRepsLow: Int?
            var targetRepsHigh: Int?
            var targetRpe: Double?
            var targetWeightKg: Double?
            var note: String?

            var programItemId: String?

            var addedInSession: Bool?
            var routinePlan: RoutineExercise? = nil

            var supersetId: UUID? = nil
        }

        struct StageBox: Codable, Equatable {
            var kind: String
            var item: Int?
            var set: Int?
            var endsAt: Int?
        }

        struct RecordedSet: Codable, Equatable {
            var exerciseIndex: Int
            var setIndex: Int
            var weightKg: Double?
            var reps: Int?
            var rpe: Double?
            var isWarmup: Bool
            var startTs: Int
            var endTs: Int
            var restSec: Int?
        }
    }

    static let defaultsKey = "noop.activeLiftSession"

    static func encode(_ snapshot: Snapshot) -> Data? {
        try? JSONEncoder().encode(snapshot)
    }

    static func decode(_ data: Data?) -> Snapshot? {
        guard let data, !data.isEmpty,
              let raw = try? JSONDecoder().decode(Snapshot.self, from: data),
              raw.startSec > 1_000_000_000,
              raw.startSec < Int(Date().timeIntervalSince1970) + 86_400,
              !raw.plan.isEmpty
        else { return nil }
        return raw
    }

    static func store(_ snapshot: Snapshot?, into d: UserDefaults = .standard) {
        guard let snapshot, let data = encode(snapshot) else {
            d.removeObject(forKey: defaultsKey)
            return
        }
        d.set(data, forKey: defaultsKey)
    }

    static func load(from d: UserDefaults = .standard) -> Snapshot? {
        decode(d.data(forKey: defaultsKey))
    }

    static func clear(_ d: UserDefaults = .standard) {
        d.removeObject(forKey: defaultsKey)
    }

    static func snapshot(engine: LiftSessionEngine,
                         programId: String?,
                         programName: String?,
                         pendingValues: [LiftSlot: LiftSessionController.PendingSetValues],
                         pendingWarmups: Set<LiftSlot>,
                         setKinds: [LiftSlot: LiftSetKind] = [:],
                         isPaused: Bool = false,
                         pausedAt: Int? = nil,
                         totalPausedSec: Int = 0) -> Snapshot {
        Snapshot(
            startSec: engine.startTs,
            programId: programId,
            programName: programName,
            plan: engine.plan.map {
                Snapshot.PlanItem(exercise: $0.exercise,
                                  primaryMuscle: $0.primaryMuscle?.rawValue,
                                  secondaryMuscles: $0.secondaryMuscles.map(\.rawValue),
                                  targetSets: $0.targetSets,
                                  restSec: $0.restSec,
                                  targetRepsLow: $0.targetRepsLow,
                                  targetRepsHigh: $0.targetRepsHigh,
                                  targetRpe: $0.targetRpe,
                                  targetWeightKg: $0.targetWeightKg,
                                  note: $0.note,
                                  programItemId: $0.programItemId,

                                  addedInSession: $0.addedInSession ? true : nil, routinePlan: $0.routinePlan,
                                  supersetId: $0.supersetId)
            },
            stage: box(engine.stage),
            sets: engine.sets.map {
                Snapshot.RecordedSet(exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex,
                                     weightKg: $0.weightKg, reps: $0.reps, rpe: $0.rpe,
                                     isWarmup: $0.isWarmup, startTs: $0.startTs, endTs: $0.endTs,
                                     restSec: $0.restSec)
            },
            stageStartedAt: engine.stageStartedAt,
            isPaused: isPaused,
            pausedAt: pausedAt,
            totalPausedSec: totalPausedSec,

            pendingValues: pendingValues
                .sorted { ($0.key.exerciseIndex, $0.key.setIndex) < ($1.key.exerciseIndex, $1.key.setIndex) }
                .map { slot, values in
                    Snapshot.PendingValue(exerciseIndex: slot.exerciseIndex, setIndex: slot.setIndex,
                                          weightKg: values.weightKg, reps: values.reps, rpe: values.rpe)
                },
            pendingWarmups: pendingWarmups
                .sorted { ($0.exerciseIndex, $0.setIndex) < ($1.exerciseIndex, $1.setIndex) }
                .map { Snapshot.SlotBox(exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex) },
            setKinds: setKinds.isEmpty ? nil : setKinds
                .sorted { ($0.key.exerciseIndex, $0.key.setIndex) < ($1.key.exerciseIndex, $1.key.setIndex) }
                .map { Snapshot.SlotKind(exerciseIndex: $0.key.exerciseIndex, setIndex: $0.key.setIndex,
                                         kind: $0.value.rawValue) })
    }

    static func setKinds(from s: Snapshot) -> [LiftSlot: LiftSetKind] {
        var out: [LiftSlot: LiftSetKind] = [:]
        for k in s.setKinds ?? [] {
            if let kind = LiftSetKind(rawValue: k.kind) {
                out[LiftSlot(exerciseIndex: k.exerciseIndex, setIndex: k.setIndex)] = kind
            }
        }
        return out
    }

    static func pendingValues(from s: Snapshot) -> [LiftSlot: LiftSessionController.PendingSetValues] {
        var out: [LiftSlot: LiftSessionController.PendingSetValues] = [:]
        for p in s.pendingValues ?? [] {
            out[LiftSlot(exerciseIndex: p.exerciseIndex, setIndex: p.setIndex)] =
                LiftSessionController.PendingSetValues(weightKg: p.weightKg, reps: p.reps, rpe: p.rpe)
        }
        return out
    }

    static func pendingWarmups(from s: Snapshot) -> Set<LiftSlot> {
        Set((s.pendingWarmups ?? []).map { LiftSlot(exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex) })
    }

    static func engine(from s: Snapshot) -> LiftSessionEngine {
        let plan = s.plan.map {
            LiftPlanItem(exercise: $0.exercise,
                         primaryMuscle: $0.primaryMuscle.flatMap(LiftMuscle.init(rawValue:)),
                         secondaryMuscles: $0.secondaryMuscles.compactMap(LiftMuscle.init(rawValue:)),
                         targetSets: $0.targetSets,
                         restSec: $0.restSec,
                         targetRepsLow: $0.targetRepsLow,
                         targetRepsHigh: $0.targetRepsHigh,
                         targetRpe: $0.targetRpe,
                         targetWeightKg: $0.targetWeightKg,
                         note: $0.note,
                         programItemId: $0.programItemId,
                         addedInSession: $0.addedInSession ?? false, routinePlan: $0.routinePlan,
                         supersetId: $0.supersetId)
        }
        let sets = s.sets.map {
            LiftRecordedSet(exerciseIndex: $0.exerciseIndex, setIndex: $0.setIndex,
                            weightKg: $0.weightKg, reps: $0.reps, rpe: $0.rpe,
                            isWarmup: $0.isWarmup, startTs: $0.startTs, endTs: $0.endTs,
                            restSec: $0.restSec)
        }
        return LiftSessionEngine(restoring: plan, startTs: s.startSec,
                                 stage: unbox(s.stage), sets: sets, stageStartedAt: s.stageStartedAt)
    }

    private static func box(_ stage: LiftSessionEngine.Stage) -> Snapshot.StageBox {
        switch stage {
        case .warmup:
            return .init(kind: "warmup", item: nil, set: nil, endsAt: nil)
        case .working(let slot):
            return .init(kind: "working", item: slot.exerciseIndex, set: slot.setIndex, endsAt: nil)
        case .resting(let slot, let endsAt):
            return .init(kind: "resting", item: slot.exerciseIndex, set: slot.setIndex, endsAt: endsAt)
        case .finished:
            return .init(kind: "finished", item: nil, set: nil, endsAt: nil)
        }
    }

    private static func unbox(_ box: Snapshot.StageBox) -> LiftSessionEngine.Stage {
        switch box.kind {
        case "working":
            guard let i = box.item, let s = box.set else { return .warmup }
            return .working(LiftSlot(exerciseIndex: i, setIndex: s))
        case "resting":
            guard let i = box.item, let s = box.set, let e = box.endsAt else { return .warmup }
            return .resting(LiftSlot(exerciseIndex: i, setIndex: s), endsAt: e)
        case "finished":
            return .finished
        default:
            return .warmup
        }
    }
}
