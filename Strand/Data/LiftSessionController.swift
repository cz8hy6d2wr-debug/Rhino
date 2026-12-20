import Foundation
import Combine
import UserNotifications
import WhoopStore
import StrandAnalytics
import StrandTraining

@MainActor
final class LiftSessionController: ObservableObject {

    @Published private(set) var engine: LiftSessionEngine? {
        didSet {
            scheduleRestTimers()
            scheduleHoldTimer()
            Repository.sessionsUnderWay["lift"] = engine?.startTs
        }
    }
    @Published private(set) var programId: String?
    @Published private(set) var programName: String?

    @Published private(set) var now = Int(Date().timeIntervalSince1970)

    @Published private(set) var isPaused = false

    private var ticker: AnyCancellable?

    @Published var isPresented = false

    @Published private(set) var savedSessions = 0

    let strapStepTaken = PassthroughSubject<Void, Never>()

    private(set) lazy var changesSettled: AnyPublisher<Void, Never> = objectWillChange
        .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
        .map { _ in () }
        .eraseToAnyPublisher()

    var isActive: Bool { engine != nil && engine?.isFinished == false }

    @Published private(set) var saveInProgress = false

    private var warnedFor: Int?
    private var pausedAt: Int?
    private var totalPausedSec = 0

    @Published private(set) var pendingWarmups: Set<LiftSlot> = []

    @Published private(set) var pendingValues: [LiftSlot: PendingSetValues] = [:]

    @Published private(set) var setKinds: [LiftSlot: LiftSetKind] = [:]

    struct PendingSetValues: Equatable {
        var weightKg: Double?
        var reps: Int?
        var rpe: Double?

        var isEmpty: Bool { weightKg == nil && reps == nil && rpe == nil }
    }

    @Published private var lastSession: [String: [Int: LiftSetCarry]] = [:]

    private var restTimers: [Task<Void, Never>] = []
    private var scheduledRestEnd: Int?

    private var scheduledHold: [Int]?
    private var holdTimer: Task<Void, Never>?

    var holdLength: (LiftPlanItem, LiftSlot) -> Int? = { _, _ in nil } {
        didSet { scheduledHold = nil; scheduleHoldTimer() }
    }

    static let holdEndBuzzes: UInt8 = 2

    private let buzz: (UInt8) -> Void

    private let setStrapHandler: ((@MainActor () -> Void)?) -> Void

    private let log: (String) -> Void

    private var lastStrapStepAt: Int?

    static let advanceConfirmBuzzes: UInt8 = 1
    static let restWarningBuzzes: UInt8 = 3

    static let restEndBuzzes: UInt8 = 2

    static let restWarningLeadSec = 5

    static let strapKnockWindowSec = 5

    init(buzz: @escaping (UInt8) -> Void,
         setStrapHandler: @escaping ((@MainActor () -> Void)?) -> Void,
         log: @escaping (String) -> Void = { _ in }) {
        self.buzz = buzz
        self.setStrapHandler = setStrapHandler
        self.log = log
    }

    @discardableResult
    func start(plan: [LiftPlanItem], programId: String?, programName: String?) -> Bool {

        guard engine == nil else { return false }
        let stamp = Int(Date().timeIntervalSince1970)
        engine = LiftSessionEngine(plan: plan, startTs: stamp)

        pendingWarmups = Set(plan.indices.flatMap { index in
            (plan[index].routinePlan?.sets ?? []).enumerated()
                .filter { $0.offset < plan[index].targetSets && $0.element.phase == .warmup }
                .map { LiftSlot(exerciseIndex: index, setIndex: $0.offset + 1) }
        })
        setKinds = [:]
        self.programId = programId
        self.programName = programName
        warnedFor = nil
        isPaused = false
        pausedAt = nil
        totalPausedSec = 0
        now = stamp
        isPresented = true
        claimStrap()
        persist()
        return true
    }

    func resumeSaved(from defaults: UserDefaults = .standard) {
        guard !isActive, let snapshot = LiftSessionPersistence.load(from: defaults) else { return }
        resume(from: snapshot)
        log("Lift Log: session picked up again after NOOP restarted")
    }

