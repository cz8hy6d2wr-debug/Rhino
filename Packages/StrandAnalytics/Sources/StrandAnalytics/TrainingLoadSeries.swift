import Foundation

public enum TrainingLoadSeries {

    public struct Workout: Equatable, Sendable {
        public let day: String
        public let minutes: Double
        public let sport: String

        public let zonePercents: [Double]?

        public init(day: String, minutes: Double, sport: String, zonePercents: [Double]?) {
            self.day = day
            self.minutes = minutes
            self.sport = sport
            self.zonePercents = zonePercents
        }
    }

    public struct DayTotals: Equatable, Sendable {
        public let day: String

        public let zoneMinutes: [Double]
        public let strengthMinutes: Double

        public var zones13: Double { zoneMinutes.prefix(3).reduce(0, +) }
        public var zones45: Double { zoneMinutes.suffix(2).reduce(0, +) }
        public var zonesAll: Double { zoneMinutes.reduce(0, +) }

        public init(day: String, zoneMinutes: [Double], strengthMinutes: Double) {
            self.day = day
            self.zoneMinutes = zoneMinutes
            self.strengthMinutes = strengthMinutes
        }
    }

    public static func isStrength(sport: String) -> Bool {
        let name = sport.lowercased()
        return name.contains("strength") || name.contains("weight")
    }

    public static func dayTotals(workouts: [Workout]) -> [DayTotals] {
        var zoneByDay: [String: [Double]] = [:]
        var strengthByDay: [String: Double] = [:]

        for workout in workouts where workout.minutes > 0 {
            if let percents = workout.zonePercents, percents.count >= 5 {
                var minutes = zoneByDay[workout.day] ?? [0, 0, 0, 0, 0]
                for zone in 0..<5 {
                    minutes[zone] += workout.minutes * percents[zone] / 100.0
                }
                zoneByDay[workout.day] = minutes
            }
            if isStrength(sport: workout.sport) {
                strengthByDay[workout.day, default: 0] += workout.minutes
            }
        }

        let days = Set(zoneByDay.keys).union(strengthByDay.keys)
        return days.sorted().map { day in
            DayTotals(day: day,
                      zoneMinutes: zoneByDay[day] ?? [0, 0, 0, 0, 0],
                      strengthMinutes: strengthByDay[day] ?? 0)
        }
    }

    public static func seriesPoints(for totals: DayTotals) -> [(key: String, value: Double)] {
        var points: [(key: String, value: Double)] = []
        for (index, minutes) in totals.zoneMinutes.enumerated() {
            points.append((key: "hr_zone\(index + 1)_min", value: minutes))
        }
        points.append((key: "hr_zones13_min", value: totals.zones13))
        points.append((key: "hr_zones45_min", value: totals.zones45))
        points.append((key: "hr_zones_all_min", value: totals.zonesAll))
        if totals.strengthMinutes > 0 {
            points.append((key: "strength_min", value: totals.strengthMinutes))
        }
        return points
    }
}
