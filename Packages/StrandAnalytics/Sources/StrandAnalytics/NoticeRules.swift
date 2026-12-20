import Foundation

public enum NoticeRules {

    public struct Wake: Equatable, Sendable {
        public let weekday: Int
        public let minute: Int
        public init(weekday: Int, minute: Int) { self.weekday = weekday; self.minute = minute }
    }

    public struct Night: Equatable, Sendable {
        public let asleepMinutes: Double
        public let charge: Double?
        public init(asleepMinutes: Double, charge: Double?) { self.asleepMinutes = asleepMinutes; self.charge = charge }
    }

    public static let nightsNeeded = 14

    public static let leadMinutes = 30

    public static let fallAsleepMinutes = 15

    public static let recoveredCharge = 67.0

    public static func sleepNeed(_ nights: [Night]) -> Int {
        let good = nights.filter { ($0.charge ?? 0) >= recoveredCharge && $0.asleepMinutes >= 180 }
            .map(\.asleepMinutes).sorted()
        guard good.count >= 5 else { return 8 * 60 }
        let median = good[good.count / 2]
        return Int(min(max(median, 7 * 60), 9.5 * 60).rounded())
    }

    public static func usualWake(_ wakes: [Wake]) -> [Int: Int] {
        guard wakes.count >= nightsNeeded else { return [:] }
        let all = median(wakes.map(\.minute))
        var out: [Int: Int] = [:]
        for day in 1...7 {
            let own = wakes.filter { $0.weekday == day }.map(\.minute)
            out[day] = own.count >= 2 ? median(own) : all
        }
        return out
    }

    public static func isAwake(minutesSinceNightEnded: Double?, stepsToday: Int?,
                               minuteOfDay: Int, usualWakeMinute: Int?) -> Bool {
        let votes = [minutesSinceNightEnded.map { $0 >= 45 },
                     stepsToday.map { $0 >= 100 },
                     usualWakeMinute.map { minuteOfDay >= $0 }].compactMap { $0 }
        guard !votes.isEmpty else { return false }
        return Double(votes.filter { $0 }.count) / Double(votes.count) >= 0.6
    }

    public static func bedtime(wakeMinute: Int, need: Int) -> (bedtime: Int, nudge: Int) {
        let bed = wakeMinute + 24 * 60 - need - fallAsleepMinutes
        return (bed, bed - leadMinutes)
    }

    public static func previousBest(_ value: Double, prior: [Double], higherIsBetter: Bool,
                                    margin: Double) -> Double? {
        guard prior.count >= 30 else { return nil }
        if higherIsBetter {
            guard let best = prior.max(), value >= best + margin else { return nil }
            return best
        }
        guard let best = prior.min(), value <= best - margin else { return nil }
        return best
    }

    public struct Week: Equatable, Sendable {
        public let asleepMinutes: Double?
        public let charge: Double?
        public let sessions: Int
        public init(asleepMinutes: Double?, charge: Double?, sessions: Int) {
            self.asleepMinutes = asleepMinutes; self.charge = charge; self.sessions = sessions
        }
    }

    public static func week(asleep: [Double?], charge: [Double?], sessions: Int) -> Week {
        func mean(_ xs: [Double?]) -> Double? {
            let v = xs.compactMap { $0 }
            return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
        }
        return Week(asleepMinutes: mean(asleep), charge: mean(charge), sessions: sessions)
    }

    private static func median(_ xs: [Int]) -> Int {
        let s = xs.sorted()
        return s.isEmpty ? 0 : s[s.count / 2]
    }
}
