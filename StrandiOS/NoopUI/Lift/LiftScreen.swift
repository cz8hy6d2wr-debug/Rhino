#if os(iOS)
import SwiftUI
import StrandFitness
import StrandAnalytics
import UniformTypeIdentifiers
import Security
import WhoopStore
import StrandImport
import StrandTraining

@MainActor
final class NoopLiftFlowModel: ObservableObject {
    @Published var programs: [LiftProgramRow] = []
    @Published var archivedPrograms: [LiftProgramRow] = []
    @Published var sessions: [LiftSessionRow] = []
    @Published var selectedProgram: LiftProgramRow?
    @Published var programItems: [LiftProgramItemRow] = []
    @Published var selectedSession: LiftSessionRow?
    @Published var sessionSets: [LiftSetRow] = []
    @Published var importResult: LiftingImportResult?
    @Published var importFileName: String?

    private var importWorkouts: [HevyCSVWorkout] = []

    private var importIsOpenGym = false

    private var importOther: StrongFitNotesExport.Format?
    @Published var importError: String?

    @Published var openGymPlan: OpenGymPlan.Read?
    @Published var importCommitted = false
    @Published var isReadingImport = false
    @Published var deletedSetIDs: Set<String> = []
    @Published var editSaved = false
    @Published var isLoaded = false

    func refresh(repo: Repository) async {
        guard let store = await repo.storeHandle() else { return }
        let allPrograms = (try? await store.liftPrograms(deviceId: repo.deviceId, includeArchived: true)) ?? []
        programs = allPrograms.filter { !$0.archived }
        archivedPrograms = allPrograms.filter(\.archived)
        let now = Int(Date().timeIntervalSince1970)
        sessions = (try? await store.liftSessions(deviceId: repo.deviceId, fromTs: 0, toTs: now)) ?? []
        isLoaded = true
    }

    func loadSession(id: String?, repo: Repository) async {
        guard let id, let store = await repo.storeHandle() else {
            selectedSession = nil
            sessionSets = []
            return
        }
        if !isLoaded { await refresh(repo: repo) }
        selectedSession = sessions.first { $0.id == id }
        sessionSets = (try? await store.liftSets(sessionId: id)) ?? []
        deletedSetIDs = []
        editSaved = false
    }

    func readImport(url: URL) async {
        isReadingImport = true
        importError = nil
        importCommitted = false
        defer { isReadingImport = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            if OpenGymPlan.isPlan(data) {
                importResult = nil
                importFileName = url.lastPathComponent
                let read = OpenGymPlan.read(data) { id in TrainingExerciseLibrary.all.first { $0.id == id }?.title }
                if let read, !read.routines.isEmpty { openGymPlan = read }
                else { importError = "The plan file holds no routines Aura can add. Nothing was added." }
                return
            }
            importIsOpenGym = OpenGymExport.isHistoryCSV(data)
            importOther = importIsOpenGym ? nil : StrongFitNotesExport.detect(data)

            let pounds = (UserDefaults.standard.string(forKey: UnitPrefs.systemKey)).flatMap(UnitSystem.init(rawValue:)) == .imperial
            let parsed = importIsOpenGym ? OpenGymExport.parse(data: data)
                : importOther != nil ? StrongFitNotesExport.parse(data: data, strongWeightsInPounds: pounds)
                : LiftingImporter.parse(data: data)
            guard parsed.sessionCount > 0 else {
                importResult = nil
                importFileName = url.lastPathComponent
                importError = "No sessions were found. Choose a Hevy, Strong, FitNotes or OpenGym CSV export, or a Liftosaur JSON export. Nothing was added."
                return
            }
            importResult = parsed
            importWorkouts = importIsOpenGym ? OpenGymExport.workouts(data: data).workouts
                : importOther != nil ? StrongFitNotesExport.workouts(data: data, strongWeightsInPounds: pounds).workouts
                : LiftingImporter.detectFormat(data: data) == .hevyCsv ? LiftingImporter.hevyWorkouts(data: data) : []
            importFileName = url.lastPathComponent
        } catch {
            importResult = nil
            importFileName = url.lastPathComponent
            importError = "The file could not be read. Nothing was added."
        }
    }

    private func storeImportedSets(store: WhoopStore, deviceId: String) async throws {
        var guesses: [String: (LiftMuscle?, [LiftMuscle])?] = [:]
        func guessed(_ name: String) -> (LiftMuscle?, [LiftMuscle])? {
            if let known = guesses[name] { return known }
            let g = NoopFitnessExerciseChoice.guessedMuscles(name).map { ($0.primary, $0.secondaries) }
            guesses[name] = g
            return g
        }
        let prefix = importIsOpenGym ? "opengym" : importOther == .strong ? "strong" : importOther == .fitNotes ? "fitnotes" : "hevy"
        let source = importIsOpenGym ? "OpenGym" : importOther == .strong ? "Strong" : importOther == .fitNotes ? "FitNotes" : "Hevy"
        for w in importWorkouts {
            let start = Int(w.start.timeIntervalSince1970), end = Int(w.end.timeIntervalSince1970)
            let nearby = (try? await store.liftSessions(deviceId: deviceId, fromTs: start - 30 * 60, toTs: max(end, start))) ?? []
            if nearby.contains(where: { !$0.id.hasPrefix(prefix) && abs($0.startTs - start) < 30 * 60 }) { continue }
            let sessionId = importIsOpenGym ? "opengym-\(start)" : importOther == nil ? "hevycsv-\(start)" : "\(prefix)-\(start)"
            var perExercise: [String: Int] = [:]
            let rows = w.sets.enumerated().map { ord, set -> LiftSetRow in
                let name = Self.catalogueName(exerciseDBId: set.exerciseId) ?? HevySync.noopName(set.exercise)
                let choice = NoopFitnessExerciseChoice.lookup(name)
                let muscles = choice.map { ($0.primary, $0.secondaries) } ?? guessed(name)
                let index = perExercise[name, default: 0]
                perExercise[name] = index + 1
                return LiftSetRow(id: "\(sessionId)-\(ord)", deviceId: deviceId, sessionId: sessionId, ord: ord,
                                  exercise: name, primaryMuscle: muscles?.0, secondaryMuscles: muscles?.1 ?? [],
                                  setIndex: index, weightKg: set.weightKg, reps: set.reps, rpe: set.rpe,
                                  isWarmup: set.isWarmup, startTs: nil, endTs: nil, restSec: nil,

                                  note: ord == 0 || w.sets[ord - 1].exercise != set.exercise ? set.note : nil,
                                  setKind: set.setType == "dropset" ? .drop : set.setType == "failure" ? .failure : nil)
            }
            _ = try await store.upsertLiftSessions([LiftSessionRow(
                id: sessionId, deviceId: deviceId, startTs: start, endTs: end, sport: LiftingImporter.sport,
                programId: nil, programName: w.title, sessionRpe: nil,
                note: String(localized: "From a \(source) export"))])
            _ = try await store.replaceLiftSessionSets(sessionId: sessionId, rows: rows)
        }
    }

