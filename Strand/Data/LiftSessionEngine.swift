import Foundation
import WhoopStore
import StrandTraining

struct LiftSlot: Hashable {
    var exerciseIndex: Int
    var setIndex: Int
}

struct LiftPlanItem: Equatable {
    var exercise: String
    var primaryMuscle: LiftMuscle?
    var secondaryMuscles: [LiftMuscle]

    var targetSets: Int

    var restSec: Int
    var targetRepsLow: Int?
    var targetRepsHigh: Int?
    var targetRpe: Double?

    var targetWeightKg: Double?
    var note: String?

    var programItemId: String?

    var addedInSession: Bool
    var routinePlan: RoutineExercise?

    var supersetId: UUID?

    var supersetGroup: UUID? { routinePlan?.supersetId ?? supersetId }

    static var defaultRestSec: Int {
        let stored = UserDefaults.standard.integer(forKey: defaultRestKey)
        return stored > 0 ? stored : 120
    }

    static let defaultRestKey = "lift.defaultRestSec"

    init(exercise: String,
         primaryMuscle: LiftMuscle? = nil,
         secondaryMuscles: [LiftMuscle] = [],
         targetSets: Int? = nil,
         restSec: Int? = nil,
         targetRepsLow: Int? = nil,
         targetRepsHigh: Int? = nil,
         targetRpe: Double? = nil,
         targetWeightKg: Double? = nil,
         note: String? = nil,
         programItemId: String? = nil,
         addedInSession: Bool = false,
         routinePlan: RoutineExercise? = nil,
         supersetId: UUID? = nil) {
        self.exercise = exercise
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles
        self.targetSets = max(1, targetSets ?? 1)
        self.restSec = max(0, restSec ?? LiftPlanItem.defaultRestSec)
        self.targetRepsLow = targetRepsLow
        self.targetRepsHigh = targetRepsHigh
        self.targetRpe = targetRpe
        self.targetWeightKg = targetWeightKg
        self.note = note
        self.programItemId = programItemId
        self.addedInSession = addedInSession
        self.routinePlan = routinePlan
        self.supersetId = supersetId
    }
}

struct LiftRecordedSet: Equatable {
    var exerciseIndex: Int
    var setIndex: Int
    var weightKg: Double?
    var reps: Int?
    var rpe: Double?
    var isWarmup: Bool
    var startTs: Int
    var endTs: Int

    var restSec: Int?

    var slot: LiftSlot { LiftSlot(exerciseIndex: exerciseIndex, setIndex: setIndex) }
}

struct LiftSetCarry: Equatable {
    var weightKg: Double?
    var reps: Int?

    static let none = LiftSetCarry(weightKg: nil, reps: nil)
}

struct LiftSessionEngine: Equatable {

    enum Stage: Equatable {

        case warmup

        case working(LiftSlot)

        case resting(LiftSlot, endsAt: Int)

        case finished
    }

    private(set) var plan: [LiftPlanItem]

    let startTs: Int
    private(set) var stage: Stage

    private(set) var sets: [LiftRecordedSet]

    private(set) var stageStartedAt: Int

    private var history: [Snapshot] = []

    private struct Snapshot: Equatable {
        var plan: [LiftPlanItem]
        var stage: Stage
        var sets: [LiftRecordedSet]
        var stageStartedAt: Int
    }

    init(plan: [LiftPlanItem], startTs: Int) {
        self.plan = plan
        self.startTs = startTs
        self.stage = .warmup
        self.sets = []
        self.stageStartedAt = startTs
    }

    init(restoring plan: [LiftPlanItem], startTs: Int, stage: Stage,
         sets: [LiftRecordedSet], stageStartedAt: Int) {
        self.plan = plan
        self.startTs = startTs
        self.stage = stage
        self.sets = sets
        self.stageStartedAt = stageStartedAt
    }

    func slots(forExercise index: Int) -> [LiftSlot] {
        guard plan.indices.contains(index) else { return [] }
        return (1...plan[index].targetSets).map { LiftSlot(exerciseIndex: index, setIndex: $0) }
    }

