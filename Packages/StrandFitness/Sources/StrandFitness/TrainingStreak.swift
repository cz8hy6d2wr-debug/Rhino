import Foundation

public enum TrainingStreak {

    public struct Reading: Equatable, Sendable {

        public let weeks: Int

        public let best: Int

        public let thisWeekDone: Bool

        public let daysLeft: Int

        public let thisWeekCount: Int

        public var atRisk: Bool { weeks > 0 && !thisWeekDone }
    }

    public static func reading(sessionDates: [Date], now: Date, calendar: Calendar = .current) -> Reading {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now) else {
            return Reading(weeks: 0, best: 0, thisWeekDone: false, daysLeft: 0, thisWeekCount: 0)
        }
        let past = sessionDates.filter { $0 <= now }
        let starts = Set(past.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start })
        let thisWeekCount = past.filter { thisWeek.contains($0) }.count
        let done = thisWeekCount > 0

        func previous(_ week: Date) -> Date? { calendar.date(byAdding: .weekOfYear, value: -1, to: week) }

        var weeks = 0
        var cursor: Date? = done ? thisWeek.start : previous(thisWeek.start)
        while let week = cursor, starts.contains(week) {
            weeks += 1
            cursor = previous(week)
        }

        var best = 0, run = 0
        var last: Date?
        for week in starts.sorted() {
            if let last, previous(week) == last { run += 1 } else { run = 1 }
            best = max(best, run)
            last = week
        }

        let today = calendar.startOfDay(for: now)
        let end = calendar.startOfDay(for: thisWeek.end)
        let daysLeft = max(0, calendar.dateComponents([.day], from: today, to: end).day ?? 0)
        return Reading(weeks: weeks, best: max(best, weeks), thisWeekDone: done, daysLeft: daysLeft,
                       thisWeekCount: thisWeekCount)
    }
}
