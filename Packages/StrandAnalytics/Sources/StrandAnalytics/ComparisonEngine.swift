import Foundation

public struct SeriesStat: Equatable, Sendable {

    public let mean: Double

    public let median: Double

    public let min: Double

    public let max: Double

    public let stdev: Double

    public let n: Int

    public let slopePerDay: Double

    public init(mean: Double, median: Double, min: Double, max: Double,
                stdev: Double, n: Int, slopePerDay: Double) {
        self.mean = mean
        self.median = median
        self.min = min
        self.max = max
        self.stdev = stdev
        self.n = n
        self.slopePerDay = slopePerDay
    }

    public static let empty = SeriesStat(mean: 0, median: 0, min: 0, max: 0,
                                         stdev: 0, n: 0, slopePerDay: 0)
}

public struct PeriodComparison: Equatable, Sendable {

    public let current: SeriesStat

    public let previous: SeriesStat

    public let delta: Double

    public let pctChange: Double?

    public let direction: Int

    public init(current: SeriesStat, previous: SeriesStat, delta: Double,
                pctChange: Double?, direction: Int) {
        self.current = current
        self.previous = previous
        self.delta = delta
        self.pctChange = pctChange
        self.direction = direction
    }
}

public enum ComparisonEngine {

    public static func stat(_ values: [Double]) -> SeriesStat {
        let n = values.count
        guard n > 0 else { return .empty }

        let mean = values.reduce(0, +) / Double(n)
        let med = median(values)
        let mn = values.min()!
        let mx = values.max()!

        let sd: Double
        if n >= 2 {
            var ss = 0.0
            for v in values { let d = v - mean; ss += d * d }
            sd = (ss / Double(n - 1)).squareRoot()
        } else {
            sd = 0.0
        }

        let slope = leastSquaresSlope(values)

        return SeriesStat(mean: mean, median: med, min: mn, max: mx,
                          stdev: sd, n: n, slopePerDay: slope)
    }

    public static func compare(current: [Double], previous: [Double]) -> PeriodComparison {
        let cur = stat(current)
        let prev = stat(previous)

        let delta = cur.mean - prev.mean

        let pct: Double?
        if prev.n > 0 && prev.mean != 0 {
            pct = (cur.mean - prev.mean) / abs(prev.mean) * 100.0
        } else {
            pct = nil
        }

        let direction: Int
        if cur.n == 0 || prev.n == 0 {
            direction = 0
        } else if delta > 0 {
            direction = 1
        } else if delta < 0 {
            direction = -1
        } else {
            direction = 0
        }

        return PeriodComparison(current: cur, previous: prev, delta: delta,
                                pctChange: pct, direction: direction)
    }

    public static func monthOverMonth(byDay: [(day: String, value: Double)],
                                      referenceDay: String) -> PeriodComparison {
        guard let (curYear, curMonth) = yearMonth(of: referenceDay) else {
            return compare(current: [], previous: [])
        }
        let (prevYear, prevMonth) = previousMonth(year: curYear, month: curMonth)
        let curPrefix = monthPrefix(year: curYear, month: curMonth)
        let prevPrefix = monthPrefix(year: prevYear, month: prevMonth)

        let sorted = byDay.sorted { $0.day < $1.day }
        var curVals: [Double] = []
        var prevVals: [Double] = []
        for row in sorted {
            if row.day.hasPrefix(curPrefix + "-") {
                curVals.append(row.value)
            } else if row.day.hasPrefix(prevPrefix + "-") {
                prevVals.append(row.value)
            }
        }
        return compare(current: curVals, previous: prevVals)
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        let n = s.count
        if n % 2 == 1 { return s[n / 2] }
        return (s[n / 2 - 1] + s[n / 2]) / 2.0
    }

    static func leastSquaresSlope(_ values: [Double]) -> Double {
        let n = values.count
        guard n >= 2 else { return 0 }
        let nD = Double(n)

        let meanX = Double(n - 1) / 2.0
        let meanY = values.reduce(0, +) / nD
        var sxy = 0.0
        var sxx = 0.0
        for i in 0..<n {
            let dx = Double(i) - meanX
            sxy += dx * (values[i] - meanY)
            sxx += dx * dx
        }
        guard sxx > 0 else { return 0 }
        return sxy / sxx
    }

    static func yearMonth(of day: String) -> (year: Int, month: Int)? {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              (1...12).contains(m) else { return nil }
        return (y, m)
    }

    static func previousMonth(year: Int, month: Int) -> (year: Int, month: Int) {
        if month == 1 { return (year - 1, 12) }
        return (year, month - 1)
    }

    static func monthPrefix(year: Int, month: Int) -> String {
        let mm = month < 10 ? "0\(month)" : "\(month)"

        return "\(year)-\(mm)"
    }
}
