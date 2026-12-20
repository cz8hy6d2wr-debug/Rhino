import Foundation

public enum ReportMetric: String, CaseIterable, Sendable {
    case workouts
    case stress
    case recovery
    case sleepHours
    case hrv
    case restingHr
    case strain
    case respRate
    case skinTempDev

    public var label: String {
        switch self {
        case .workouts:    return "Workouts"
        case .stress:      return "Stress"
        case .recovery:    return "Recovery"
        case .sleepHours:  return "Sleep"
        case .hrv:         return "HRV"
        case .restingHr:   return "Resting HR"
        case .strain:      return "Strain"
        case .respRate:    return "Respiratory rate"
        case .skinTempDev: return "Skin temp"
        }
    }

    public var unit: String {
        switch self {
        case .recovery, .strain, .stress: return ""
        case .workouts:          return "/day"
        case .sleepHours:        return "h"
        case .hrv:               return "ms"
        case .restingHr:         return "bpm"
        case .respRate:          return "br/min"
        case .skinTempDev:       return "°C"
        }
    }

    public var usesOneDecimal: Bool {
        switch self {
        case .sleepHours, .respRate, .skinTempDev, .stress, .workouts: return true
        default:                                                       return false
        }
    }

    public var higherIsBetter: Bool {
        switch self {
        case .restingHr, .respRate, .stress: return false
        default:                             return true
        }
    }

    public var framesGoodBad: Bool {
        switch self {
        case .skinTempDev, .workouts: return false
        default:                      return true
        }
    }

    public var trendSlopeThreshold: Double {
        switch self {
        case .workouts:    return 0.03
        case .stress:      return 0.02
        case .recovery:    return 0.5
        case .strain:      return 0.5
        case .sleepHours:  return 0.05
        case .hrv:         return 0.4
        case .restingHr:   return 0.2
        case .respRate:    return 0.1
        case .skinTempDev: return 0.03
        }
    }
}

public struct ReportDisplayUnits: Equatable, Sendable {

    public let fahrenheit: Bool

    public let effortFactor: Double

    public init(fahrenheit: Bool, effortFactor: Double) {
        self.fahrenheit = fahrenheit
        self.effortFactor = effortFactor
    }

    public static let stored = ReportDisplayUnits(fahrenheit: false, effortFactor: 1.0)
}

public enum ReportTrend: String, Equatable, Sendable {
    case rising
    case falling
    case flat
}

public struct DayValue: Equatable, Sendable {
    public let day: String
    public let value: Double

    public init(day: String, value: Double) {
        self.day = day
        self.value = value
    }
}

public struct MetricRangeStat: Equatable, Sendable {
    public let metric: ReportMetric

    public let n: Int

    public let mean: Double

    public let min: DayValue

    public let max: DayValue

    public let firstHalfMean: Double

    public let secondHalfMean: Double

    public let trend: ReportTrend

    public let latest: DayValue

    public init(metric: ReportMetric, n: Int, mean: Double, min: DayValue, max: DayValue,
                firstHalfMean: Double, secondHalfMean: Double, trend: ReportTrend,
                latest: DayValue) {
        self.metric = metric
        self.n = n
        self.mean = mean
        self.min = min
        self.max = max
        self.firstHalfMean = firstHalfMean
        self.secondHalfMean = secondHalfMean
        self.trend = trend
        self.latest = latest
    }

    public var halfDelta: Double { secondHalfMean - firstHalfMean }
}

public struct RangeReport: Equatable, Sendable {

    public let start: String

    public let end: String

    public let totalDays: Int

    public let metrics: [MetricRangeStat]

    public let headlines: [String]

    public init(start: String, end: String, totalDays: Int,
                metrics: [MetricRangeStat], headlines: [String]) {
        self.start = start
        self.end = end
        self.totalDays = totalDays
        self.metrics = metrics
        self.headlines = headlines
    }

    public func stat(_ metric: ReportMetric) -> MetricRangeStat? {
        metrics.first { $0.metric == metric }
    }

    public var isEmpty: Bool { metrics.isEmpty }
}

public enum RangeReportEngine {

