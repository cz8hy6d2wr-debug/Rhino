import Foundation

enum ActiveWorkoutClock {

    static func activeElapsed(start: Date, pausedAt: Date?, pausedDuration: TimeInterval,
                              now: Date = Date()) -> TimeInterval {
        max(0, now.timeIntervalSince(start) - pausedDuration
            - (pausedAt.map { now.timeIntervalSince($0) } ?? 0))
    }

    static func clock(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
