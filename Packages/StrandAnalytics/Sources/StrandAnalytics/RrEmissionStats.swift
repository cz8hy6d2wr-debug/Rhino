import Foundation

public enum RrEmissionStats {

    public struct Result: Equatable, Sendable {

        public let secondsWithRr: Int

        public let intervals: Int

        public let sumRrMs: Int

        public let spanSec: Int

        public let ratio: Double

        public let perSecond: [Int]

        public let gapHist: [Int]

        public let fill: [Int]

        public init(secondsWithRr: Int, intervals: Int, sumRrMs: Int, spanSec: Int,
                    ratio: Double, perSecond: [Int],
                    gapHist: [Int] = [0, 0, 0, 0, 0, 0, 0, 0], fill: [Int] = [0, 0, 0, 0]) {
            self.secondsWithRr = secondsWithRr
            self.intervals = intervals
            self.sumRrMs = sumRrMs
            self.spanSec = spanSec
            self.ratio = ratio
            self.perSecond = perSecond
            self.gapHist = gapHist
            self.fill = fill
        }

        public var modalGapSec: Int {
            guard let m = gapHist.max(), m > 0, let i = gapHist.firstIndex(of: m) else { return 0 }
            return i + 1
        }
    }

    public static func compute(_ rr: [(ts: Int, rrMs: Int)]) -> Result {
        guard !rr.isEmpty else {
            return Result(secondsWithRr: 0, intervals: 0, sumRrMs: 0, spanSec: 0,
                          ratio: 0, perSecond: [0, 0, 0, 0])
        }
        var bySecond: [Int: [Int]] = [:]
        var sum = 0
        var minTs = Int.max
        var maxTs = Int.min
        for r in rr {
            bySecond[r.ts, default: []].append(r.rrMs)
            sum += r.rrMs
            if r.ts < minTs { minTs = r.ts }
            if r.ts > maxTs { maxTs = r.ts }
        }

        let span = maxTs - minTs + 1
        var hist = [0, 0, 0, 0]
        for (_, vals) in bySecond {
            let i = min(vals.count, 4) - 1
            if i >= 0 { hist[i] += 1 }
        }

        let stamps = bySecond.keys.sorted()
        var gapHist = [0, 0, 0, 0, 0, 0, 0, 0]
        var fill = [0, 0, 0, 0]
        if stamps.count >= 2 {
            for i in 0..<(stamps.count - 1) {
                let gap = stamps[i + 1] - stamps[i]
                guard gap >= 1 else { continue }
                gapHist[min(gap, 8) - 1] += 1
                let recSum = (bySecond[stamps[i]] ?? []).reduce(0, +)
                let f = Double(recSum) / 1000.0 / Double(gap)
                fill[f <= 1.0 ? 0 : (f <= 1.5 ? 1 : (f <= 2.0 ? 2 : 3))] += 1
            }
        }
        let ratio = span > 0 ? Double(sum) / 1000.0 / Double(span) : 0
        return Result(secondsWithRr: bySecond.count, intervals: rr.count, sumRrMs: sum,
                      spanSec: span, ratio: ratio, perSecond: hist, gapHist: gapHist, fill: fill)
    }

    public static let liveCensusMinGapSec: Int = 900

    public static func shouldEmitLiveCensus(lastEmitSec: Int, nowSec: Int,
                                            minGapSec: Int = liveCensusMinGapSec) -> Bool {

        if lastEmitSec <= 0 { return true }
        if nowSec < lastEmitSec { return true }
        return nowSec - lastEmitSec >= minGapSec
    }

    public static func logLine(path: String, offered: Int, inserted: Int?, _ r: Result) -> String {

        let ins = inserted.map(String.init) ?? "n/a"
        let ratio = String(format: "%.2f", r.ratio)
        let rep = r.secondsWithRr > 0 ? Double(r.sumRrMs) / 1000.0 / Double(r.secondsWithRr) : 0
        let h = r.perSecond
        return "rr emit path=\(path) offered=\(offered) inserted=\(ins) secs=\(r.secondsWithRr) "
            + "sumRr=\(r.sumRrMs / 1000)s span=\(r.spanSec)s ratio=\(ratio) "
            + "ratioRep=\(String(format: "%.2f", rep)) "
            + "perSec[1/2/3/4+]=\(h[0])/\(h[1])/\(h[2])/\(h[3]) "
            + "modalGap=\(r.modalGapSec)s "
            + "fill[<=1/<=1.5/<=2/>2]=\(r.fill[0])/\(r.fill[1])/\(r.fill[2])/\(r.fill[3])"
    }
}
