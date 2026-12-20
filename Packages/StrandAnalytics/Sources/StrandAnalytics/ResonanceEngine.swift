import Foundation

public enum ResonanceEngine {

    public static let fullSweepPaces: [Double] = [4.5, 5.0, 5.5, 6.0, 6.5, 7.0]

    public static let quickSweepPaces: [Double] = [4.5, 5.5, 6.5]

    public static let fallbackBpm: Double = 5.5

    public static let transientDropSeconds: Int = 30

    public static let minBeatsPerPace: Int = HRVAnalyzer.minBeats

    public static let minCyclesPerPace: Int = 3

    public static let minScoredPaces: Int = 3

    public struct RrBeat: Equatable, Sendable {
        public let ts: Int
        public let rrMs: Int
        public init(ts: Int, rrMs: Int) { self.ts = ts; self.rrMs = rrMs }
    }

    public struct PaceSample: Equatable, Sendable {
        public let bpm: Double
        public let rr: [RrBeat]
        public let startTs: Int
        public let endTs: Int
        public init(bpm: Double, rr: [RrBeat], startTs: Int, endTs: Int) {
            self.bpm = bpm; self.rr = rr; self.startTs = startTs; self.endTs = endTs
        }
    }

    public struct PaceScore: Equatable, Sendable {

        public let bpm: Double

        public let rsaAmplitude: Double?

        public let rmssd: Double?

        public let cleanBeats: Int

        public let scoredCycles: Int

        public var scored: Bool { rsaAmplitude != nil }

        public init(bpm: Double, rsaAmplitude: Double?, rmssd: Double?, cleanBeats: Int, scoredCycles: Int) {
            self.bpm = bpm; self.rsaAmplitude = rsaAmplitude; self.rmssd = rmssd
            self.cleanBeats = cleanBeats; self.scoredCycles = scoredCycles
        }
    }

    public struct SweepResult: Equatable, Sendable {

        public let scores: [PaceScore]

        public let lockedBpm: Double

        public let didLock: Bool

        public init(scores: [PaceScore], lockedBpm: Double, didLock: Bool) {
            self.scores = scores; self.lockedBpm = lockedBpm; self.didLock = didLock
        }
    }

    public static func scorePace(_ sample: PaceSample) -> PaceScore {
        let cycleMs = 60_000.0 / max(sample.bpm, BreathPacer.minBpm)
        let cycleSec = cycleMs / 1000.0

        let windowStart = sample.startTs + transientDropSeconds

        let steady = sample.rr
            .filter { $0.ts >= windowStart && $0.ts <= sample.endTs }
            .enumerated()
            .sorted { ($0.element.ts, $0.offset) < ($1.element.ts, $1.offset) }
            .map(\.element)

        let cleanMs = HRVAnalyzer.cleanRR(steady.map { Double($0.rrMs) })
        guard cleanMs.count >= minBeatsPerPace else {
            return PaceScore(bpm: sample.bpm, rsaAmplitude: nil, rmssd: nil,
                             cleanBeats: cleanMs.count, scoredCycles: 0)
        }

        let cleanBeats = repairTimestamps(steady: steady, cleanMs: cleanMs)
        let rmssd = HRVAnalyzer.rmssdRaw(cleanMs)

        var swings: [Double] = []
        if cycleSec > 0, let firstTs = cleanBeats.first?.ts {
            var cycleIdx = 0
            var cycleHRs: [Double] = []
            func flush() {
                if cycleHRs.count >= 2 {
                    let hi = cycleHRs.max() ?? 0
                    let lo = cycleHRs.min() ?? 0
                    swings.append(hi - lo)
                }
                cycleHRs.removeAll(keepingCapacity: true)
            }
            for beat in cleanBeats {
                let idx = Int(Double(beat.ts - firstTs) / cycleSec)
                if idx != cycleIdx { flush(); cycleIdx = idx }
                cycleHRs.append(60_000.0 / beat.rrMs)
            }
            flush()
        }

        guard swings.count >= minCyclesPerPace else {
            return PaceScore(bpm: sample.bpm, rsaAmplitude: nil, rmssd: rmssd,
                             cleanBeats: cleanMs.count, scoredCycles: swings.count)
        }
        let rsa = swings.reduce(0, +) / Double(swings.count)
        return PaceScore(bpm: sample.bpm, rsaAmplitude: rsa, rmssd: rmssd,
                         cleanBeats: cleanMs.count, scoredCycles: swings.count)
    }

    public static func sweep(_ samples: [PaceSample]) -> SweepResult {
        let scores = samples.map { scorePace($0) }
        let scored = scores.filter { $0.scored }

        guard scored.count >= minScoredPaces else {
            return SweepResult(scores: scores, lockedBpm: fallbackBpm, didLock: false)
        }

        let best = scored.max { a, b in
            let ra = a.rsaAmplitude ?? 0, rb = b.rsaAmplitude ?? 0
            if ra != rb { return ra < rb }
            let ma = a.rmssd ?? 0, mb = b.rmssd ?? 0
            if ma != mb { return ma < mb }
            return a.bpm > b.bpm
        }
        return SweepResult(scores: scores, lockedBpm: best?.bpm ?? fallbackBpm, didLock: true)
    }

    struct CleanBeat: Equatable { let ts: Int; let rrMs: Double }

    static func repairTimestamps(steady: [RrBeat], cleanMs: [Double]) -> [CleanBeat] {
        var out: [CleanBeat] = []
        out.reserveCapacity(cleanMs.count)
        var si = 0
        for v in cleanMs {
            while si < steady.count && Double(steady[si].rrMs) != v { si += 1 }
            if si < steady.count {
                out.append(CleanBeat(ts: steady[si].ts, rrMs: v))
                si += 1
            }
        }
        return out
    }
}
