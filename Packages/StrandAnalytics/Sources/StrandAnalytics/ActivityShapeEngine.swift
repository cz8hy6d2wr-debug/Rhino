import Foundation

public struct ActivityShape: Equatable, Sendable {

    public let cumulativeByHour: [Double]

    public let sampleDays: Int

    public let expectedActiveByHour: [Double]

    public init(cumulativeByHour: [Double], sampleDays: Int,
                expectedActiveByHour: [Double] = []) {
        self.cumulativeByHour = cumulativeByHour
        self.sampleDays = sampleDays
        self.expectedActiveByHour = expectedActiveByHour
    }

    public func expectedFraction(elapsedSeconds: Double, dayDurationSeconds: Double) -> Double {
        guard cumulativeByHour.count == 24, dayDurationSeconds > 0 else { return 0 }
        let progress = min(1, max(0, elapsedSeconds / dayDurationSeconds))
        let position = progress * 24
        if position <= 0 { return 0 }
        if position >= 24 { return 1 }
        let index = Int(position)
        let withinHour = position - Double(index)
        let start = index == 0 ? 0 : cumulativeByHour[index - 1]
        let end = cumulativeByHour[index]
        return min(1, max(0, start + (end - start) * withinHour))
    }

    public func expectedActivity(elapsedSeconds: Double, dayDurationSeconds: Double)
        -> (toNow: Double, remaining: Double)? {
        guard expectedActiveByHour.count == 24, dayDurationSeconds > 0 else { return nil }
        let position = min(24, max(0, elapsedSeconds / dayDurationSeconds * 24))
        let wholeHours = min(24, Int(position))
        let partial = position - Double(wholeHours)
        var toNow = expectedActiveByHour.prefix(wholeHours).reduce(0, +)
        if wholeHours < 24 { toNow += expectedActiveByHour[wholeHours] * partial }
        let total = expectedActiveByHour.reduce(0, +)
        return (toNow, max(0, total - toNow))
    }
}

public enum ActivityShapeEngine {

    public static let minimumDays = 7
    public static let maximumWindowDays = 28

    public static let minimumDailyActiveKcal = 50.0

    public struct DayProfile: Equatable, Sendable {
        public let day: String

        public let activeByHour: [Double]

        public init(day: String, activeByHour: [Double]) {
            self.day = day
            self.activeByHour = activeByHour
        }
    }

    public static func fit(days: [DayProfile]) -> ActivityShape? {
        let usable = days
            .filter { $0.activeByHour.count == 24 }
            .compactMap { day -> [Double]? in
                let clean = day.activeByHour.map { $0.isFinite && $0 > 0 ? $0 : 0 }
                let total = clean.reduce(0, +)
                guard total >= minimumDailyActiveKcal else { return nil }
                return clean
            }
            .suffix(maximumWindowDays)
        guard usable.count >= minimumDays else { return nil }

        let normalizedDays = usable.map { day -> [Double] in
            let total = day.reduce(0, +)
            return day.map { $0 / total }
        }

        var shares: [Double] = []
        shares.reserveCapacity(24)
        for hour in 0..<24 {
            shares.append(median(normalizedDays.map { $0[hour] }))
        }
        var running = 0.0
        var cumulative: [Double] = []
        cumulative.reserveCapacity(24)
        for share in shares {
            running += share
            cumulative.append(running)
        }
        guard let last = cumulative.last, last > 0 else { return nil }

        var normalized = cumulative.map { min(1, max(0, $0 / last)) }
        for index in 1..<normalized.count {
            normalized[index] = max(normalized[index], normalized[index - 1])
        }
        normalized[23] = 1.0
        let expected = (0..<24).map { hour in median(usable.map { $0[hour] }) }
        return ActivityShape(cumulativeByHour: normalized, sampleDays: usable.count,
                             expectedActiveByHour: expected)
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }
}
