import Foundation

public struct PpgHrSample: Equatable, Codable, Sendable {
    public let ts: Int
    public let bpm: Int

    public let conf: Double
    public init(ts: Int, bpm: Int, conf: Double) {
        self.ts = ts; self.bpm = bpm; self.conf = conf
    }
}

public enum PpgHr {
    public static let sampleRateHz = 24
    public static let windowSeconds = 8
    public static let hrLoBpm = 30.0
    public static let hrHiBpm = 220.0
    public static let minConfidence = 0.3

    static func detrend(_ x: [Double]) -> [Double] {
        let n = x.count
        guard n > 1 else { return x.map { _ in 0 } }
        let nD = Double(n)

        let sumI = nD * (nD - 1) / 2
        let sumI2 = (nD - 1) * nD * (2 * nD - 1) / 6
        var sumY = 0.0, sumIY = 0.0
        for (i, y) in x.enumerated() { let id = Double(i); sumY += y; sumIY += id * y }
        let denom = nD * sumI2 - sumI * sumI
        guard denom != 0 else {
            let mean = sumY / nD
            return x.map { $0 - mean }
        }
        let slope = (nD * sumIY - sumI * sumY) / denom
        let intercept = (sumY - slope * sumI) / nD
        return x.enumerated().map { (i, y) in y - (slope * Double(i) + intercept) }
    }

    static func acf(_ x: [Double], _ lag: Int) -> Double {
        let n = x.count - lag
        guard n > 0 else { return 0 }
        let mean = x.reduce(0, +) / Double(x.count)
        var den = 0.0
        for v in x { let d = v - mean; den += d * d }
        guard den != 0 else { return 0 }
        var num = 0.0
        for i in 0..<n { num += (x[i] - mean) * (x[i + lag] - mean) }
        return num / den
    }

    static func removeRecordRateComponent(_ x: [Double], fs: Int) -> [Double] {
        let n = x.count
        guard fs > 1, n >= fs * 4 else { return x }
        var withinSum = 0.0, withinCount = 0, boundarySum = 0.0, boundaryCount = 0
        for i in 1..<n {
            let d = abs(x[i] - x[i - 1])
            if i % fs == 0 { boundarySum += d; boundaryCount += 1 } else { withinSum += d; withinCount += 1 }
        }
        guard withinCount > 0, boundaryCount > 0 else { return x }
        let within = withinSum / Double(withinCount)
        let boundary = boundarySum / Double(boundaryCount)

        guard within > 0, boundary > within * 3 else { return x }
        var colSum = [Double](repeating: 0, count: fs)
        var colCount = [Int](repeating: 0, count: fs)
        for i in 0..<n { let p = i % fs; colSum[p] += x[i]; colCount[p] += 1 }
        var colMean = [Double](repeating: 0, count: fs)
        for p in 0..<fs where colCount[p] > 0 { colMean[p] = colSum[p] / Double(colCount[p]) }
        return x.enumerated().map { (i, v) in v - colMean[i % fs] }
    }

    public static func estimate(_ samples: [Int],
                                fs: Int = sampleRateHz,
                                loBpm: Double = hrLoBpm,
                                hiBpm: Double = hrHiBpm,
                                minConf: Double = minConfidence,
                                subLagInterp: Bool = false) -> (bpm: Double, conf: Double)? {
        guard samples.count >= fs * 3 else { return nil }

        let x = detrend(removeRecordRateComponent(samples.map(Double.init), fs: fs))
        let fsD = Double(fs)
        let loLag = max(2, Int((fsD * 60 / hiBpm).rounded()))
        let hiLag = min(x.count - 2, Int((fsD * 60 / loBpm).rounded()))
        guard hiLag > loLag else { return nil }
        var vals = [Int: Double]()
        var peak = -Double.infinity
        for lag in loLag...hiLag {
            let v = acf(x, lag)
            vals[lag] = v
            if v > peak { peak = v }
        }
        guard peak >= minConf else { return nil }

        var bestLag: Int? = nil
        if loLag + 1 <= hiLag - 1 {
            for lag in (loLag + 1)...(hiLag - 1) {
                let v = vals[lag]!
                if v >= 0.85 * peak && v >= vals[lag - 1]! && v >= vals[lag + 1]! {
                    bestLag = lag
                    break
                }
            }
        }
        let lag = bestLag ?? (vals.max { $0.value < $1.value }!.key)

        var refinedLag = Double(lag)
        if subLagInterp, lag - 1 >= loLag, lag + 1 <= hiLag {
            let y0 = vals[lag - 1]!, y1 = vals[lag]!, y2 = vals[lag + 1]!
            let denom = y0 - 2 * y1 + y2
            if denom < 0 {
                let delta = min(1.0, max(-1.0, 0.5 * (y0 - y2) / denom))
                refinedLag = min(Double(hiLag), max(Double(loLag), Double(lag) + delta))
            }
        }

        let bpm = (fsD * 60 / refinedLag).rounded()
        let conf = (vals[lag]! * 1000).rounded() / 1000
        return (bpm, conf)
    }

    public static func derivePpgHr(records: [(ts: Int, samples: [Int])],
                                   fs: Int = sampleRateHz,
                                   windowSeconds: Int = windowSeconds,
                                   subLagInterp: Bool = false) -> [PpgHrSample] {
        guard !records.isEmpty else { return [] }

        var secs = [Int: [Int]]()
        for r in records { secs[r.ts] = r.samples }
        let order = secs.keys.sorted()

        var runs = [[Int]]()
        var cur = [order[0]]
        for u in order.dropFirst() {
            if u - cur.last! == 1 { cur.append(u) }
            else { runs.append(cur); cur = [u] }
        }
        runs.append(cur)

        let half = windowSeconds / 2
        var out = [PpgHrSample]()
        for run in runs where run.count >= 3 {
            let runSet = Set(run)
            for t in run {

                var win = [Int]()
                for u in (t - half)...(t + half) where runSet.contains(u) { win.append(u) }
                guard win.count >= 3 else { continue }
                var sig = [Int]()
                for u in win { sig.append(contentsOf: secs[u]!) }
                if let est = estimate(sig, fs: fs, subLagInterp: subLagInterp) {
                    out.append(PpgHrSample(ts: t, bpm: Int(est.bpm), conf: est.conf))
                }
            }
        }
        out.sort { $0.ts < $1.ts }
        return out
    }
}