    public static func build(metrics: [ReportMetric: [String: Double]],
                             start: String, end: String,
                             units: ReportDisplayUnits = .stored) -> RangeReport {

        guard start <= end else {
            return RangeReport(start: start, end: end, totalDays: 0,
                               metrics: [], headlines: [])
        }
        let totalDays = dayCount(start: start, end: end)

        var stats: [MetricRangeStat] = []
        for metric in ReportMetric.allCases {
            let series = metrics[metric] ?? [:]

            let ordered = series
                .filter { $0.key >= start && $0.key <= end }
                .sorted { $0.key < $1.key }
            guard !ordered.isEmpty else { continue }

            let days = ordered.map { $0.key }
            let values = ordered.map { $0.value }
            let n = values.count

            let mn = mean(values)

            var minDV = DayValue(day: days[0], value: values[0])
            var maxDV = DayValue(day: days[0], value: values[0])
            for i in 1..<n {
                if values[i] < minDV.value { minDV = DayValue(day: days[i], value: values[i]) }
                if values[i] > maxDV.value { maxDV = DayValue(day: days[i], value: values[i]) }
            }

            let mid = n / 2
            let firstHalf = Array(values[0..<mid])
            let secondHalf = Array(values[mid..<n])

            let firstMean = firstHalf.isEmpty ? mn : mean(firstHalf)
            let secondMean = secondHalf.isEmpty ? mn : mean(secondHalf)

            let slope = leastSquaresSlope(values)
            let trend = trendFromSlope(slope, threshold: metric.trendSlopeThreshold)

            let latest = DayValue(day: days[n - 1], value: values[n - 1])

            stats.append(MetricRangeStat(
                metric: metric, n: n, mean: mn, min: minDV, max: maxDV,
                firstHalfMean: firstMean, secondHalfMean: secondMean,
                trend: trend, latest: latest))
        }

        let headlines = makeHeadlines(stats, units: units)
        return RangeReport(start: start, end: end, totalDays: totalDays,
                           metrics: stats, headlines: headlines)
    }

    public static func displayValue(_ v: Double, metric: ReportMetric,
                                    units: ReportDisplayUnits) -> Double {
        switch metric {
        case .skinTempDev: return units.fahrenheit ? v * 9.0 / 5.0 : v
        case .strain:      return v * units.effortFactor
        default:           return v
        }
    }

    public static func displayUnit(_ metric: ReportMetric, units: ReportDisplayUnits) -> String {
        switch metric {
        case .skinTempDev: return units.fahrenheit ? "Δ°F" : "Δ°C"
        case .strain:      return units.effortFactor == 1.0 ? "" : "/ 21"
        default:           return metric.unit
        }
    }

    static func makeHeadlines(_ stats: [MetricRangeStat],
                              units: ReportDisplayUnits = .stored) -> [String] {
        let ranked = stats.sorted { salience($0) > salience($1) }
        return ranked.map { headline($0, units: units) }
    }

    static func salience(_ s: MetricRangeStat) -> Double {
        let t = s.metric.trendSlopeThreshold
        return t > 0 ? abs(s.halfDelta) / t : abs(s.halfDelta)
    }

    static func headline(_ s: MetricRangeStat, units: ReportDisplayUnits = .stored) -> String {
        let word: String
        switch s.trend {
        case .rising:  word = "trending up"
        case .falling: word = "trending down"
        case .flat:    word = "holding steady"
        }
        let frame: String
        if s.trend == .flat || !s.metric.framesGoodBad {

            frame = ""
        } else {
            let up = s.trend == .rising
            let good = (up == s.metric.higherIsBetter)
            frame = good ? " - a good sign" : " - worth a look"
        }
        let rawUnit = displayUnit(s.metric, units: units)
        let unit = rawUnit.isEmpty ? "" : " \(rawUnit)"
        let first = displayValue(s.firstHalfMean, metric: s.metric, units: units)
        let second = displayValue(s.secondHalfMean, metric: s.metric, units: units)
        return "\(s.metric.label) is \(word) (avg \(round1(first))\(unit) → "
            + "\(round1(second))\(unit))\(frame)."
    }

    static func trendFromSlope(_ slope: Double, threshold: Double) -> ReportTrend {
        if slope > threshold { return .rising }
        if slope < -threshold { return .falling }
        return .flat
    }

    static func dayCount(start: String, end: String) -> Int {
        guard let (sy, sm, sd) = parseYMD(start),
              let (ey, em, ed) = parseYMD(end) else { return 0 }
        let diff = julianDayNumber(ey, em, ed) - julianDayNumber(sy, sm, sd)
        return diff < 0 ? 0 : diff + 1
    }

    static func parseYMD(_ s: String) -> (Int, Int, Int)? {
        let parts = s.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), d >= 1, d <= daysInMonth(y, m) else { return nil }
        return (y, m, d)
    }

    static func daysInMonth(_ y: Int, _ m: Int) -> Int {
        switch m {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11:           return 30
        case 2: return isLeap(y) ? 29 : 28
        default: return 0
        }
    }

    static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0) }

    static func julianDayNumber(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let a = (14 - m) / 12
        let yy = y + 4800 - a
        let mm = m + 12 * a - 3
        return d + (153 * mm + 2) / 5 + 365 * yy + yy / 4 - yy / 100 + yy / 400 - 32045
    }

    static func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    static func leastSquaresSlope(_ values: [Double]) -> Double {
        let n = values.count
        guard n >= 2 else { return 0 }
        let meanX = Double(n - 1) / 2.0
        let meanY = mean(values)
        var num = 0.0, den = 0.0
        for (i, v) in values.enumerated() {
            let dx = Double(i) - meanX
            num += dx * (v - meanY)
            den += dx * dx
        }
        return den == 0 ? 0 : num / den
    }

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
}
