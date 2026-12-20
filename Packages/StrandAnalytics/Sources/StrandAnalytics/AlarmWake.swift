import Foundation
import WhoopProtocol

public enum AlarmWake {
    public static let windowS = 600
    public static let stepS = 300

    public static let settleFactor = 1.0

    public static let floorG = 0.008

    public static let settleWindows = 2

    public static let minLevelWindows = 6

    public static let minSamples = windowS / 3

    public static func apply(_ stages: [StageSegment], start: Int, end: Int, grav: [GravitySample],
                             rings: [Int]) -> [StageSegment] {
        guard let ring = rings.filter({ $0 > start && $0 < end }).min(), !stages.isEmpty else { return stages }
        let motion = grav.compactMap { g in g.dynAccel.map { (ts: g.ts, g: $0) } }.sorted { $0.ts < $1.ts }
        guard let level = sleepLevel(stages, start: start, ring: ring, motion: motion) else { return stages }
        let bar = max(level * settleFactor, floorG)
        let settle = settleTime(from: ring, end: end, bar: bar, motion: motion) ?? end
        guard settle > ring else { return stages }
        return relabelSleepAsWake(stages, from: ring, to: settle)
    }

    static func sleepLevel(_ stages: [StageSegment], start: Int, ring: Int,
                           motion: [(ts: Int, g: Double)]) -> Double? {
        var levels: [Double] = []
        var t = start
        while t + windowS <= ring {
            let mid = t + windowS / 2
            let asleep = stages.first { $0.start <= mid && mid < $0.end }.map { $0.stage != "wake" } ?? false
            if asleep, let p = p90(motion, from: t, to: t + windowS) { levels.append(p) }
            t += stepS
        }
        guard levels.count >= minLevelWindows else { return nil }
        return median(levels)
    }

    static func settleTime(from ring: Int, end: Int, bar: Double, motion: [(ts: Int, g: Double)]) -> Int? {
        var run = 0
        var runStart = ring
        var t = ring
        while t + windowS <= end {
            if let p = p90(motion, from: t, to: t + windowS), p < bar {
                if run == 0 { runStart = t }
                run += 1
                if run >= settleWindows { return runStart }
            } else {
                run = 0
            }
            t += stepS
        }
        return nil
    }

    static func p90(_ motion: [(ts: Int, g: Double)], from: Int, to: Int) -> Double? {
        let lo = lowerBound(motion, from)
        let hi = lowerBound(motion, to)
        guard hi - lo >= minSamples else { return nil }
        let values = motion[lo..<hi].map(\.g).sorted()
        let rank = 0.9 * Double(values.count - 1)
        let below = Int(rank.rounded(.down))
        let above = min(below + 1, values.count - 1)
        return values[below] + (values[above] - values[below]) * (rank - Double(below))
    }

    private static func lowerBound(_ motion: [(ts: Int, g: Double)], _ ts: Int) -> Int {
        var lo = 0, hi = motion.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if motion[mid].ts < ts { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    static func relabelSleepAsWake(_ stages: [StageSegment], from: Int, to: Int) -> [StageSegment] {
        var out: [StageSegment] = []
        func push(_ s: StageSegment) {
            guard s.end > s.start else { return }
            if let last = out.last, last.stage == s.stage, last.end == s.start {
                out[out.count - 1].end = s.end
            } else {
                out.append(s)
            }
        }
        for s in stages {
            guard s.stage != "wake", s.end > from, s.start < to else { push(s); continue }
            push(StageSegment(start: s.start, end: max(s.start, from), stage: s.stage))
            push(StageSegment(start: max(s.start, from), end: min(s.end, to), stage: "wake"))
            push(StageSegment(start: min(s.end, to), end: s.end, stage: s.stage))
        }
        return out
    }
}
