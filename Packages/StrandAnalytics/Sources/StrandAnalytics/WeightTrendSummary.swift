import Foundation

public struct WeightTrendSummary: Equatable, Sendable {

    public let latestKg: Double

    public let latestAt: Date

    public let trendKg: Double

    public let isTrendReliable: Bool

    public let change7dKg: Double?

    public let change30dKg: Double?

    public let ratePerWeekKg: Double?

    public let readingCount: Int

    public init(latestKg: Double, latestAt: Date, trendKg: Double, isTrendReliable: Bool,
                change7dKg: Double?, change30dKg: Double?, ratePerWeekKg: Double?, readingCount: Int) {
        self.latestKg = latestKg
        self.latestAt = latestAt
        self.trendKg = trendKg
        self.isTrendReliable = isTrendReliable
        self.change7dKg = change7dKg
        self.change30dKg = change30dKg
        self.ratePerWeekKg = ratePerWeekKg
        self.readingCount = readingCount
    }
}
extension WeightTrendSummary {

    public static func smoothedSeries(_ samples: [(date: Date, value: Double)]) -> [(date: Date, value: Double)] {
        let usable = samples
            .filter { GoalMeasure.isPlausible($0.value, cfg: GoalMeasure.weightTrend) }
            .sorted { $0.date < $1.date }
        let centres = GoalMeasure.smoothedSeries(usable.map(\.value), cfg: GoalMeasure.weightTrend)
        return zip(usable.map(\.date), centres).map { (date: $0, value: $1) }
    }

    public static func summarize(_ samples: [(date: Date, value: Double)],
                                 now: Date = Date()) -> WeightTrendSummary? {
        let usable = samples
            .filter { GoalMeasure.isPlausible($0.value, cfg: GoalMeasure.weightTrend) }
            .sorted { $0.date < $1.date }
        guard let newest = usable.last else { return nil }

        let centres = GoalMeasure.smoothedSeries(usable.map(\.value), cfg: GoalMeasure.weightTrend)
        guard let trend = centres.last else { return nil }
        let dated = zip(usable.map(\.date), centres).map { (date: $0, centre: $1) }

        func centre(daysAgo days: Int) -> Double? {
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
            return dated.last(where: { $0.date <= cutoff })?.centre
        }

        let rate = GoalMilestones.observedRatePerDay(
            series: dated.map { GoalMilestones.Sample(date: $0.date, value: $0.centre) },
            now: now)

        return WeightTrendSummary(
            latestKg: newest.value,
            latestAt: newest.date,
            trendKg: trend,
            isTrendReliable: centres.count >= GoalMeasure.trendReliableAfter,
            change7dKg: centre(daysAgo: 7).map { trend - $0 },
            change30dKg: centre(daysAgo: 30).map { trend - $0 },
            ratePerWeekKg: rate.map { $0 * 7.0 },
            readingCount: usable.count
        )
    }
}
