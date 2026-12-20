import Foundation

public enum ActivityBoutDetector {

    public static let minCoverageS = 20
    public static let startReserve = 0.30
    public static let holdReserve = 0.22
    public static let recoveryReserve = 0.12
    public static let restToleranceMin = 5
    public static let dipToleranceMin = 2
    public static let maxGapMin = 3
    public static let minDurationMin = 10
    public static let minTrimp = 4.5
    public static let hardReserve = 0.35
    public static let minHardMinutes = 5
    public static let activeMotion = 0.05
    public static let minActiveFraction = 0.4

    public static let mergeGapMin = 6

    public static let walkingStepsPerMin = 60

    public static let walkPauseToleranceMin = 3

    public static let minWalkingFraction = 0.7

    public static let lightReserve = 0.45
    public static let lightMinStepsPerMin = 28.0
    public static let lightLongMin = 75
    public static let lightLongStepsPerMin = 45.0

    static let maxStepsPerSample = 20
    static let maxStepGapS = 5

    public enum Sport: String, Sendable, CaseIterable {
        case strength, activity, walk, run
    }

    public struct Bout: Equatable, Sendable {
        public let startSec: Int
        public let endSec: Int
        public let avgBpm: Int
        public let peakBpm: Int
        public let trimp: Double
        public let sport: Sport

        public let reason: String

        public var light: Bool = false

        public var stepsPerMin: Double? = nil

        public var durationMin: Int { (endSec - startSec) / 60 }
    }

    public struct Span: Equatable, Sendable {
        public let startSec: Int
        public let endSec: Int
        public init(startSec: Int, endSec: Int) {
            self.startSec = startSec
            self.endSec = endSec
        }
        func overlaps(_ s: Int, _ e: Int) -> Bool { s <= endSec && e >= startSec }
    }

    struct Minute {
        let start: Int
        var hrSum = 0.0, hrCount = 0, peak = 0
        var motionSum = 0.0, motionCount = 0
        var mean: Double { hrCount > 0 ? hrSum / Double(hrCount) : 0 }
        var motion: Double? { motionCount > 0 ? motionSum / Double(motionCount) : nil }
    }