    var allSlots: [LiftSlot] { plan.indices.flatMap { slots(forExercise: $0) } }

    func recordedSet(for slot: LiftSlot) -> LiftRecordedSet? {
        sets.first { $0.slot == slot }
    }

    func isCompleted(_ slot: LiftSlot) -> Bool { recordedSet(for: slot) != nil }

    var currentSlot: LiftSlot? {
        switch stage {
        case .working(let s): return s
        case .resting(let s, _): return s
        case .warmup, .finished: return nil
        }
    }

    var nextPendingSlot: LiftSlot? {
        allSlots.first { !isCompleted($0) }
    }

    func slotAfter(_ slot: LiftSlot) -> LiftSlot? {
        nextSlot(after: slot, excludingCurrent: false)
    }

    private func nextSlot(after slot: LiftSlot, excludingCurrent: Bool) -> LiftSlot? {
        let group = planItem(for: slot)?.supersetGroup
        let candidates: [LiftSlot]
        if let group {
            candidates = plan.indices.filter { plan[$0].supersetGroup == group }
                .flatMap { slots(forExercise: $0) }
                .sorted { ($0.setIndex, $0.exerciseIndex) < ($1.setIndex, $1.exerciseIndex) }
        } else {
            candidates = slots(forExercise: slot.exerciseIndex)
        }
        return (candidates + allSlots).first { !isCompleted($0) && (!excludingCurrent || $0 != slot) }
    }

    var upcomingSlot: LiftSlot? {
        switch stage {
        case .warmup:
            return nextPendingSlot
        case .working(let slot), .resting(let slot, _):
            return nextSlot(after: slot, excludingCurrent: true)
        case .finished:
            return nil
        }
    }

    var allCompleted: Bool { nextPendingSlot == nil }
    var isFinished: Bool { stage == .finished }
    var canUndo: Bool { !history.isEmpty }

    var plannedWorkingSets: Int { plan.reduce(0) { $0 + $1.targetSets } }
    var completedWorkingSets: Int { sets.filter { !$0.isWarmup }.count }

    func planItem(for slot: LiftSlot) -> LiftPlanItem? {
        guard plan.indices.contains(slot.exerciseIndex) else { return nil }
        var item = plan[slot.exerciseIndex]
        if let sets = item.routinePlan?.sets, sets.indices.contains(slot.setIndex - 1) {
            let set = sets[slot.setIndex - 1]
            item.targetWeightKg = set.targetWeightKg
            item.targetRepsLow = set.repsMin
            item.targetRepsHigh = set.repsMax
            item.restSec = set.restSeconds ?? item.routinePlan?.restSeconds ?? item.restSec
        }
        return item
    }

    func restRemaining(now: Int) -> Int? {
        guard case .resting(_, let endsAt) = stage else { return nil }
        return max(0, endsAt - now)
    }

    func previousSetInSession(for slot: LiftSlot) -> LiftRecordedSet? {
        (1..<max(1, slot.setIndex)).reversed()
            .compactMap { recordedSet(for: LiftSlot(exerciseIndex: slot.exerciseIndex, setIndex: $0)) }
            .first
    }

    func carry(for slot: LiftSlot, lastSession: [Int: LiftSetCarry]) -> LiftSetCarry {
        let previous = previousSetInSession(for: slot).map { values(of: $0.slot, lastSession: lastSession) }
        let last = lastSession[slot.setIndex]
        let item = planItem(for: slot)
        if let item, item.routinePlan != nil {
            return LiftSetCarry(weightKg: item.targetWeightKg ?? previous?.weightKg ?? last?.weightKg,
                                reps: item.targetRepsLow ?? previous?.reps ?? last?.reps)
        }
        return LiftSetCarry(
            weightKg: previous?.weightKg ?? last?.weightKg ?? item?.targetWeightKg,
            reps: previous?.reps ?? last?.reps ?? item?.targetRepsLow)
    }

    func values(of slot: LiftSlot, lastSession: [Int: LiftSetCarry]) -> LiftSetCarry {
        let grey = carry(for: slot, lastSession: lastSession)
        guard let set = recordedSet(for: slot) else { return grey }
        return LiftSetCarry(weightKg: set.weightKg ?? grey.weightKg, reps: set.reps ?? grey.reps)
    }

