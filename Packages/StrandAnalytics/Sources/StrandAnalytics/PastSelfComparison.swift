import Foundation

public enum PastSelfComparison {

    public struct Metric: Equatable, Sendable, Identifiable {
        public let id: String

        public let higherIsBetter: Bool?

        public let steadyWithin: Double

        public let fullScale: Double

        public let minDays: Int

        public let leastReading: Double

        public init(id: String, higherIsBetter: Bool?, steadyWithin: Double, fullScale: Double, minDays: Int = 7,
                    leastReading: Double = 0) {
            self.id = id
            self.higherIsBetter = higherIsBetter
            self.steadyWithin = steadyWithin
            self.fullScale = fullScale
            self.minDays = minDays
            self.leastReading = leastReading
        }
    }

    public struct Sample: Equatable, Sendable {
        public let day: String
        public let value: Double
        public let device: String

        public init(day: String, value: Double, device: String) {
            self.day = day
            self.value = value
            self.device = device
        }
    }

    public enum Call: Equatable, Sendable {
        case better, worse, steady

        case changed

        case differentDevices
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let metric: Metric
        public let then: Double
        public let now: Double
        public let thenDevice: String
        public let nowDevice: String
        public let call: Call
        public var id: String { metric.id }
        public var change: Double { now - then }

        public var travel: Double { max(-1, min(1, change / metric.fullScale)) }
    }

    public enum Headline: Equatable, Sendable {
        case better, worse, mixed, same, roughGuide, nothingYet
    }

    public struct Result: Equatable, Sendable {
        public let rows: [Row]
        public let headline: Headline
    }

    public static let windowDays = 28

    public static func compare(_ series: [(metric: Metric, samples: [Sample])],
                               anchorDay: String,
                               monthsBack: Int) -> Result {
        guard let nowRange = range(endingOn: anchorDay, monthsBack: 0),
              let thenRange = range(endingOn: anchorDay, monthsBack: monthsBack) else {
            return Result(rows: [], headline: .nothingYet)
        }
        var rows: [Row] = []
        for (metric, all) in series {
            let samples = all.filter { $0.value >= metric.leastReading }
            let now = samples.filter { nowRange.contains($0.day) && $0.value.isFinite }
            let then = samples.filter { thenRange.contains($0.day) && $0.value.isFinite }

            let usable = { (rows: [Sample], device: String) in
                Set(rows.filter { $0.device == device }.map(\.day)).count >= metric.minDays
            }
            let shared = Set(now.map(\.device)).intersection(then.map(\.device))
                .filter { usable(now, $0) && usable(then, $0) }
                .max { a, b in
                    (now.filter { $0.device == a }.count + then.filter { $0.device == a }.count, b)
                        < (now.filter { $0.device == b }.count + then.filter { $0.device == b }.count, a)
                }
            let nowDevice = shared ?? mainDevice(now)
            let thenDevice = shared ?? mainDevice(then)
            guard let nowDevice, let thenDevice,
                  let nowMean = mean(now.filter { $0.device == nowDevice }, minDays: metric.minDays),
                  let thenMean = mean(then.filter { $0.device == thenDevice }, minDays: metric.minDays) else { continue }
            let call = call(metric: metric, then: thenMean, now: nowMean, sameDevice: nowDevice == thenDevice)
            rows.append(Row(metric: metric, then: thenMean, now: nowMean,
                            thenDevice: thenDevice, nowDevice: nowDevice, call: call))
        }
        return Result(rows: rows, headline: headline(rows))
    }

    public static func hasHistory(_ series: [(metric: Metric, samples: [Sample])],
                                  anchorDay: String, monthsBack: Int) -> Bool {
        !compare(series, anchorDay: anchorDay, monthsBack: monthsBack).rows.isEmpty
    }

    private static func call(metric: Metric, then: Double, now: Double, sameDevice: Bool) -> Call {
        guard sameDevice else { return .differentDevices }
        let change = now - then
        guard abs(change) >= metric.steadyWithin else { return .steady }
        guard let higherIsBetter = metric.higherIsBetter else { return .changed }
        return (change > 0) == higherIsBetter ? .better : .worse
    }

    private static func headline(_ rows: [Row]) -> Headline {
        guard !rows.isEmpty else { return .nothingYet }
        let better = rows.filter { $0.call == .better }.count
        let worse = rows.filter { $0.call == .worse }.count
        if better == 0 && worse == 0 {
            return rows.allSatisfy { $0.call == .differentDevices } ? .roughGuide : .same
        }
        if better > worse { return .better }
        if worse > better { return .worse }
        return .mixed
    }

    private static func mean(_ samples: [Sample], minDays: Int) -> Double? {
        guard !samples.isEmpty, Set(samples.map(\.day)).count >= minDays else { return nil }
        return samples.reduce(0) { $0 + $1.value } / Double(samples.count)
    }

    private static func mainDevice(_ samples: [Sample]) -> String? {
        var counts: [String: Int] = [:]
        for sample in samples { counts[sample.device, default: 0] += 1 }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    private static func range(endingOn day: String, monthsBack: Int) -> ClosedRange<String>? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let format = DateFormatter()
        format.calendar = calendar
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = calendar.timeZone
        format.dateFormat = "yyyy-MM-dd"
        guard let anchor = format.date(from: day),
              let end = calendar.date(byAdding: .month, value: -monthsBack, to: anchor),
              let start = calendar.date(byAdding: .day, value: -(windowDays - 1), to: end) else { return nil }
        return format.string(from: start)...format.string(from: end)
    }
}
