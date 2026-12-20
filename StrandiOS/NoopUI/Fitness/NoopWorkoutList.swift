#if os(iOS)
import Foundation
import WhoopStore

@MainActor
enum NoopWorkoutList {
    private static var cached: (seq: Int, rows: [WorkoutRow])?
    private static var inFlight: Task<[WorkoutRow], Never>?

    private static var generation = 0
    private static let observer: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: NoopFitnessModel.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { generation += 1 }
        }

    static func rows(_ repo: Repository) async -> [WorkoutRow] {
        let seq = Self.seq(repo)
        if let cached, cached.seq == seq { return cached.rows }
        if let inFlight { return await inFlight.value }
        let task = Task { await repo.workoutRows(days: 4000, reconcileHrCap: 0) }
        inFlight = task
        let rows = await task.value
        inFlight = nil
        cached = (seq, rows)
        return rows
    }

    static func seq(_ repo: Repository) -> Int {
        _ = observer
        return repo.refreshSeq &* 4_096 &+ generation
    }
}
#endif