    var unperformedSlots: [LiftSlot] {
        allSlots.filter { !isCompleted($0) }
    }

    mutating func start(_ slot: LiftSlot, now: Int) {
        guard planItem(for: slot) != nil else { return }
        pushHistory()

        closeRunningRest(now: now)
        sets.removeAll { $0.slot == slot }
        stage = .working(slot)
        stageStartedAt = now
    }

    mutating func advance(now: Int) {
        switch stage {
        case .warmup:
            guard let next = nextPendingSlot else { return }
            start(next, now: now)

        case .working(let slot):
            pushHistory()

            sets.append(LiftRecordedSet(
                exerciseIndex: slot.exerciseIndex, setIndex: slot.setIndex,
                weightKg: nil, reps: nil, rpe: nil, isWarmup: false,
                startTs: stageStartedAt, endTs: now, restSec: nil))
            let rest = planItem(for: slot)?.restSec ?? LiftPlanItem.defaultRestSec
            stage = .resting(slot, endsAt: now + rest)
            stageStartedAt = now

        case .resting(let slot, _):
            pushHistory()

            if let i = sets.firstIndex(where: { $0.slot == slot }) {
                sets[i].restSec = max(0, now - stageStartedAt)
            }
            if let next = slotAfter(slot) {
                stage = .working(next)
                stageStartedAt = now
            } else {

                stage = .resting(slot, endsAt: now)
                stageStartedAt = now
            }

        case .finished:
            break
        }
    }

    mutating func updateSet(_ slot: LiftSlot,
                            weightKg: Double?, reps: Int?, rpe: Double?, isWarmup: Bool) {
        guard let i = sets.firstIndex(where: { $0.slot == slot }) else { return }
        sets[i].weightKg = weightKg
        sets[i].reps = reps
        sets[i].rpe = rpe
        sets[i].isWarmup = isWarmup
    }

    static let maxSetsPerExercise = 20

    @discardableResult
    mutating func addSet(toExercise index: Int) -> Bool {
        guard plan.indices.contains(index),
              plan[index].targetSets < LiftSessionEngine.maxSetsPerExercise else { return false }
        pushHistory()
        plan[index].targetSets += 1
        return true
    }

    func canRemoveSet(fromExercise index: Int) -> Bool {
        guard plan.indices.contains(index), plan[index].targetSets > 1 else { return false }
        let last = LiftSlot(exerciseIndex: index, setIndex: plan[index].targetSets)
        return !isCompleted(last) && currentSlot != last
    }

    @discardableResult
    mutating func removeSet(fromExercise index: Int) -> Bool {
        guard canRemoveSet(fromExercise: index) else { return false }
        pushHistory()
        plan[index].targetSets -= 1
        return true
    }

    func canInsertLeadingSets(_ count: Int, intoExercise index: Int) -> Bool {
        guard count > 0, plan.indices.contains(index),
              plan[index].targetSets + count <= LiftSessionEngine.maxSetsPerExercise else { return false }
        return !slots(forExercise: index).contains { isCompleted($0) }
    }

    @discardableResult
    mutating func insertLeadingSets(_ sets: [RoutineSetPlan], workingTargets: [RoutineSetPlan],
                                    intoExercise index: Int) -> Bool {
        guard canInsertLeadingSets(sets.count, intoExercise: index) else { return false }
        history.removeAll()
        var line = plan[index]
        var routine = line.routinePlan ?? RoutineExercise(exerciseId: line.exercise, sets: workingTargets,
                                                          restSeconds: line.restSec, supersetId: line.supersetId,
                                                          note: line.note)
        if line.routinePlan == nil { line.supersetId = nil }
        routine.sets.insert(contentsOf: sets, at: 0)
        line.routinePlan = routine
        line.targetSets += sets.count
        plan[index] = line
        if case .working(let current) = stage, current.exerciseIndex == index {
            stage = .working(LiftSlot(exerciseIndex: index, setIndex: current.setIndex + sets.count))
        }
        return true
    }