    public static func detect(hr: [(ts: Int, bpm: Int)], minuteHr: [(ts: Int, bpm: Int)] = [],
                              restingBpm: Double, maxBpm: Double,
                              motion: [(ts: Int, intensity: Double)] = [],
                              steps: [(ts: Int, counter: Int, activityClass: Int?)] = [],
                              sleep: [Span] = [], exclude: [Span] = []) -> [Bout] {
        guard maxBpm > restingBpm + 20, hr.count + minuteHr.count > 1 else { return [] }
        let minutes = bin(hr: hr, minuteHr: minuteHr, motion: motion)
        guard !minutes.isEmpty else { return [] }
        let r: (Minute) -> Double = { ($0.mean - restingBpm) / (maxBpm - restingBpm) }

        var raw: [(Int, Int)] = []
        var i = 0
        while i < minutes.count {
            guard r(minutes[i]) >= startReserve else { i += 1; continue }
            var lastStrong = i
            var j = i
            var restRun = 0, dipRun = 0
            while j + 1 < minutes.count {
                let next = minutes[j + 1]
                if (next.start - minutes[j].start) / 60 > maxGapMin { break }
                let rv = r(next)
                if rv >= holdReserve {
                    restRun = 0; dipRun = 0
                } else if rv >= recoveryReserve {
                    restRun += 1
                    if restRun > restToleranceMin { break }
                } else {
                    dipRun += 1
                    restRun += 1
                    if dipRun > dipToleranceMin || restRun > restToleranceMin { break }
                }
                j += 1
                if rv >= startReserve { lastStrong = j }
            }
            raw.append((i, lastStrong))
            i = j + 1
        }

        var merged: [(Int, Int)] = []
        for b in raw {
            if let last = merged.last,
               (minutes[b.0].start - minutes[last.1].start) / 60 <= mergeGapMin,
               !hasGap(minutes, from: last.1, to: b.0) {
                merged[merged.count - 1].1 = b.1
            } else {
                merged.append(b)
            }
        }

        let ticks = stepTicks(steps)
        let stepsRecorded = Set(steps.map { $0.ts / 60 * 60 })
        var out: [Bout] = []
        for (a, b) in merged {
            let span = Array(minutes[a...b])
            let start = span.first!.start, end = span.last!.start + 60
            guard (end - start) / 60 >= minDurationMin else { continue }
            guard !sleep.contains(where: { $0.overlaps(start, end) }),
                  !exclude.contains(where: { $0.overlaps(start, end) }) else { continue }
            let reserves = span.map(r)
            let trimp = impulse(reserves)
            guard trimp >= minTrimp else { continue }
            let hard = reserves.filter { $0 >= hardReserve }.count
            let withMotion = span.compactMap(\.motion)
            let reason: String
            if withMotion.count >= span.count / 2 {
                let active = Double(withMotion.filter { $0 >= activeMotion }.count) / Double(withMotion.count)
                guard active >= minActiveFraction || hard >= minHardMinutes else { continue }
                reason = active >= minActiveFraction ? "movement \(Int(active * 100))%" : "hard minutes \(hard)"
            } else {
                guard hard >= minHardMinutes else { continue }
                reason = "hard minutes \(hard), no motion recorded"
            }

            let minutesLong = (end - start) / 60
            let recorded = stride(from: start, to: end, by: 60).filter { stepsRecorded.contains($0) }.count
            var light = false, perMin: Double?
            let sortedR = reserves.sorted()
            let p90 = sortedR[min(sortedR.count - 1, Int(Double(sortedR.count) * 0.9))]
            if recorded * 2 >= minutesLong {
                let total = stride(from: start, to: end, by: 60).reduce(0) { $0 + (ticks[$1] ?? 0) }
                perMin = Double(total) / Double(max(1, minutesLong))
                if p90 < lightReserve, let perMin {
                    guard perMin >= lightMinStepsPerMin else { continue }
                    guard minutesLong <= lightLongMin || perMin >= lightLongStepsPerMin else { continue }
                    light = true
                }
            } else if p90 < lightReserve {

                continue
            }
            let total = span.reduce(0) { $0 + $1.hrSum }, count = span.reduce(0) { $0 + $1.hrCount }
            var bout = Bout(startSec: start, endSec: end,
                            avgBpm: Int((total / Double(max(1, count))).rounded()),
                            peakBpm: span.map(\.peak).max() ?? 0,
                            trimp: trimp, sport: sport(span, reserves: reserves),
                            reason: reason)
            bout.light = light
            bout.stepsPerMin = perMin
            out.append(bout)
        }

        for walk in stepBouts(steps, minutes: minutes, reserve: r, sleep: sleep, exclude: exclude) {
            func covered(_ b: Bout) -> Bool {
                2 * (min(b.endSec, walk.endSec) - max(b.startSec, walk.startSec)) >= b.endSec - b.startSec
            }
            let same = out.filter { $0.startSec < walk.endSec && walk.startSec < $0.endSec }
            guard same.allSatisfy(covered) else { continue }
            out.removeAll { $0.startSec < walk.endSec && walk.startSec < $0.endSec }
            out.append(walk)
        }
        return out.sorted { $0.startSec < $1.startSec }
    }

    public static func isUnsure(_ bout: Bout, stepsLine: Double) -> Bool {
        guard bout.light, bout.sport != .walk, bout.sport != .run, let perMin = bout.stepsPerMin else { return false }
        return perMin < stepsLine
    }