    func resume(from snapshot: LiftSessionPersistence.Snapshot, present: Bool = false) {
        engine = LiftSessionPersistence.engine(from: snapshot)
        programId = snapshot.programId
        programName = snapshot.programName

        pendingValues = LiftSessionPersistence.pendingValues(from: snapshot)
        pendingWarmups = LiftSessionPersistence.pendingWarmups(from: snapshot)
        setKinds = LiftSessionPersistence.setKinds(from: snapshot)
        isPaused = snapshot.isPaused ?? false
        pausedAt = isPaused ? (snapshot.pausedAt ?? snapshot.stageStartedAt) : nil
        totalPausedSec = max(0, snapshot.totalPausedSec ?? 0)
        now = isPaused ? (pausedAt ?? snapshot.stageStartedAt) : Int(Date().timeIntervalSince1970)

        if case .resting(_, let endsAt) = engine?.stage,
           endsAt - Self.unixNow <= LiftSessionController.restWarningLeadSec {
            warnedFor = endsAt
        } else {
            warnedFor = nil
        }
        isPresented = present
        claimStrap()
    }

    func discard() {
        guard !saveInProgress else { return }
        teardown()
        LiftSessionPersistence.clear()
    }

    @discardableResult
    func beginSaving() -> Bool {
        guard engine != nil, !saveInProgress else { return false }
        saveInProgress = true
        return true
    }

    func saveFailed() {
        saveInProgress = false
    }

    func finishedSaving() {
        teardown()
        LiftSessionPersistence.clear()
        savedSessions += 1
    }

    private func teardown() {
        saveInProgress = false
        engine = nil
        programId = nil
        programName = nil
        warnedFor = nil
        isPaused = false
        pausedAt = nil
        totalPausedSec = 0
        lastStrapStepAt = nil
        pendingWarmups = []
        pendingValues = [:]
        setKinds = [:]
        isPresented = false
        setStrapHandler(nil)
        scheduleRestAlert(endsAt: nil)
    }

