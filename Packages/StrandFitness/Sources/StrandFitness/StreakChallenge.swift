import Foundation

public struct StreakChallenge: Codable, Equatable, Sendable {

    public var target: Int
    public var acceptedAt: Date

    public var runStart: Date?

    public var startCount: Int

    public var base: Int?

    public var peak: Int?

    public init(target: Int, acceptedAt: Date, runStart: Date?, startCount: Int, base: Int? = nil) {
        self.target = target; self.acceptedAt = acceptedAt; self.runStart = runStart; self.startCount = startCount
        self.base = base
    }

    public init(base: Int, target: Int, reading: ActivityStreak.Reading, now: Date) {
        self.init(target: target, acceptedAt: now, runStart: reading.current > 0 ? reading.since : nil,
                  startCount: reading.current, base: base)
    }

    public var legStart: Int { min(base ?? startCount, target - 1) }

    public enum State: Equatable, Sendable {
        case active(done: Int)
        case complete

        case broken
    }

    public static let ladder = [7, 14, 20, 30, 50, 75, 100, 150, 200, 250, 300, 365, 500, 730, 1000]

    public static let comeback = 3

    static func rungs(after n: Int, count: Int) -> [Int] {
        var out = Array(ladder.filter { $0 > n }.prefix(count))
        var year = ((max(n, ladder.last ?? 0) / 365) + 1) * 365
        while out.count < count { if year > (out.last ?? n) { out.append(year) }; year += 365 }
        return out
    }

    public static func leg(for current: Int, afterBreak: Bool) -> (base: Int, target: Int) {
        if afterBreak, current < comeback { return (0, comeback) }
        let target = rungs(after: current, count: 1)[0]
        return (ladder.last { $0 <= current && $0 < target } ?? 0, target)
    }

    public static func options(after reached: Int) -> [Int] { rungs(after: reached, count: 2) }

    public func state(_ r: ActivityStreak.Reading, calendar cal: Calendar = .current) -> State {
        if let runStart {
            guard r.current > 0, r.since == runStart else { return .broken }
        } else if r.current > 0, let since = r.since, since < cal.startOfDay(for: acceptedAt) {

            return .active(done: 0)
        }
        return r.current >= target ? .complete : .active(done: r.current)
    }

    public static func reachDate(_ target: Int, reading r: ActivityStreak.Reading, today: Date,
                                 pausedThrough: Date? = nil, calendar cal: Calendar = .current) -> Date {
        let need = max(0, target - r.current)
        if let end = pausedThrough, cal.startOfDay(for: end) >= cal.startOfDay(for: today) {
            return cal.date(byAdding: .day, value: need, to: cal.startOfDay(for: end)) ?? today
        }
        let todayKept = r.todayCover == .trained || r.todayCover == .earnedRest
        let offset = todayKept ? need : max(0, need - 1)
        return cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: today)) ?? today
    }
}
