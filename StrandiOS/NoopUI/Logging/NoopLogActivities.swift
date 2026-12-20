import SwiftUI
import StrandImport
import WhoopStore

enum NoopLogActivity {
    private static let sportPrefix = "sport:"
    private static let routinePrefix = "routine:"

    private static let aliases: [String: [String]] = [
        "Running": ["run", "ran", "jog", "jogging"], "Walking": ["walk", "walked"],
        "Cycling": ["bike", "biking", "ride", "cycle"], "Hiking": ["hike", "hiked"],
        "Pool swim": ["swim", "swimming", "swam"], "Dancing": ["dance", "danced"],
        "Weightlifting": ["weights", "lifting", "lift", "gym"], "Climbing": ["climb"],
        "Soccer": ["football"], "Rowing": ["row"], "Martial arts": ["karate", "taekwondo", "mma"],
    ]

    private static let notSessions: Set<String> = ["Stretching", "Meditation"]

    static let sports: [LogItem] = NoopSportGroups.all.flatMap(\.sports).filter { !notSessions.contains($0) }.map { name in
        LogItem(id: sportPrefix + name, name: name, symbol: NoopFitnessCardioLive.symbol(for: name), group: .custom,
                when: .day, kind: .yesNo, aliases: aliases[name] ?? [], questions: [])
    }

    static func item(routine: NoopFitnessSnapshot.Routine) -> LogItem {
        LogItem(id: routinePrefix + "\(routine.id)", name: routine.name, symbol: NoopFitnessCardioLive.symbol(for: NoopSportIcon.strength),
                group: .custom, when: .day, kind: .yesNo, aliases: [], questions: [])
    }

    static func isActivity(_ item: LogItem) -> Bool { isSport(item) || isRoutine(item) }
    static func isSport(_ item: LogItem) -> Bool { item.id.hasPrefix(sportPrefix) }
    static func isRoutine(_ item: LogItem) -> Bool { item.id.hasPrefix(routinePrefix) }

    static func sport(of item: LogItem) -> String { isRoutine(item) ? LiftingImporter.sport : item.name }

    static func routines(repo: Repository) async -> [NoopFitnessSnapshot.Routine] {
        guard let store = await repo.storeHandle() else { return [] }
        let programs = ((try? await store.liftPrograms(deviceId: repo.deviceId)) ?? []).sorted { $0.updatedAt > $1.updatedAt }
        var out: [NoopFitnessSnapshot.Routine] = []
        for p in programs {
            let items = (try? await store.liftProgramItems(programId: p.id)) ?? []
            out.append(.init(id: p.id, name: p.name, exercises: Set(items.map(\.exercise)).count,
                             sets: items.reduce(0) { $0 + ($1.targetSets ?? 1) }))
        }
        return out
    }

    @MainActor static func save(_ row: WorkoutRow, repo: Repository, app: AppModel) async {
        await repo.saveManualWorkout(row, replacing: nil)
        NoopFitnessModel.markChanged()
        await app.intelligence.analyzeRecent()
        await repo.refresh()

        NoopFitnessModel.markChanged()
    }
}