    private func claimStrap() {
        setStrapHandler({ [weak self] in self?.advance(fromStrap: true) })
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] instant in
                guard let self else { return }
                guard !self.isPaused else { return }
                self.now = Int(instant.timeIntervalSince1970)
                self.fireRestWarningIfDue()
            }
    }

    static var unixNow: Int { Int(Date().timeIntervalSince1970) }

    func advance(fromStrap: Bool = false) {
        guard let current = engine, !isPaused, !saveInProgress else { return }

        let stamp = Int(Date().timeIntervalSince1970)
        if fromStrap {
            if let last = lastStrapStepAt,
               Self.isKnock(secondsSinceLastStep: stamp - last, stage: current.stage, now: stamp) {

                log("Lift Log: that double-tap was not acted on — \(stamp - last) s after the last one it "
                    + "acted on (under \(Self.strapKnockWindowSec) s is taken as a knock)")
                return
            }
            lastStrapStepAt = stamp

            buzz(LiftSessionController.advanceConfirmBuzzes)
        }

        engine?.advance(now: stamp)

        if fromStrap { strapStepTaken.send() }
        applyPendingInput()
        warnedFor = nil
        persist()
    }

    static func isKnock(secondsSinceLastStep: Int, stage: LiftSessionEngine.Stage, now: Int) -> Bool {
        guard (0..<strapKnockWindowSec).contains(secondsSinceLastStep) else { return false }
        if case .resting(_, let endsAt) = stage, endsAt <= now { return false }
        return true
    }

    struct Presentation: Equatable {
        var isResting: Bool
        var isPaused: Bool
        var isReady: Bool

        var exercise: String

        var status: String

        var detail: String?

        var next: String
        var setsDone: Int
        var setsPlanned: Int
        var stageStartedAt: Date

        var restEndsAt: Date?

        var heldClockSeconds: Int?

        var sessionElapsedSeconds: Int
    }

    static func nextLine(_ engine: LiftSessionEngine) -> String {
        if let upcoming = engine.upcomingSlot, let item = engine.planItem(for: upcoming) {
            return String(localized: "Next: Set \(upcoming.setIndex) · \(item.exercise)")
        }
        return engine.allCompleted ? String(localized: "All sets done") : String(localized: "Last set")
    }

    func presentation(system: UnitSystem) -> Presentation? {
        guard let engine, !engine.isFinished else { return nil }
        let started = Date(timeIntervalSince1970: TimeInterval(engine.stageStartedAt))
        let done = engine.completedWorkingSets
        let planned = engine.plannedWorkingSets
        let fallback = String(localized: "\(done) of \(planned) sets done")
        let elapsed = sessionElapsedSeconds
        let next = Self.nextLine(engine)

        guard let slot = engine.currentSlot, let item = engine.planItem(for: slot) else {
            return Presentation(isResting: false, isPaused: isPaused, isReady: false,
                                exercise: programName ?? String(localized: "Session"),
                                status: fallback, detail: nil, next: next,
                                setsDone: done, setsPlanned: planned,
                                stageStartedAt: started, restEndsAt: nil,
                                heldClockSeconds: isPaused ? 0 : nil,
                                sessionElapsedSeconds: elapsed)
        }

        let detail = setNumbers(for: slot, system: system)
        switch engine.stage {
        case .resting(_, let endsAt):

            let ready = endsAt <= (isPaused ? now : Self.unixNow)
            let restingStatus = ready ? String(localized: "Ready for the next set")
                                      : String(localized: "Resting after set \(slot.setIndex)")
            return Presentation(
                isResting: true, isPaused: isPaused, isReady: ready, exercise: item.exercise,
                status: isPaused ? String(localized: "Paused · set \(slot.setIndex)") : restingStatus,
                detail: detail, next: next, setsDone: done, setsPlanned: planned,
                stageStartedAt: started,
                restEndsAt: Date(timeIntervalSince1970: TimeInterval(endsAt)),
                heldClockSeconds: isPaused ? max(0, endsAt - now) : nil,
                sessionElapsedSeconds: elapsed)
        default:
            return Presentation(
                isResting: false, isPaused: isPaused, isReady: false, exercise: item.exercise,
                status: isPaused ? String(localized: "Paused · set \(slot.setIndex)")
                                 : String(localized: "Set \(slot.setIndex)"),
                detail: detail, next: next, setsDone: done, setsPlanned: planned,
                stageStartedAt: started, restEndsAt: nil,
                heldClockSeconds: isPaused ? max(0, now - engine.stageStartedAt) : nil,
                sessionElapsedSeconds: elapsed)
        }
    }

    var sessionElapsedSeconds: Int {
        guard let engine else { return 0 }
        let instant = isPaused ? (pausedAt ?? now) : now
        return max(0, instant - engine.startTs - totalPausedSec)
    }

    func togglePause() {
        guard engine != nil, !saveInProgress else { return }
        let actualNow = Int(Date().timeIntervalSince1970)
        if isPaused {
            let heldAt = pausedAt ?? actualNow
            let duration = max(0, actualNow - heldAt)
            engine?.shiftLiveStage(by: duration)
            totalPausedSec += duration
            pausedAt = nil
            isPaused = false
            now = actualNow
            scheduleRestAlert(endsAt: restEndsAt)
        } else {
            pausedAt = actualNow
            now = actualNow
            isPaused = true

            scheduleRestAlert(endsAt: nil)
        }
        warnedFor = nil
        persist()
    }

    func adjustRest(by seconds: Int) {
        guard engine != nil, !isPaused, !saveInProgress else { return }
        let stamp = Self.unixNow
        engine?.adjustRest(by: seconds, now: stamp)
        now = stamp
        warnedFor = nil
        persist()
    }

    func skipRest() {
        guard engine != nil, !isPaused, !saveInProgress else { return }
        let stamp = Self.unixNow
        engine?.skipRest(now: stamp)
        now = stamp
        persist()
    }

    func setNumbers(for slot: LiftSlot, system: UnitSystem) -> String? {
        guard engine != nil else { return nil }
        let grey = values(of: slot)
        let typed = pendingValues[slot]
        let shown = LiftSetCarry(weightKg: typed?.weightKg ?? grey.weightKg, reps: typed?.reps ?? grey.reps)

        let weight = shown.weightKg.map {
            LiftFormat.trim(LiftFormat.display(fromKilograms: $0, system: system))
            + " " + LiftFormat.weightUnit(system)
        }
        switch (shown.reps, weight) {
        case (let r?, let w?): return "\(r) x \(w)"
        case (let r?, nil):    return String(localized: "\(r) reps")
        case (nil, let w?):    return w
        case (nil, nil):       return nil
        }
    }

    func setLastSession(_ values: [String: [Int: LiftSetCarry]]) {
        lastSession = values
    }

    func carry(for slot: LiftSlot) -> LiftSetCarry {
        engine?.carry(for: slot, lastSession: lastSessionSets(for: slot)) ?? .none
    }

    func values(of slot: LiftSlot) -> LiftSetCarry {
        engine?.values(of: slot, lastSession: lastSessionSets(for: slot)) ?? .none
    }

    private func lastSessionSets(for slot: LiftSlot) -> [Int: LiftSetCarry] {
        engine?.planItem(for: slot).flatMap { lastSession[$0.exercise] } ?? [:]
    }

    func setWarmup(_ slot: LiftSlot, _ isWarmup: Bool) {
        guard !saveInProgress else { return }
        if isWarmup { pendingWarmups.insert(slot); setKinds.removeValue(forKey: slot) } else { pendingWarmups.remove(slot) }
        if let row = engine?.recordedSet(for: slot) {
            engine?.updateSet(slot, weightKg: row.weightKg, reps: row.reps,
                              rpe: row.rpe, isWarmup: isWarmup)
        }
        persist()
    }

    func isWarmup(_ slot: LiftSlot) -> Bool {
        if let row = engine?.recordedSet(for: slot) { return row.isWarmup }
        return pendingWarmups.contains(slot)
    }

    func setKind(_ slot: LiftSlot, _ kind: LiftSetKind?) {
        guard !saveInProgress, engine?.planItem(for: slot) != nil else { return }
        if let kind {
            setKinds[slot] = kind
            if isWarmup(slot) { setWarmup(slot, false) }
        } else {
            setKinds.removeValue(forKey: slot)
        }
        persist()
    }

    func kind(of slot: LiftSlot) -> LiftSetKind? { setKinds[slot] }

    func coachNote(forExercise index: Int, incrementKg: Double) -> LiftCoachNote? {
        guard let plan = engine?.plan, plan.indices.contains(index), let last = lastSession[plan[index].exercise] else { return nil }
        let item = plan[index]
        return LiftCoachNote.make(lastSession: last, item: item, incrementKg: incrementKg)
    }

    func warmupSuggestion(forExercise index: Int, incrementKg: Double) -> [RoutineSetPlan] {
        guard let engine, !saveInProgress else { return [] }
        let slots = engine.slots(forExercise: index)
        guard !slots.contains(where: isWarmup), let first = slots.first else { return [] }
        let weight = pendingValues[first]?.weightKg ?? values(of: first).weightKg
        let ramp = WarmupPlanner.suggestedSets(firstWorkSetKg: weight, mode: .weightReps, incrementKg: incrementKg)
        guard engine.canInsertLeadingSets(ramp.count, intoExercise: index) else { return [] }
        let rest = engine.plan[index].routinePlan?.warmupRestSeconds ?? LiftSessionController.warmupRestSec
        return ramp.map { var set = $0; set.restSeconds = rest; return set }
    }

    static var warmupRestSec: Int {
        let stored = UserDefaults.standard.integer(forKey: warmupRestKey)
        return stored > 0 ? stored : 60
    }
    static let warmupRestKey = "lift.warmupRestSec"

    static let autoScrollKey = "lift.autoScroll"

    static let barKgKey = "lift.barKg"

    @discardableResult
    func insertWarmups(intoExercise index: Int, incrementKg: Double) -> Int {
        guard let engine else { return 0 }
        let ramp = warmupSuggestion(forExercise: index, incrementKg: incrementKg)
        guard !ramp.isEmpty else { return 0 }
        let working = engine.slots(forExercise: index).map { slot -> RoutineSetPlan in
            let shown = values(of: slot)
            let line = engine.planItem(for: slot)
            return RoutineSetPlan(targetWeightKg: shown.weightKg, repsMin: shown.reps,
                                  repsMax: line?.targetRepsHigh ?? shown.reps, restSeconds: line?.restSec)
        }
        guard self.engine?.insertLeadingSets(ramp, workingTargets: working, intoExercise: index) == true else { return 0 }
        let n = ramp.count
        func moved(_ slot: LiftSlot) -> LiftSlot {
            slot.exerciseIndex == index ? LiftSlot(exerciseIndex: index, setIndex: slot.setIndex + n) : slot
        }
        pendingValues = Dictionary(uniqueKeysWithValues: pendingValues.map { (moved($0.key), $0.value) })
        setKinds = Dictionary(uniqueKeysWithValues: setKinds.map { (moved($0.key), $0.value) })
        pendingWarmups = Set(pendingWarmups.map(moved))
        for set in 1...n { pendingWarmups.insert(LiftSlot(exerciseIndex: index, setIndex: set)) }
        persist()
        return n
    }

    @discardableResult
    func linkSuperset(_ index: Int) -> Bool {
        guard !saveInProgress, engine?.linkSuperset(index) == true else { return false }
        persist()
        return true
    }

    @discardableResult
    func unlinkSuperset(_ index: Int) -> Bool {
        guard !saveInProgress, engine?.unlinkSuperset(index) == true else { return false }
        persist()
        return true
    }

    private func applyPendingInput() {
        guard let engine, let last = engine.sets.last else { return }
        let typed = pendingValues.removeValue(forKey: last.slot)
        let warmup = last.isWarmup || pendingWarmups.contains(last.slot)
        guard typed != nil || warmup != last.isWarmup else { return }
        self.engine?.updateSet(last.slot,
                               weightKg: typed?.weightKg ?? last.weightKg,
                               reps: typed?.reps ?? last.reps,
                               rpe: typed?.rpe ?? last.rpe,
                               isWarmup: warmup)
    }

    func start(_ slot: LiftSlot, fromStrap: Bool = false) {
        guard engine != nil, !isPaused, !saveInProgress else { return }
        if fromStrap { buzz(LiftSessionController.advanceConfirmBuzzes) }
        let stamp = Int(Date().timeIntervalSince1970)
        engine?.start(slot, now: stamp)

        warnedFor = nil
        persist()
    }

    @discardableResult
    func addSet(toExercise index: Int) -> Bool {
        guard !saveInProgress else { return false }
        guard engine?.addSet(toExercise: index) == true else { return false }
        persist()
        return true
    }

    @discardableResult
    func swapToBackup(exerciseIndex index: Int, primaryMuscle: LiftMuscle?, secondaryMuscles: [LiftMuscle]) -> Bool {
        guard !saveInProgress, engine?.swapToBackup(exerciseIndex: index, primaryMuscle: primaryMuscle,
                                                    secondaryMuscles: secondaryMuscles) == true else { return false }
        persist()
        return true
    }

    @discardableResult
    func addExercise(_ name: String, primaryMuscle: LiftMuscle?, secondaryMuscles: [LiftMuscle]) -> Bool {
        let line = LiftPlanItem(exercise: name, primaryMuscle: primaryMuscle,
                                secondaryMuscles: secondaryMuscles.filter { $0 != primaryMuscle },
                                targetSets: 1, targetRepsLow: 0, targetWeightKg: 0,
                                programItemId: UUID().uuidString, addedInSession: true)
        guard engine?.addExercise(line) == true else { return false }
        persist()
        return true
    }

    @discardableResult
    func removeSet(fromExercise index: Int) -> Bool {
        guard !saveInProgress else { return false }
        guard let engine, engine.canRemoveSet(fromExercise: index) else { return false }
        let dropped = LiftSlot(exerciseIndex: index, setIndex: engine.plan[index].targetSets)
        self.engine?.removeSet(fromExercise: index)

        pendingWarmups.remove(dropped)
        pendingValues.removeValue(forKey: dropped)
        setKinds.removeValue(forKey: dropped)
        persist()
        return true
    }

    func updateSet(_ slot: LiftSlot, weightKg: Double?, reps: Int?, rpe: Double?, isWarmup: Bool) {
        guard !saveInProgress else { return }
        if engine?.recordedSet(for: slot) != nil {
            engine?.updateSet(slot, weightKg: weightKg, reps: reps, rpe: rpe, isWarmup: isWarmup)
        } else if engine?.planItem(for: slot) != nil {
            let values = PendingSetValues(weightKg: weightKg, reps: reps, rpe: rpe)

            if values.isEmpty { pendingValues.removeValue(forKey: slot) }
            else { pendingValues[slot] = values }
        }
        persist()
    }

    func enteredValues(for slot: LiftSlot) -> PendingSetValues {
        if let row = engine?.recordedSet(for: slot) {
            return PendingSetValues(weightKg: row.weightKg, reps: row.reps, rpe: row.rpe)
        }
        return pendingValues[slot] ?? PendingSetValues(weightKg: nil, reps: nil, rpe: nil)
    }

    func undo() {
        guard !saveInProgress else { return }
        engine?.undo()
        persist()
    }

    func closeRunningRest() {
        guard !saveInProgress else { return }
        engine?.closeRunningRest(now: Int(Date().timeIntervalSince1970))
        persist()
    }

    func finish() {
        guard !saveInProgress else { return }
        engine?.finish(now: Int(Date().timeIntervalSince1970))
        persist()
    }

    var unfinishedSlots: [LiftSlot] { engine?.unperformedSlots ?? [] }

    struct FinishedSet: Equatable {
        var slot: LiftSlot
        var weightKg: Double?
        var reps: Int?
        var rpe: Double?
        var isWarmup: Bool
        var startTs: Int?
        var endTs: Int?
        var restSec: Int?
        var kind: LiftSetKind? = nil
    }

    func setsToSave(completingUnfinished: Bool) -> [FinishedSet] {
        guard let engine else { return [] }

        func planned(_ slot: LiftSlot) -> Double? { engine.planItem(for: slot)?.targetRpe }
        var out = engine.sets.map { set -> FinishedSet in
            let shown = values(of: set.slot)
            return FinishedSet(slot: set.slot, weightKg: shown.weightKg, reps: shown.reps,
                               rpe: set.rpe ?? planned(set.slot), isWarmup: set.isWarmup,
                               startTs: set.startTs, endTs: set.endTs, restSec: set.restSec,
                               kind: set.isWarmup ? nil : setKinds[set.slot])
        }
        for slot in engine.allSlots where !engine.isCompleted(slot) {
            let typed = pendingValues[slot]
            let grey = carry(for: slot)
            out.append(FinishedSet(slot: slot,
                                   weightKg: completingUnfinished ? typed?.weightKg ?? grey.weightKg : 0,
                                   reps: completingUnfinished ? typed?.reps ?? grey.reps : 0,
                                   rpe: completingUnfinished ? typed?.rpe ?? planned(slot) : nil,
                                   isWarmup: pendingWarmups.contains(slot),
                                   startTs: nil, endTs: nil, restSec: nil,
                                   kind: pendingWarmups.contains(slot) ? nil : setKinds[slot]))
        }
        return out
    }

    static func anyPerformed(_ sets: [FinishedSet]) -> Bool {
        sets.contains { LiftMetrics.isPerformed(reps: $0.reps) }
    }

    struct SetCountChange: Equatable {
        var itemId: String
        var exercise: String
        var from: Int
        var to: Int
    }

    static func setCountChanges(plan: [LiftPlanItem], program items: [LiftProgramItemRow]) -> [SetCountChange] {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return plan.compactMap { line in

            guard let id = line.programItemId, let row = byId[id], row.exercise == line.exercise else { return nil }
            let saved = max(1, row.targetSets ?? 1)
            guard saved != line.targetSets else { return nil }
            return SetCountChange(itemId: id, exercise: line.exercise, from: saved, to: line.targetSets)
        }
    }

    static func applyingHeaviestSets(_ sets: [FinishedSet], plan: [LiftPlanItem],
                                     to items: [LiftProgramItemRow]) -> [LiftProgramItemRow] {
        var heaviest: [String: FinishedSet] = [:]
        for set in sets where set.startTs != nil && !set.isWarmup && LiftMetrics.isPerformed(reps: set.reps) {
            guard plan.indices.contains(set.slot.exerciseIndex),
                  let id = plan[set.slot.exerciseIndex].programItemId else { continue }
            if let best = heaviest[id], !isHeavier(set, than: best) { continue }
            heaviest[id] = set
        }
        return items.map { row in

            guard let top = heaviest[row.id],
                  plan.contains(where: { $0.programItemId == row.id && $0.exercise == row.exercise }) else { return row }
            var edited = row
            if let data = row.planJSON?.data(using: .utf8),
               var routine = try? JSONDecoder().decode(RoutineExercise.self, from: data) {

                let working = sets.filter {
                    !$0.isWarmup && plan.indices.contains($0.slot.exerciseIndex)
                        && plan[$0.slot.exerciseIndex].programItemId == row.id
                }.sorted { $0.slot.setIndex < $1.slot.setIndex }
                let planned = routine.sets.indices.filter { routine.sets[$0].phase == .work }
                for (index, set) in zip(planned, working)
                where set.startTs != nil && LiftMetrics.isPerformed(reps: set.reps) {
                    routine.sets[index] = Self.adopting(set, into: routine.sets[index])
                }
                if let json = try? JSONEncoder().encode(routine) {
                    edited.planJSON = String(decoding: json, as: UTF8.self)
                    edited.targetWeightKg = routine.sets.first?.targetWeightKg
                    edited.targetRepsLow = routine.sets.first?.repsMin
                    edited.targetRepsHigh = routine.sets.first?.repsMax
                }
                return edited
            }
            if let weight = top.weightKg { edited.targetWeightKg = weight }
            if let reps = top.reps {
                edited.targetRepsLow = reps
                if let high = edited.targetRepsHigh, high < reps { edited.targetRepsHigh = nil }
            }
            return edited
        }
    }

    static func adopting(_ set: FinishedSet, into plan: RoutineSetPlan) -> RoutineSetPlan {
        var plan = plan
        if let weight = set.weightKg, weight.isFinite, weight >= 0 { plan.targetWeightKg = weight }
        if let reps = set.reps, reps > 0 {
            if let low = plan.repsMin, let high = plan.repsMax, low < high {
                plan.repsMin = min(low, reps)
                plan.repsMax = max(high, reps)
            } else {
                plan.repsMin = reps
                plan.repsMax = reps
            }
        }
        if (plan.targetDurationS ?? 0) > 0, let start = set.startTs, let end = set.endTs, end > start {
            plan.targetDurationS = end - start
        }
        return plan
    }

    private static func isHeavier(_ a: FinishedSet, than b: FinishedSet) -> Bool {
        let (weightA, weightB) = (a.weightKg ?? -1, b.weightKg ?? -1)
        if weightA != weightB { return weightA > weightB }
        return (a.reps ?? -1) > (b.reps ?? -1)
    }

    static func programAfterSession(_ sets: [FinishedSet], plan: [LiftPlanItem],
                                    program items: [LiftProgramItemRow], keepingChanges: Bool,
                                    programId: String, deviceId: String) -> [LiftProgramItemRow] {
        var lines = items
        if keepingChanges {
            lines = applying(setCountChanges(plan: plan, program: items), to: lines)
            let next = (items.map(\.ord).max() ?? -1) + 1
            for (offset, line) in plan.filter(\.addedInSession).enumerated() {
                guard let id = line.programItemId, !lines.contains(where: { $0.id == id }) else { continue }
                lines.append(LiftProgramItemRow(
                    id: id, deviceId: deviceId, programId: programId, ord: next + offset,
                    exercise: line.exercise, targetSets: line.targetSets,
                    targetRepsLow: 0, targetRepsHigh: nil, targetRpe: nil, targetWeightKg: 0,
                    restSec: nil, note: nil))
            }
        }
        return applyingHeaviestSets(sets, plan: plan, to: lines)
    }

    static func applying(_ changes: [SetCountChange], to items: [LiftProgramItemRow]) -> [LiftProgramItemRow] {
        let counts = Dictionary(changes.map { ($0.itemId, $0.to) }, uniquingKeysWith: { first, _ in first })
        return items.map { row in
            guard let sets = counts[row.id] else { return row }
            var edited = row
            edited.targetSets = sets
            if let data = row.planJSON?.data(using: .utf8),
               var routine = try? JSONDecoder().decode(RoutineExercise.self, from: data) {
                routine.sets = Array(routine.sets.prefix(max(1, sets)))
                while routine.sets.count < max(1, sets) {
                    let last = routine.sets.last ?? RoutineSetPlan()
                    routine.sets.append(.init(phase: last.phase, intensifier: last.intensifier,
                        targetWeightKg: last.targetWeightKg, repsMin: last.repsMin, repsMax: last.repsMax,
                        targetDurationS: last.targetDurationS, targetDistanceM: last.targetDistanceM,
                        restSeconds: last.restSeconds, intensifierConfiguration: last.intensifierConfiguration))
                }
                if let json = try? JSONEncoder().encode(routine) { edited.planJSON = String(decoding: json, as: UTF8.self) }
            }
            return edited
        }
    }

    private func scheduleRestTimers() {
        let endsAt = restEndsAt
        guard endsAt != scheduledRestEnd else { return }
        scheduledRestEnd = endsAt
        scheduleRestAlert(endsAt: endsAt)
        restTimers.forEach { $0.cancel() }
        restTimers = []
        guard let endsAt else { return }
        let times = Self.restEventTimes(endsAt: endsAt, now: Self.unixNow)
        restTimers.append(after(times.warning) { $0.fireRestWarningIfDue() })
        if let end = times.end {
            restTimers.append(after(end) { $0.restDidEnd() })
        }
    }

    private func scheduleHoldTimer() {
        var hold: [Int]?
        if let engine, case .working(let slot) = engine.stage, let item = engine.planItem(for: slot),
           let seconds = holdLength(item, slot), seconds > 0 {
            hold = [slot.exerciseIndex, slot.setIndex, engine.stageStartedAt + seconds]
        }
        guard hold != scheduledHold else { return }
        scheduledHold = hold
        holdTimer?.cancel()
        guard let hold, hold[2] > Self.unixNow else { holdTimer = nil; return }
        holdTimer = after(hold[2]) { controller in
            guard !controller.isPaused, controller.scheduledHold == hold else { return }
            controller.buzz(LiftSessionController.holdEndBuzzes)
        }
    }

    private var restEndsAt: Int? {
        if case .resting(_, let end) = engine?.stage { return end }
        return nil
    }

    static let restAlertId = "noop.lift.rest"
    static let restAlertCategory = "noop.lift.rest"

    static let restAlertsKey = "lift.restAlerts"
    static var restAlertsEnabled: Bool {
        UserDefaults.standard.object(forKey: restAlertsKey) as? Bool ?? true
    }

    static func askForRestAlertsIfUndecided() {
        #if os(iOS)
        guard restAlertsEnabled else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        #endif
    }

    func refreshRestAlert() { scheduleRestAlert(endsAt: restEndsAt) }

    func scheduleRestAlert(endsAt: Int?) {
        #if os(iOS)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restAlertId])
        guard let endsAt, !isPaused, Self.restAlertsEnabled, let engine else { return }
        let seconds = endsAt - Self.unixNow
        guard seconds >= 2 else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Rest is over")
        content.opens("lift-live")
        if let next = engine.upcomingSlot, let line = engine.planItem(for: next) {
            content.body = isWarmup(next)
                ? String(localized: "Next: \(line.exercise), warm-up")
                : String(localized: "Next: \(line.exercise), set \(next.setIndex)")
        } else {
            content.body = String(localized: "Every set is done. Finish when you are ready.")
        }
        content.sound = .default
        content.categoryIdentifier = Self.restAlertCategory
        content.threadIdentifier = Self.restAlertCategory
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
        let request = UNNotificationRequest(identifier: Self.restAlertId, content: content, trigger: trigger)
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            else { return }
            center.add(request)
        }
        #endif
    }

    static func restEventTimes(endsAt: Int, now: Int) -> (warning: Int, end: Int?) {
        (warning: max(now + 1, endsAt - restWarningLeadSec), end: endsAt > now ? endsAt : nil)
    }

    private func after(_ unix: Int,
                       _ action: @escaping @MainActor (LiftSessionController) -> Void) -> Task<Void, Never> {
        let delay = Date(timeIntervalSince1970: TimeInterval(unix)).timeIntervalSinceNow
        return Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    private func fireRestWarningIfDue() {
        guard !isPaused else { return }
        guard let engine, case .resting(_, let endsAt) = engine.stage else { return }
        guard warnedFor != endsAt else { return }
        guard endsAt - Self.unixNow <= LiftSessionController.restWarningLeadSec else { return }
        warnedFor = endsAt
        buzz(LiftSessionController.restWarningBuzzes)
    }

    private func restDidEnd() {

        if !isPaused, engine?.allCompleted == false, case .resting = engine?.stage {
            buzz(LiftSessionController.restEndBuzzes)
        }
        objectWillChange.send()
    }

    private func persist() {
        guard let engine, !engine.isFinished else { return }
        LiftSessionPersistence.store(
            LiftSessionPersistence.snapshot(engine: engine,
                                            programId: programId,
                                            programName: programName,
                                            pendingValues: pendingValues,
                                            pendingWarmups: pendingWarmups,
                                            setKinds: setKinds,
                                            isPaused: isPaused,
                                            pausedAt: pausedAt,
                                            totalPausedSec: totalPausedSec))
    }
}
