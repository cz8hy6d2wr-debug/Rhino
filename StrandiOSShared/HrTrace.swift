import Foundation

public struct HrPoint: Codable, Equatable, Sendable {
    public let ts: Int64
    public let bpm: Int
    public init(ts: Int64, bpm: Int) {
        self.ts = ts
        self.bpm = bpm
    }
}

public enum HrTrace {

    public static let windowSec: Int64 = 3 * 60 * 60

    public static let bucketSec: Int64 = 60

    public static let gapSec: Int64 = 15 * bucketSec

    public static let maxPoints = 200

    public static func append(_ series: [HrPoint], ts: Int64, bpm: Int, nowSec: Int64? = nil) -> [HrPoint] {
        let now = nowSec ?? ts
        guard bpm > 0 else { return prune(series, nowSec: now) }
        let bucket = ts / bucketSec * bucketSec
        var out = series.filter { $0.ts != bucket }
        out.append(HrPoint(ts: bucket, bpm: bpm))

        return prune(out, nowSec: now)
    }

    public static func prune(_ series: [HrPoint], nowSec: Int64) -> [HrPoint] {
        let floor = nowSec - windowSec
        let kept = series.filter { $0.ts >= floor }.sorted { $0.ts < $1.ts }
        guard kept.count > maxPoints else { return kept }
        return Array(kept.suffix(maxPoints))
    }

    public struct Stats: Equatable {
        public let min: Int
        public let max: Int
        public let latest: Int
    }

    public static func stats(_ series: [HrPoint]) -> Stats? {
        guard let first = series.first, let last = series.last else { return nil }
        var lo = first.bpm
        var hi = first.bpm
        for p in series {
            if p.bpm < lo { lo = p.bpm }
            if p.bpm > hi { hi = p.bpm }
        }
        return Stats(min: lo, max: hi, latest: last.bpm)
    }

    public struct Pt: Equatable {
        public let x: CGFloat
        public let y: CGFloat
        public let startsRun: Bool

        public init(x: CGFloat, y: CGFloat, startsRun: Bool = false) {
            self.x = x
            self.y = y
            self.startsRun = startsRun
        }
    }

    public static func runs(_ points: [Pt]) -> [ClosedRange<Int>] {
        guard !points.isEmpty else { return [] }
        var out: [ClosedRange<Int>] = []
        var start = 0
        for i in 1..<points.count where points[i].startsRun {
            out.append(start...(i - 1))
            start = i
        }
        out.append(start...(points.count - 1))
        return out
    }

    public static func points(_ series: [HrPoint], width: CGFloat, height: CGFloat) -> [Pt] {
        guard !series.isEmpty, width > 0, height > 0,
              let t0 = series.first?.ts, let t1 = series.last?.ts else { return [] }
        let span = CGFloat(t1 - t0)
        var lo = series[0].bpm
        var hi = series[0].bpm
        for p in series {
            if p.bpm < lo { lo = p.bpm }
            if p.bpm > hi { hi = p.bpm }
        }
        let range = CGFloat(hi - lo)
        return series.enumerated().map { i, p in
            let x = span <= 0 ? 0 : CGFloat(p.ts - t0) / span * width
            let y = range <= 0 ? height / 2 : height - CGFloat(p.bpm - lo) / range * height
            return Pt(x: x, y: y, startsRun: i > 0 && p.ts - series[i - 1].ts > gapSec)
        }
    }

    public static func bpmTicks(_ stats: Stats) -> [Int] {
        [stats.max, (stats.min + stats.max + 1) / 2, stats.min]
    }

    public static func timeTicks(_ series: [HrPoint]) -> [Int64] {
        guard let first = series.first?.ts, let last = series.last?.ts else { return [] }
        if first == last { return [first] }
        let mid = first + (last - first) / 2
        if mid == first || mid == last { return [first, last] }
        return [first, mid, last]
    }
}

public enum HrDisplay {

    public static let liveWindow: TimeInterval = 2 * 60

    public static let staleCap: TimeInterval = 15 * 60

    public static func resolve(bpm: Int?, newestPointTs: Int64?, now: Date) -> (bpm: Int?, stale: Bool) {
        guard let bpm, bpm > 0 else { return (nil, false) }

        guard let newestPointTs else { return (bpm, false) }
        let age = now.timeIntervalSince1970 - TimeInterval(newestPointTs)
        if age > staleCap { return (nil, false) }
        return (bpm, age > liveWindow)
    }
}