    @discardableResult
    mutating func linkSuperset(_ index: Int) -> Bool {
        guard plan.indices.contains(index), plan.indices.contains(index + 1) else { return false }
        pushHistory()
        let group = plan[index].supersetGroup ?? plan[index + 1].supersetGroup ?? UUID()
        let joining = Set([plan[index].supersetGroup, plan[index + 1].supersetGroup].compactMap { $0 })
        for i in plan.indices where i == index || i == index + 1 || plan[i].supersetGroup.map(joining.contains) == true {
            setGroup(group, at: i)
        }
        return true
    }

    @discardableResult
    mutating func unlinkSuperset(_ index: Int) -> Bool {
        guard plan.indices.contains(index), let group = plan[index].supersetGroup else { return false }
        pushHistory()
        setGroup(nil, at: index)
        let rest = plan.indices.filter { plan[$0].supersetGroup == group }
        if rest.count == 1 { setGroup(nil, at: rest[0]) }
        return true
    }

    private mutating func setGroup(_ group: UUID?, at index: Int) {
        if plan[index].routinePlan != nil { plan[index].routinePlan?.supersetId = group; plan[index].supersetId = nil }
        else { plan[index].supersetId = group }
    }

    static let maxExercises = 200

    @discardableResult
    mutating func addExercise(_ item: LiftPlanItem) -> Bool {
        guard stage != .finished, plan.count < LiftSessionEngine.maxExercises else { return false }
        pushHistory()
        var line = item
        line.targetSets = 1
        plan.append(line)
        return true
    }

    func backup(forExercise index: Int) -> String? {
        guard stage != .finished, plan.indices.contains(index),
              let backup = plan[index].routinePlan?.backupExercise, !backup.isEmpty,
              !slots(forExercise: index).contains(where: isCompleted) else { return nil }
        return backup
    }

    @discardableResult
    mutating func swapToBackup(exerciseIndex index: Int, primaryMuscle: LiftMuscle?, secondaryMuscles: [LiftMuscle]) -> Bool {
        guard let backup = backup(forExercise: index), var routine = plan[index].routinePlan else { return false }
        pushHistory()
        routine.backupExercise = plan[index].exercise
        for set in routine.sets.indices { routine.sets[set].targetWeightKg = nil }
        plan[index].routinePlan = routine
        plan[index].exercise = backup
        plan[index].primaryMuscle = primaryMuscle
        plan[index].secondaryMuscles = secondaryMuscles.filter { $0 != primaryMuscle }
        plan[index].targetWeightKg = nil
        return true
    }

    mutating func closeRunningRest(now: Int) {
        if case .resting(let slot, _) = stage,
           let i = sets.firstIndex(where: { $0.slot == slot }), sets[i].restSec == nil {
            sets[i].restSec = max(0, now - stageStartedAt)
        }
    }

    mutating func finish(now: Int) {
        guard stage != .finished else { return }
        pushHistory()
        closeRunningRest(now: now)
        stage = .finished
        stageStartedAt = now
    }

    mutating func undo() {
        guard let previous = history.popLast() else { return }
        plan = previous.plan
        stage = previous.stage
        sets = previous.sets
        stageStartedAt = previous.stageStartedAt
    }

    mutating func shiftLiveStage(by seconds: Int) {
        guard seconds > 0, stage != .finished else { return }
        stageStartedAt += seconds
        if case .resting(let slot, let endsAt) = stage {
            stage = .resting(slot, endsAt: endsAt + seconds)
        }
    }

    mutating func adjustRest(by seconds: Int, now: Int) {
        guard case .resting(let slot, let endsAt) = stage, endsAt > now || seconds > 0 else { return }
        stage = .resting(slot, endsAt: max(now, max(endsAt, now) + seconds))
    }

    mutating func skipRest(now: Int) {
        guard case .resting(let slot, let endsAt) = stage, endsAt > now else { return }
        stage = .resting(slot, endsAt: now)
    }

    private mutating func pushHistory() {
        history.append(Snapshot(plan: plan, stage: stage,
                                sets: sets, stageStartedAt: stageStartedAt))
    }
}