    static func stepTicks(_ steps: [(ts: Int, counter: Int, activityClass: Int?)]) -> [Int: Int] {
        let sorted = steps.sorted { $0.ts < $1.ts }
        var ticks: [Int: Int] = [:]
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let rise = b.counter - a.counter
            if rise > 0, rise <= maxStepsPerSample, b.ts - a.ts <= maxStepGapS { ticks[b.ts / 60 * 60, default: 0] += rise }
        }
        return ticks
    }

    static func impulse(_ reserves: [Double]) -> Double {
        reserves.reduce(0) { acc, x in
            let rr = min(1, max(0, x))
            return acc + rr * 0.75 * exp(1.795 * rr)
        }
    }

    static func stepBouts(_ steps: [(ts: Int, counter: Int, activityClass: Int?)], minutes: [Minute],
                          reserve: (Minute) -> Double, sleep: [Span], exclude: [Span]) -> [Bout] {
        guard steps.count > 1 else { return [] }
        let sorted = steps.sorted { $0.ts < $1.ts }
        let ticks = stepTicks(sorted)
        var walkSec: [Int: Int] = [:], runSec: [Int: Int] = [:]
        for s in sorted {
            if s.activityClass == 1 { walkSec[s.ts / 60 * 60, default: 0] += 1 }
            if s.activityClass == 2 { runSec[s.ts / 60 * 60, default: 0] += 1 }
        }
        let walking = ticks.filter { $0.value >= walkingStepsPerMin }.keys.sorted()
        var out: [Bout] = []
        var i = 0
        while i < walking.count {
            var j = i
            while j + 1 < walking.count, (walking[j + 1] - walking[j]) / 60 - 1 <= walkPauseToleranceMin { j += 1 }
            let start = walking[i], end = walking[j] + 60
            let spanMin = (end - start) / 60, walkingMin = j - i + 1
            i = j + 1
            guard spanMin >= minDurationMin, Double(walkingMin) / Double(spanMin) >= minWalkingFraction,
                  !sleep.contains(where: { $0.overlaps(start, end) }),
                  !exclude.contains(where: { $0.overlaps(start, end) }) else { continue }
            let span = minutes.filter { $0.start >= start && $0.start < end }
            let count = span.reduce(0) { $0 + $1.hrCount }
            guard count > 0 else { continue }
            let inSpan = stride(from: start, to: end, by: 60)
            let total = inSpan.reduce(0) { $0 + (ticks[$1] ?? 0) }
            let running = inSpan.reduce(0) { $0 + (runSec[$1] ?? 0) } > inSpan.reduce(0) { $0 + (walkSec[$1] ?? 0) }
            var bout = Bout(startSec: start, endSec: end,
                            avgBpm: Int((span.reduce(0) { $0 + $1.hrSum } / Double(count)).rounded()),
                            peakBpm: span.map(\.peak).max() ?? 0,
                            trimp: impulse(span.map(reserve)), sport: running ? .run : .walk,
                            reason: "steps \(total / spanMin) a minute")
            bout.stepsPerMin = Double(total) / Double(spanMin)
            out.append(bout)
        }
        return out
    }

    static func bin(hr: [(ts: Int, bpm: Int)], minuteHr: [(ts: Int, bpm: Int)] = [],
                    motion: [(ts: Int, intensity: Double)]) -> [Minute] {
        var byMinute: [Int: Minute] = [:]
        for s in hr where s.bpm > 25 && s.bpm < 230 {
            let m = s.ts / 60 * 60
            var x = byMinute[m] ?? Minute(start: m)
            x.hrSum += Double(s.bpm); x.hrCount += 1; x.peak = max(x.peak, s.bpm)
            byMinute[m] = x
        }

        let sorted = hr.map(\.ts).sorted()
        var covered: [Int: Int] = [:]
        for (k, t) in sorted.enumerated() {
            let next = k + 1 < sorted.count ? sorted[k + 1] : t + 1
            covered[t / 60 * 60, default: 0] += min(max(1, next - t), 15)
        }

        for s in minuteHr where s.bpm > 25 && s.bpm < 230 {
            let m = s.ts / 60 * 60
            guard (covered[m] ?? 0) < minCoverageS else { continue }
            var x = Minute(start: m)
            x.hrSum = Double(s.bpm); x.hrCount = 1; x.peak = s.bpm
            byMinute[m] = x
            covered[m] = 60
        }
        for p in motion {
            let m = p.ts / 60 * 60
            guard var x = byMinute[m] else { continue }
            x.motionSum += p.intensity; x.motionCount += 1
            byMinute[m] = x
        }
        return byMinute.values
            .filter { (covered[$0.start] ?? 0) >= minCoverageS }
            .sorted { $0.start < $1.start }
    }

    static func hasGap(_ minutes: [Minute], from a: Int, to b: Int) -> Bool {
        guard a < b else { return false }
        for k in a..<b where (minutes[k + 1].start - minutes[k].start) / 60 > maxGapMin { return true }
        return false
    }

    static func sport(_ span: [Minute], reserves: [Double]) -> Sport {
        cycles(reserves) >= 4 ? .strength : .activity
    }

    static func cycles(_ x: [Double]) -> Int {
        guard x.count >= 5 else { return 0 }
        var peaks: [Int] = []
        for k in 1..<(x.count - 1) where x[k] > x[k - 1] && x[k] >= x[k + 1] {
            let leftMin = x[max(0, k - 3)..<k].min() ?? x[k]
            let rightMin = x[(k + 1)...min(x.count - 1, k + 3)].min() ?? x[k]
            if x[k] - leftMin >= 0.08 && x[k] - rightMin >= 0.08 { peaks.append(k) }
        }
        var n = 0
        for (a, b) in zip(peaks, peaks.dropFirst()) where (2...5).contains(b - a) { n += 1 }
        return n
    }
}
