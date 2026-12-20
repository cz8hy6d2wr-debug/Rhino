import Foundation

public enum DailyRhythm {

    public static let minutesPerDay = 1440

    public static let minimumMinutesPerDay = 960

    public static let minimumDays = 5

    public static let maxBlindHours = 2

    public static let minimumMinutesPerHour = 30

    public struct Day: Equatable, Sendable {
        public let key: String
        public let minutes: [Double?]
        public init(key: String, minutes: [Double?]) {
            precondition(minutes.count == DailyRhythm.minutesPerDay)
            self.key = key
            self.minutes = minutes
        }
        public var observed: Int { minutes.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }
        public var counts: Bool { observed >= DailyRhythm.minimumMinutesPerDay }
    }

    public struct Reading: Equatable, Sendable {

        public let profile: [Double]

        public let peakMinute: Int

        public let relativeAmplitude: Double

        public let stability: Double

        public let fragmentation: Double

        public let days: Int

        public let quietStartHour: Int
    }

    public enum Outcome: Equatable, Sendable {
        case reading(Reading)

        case gathering(days: Int)

        case blindSpot(hours: Int)

        case flat
    }

    public static func read(_ days: [Day]) -> Outcome {
        let counting = days.filter(\.counts)
        guard counting.count >= minimumDays else { return .gathering(days: counting.count) }

        var hourMinutes = [Int](repeating: 0, count: 24)
        var hourSum = [Double](repeating: 0, count: 24)
        for d in counting {
            for (m, v) in d.minutes.enumerated() {
                guard let v else { continue }
                hourMinutes[m / 60] += 1
                hourSum[m / 60] += v
            }
        }
        let blind = longestCyclicRun(hourMinutes.map { $0 < minimumMinutesPerHour })
        guard blind <= maxBlindHours else { return .blindSpot(hours: blind) }

        var xtx = [[Double]](repeating: [0, 0, 0], count: 3)
        var xty = [0.0, 0.0, 0.0]
        for d in counting {
            for (m, v) in d.minutes.enumerated() {
                guard let v else { continue }
                let w = 2 * Double.pi * Double(m) / Double(minutesPerDay)
                let x = [1, cos(w), sin(w)]
                for i in 0..<3 {
                    xty[i] += x[i] * v
                    for j in 0..<3 { xtx[i][j] += x[i] * x[j] }
                }
            }
        }
        guard let beta = solve3(xtx, xty) else { return .flat }
        let mesor = beta[0]
        let amplitude = (beta[1] * beta[1] + beta[2] * beta[2]).squareRoot()
        guard mesor > 0, amplitude / mesor >= 0.10 else { return .flat }
        var phase = atan2(beta[2], beta[1])
        if phase < 0 { phase += 2 * Double.pi }
        let peak = Int((phase / (2 * Double.pi) * Double(minutesPerDay)).rounded()) % minutesPerDay

        var hourly: [Double?] = []
        for d in counting {
            for h in 0..<24 {
                let slice = d.minutes[(h * 60)..<(h * 60 + 60)].compactMap { $0 }
                hourly.append(slice.count >= minimumMinutesPerHour ? slice.reduce(0, +) / Double(slice.count) : nil)
            }
        }
        let values = hourly.compactMap { $0 }
        let mean = values.reduce(0, +) / Double(max(values.count, 1))
        let total = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
        var hourMeans = [Double](repeating: 0, count: 24)
        var hourCounts = [Int](repeating: 0, count: 24)
        for (i, v) in hourly.enumerated() { if let v { hourMeans[i % 24] += v; hourCounts[i % 24] += 1 } }
        for h in 0..<24 where hourCounts[h] > 0 { hourMeans[h] /= Double(hourCounts[h]) }
        let between = (0..<24).reduce(0.0) { $0 + Double(hourCounts[$1]) * pow(hourMeans[$1] - mean, 2) }
        let stability = total > 0 ? min(max(between / total, 0), 1) : 0
        var successive = 0.0, pairs = 0
        for i in 1..<hourly.count {
            if let a = hourly[i - 1], let b = hourly[i] { successive += (b - a) * (b - a); pairs += 1 }
        }
        let variance = total / Double(max(values.count, 1))
        let fragmentation = pairs > 0 && variance > 0 ? (successive / Double(pairs)) / variance : 0

        let profileRaw = (0..<24).map { hourMinutes[$0] > 0 ? hourSum[$0] / Double(hourMinutes[$0]) : 0 }
        let top = profileRaw.max() ?? 0
        let profile = profileRaw.map { top > 0 ? $0 / top : 0 }
        func fiveHours(from start: Int) -> Double {
            var sum = 0.0
            for k in 0..<5 { sum += profileRaw[(start + k) % 24] }
            return sum
        }
        let quiet = (0..<24).min { fiveHours(from: $0) < fiveHours(from: $1) } ?? 0

        return .reading(Reading(profile: profile, peakMinute: peak, relativeAmplitude: amplitude / mesor,
                                stability: stability, fragmentation: fragmentation, days: counting.count,
                                quietStartHour: quiet))
    }

    public static func days(minuteMeans: [(localMinute: Int, value: Double)], dayKey: (Int) -> String) -> [Day] {
        var byDay: [Int: [Double?]] = [:]
        for (minute, value) in minuteMeans {
            let day = Int(floor(Double(minute) / Double(minutesPerDay)))
            var row = byDay[day] ?? [Double?](repeating: nil, count: minutesPerDay)
            row[minute - day * minutesPerDay] = value
            byDay[day] = row
        }
        return byDay.keys.sorted().map { Day(key: dayKey($0), minutes: byDay[$0]!) }
    }

    private static func longestCyclicRun(_ flags: [Bool]) -> Int {
        guard flags.contains(false) else { return flags.count }
        var best = 0, run = 0
        for f in flags + flags { run = f ? run + 1 : 0; best = max(best, run) }
        return min(best, flags.count)
    }

    private static func solve3(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        var m = a, v = b
        for c in 0..<3 {
            guard let p = (c..<3).max(by: { abs(m[$0][c]) < abs(m[$1][c]) }), abs(m[p][c]) > 1e-12 else { return nil }
            m.swapAt(c, p); v.swapAt(c, p)
            for r in 0..<3 where r != c {
                let f = m[r][c] / m[c][c]
                for k in c..<3 { m[r][k] -= f * m[c][k] }
                v[r] -= f * v[c]
            }
        }
        return (0..<3).map { v[$0] / m[$0][$0] }
    }
}
