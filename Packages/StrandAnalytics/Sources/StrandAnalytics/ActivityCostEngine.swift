import Foundation

public struct ActivityCost: Equatable, Sendable {

    public let sport: String

    public let delta: Double

    public let meanNextMorning: Double

    public let baselineMean: Double

    public let daysToBaseline: Int?

    public let n: Int

    public let confidence: ScoreConfidence

    public init(sport: String, delta: Double, meanNextMorning: Double, baselineMean: Double,
                daysToBaseline: Int?, n: Int, confidence: ScoreConfidence) {
        self.sport = sport
        self.delta = delta
        self.meanNextMorning = meanNextMorning
        self.baselineMean = baselineMean
        self.daysToBaseline = daysToBaseline
        self.n = n
        self.confidence = confidence
    }

    public func sentence() -> String {
        let mag = abs(delta)
        let points = ActivityCostEngine.roundToInt(mag)
        if mag < ActivityCostEngine.barelyMovesPoints {
            return "Sessions like this barely move your next-day Charge (n=\(n))."
        }
        let direction = delta >= 0 ? "cost you" : "lift"
        let head = "Sessions like this usually \(direction) about \(points) Charge "
            + "point\(points == 1 ? "" : "s") the next morning"
        if let days = daysToBaseline {
            return head + " and take about \(days) day\(days == 1 ? "" : "s") to bounce back (n=\(n))."
        }
        return head + " (n=\(n))."
    }
}

public enum ActivityCostEngine {

    public static let minSessions: Int = 4

    public static let solidSessions: Int = 8

    public static let maxLookahead: Int = 7

    public static let tolerance: Double = 3.0

    public static let barelyMovesPoints: Double = 1.0

    public static func evaluate(activityDaysBySport: [String: Set<String>],
                                recoveryByDay: [String: Double]) -> [ActivityCost] {
        guard !activityDaysBySport.isEmpty, !recoveryByDay.isEmpty else { return [] }

        var activeUnion: Set<String> = []
        for (_, days) in activityDaysBySport { activeUnion.formUnion(days) }
        var affected = activeUnion
        for day in activeUnion {
            for k in 1...maxLookahead {
                if let d = CorrelationEngine.shiftDay(day, by: k) { affected.insert(d) }
            }
        }
        var restValues: [Double] = []
        for (day, value) in recoveryByDay where !affected.contains(day) {
            restValues.append(value)
        }

        guard !restValues.isEmpty else { return [] }
        let baselineMean = mean(restValues)

        var results: [ActivityCost] = []

        for sport in activityDaysBySport.keys.sorted() {
            let taggedDays = activityDaysBySport[sport]!

            var nextMornings: [Double] = []
            for day in taggedDays {
                guard let d1 = CorrelationEngine.shiftDay(day, by: 1),
                      let v = recoveryByDay[d1] else { continue }
                nextMornings.append(v)
            }
            let n = nextMornings.count

            if n < minSessions { continue }

            let meanNextMorning = mean(nextMornings)
            let delta = baselineMean - meanNextMorning
            let daysToBaseline = forwardDaysToBaseline(taggedDays: taggedDays,
                                                       recoveryByDay: recoveryByDay,
                                                       baselineMean: baselineMean)
            let confidence: ScoreConfidence = n >= solidSessions ? .solid : .building

            results.append(ActivityCost(sport: sport, delta: delta,
                                        meanNextMorning: meanNextMorning,
                                        baselineMean: baselineMean,
                                        daysToBaseline: daysToBaseline,
                                        n: n, confidence: confidence))
        }

        return rank(results)
    }

    static func forwardDaysToBaseline(taggedDays: Set<String>,
                                      recoveryByDay: [String: Double],
                                      baselineMean: Double) -> Int? {
        let target = baselineMean - tolerance
        for k in 1...maxLookahead {
            var vals: [Double] = []
            for day in taggedDays {
                guard let dk = CorrelationEngine.shiftDay(day, by: k),
                      let v = recoveryByDay[dk] else { continue }
                vals.append(v)
            }
            guard !vals.isEmpty else { continue }
            if mean(vals) >= target { return k }
        }
        return nil
    }

    static func rank(_ items: [ActivityCost]) -> [ActivityCost] {
        items.sorted { a, b in
            let da = abs(a.delta), db = abs(b.delta)
            if da != db { return da > db }
            let ra = confidenceRank(a.confidence), rb = confidenceRank(b.confidence)
            if ra != rb { return ra > rb }
            return a.sport < b.sport
        }
    }

    static func confidenceRank(_ c: ScoreConfidence) -> Int {
        switch c {
        case .solid: return 2
        case .building: return 1
        case .calibrating: return 0
        }
    }

    static func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    static func roundToInt(_ x: Double) -> Int {
        Int(x.rounded())
    }
}