    func addOpenGymRoutines(_ ids: Set<String>, repo: Repository) async -> Int {
        guard let read = openGymPlan, let store = await repo.storeHandle() else { return 0 }
        let now = Int(Date().timeIntervalSince1970)
        let vocabulary = (try? await store.liftExercises(deviceId: repo.deviceId)) ?? []
        var count = 0
        for r in read.routines where ids.contains(r.sourceId) {
            let programId = "opengym-routine-\(r.sourceId)"
            do {
                let items = try r.lines.enumerated().map { ord, line -> LiftProgramItemRow in
                    let work = line.plan.sets.first { $0.phase == .work }
                    return LiftProgramItemRow(
                        id: "\(programId)-\(ord)", deviceId: repo.deviceId, programId: programId, ord: ord,
                        exercise: line.title, targetSets: line.plan.sets.count,
                        targetRepsLow: work?.repsMin, targetRepsHigh: work?.repsMax, targetRpe: nil,
                        targetWeightKg: work?.targetWeightKg, restSec: line.plan.restSeconds, note: line.plan.note,
                        planJSON: String(decoding: try JSONEncoder().encode(line.plan), as: UTF8.self))
                }

                let exercises = r.lines.compactMap { line -> LiftExerciseRow? in
                    guard !vocabulary.contains(where: { $0.name == line.title }) else { return nil }
                    let choice = NoopFitnessExerciseChoice.lookup(line.title)
                    return LiftExerciseRow(id: "ex-\(UUID().uuidString)", deviceId: repo.deviceId, name: line.title,
                                           primaryMuscle: choice?.primary, secondaryMuscles: choice?.secondaries ?? [],
                                           createdAt: now, lastUsedTs: nil)
                }
                if !exercises.isEmpty { _ = try await store.upsertLiftExercises(exercises) }
                try await store.saveLiftProgram(LiftProgramRow(id: programId, deviceId: repo.deviceId, name: r.title,
                                                               note: "From OpenGym", createdAt: now, updatedAt: now,
                                                               archived: false), items: items)
                count += 1
            } catch { continue }
        }
        if count > 0 {
            NoopFitnessModel.markChanged()
            await refresh(repo: repo)
        }
        return count
    }

    nonisolated static func catalogueName(exerciseDBId id: String?) -> String? {
        guard let id, !id.isEmpty else { return nil }
        return TrainingExerciseLibrary.all.first { $0.id == "exdb:\(id)" }?.title
    }

    func commitImport(repo: Repository) async -> Bool {
        guard !importCommitted, let result = importResult,
              let store = await repo.storeHandle() else { return false }
        let rows = result.sessions.map { item in
            WorkoutRow(
                startTs: Int(item.start.timeIntervalSince1970), endTs: Int(item.end.timeIntervalSince1970),
                sport: LiftingImporter.sport, source: LiftingImporter.sourceId,
                durationS: item.durationS, energyKcal: nil, avgHr: nil, maxHr: nil,
                strain: nil, distanceM: nil, zonesJSON: nil,
                notes: item.volumeLoadNote(), steps: nil
            )
        }
        do {
            try await store.upsertWorkouts(rows, deviceId: LiftingImporter.sourceId)
            try await storeImportedSets(store: store, deviceId: repo.deviceId)
            NoopFitnessModel.markChanged()
            importCommitted = true
            await repo.refresh()
            await refresh(repo: repo)
            return true
        } catch {
            importError = "The sessions could not be written to the local record. Nothing was added."
            return false
        }
    }
}

struct NoopAct10Screens: View {
    var navigation: NoopNavigation
    @ObservedObject var flow: NoopLiftFlowModel

    var body: some View {
        switch navigation.route {
        case .liftLive: NoopLiftLiveScreen(navigation: navigation, flow: flow)
        case .liftDetail: NoopLiftDetailScreen(navigation: navigation, flow: flow)
        case .liftEdit: NoopLiftEditScreen(navigation: navigation, flow: flow)
        case .liftImport: NoopLiftImportScreen(navigation: navigation, flow: flow)
        case .liftReview: NoopLiftReviewScreen(navigation: navigation, flow: flow)
        case .liftMuscles: NoopLiftMusclesScreen(navigation: navigation, flow: flow)

        default: Color.clear.onAppear { navigation.reset(to: .fitness) }
        }
    }
}
#endif
