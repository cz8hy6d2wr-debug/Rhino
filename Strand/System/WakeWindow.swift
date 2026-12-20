import Foundation
import WhoopProtocol

enum WakeWindow {

    static let minWindowMinutes = 5
    static let maxWindowMinutes = 90

    static let firmwareHandoverSeconds: TimeInterval = 60

    static let lookbackSeconds: TimeInterval = 3_600

    static let recentSeconds: TimeInterval = 900

    static let restlessElevationBpm = 3.0

    static let risingBpmPer10Min = 1.5

    static let restlessStdDevBpm = 3.0

    static let rampSeconds: TimeInterval = 600

    static let minSamples = 20
    static let minSpanSeconds: TimeInterval = 240

    struct Decision: Equatable {
        let fire: Bool

        let buzzLoops: Int
        let reason: String
    }

    static func evaluate(now: Date, wake: Date, windowMinutes: Int, recent: [HRSample]) -> Decision {
        let windowSeconds = TimeInterval(min(max(windowMinutes, minWindowMinutes), maxWindowMinutes) * 60)
        let remaining = wake.timeIntervalSince(now)

        if remaining > windowSeconds + 1 {
            return Decision(fire: false, buzzLoops: 0, reason: "before window")
        }

        if remaining <= firmwareHandoverSeconds {
            return Decision(fire: false, buzzLoops: 0, reason: "inside firmware handover")
        }

        let nowS = Int(now.timeIntervalSince1970)
        let recentOnly = recent.filter { $0.ts > nowS - Int(recentSeconds) }
        guard recentOnly.count >= minSamples,
              let firstTs = recentOnly.first?.ts,
              Double(nowS - firstTs) >= minSpanSeconds else {
            return Decision(fire: false, buzzLoops: 0, reason: "insufficient recent HR data")
        }
        let bpm = recentOnly.map { Double($0.bpm) }.sorted()
        let recentFloor = mean(Array(bpm.prefix(bpm.count / 3)))

        let older = recent.filter { $0.ts <= nowS - Int(recentSeconds) }.map { Double($0.bpm) }.sorted()
        let overnightFloor = older.isEmpty ? recentFloor : mean(Array(older.prefix(older.count / 3)))
        let elevation = recentFloor - overnightFloor

        let ordered = recentOnly.sorted { $0.ts < $1.ts }
        let leading = ordered.prefix(ordered.count / 3).map { Double($0.bpm) }
        let trailing = ordered.suffix(ordered.count / 3).map { Double($0.bpm) }
        let spanMin = max(Double(nowS - firstTs) / 60.0, 1)
        let slope = (mean(trailing) - mean(leading)) / spanMin * 10.0
        let meanBpm = mean(bpm)
        let stdDev = (bpm.map { ($0 - meanBpm) * ($0 - meanBpm) }.reduce(0, +) / Double(bpm.count)).squareRoot()

        let restless = elevation >= restlessElevationBpm
            || slope >= risingBpmPer10Min
            || stdDev >= restlessStdDevBpm
        if restless {
            return Decision(fire: true, buzzLoops: 1, reason: String(format: "wakeable HR pattern (floor +%.1f bpm, slope %+.1f bpm/10min, sd %.1f)", elevation, slope, stdDev))
        }

        if remaining <= rampSeconds {
            return Decision(fire: true, buzzLoops: 2, reason: String(format: "ramp (still %.1f min to wake, floor +%.1f bpm, sd %.1f)", remaining / 60, elevation, stdDev))
        }
        return Decision(fire: false, buzzLoops: 0, reason: String(format: "stable deep-looking pattern (floor +%.1f bpm, slope %+.1f, sd %.1f)", elevation, slope, stdDev))
    }

    private static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}
