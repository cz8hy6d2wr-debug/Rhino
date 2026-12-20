import Foundation

public enum PowerAnalysis {
    public struct Reading: Sendable, Equatable {

        public var ts: Int
        public var watts: Double
        public init(ts: Int, watts: Double) {
            self.ts = ts
            self.watts = watts
        }
    }

    public struct Summary: Sendable, Equatable {
        public let average: Double

        public let weightedAverage: Double?
        public let max: Double

        public let seconds: Int
    }

    public struct CriticalPower: Sendable, Equatable {
        public let watts: Double

        public let wPrime: Double

        public let efforts: [Effort]

        public let isEstimate: Bool
    }

    public struct Effort: Sendable, Equatable {
        public let seconds: Int
        public let watts: Double
        public init(seconds: Int, watts: Double) {
            self.seconds = seconds
            self.watts = watts
        }
    }

    public struct Band: Sendable, Equatable {

        public let low: Int
        public let seconds: Int
    }

    public static let holdSeconds = 5

    static let rollingSeconds = 30

    public static let criticalDurations = [180, 300, 480, 720, 1200]

    static func stretches(_ readings: [Reading]) -> [[Double]] {
        let rs = readings.filter { $0.watts.isFinite }.sorted { $0.ts < $1.ts }
        var out: [[Double]] = []
        var current: [Double] = []
        for i in rs.indices {
            let span = (i + 1 < rs.count ? rs[i + 1].ts : rs[i].ts + 1) - rs[i].ts
            if span <= 0 { continue }
            let w = max(0, rs[i].watts)
            if span <= holdSeconds {
                current += Array(repeating: w, count: span)
            } else {
                current.append(w)
                out.append(current)
                current = []
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    public static func summary(_ readings: [Reading]) -> Summary? {
        let parts = stretches(readings)
        let all = parts.flatMap { $0 }
        guard !all.isEmpty, let peak = all.max() else { return nil }
        return Summary(average: all.reduce(0, +) / Double(all.count),
                       weightedAverage: weightedAverage(parts), max: peak, seconds: all.count)
    }

    static func weightedAverage(_ parts: [[Double]]) -> Double? {
        var sum = 0.0
        var n = 0
        for part in parts where part.count >= rollingSeconds {
            var window = part.prefix(rollingSeconds).reduce(0, +)
            for i in rollingSeconds...part.count {
                if i > rollingSeconds { window += part[i - 1] - part[i - 1 - rollingSeconds] }
                sum += pow(window / Double(rollingSeconds), 4)
                n += 1
            }
        }
        return n == 0 ? nil : pow(sum / Double(n), 0.25)
    }

    public static func meanMax(_ readings: [Reading], seconds: Int) -> Double? {
        meanMax(stretches(readings), seconds: seconds)
    }

    static func meanMax(_ parts: [[Double]], seconds: Int) -> Double? {
        guard seconds > 0 else { return nil }
        var best: Double?
        for part in parts where part.count >= seconds {
            var window = part.prefix(seconds).reduce(0, +)
            var top = window
            for i in seconds..<part.count {
                window += part[i] - part[i - seconds]
                top = max(top, window)
            }
            best = max(best ?? 0, top / Double(seconds))
        }
        return best
    }

    public static func bestEfforts(_ readings: [Reading]) -> [Effort] {
        let parts = stretches(readings)
        return criticalDurations.compactMap { d in meanMax(parts, seconds: d).map { Effort(seconds: d, watts: $0) } }
    }

    public static func criticalPower(_ efforts: [Effort]) -> CriticalPower? {
        guard efforts.count >= 2 else { return nil }
        let t = efforts.map { Double($0.seconds) }
        let work = efforts.map { $0.watts * Double($0.seconds) }
        let n = Double(efforts.count)
        let mt = t.reduce(0, +) / n, mw = work.reduce(0, +) / n
        let sxx = zip(t, t).map { ($0 - mt) * ($1 - mt) }.reduce(0, +)
        let sxy = zip(t, work).map { ($0 - mt) * ($1 - mw) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        let cp = sxy / sxx
        let wPrime = mw - cp * mt
        guard cp > 0, wPrime > 0, cp.isFinite, wPrime.isFinite else { return nil }
        let estimate = efforts.count < 3 || (efforts.map(\.seconds).max() ?? 0) < 600
        return CriticalPower(watts: cp, wPrime: wPrime, efforts: efforts, isEstimate: estimate)
    }

    public static func distribution(_ readings: [Reading], width: Int = 25) -> [Band] {
        guard width > 0 else { return [] }
        let all = stretches(readings).flatMap { $0 }
        guard !all.isEmpty else { return [] }
        var counts: [Int: Int] = [:]
        for w in all { counts[Int(w) / width * width, default: 0] += 1 }
        let lo = counts.keys.min()!, hi = counts.keys.max()!
        return stride(from: lo, through: hi, by: width).map { Band(low: $0, seconds: counts[$0] ?? 0) }
    }
}
