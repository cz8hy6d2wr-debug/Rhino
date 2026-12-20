import Foundation
import WhoopProtocol

public enum StressIndex {

    public static let binWidthSec: Double = 0.05

    public static let minBeats: Int = 20

    public struct Components: Equatable, Sendable {

        public let moSec: Double

        public let aMoPercent: Double

        public let mxDMnSec: Double

        public let si: Double

        public init(moSec: Double, aMoPercent: Double, mxDMnSec: Double, si: Double) {
            self.moSec = moSec; self.aMoPercent = aMoPercent; self.mxDMnSec = mxDMnSec; self.si = si
        }
    }

    public static func stressIndex(rr: [RRInterval]) -> Double? {
        components(rr: rr)?.si
    }

    public static func stressIndex(rawRR: [Double]) -> Double? {
        components(rawRR: rawRR)?.si
    }

    public static func components(rr: [RRInterval]) -> Components? {
        components(rawRR: rr.map { Double($0.rrMs) })
    }

    public static func components(rawRR: [Double]) -> Components? {
        let clean = HRVAnalyzer.cleanRR(rawRR)
        guard clean.count >= minBeats else { return nil }

        guard 1.0 - Double(clean.count) / Double(rawRR.count) <= HRVAnalyzer.defaultSpotMaxRejectedFraction else { return nil }

        let sec = clean.map { $0 / 1000.0 }
        let minV = sec.min()!
        let maxV = sec.max()!
        let mxDMn = maxV - minV
        guard mxDMn > 0 else { return nil }

        let binCount = max(1, Int((mxDMn / binWidthSec).rounded(.down)) + 1)
        var counts = [Int](repeating: 0, count: binCount)
        for v in sec {
            var idx = Int(((v - minV) / binWidthSec).rounded(.down))
            if idx < 0 { idx = 0 }
            if idx >= binCount { idx = binCount - 1 }
            counts[idx] += 1
        }

        var modeIdx = 0
        var modeCount = counts[0]
        for i in 1..<binCount where counts[i] > modeCount {
            modeCount = counts[i]
            modeIdx = i
        }

        let mo = minV + (Double(modeIdx) + 0.5) * binWidthSec
        let aMo = Double(modeCount) / Double(sec.count) * 100.0

        guard mo > 0 else { return nil }
        let si = aMo / (2.0 * mo * mxDMn)
        return Components(moSec: mo, aMoPercent: aMo, mxDMnSec: mxDMn, si: si)
    }
}
