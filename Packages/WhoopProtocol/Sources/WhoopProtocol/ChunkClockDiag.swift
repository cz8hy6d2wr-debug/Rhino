import Foundation

public enum ChunkClockDiag {

    public static func line(chunk: Int,
                            deviceClockRef: Int,
                            wallClockRef: Int,
                            rrTimestamps: [Int]) -> String? {
        guard !rrTimestamps.isEmpty else { return nil }

        let offset = wallClockRef - deviceClockRef

        let staleGateOpen = abs(offset) > histStaleClockThresholdSec

        var perSecond: [Int: Int] = [:]
        var oldest = rrTimestamps[0], newest = rrTimestamps[0]
        for ts in rrTimestamps {
            perSecond[ts, default: 0] += 1
            if ts < oldest { oldest = ts }
            if ts > newest { newest = ts }
        }
        let stampedSeconds = perSecond.count
        let maxPerSecond = perSecond.values.max() ?? 0
        let spanSeconds = newest - oldest + 1

        return "Backfill: hist clock chunk=\(chunk) offset=\(signed(offset))s staleGate=\(staleGateOpen ? "open" : "closed")"
            + " rr=\(rrTimestamps.count) secs=\(stampedSeconds)"
            + " pack=\(fixed2(rrTimestamps.count, stampedSeconds)) max=\(maxPerSecond)"
            + " span=\(spanSeconds)s dens=\(fixed2(rrTimestamps.count, spanSeconds))"
    }

    static func signed(_ v: Int) -> String { v >= 0 ? "+\(v)" : "\(v)" }

    static func fixed2(_ numerator: Int, _ denominator: Int) -> String {
        guard denominator > 0 else { return "0.00" }
        let hundredths = (numerator * 200 + denominator) / (denominator * 2)
        let frac = hundredths % 100
        return "\(hundredths / 100)." + (frac < 10 ? "0\(frac)" : "\(frac)")
    }
}
