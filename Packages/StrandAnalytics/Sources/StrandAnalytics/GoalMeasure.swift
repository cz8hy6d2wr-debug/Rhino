import Foundation

public enum GoalMeasure {

    public static let runWindowDays = 56

    public static let consistencyWindowDays = 28

    public static let sleepWindowNights = 7

    public static let scoreWindowDays = 7

    public static let scoreTrendWindowDays = 28

    public static let weightWindowDays = 90

    public struct TrendCfg: Equatable, Sendable {

        public let minVal: Double
        public let maxVal: Double

        public let halfLifeDays: Double
        public init(minVal: Double, maxVal: Double, halfLifeDays: Double) {
            self.minVal = minVal
            self.maxVal = maxVal
            self.halfLifeDays = halfLifeDays
        }
    }

    public static let weightTrend = TrendCfg(minVal: 25.0, maxVal: 400.0, halfLifeDays: 10.0)

    public static let scoreTrend = TrendCfg(minVal: 0.0, maxVal: 100.0, halfLifeDays: 7.0)

    public static func requiredCompletions(for planned: Int,
                                           successFraction: Double = 0.8) -> Int {
        guard planned > 0 else { return 0 }
        let byFraction = Int(ceil(Double(planned) * successFraction))
        return min(byFraction, max(1, planned - 1))
    }

    public struct Smoothed: Equatable, Sendable {

        public let value: Double

        public let isReliable: Bool
        public init(value: Double, isReliable: Bool) {
            self.value = value
            self.isReliable = isReliable
        }
    }

    public static let trendReliableAfter = 4

    public static func smoothedTrend(_ values: [Double], cfg: TrendCfg) -> Smoothed? {
        let centres = smoothedSeries(values, cfg: cfg)
        guard let last = centres.last else { return nil }
        return Smoothed(value: last, isReliable: centres.count >= trendReliableAfter)
    }

    public static func isPlausible(_ value: Double, cfg: TrendCfg) -> Bool {
        value >= cfg.minVal && value <= cfg.maxVal && value.isFinite
    }

    public static func smoothedSeries(_ values: [Double], cfg: TrendCfg) -> [Double] {
        let usable = values.filter { isPlausible($0, cfg: cfg) }
        guard let first = usable.first else { return [] }
        let lambda = 1.0 - pow(0.5, 1.0 / max(cfg.halfLifeDays, 0.5))
        var centre = first
        var centres = [first]
        for value in usable.dropFirst() {
            centre = lambda * value + (1.0 - lambda) * centre
            centres.append(centre)
        }
        return centres
    }

    public static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    public static func maximum(_ values: [Double]) -> Double? {
        values.max()
    }

    public static func perWeek(count: Int, overDays: Int) -> Double? {
        guard overDays > 0, count >= 0 else { return nil }
        return Double(count) / (Double(overDays) / 7.0)
    }

    public static func minutesPerWeek(durationsS: [Double], overDays: Int) -> Double? {
        guard overDays > 0 else { return nil }
        guard !durationsS.isEmpty else { return 0 }
        let minutes = durationsS.reduce(0, +) / 60.0
        return minutes / (Double(overDays) / 7.0)
    }
}
