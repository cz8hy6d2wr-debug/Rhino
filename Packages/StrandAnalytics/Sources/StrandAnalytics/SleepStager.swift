import Foundation
import WhoopProtocol

public struct RespRateRRDiagnostic: Equatable, Sendable {
    public enum Rejection: String, Equatable, Sendable {
        case none
        case invalidSession
        case tooFewUsableBeats
        case untrustworthyBeatTiming
        case tooShortSpan
        case insufficientResampleGrid
        case flatTachogram
        case noValidWindows
        case implausibleRate
    }

    public internal(set) var rateBpm: Double?
    public internal(set) var candidateRateBpm: Double?
    public internal(set) var rejection: Rejection
    public internal(set) var inputRowCount: Int
    public internal(set) var inBedRowCount: Int
    public internal(set) var usableRowCount: Int
    public internal(set) var beatAccurateFraction: Double?
    public internal(set) var totalSpanSeconds: Double?
    public internal(set) var spliceCount: Int
    public internal(set) var totalWindowCount: Int
    public internal(set) var acceptedWindowCount: Int
    public internal(set) var skippedSpliceWindowCount: Int
    public internal(set) var skippedShortWindowCount: Int
    public internal(set) var skippedPeakWindowCount: Int
    public internal(set) var skippedIntervalWindowCount: Int

    init(inputRowCount: Int) {
        rateBpm = nil
        candidateRateBpm = nil
        rejection = .none
        self.inputRowCount = inputRowCount
        inBedRowCount = 0
        usableRowCount = 0
        beatAccurateFraction = nil
        totalSpanSeconds = nil
        spliceCount = 0
        totalWindowCount = 0
        acceptedWindowCount = 0
        skippedSpliceWindowCount = 0
        skippedShortWindowCount = 0
        skippedPeakWindowCount = 0
        skippedIntervalWindowCount = 0
    }

    public var summary: String {
        let rate = rateBpm.map { String(format: "%.1f", $0) } ?? "nil"
        let candidate = candidateRateBpm.map { String(format: "%.1f", $0) } ?? "nil"
        let accurate = beatAccurateFraction.map { String(format: "%.3f", $0) } ?? "n/a"
        let span = totalSpanSeconds.map { String(format: "%.0f", $0) } ?? "n/a"
        return "Resp RSA: rate=\(rate) candidate=\(candidate) reason=\(rejection.rawValue) "
            + "rows(input=\(inputRowCount),inBed=\(inBedRowCount),usable=\(usableRowCount)) "
            + "beatAcc=\(accurate) span=\(span)s splices=\(spliceCount) "
            + "windows(kept=\(acceptedWindowCount)/\(totalWindowCount),"
            + "splice=\(skippedSpliceWindowCount),short=\(skippedShortWindowCount),"
            + "peaks=\(skippedPeakWindowCount),intervals=\(skippedIntervalWindowCount))"
    }
}

public struct StageSegment: Equatable, Sendable, Codable {
    public var start: Int
    public var end: Int
    public var stage: String
    public init(start: Int, end: Int, stage: String) {
        self.start = start; self.end = end; self.stage = stage
    }
}

public struct SleepSession: Equatable, Sendable, Codable {
    public let start: Int
    public let end: Int

    public let efficiency: Double
    public let stages: [StageSegment]

    public let restingHR: Int?

    public let avgHRV: Double?

    public let hrOnly: Bool

    public init(start: Int, end: Int, efficiency: Double, stages: [StageSegment],
                restingHR: Int?, avgHRV: Double?, hrOnly: Bool = false) {
        self.start = start; self.end = end; self.efficiency = efficiency
        self.stages = stages; self.restingHR = restingHR; self.avgHRV = avgHRV
        self.hrOnly = hrOnly
    }
}

public enum SleepStager {

    public static let rhrMinBinSamples: Int = 5

    public static let rhrMinPlausibleBpm: Double = 25

    public static let gravityStillThresholdG: Double = 0.01

    public static let stillWindowMin: Int = 15

    public static let stillFraction: Double = 0.70

    public static let maxGapMin: Int = 20

    public static let mergeMin: Int = 15

    public static let minSleepMin: Int = 60

    public static let defaultIntervalS: Double = 60.0

    public static var daytimeBandStartHour: Int { SleepSchedule.current.awakeStartHour }

    public static var daytimeBandEndHour: Int { SleepSchedule.current.awakeEndHour }

    public static let nightContinuationGapMin: Int = 90

    public static let daytimeMinSleepMin: Int = 90

    public static let daytimeRestingHRMult: Double = 0.95

    public static let maxMainSleepSpanS: Int = 16 * 60 * 60

    public static let morningStillnessWindowMin: Int = 180

    public static let morningReonsetRestingHRMult: Double = 0.90

    public static let eveningBandStartHour: Int = 20

    public static let eveningStillnessWindowMin: Int = 180

    public static let bandStateAsleep: Int = 2

    public static let morningReonsetBandAsleepFrac: Double = 0.6

    static let secondsPerDay: Int = 86_400

    public static let minWindowSamples: Int = 3

    public static let hrSleepBaselineMult: Double = 1.05

    public static let hrRefineMinSamples: Int = 30

    public static let onsetPersistEpochs: Int = 3

    public static let offWristHRGapMin: Int = 20

    public static let maxOffWristSleepFraction: Double = 0.5

    static let hrDenseSpacingS: Int = 600

    public static let sparseGravitySpanFrac: Double = 0.5

    public static let hrSleepBandMult: Double = hrSleepBaselineMult

    public static let sparseBridgeGapMin: Int = 90

    public static let sparseBridgeActiveMaxMin: Int = 30

    public static let sparseBridgeActiveMaxInBandMin: Int = 60

    public static let epochS: Double = 30.0
    public static let featureWindowS: Double = 5 * 60.0
    public static let ckCountDivisor: Double = 100.0
    public static let ckCountClip: Double = 300.0
    public static let moveDeltaThresholdG: Double = 0.01
    public static let hrDogSigma1S: Double = 120.0
    public static let hrDogSigma2S: Double = 600.0

    public static let stageHRLowPct: Double = 25.0
    public static let stageHRHighPct: Double = 70.0
    public static let stageHRVHighPct: Double = 70.0
    public static let stageHRVarHighPct: Double = 65.0
    public static let stageRRVHighPct: Double = 65.0
    public static let stageRRVLowPct: Double = 50.0
    public static let stageWakeMoveFrac: Double = 0.15
    public static let stageStillMoveFrac: Double = 0.10

    public static let cardiacSparseEpochFrac: Double = 0.5

    public static let smoothEpochs: Int = 5
    public static let noREMAfterOnsetMin: Double = 15.0
    public static let deepFirstFraction: Double = 1.0 / 3.0

    public static let fragmentMergeMin: Double = 3.0

    public static let fragmentMergeEpochs: Int = Int((fragmentMergeMin * 60.0 / epochS).rounded())

    public static let ckWeights: [Double] = [106.0, 54.0, 58.0, 76.0, 230.0, 74.0, 67.0]
    public static let ckScale: Double = 0.001
    public static let ckBack: Int = 4
    public static let ckFwd: Int = 2

    static func gravityDeltas(_ grav: [GravitySample]) -> [Double] {
        var deltas: [Double] = []
        deltas.reserveCapacity(grav.count)
        var prev: GravitySample? = nil
        for (i, r) in grav.enumerated() {
            if i == 0 {
                deltas.append(0.0)
            } else if let p = prev {
                let dx = p.x - r.x, dy = p.y - r.y, dz = p.z - r.z
                deltas.append((dx * dx + dy * dy + dz * dz).squareRoot())
            } else {
                deltas.append(0.0)
            }
            prev = r
        }
        return deltas
    }

    static func medianIntervalS(_ times: [Int]) -> Double {
        guard times.count >= 2 else { return defaultIntervalS }
        var gaps: [Double] = []
        for i in 0..<(times.count - 1) {
            let g = Double(times[i + 1] - times[i])
            if g > 0 && g < 300 { gaps.append(g) }
        }
        guard !gaps.isEmpty else { return defaultIntervalS }
        gaps.sort()
        return max(gaps[gaps.count / 2], 1.0)
    }

    static func windowSize(_ times: [Int]) -> Int {
        let interval = medianIntervalS(times)
        return max(minWindowSamples, Int(Double(stillWindowMin * 60) / interval))
    }

    static func largestGapS(_ times: [Int]) -> Double {
        guard times.count >= 2 else { return 0 }
        var mx = 0.0
        for i in 0..<(times.count - 1) {
            let g = Double(times[i + 1] - times[i])
            if g > mx { mx = g }
        }
        return mx
    }

    static func isGravitySparse(_ grav: [GravitySample], hr: [HRSample]) -> Bool {
        if grav.count < 2 || hr.count < 2 { return false }
        let hrSpan = Double(hr[hr.count - 1].ts - hr[0].ts)
        if hrSpan <= 0 { return false }
        let gravSpan = Double(grav[grav.count - 1].ts - grav[0].ts)
        if gravSpan < sparseGravitySpanFrac * hrSpan { return true }

        return largestGapS(grav.map { $0.ts }) > Double(maxGapMin * 60)
    }

    static func hrSleepBandAcross(_ a: Int, _ b: Int, hr: [HRSample], baseline: Double?) -> Bool {
        guard let baseline = baseline else { return false }
        let seg = hr.filter { $0.ts > a && $0.ts <= b }
        if seg.isEmpty { return false }

        let medianHR = HRVAnalyzer.median(seg.map { Double($0.bpm) })
        return medianHR <= baseline * hrSleepBandMult
    }

    static func classifyStill(_ grav: [GravitySample], _ deltas: [Double]) -> [Bool] {
        let n = grav.count
        if n < 2 { return [Bool](repeating: false, count: n) }
        let half = windowSize(grav.map { $0.ts }) / 2

        var stillPrefix = [Int](repeating: 0, count: n + 1)
        for i in 0..<n {
            stillPrefix[i + 1] = stillPrefix[i] + (deltas[i] < gravityStillThresholdG ? 1 : 0)
        }
        var flags: [Bool] = []
        flags.reserveCapacity(n)
        for i in 0..<n {
            let lo = max(0, i - half)
            let hi = min(n, i + half + 1)
            let stillCount = stillPrefix[hi] - stillPrefix[lo]
            flags.append(Double(stillCount) / Double(hi - lo) >= stillFraction)
        }
        return flags
    }

    struct Period { var stage: String; var start: Int; var end: Int }

    static func buildRuns(_ grav: [GravitySample], _ flags: [Bool],
                          sparse: Bool = false, hr: [HRSample] = [], baseline: Double? = nil) -> [Period] {
        let n = grav.count
        if n == 0 { return [] }
        let times = grav.map { $0.ts }
        let maxGapS = maxGapMin * 60
        var periods: [Period] = []
        var runStart = 0
        for i in 1...n {
            let atEnd = (i == n)
            let close: Bool
            if atEnd {
                close = true
            } else {
                let classChanged = flags[i] != flags[runStart]
                var gapExceeded = (times[i] - times[i - 1]) > maxGapS

                if sparse && gapExceeded && !classChanged && flags[runStart]
                    && hrSleepBandAcross(times[i - 1], times[i], hr: hr, baseline: baseline) {
                    gapExceeded = false
                }
                close = classChanged || gapExceeded
            }
            if close {
                periods.append(Period(stage: flags[runStart] ? "sleep" : "active",
                                      start: times[runStart], end: times[i - 1]))
                runStart = i
            }
        }
        return periods
    }

    public static let hrOnlyAnchorPercentile: Double = 0.10

    public static let hrOnlyBandMult: Double = 1.05

    static func hrOnlyBaseline(_ hr: [HRSample]) -> Double? {
        hrPercentile(hr, hrOnlyAnchorPercentile)
    }

    static func hrPercentile(_ hr: [HRSample], _ p: Double) -> Double? {
        percentileOfSorted(hr.map { Double($0.bpm) }.sorted(), p)
    }

    static func percentileOfSorted(_ sorted: [Double], _ p: Double) -> Double? {
        if sorted.isEmpty { return nil }
        let idx = min(max(Int(Double(sorted.count - 1) * p), 0), sorted.count - 1)
        return sorted[idx]
    }

    static func distinctEpochs(_ sortedByTs: [HRSample]) -> Int {
        var count = 0
        var last = Int.min
        for s in sortedByTs {
            let key = s.ts / hrOnlyEpochS
            if key != last { count += 1; last = key }
        }
        return count
    }

    public static let hrOnlyEpochS: Int = 60

    static func hrOnlySleepRuns(_ hr: [HRSample], baseline: Double?,
                                epochS: Int = hrOnlyEpochS,
                                maxGapMinutes: Int = maxGapMin) -> [Period] {
        guard let baseline = baseline, baseline > 0 else { return [] }
        if hr.isEmpty || epochS <= 0 { return [] }
        var byEpoch: [Int: [Double]] = [:]
        var lastTs: [Int: Int] = [:]
        for s in hr {
            let k = s.ts / epochS
            byEpoch[k, default: []].append(Double(s.bpm))
            lastTs[k] = max(lastTs[k] ?? Int.min, s.ts)
        }
        let keys = byEpoch.keys.sorted()

        let times = keys.map { $0 * epochS }
        let ends = keys.map { lastTs[$0]! }
        let flags = keys.map { HRVAnalyzer.median(byEpoch[$0]!) <= baseline * hrOnlyBandMult }
        let maxGapS = maxGapMinutes * 60
        var periods: [Period] = []
        var runStart = 0
        for i in 1...keys.count {
            let atEnd = (i == keys.count)
            let close: Bool
            if atEnd {
                close = true
            } else {
                close = flags[i] != flags[runStart] || (times[i] - times[i - 1]) > maxGapS
            }
            if close {
                periods.append(Period(stage: flags[runStart] ? "sleep" : "active",
                                      start: times[runStart], end: ends[i - 1]))
                runStart = i
            }
        }
        return periods
    }

    public static let nightSpanSeconds = 12 * 3_600

    public static func nightMotionRows(_ grav: [GravitySample], dayStart: Int) -> Int {
        let low = dayStart - nightSpanSeconds, high = dayStart + nightSpanSeconds
        return grav.reduce(into: 0) { n, g in if g.ts >= low && g.ts <= high { n += 1 } }
    }

    public static func hrOnlySessions(day: String, hr: [HRSample], rr: [RRInterval], resp: [RespSample],
                                      minMinutes: Int = minSleepMin,
                                      traceSink: ((String) -> Void)? = nil) -> [SleepSession] {
        let hrS = hr.sorted { $0.ts < $1.ts }

        let sortedBpm = hrS.map { Double($0.bpm) }.sorted()
        guard let baseline = percentileOfSorted(sortedBpm, hrOnlyAnchorPercentile) else {
            traceSink?(GateTrace.hrOnlyLine(day: day, anchorBpm: nil, bandBpm: nil, hrP50: nil, hrP90: nil,
                                            epochs: 0, runs: 0,
                                            mergedRuns: 0, sleepRuns: 0, longestSleepMin: 0,
                                            staged: 0, kept: 0, minSleepMin: minMinutes))
            return []
        }
        let rrS = rr.sorted { $0.ts < $1.ts }
        var out: [SleepSession] = []

        let rawRuns = hrOnlySleepRuns(hrS, baseline: baseline)
        let merged = mergePeriods(rawRuns)
        var staged = 0
        var longestSleepS = 0
        for p in merged {
            if p.stage != "sleep" { continue }
            longestSleepS = max(longestSleepS, p.end - p.start)
            if (p.end - p.start) < minMinutes * 60 { continue }
            let stages = SleepStagerV2.stageSession(start: p.start, end: p.end, grav: [],
                                                    hr: hrS, rr: rrS, resp: resp)
            staged += 1
            if stages.isEmpty { continue }

            out.append(SleepSession(start: p.start, end: p.end,
                                    efficiency: efficiency(start: p.start, end: p.end, stages: stages),
                                    stages: stages,
                                    restingHR: sessionRestingHR(start: p.start, end: p.end, hr: hrS),
                                    avgHRV: sessionAvgHRV(start: p.start, end: p.end, rr: rrS),
                                    hrOnly: true))
        }
        traceSink?(GateTrace.hrOnlyLine(
            day: day,
            anchorBpm: baseline,
            bandBpm: baseline * hrOnlyBandMult,

            hrP50: percentileOfSorted(sortedBpm, 0.50),
            hrP90: percentileOfSorted(sortedBpm, 0.90),

            epochs: distinctEpochs(hrS),
            runs: rawRuns.count,
            mergedRuns: merged.count,
            sleepRuns: merged.filter { $0.stage == "sleep" }.count,
            longestSleepMin: longestSleepS / 60,
            staged: staged,
            kept: out.count,
            minSleepMin: minMinutes))
        return out
    }

    static func mergePeriods(_ periods: [Period], mergeMinutes: Int = mergeMin) -> [Period] {
        if periods.isEmpty { return [] }
        var pending = periods
        let thresholdS = mergeMinutes * 60
        let maxGapS = maxGapMin * 60
        var merged: [Period] = []
        var i = 0
        while i < pending.count {
            let current = pending[i]
            let tooShort = (current.end - current.start) < thresholdS
            if !tooShort { merged.append(current); i += 1; continue }

            let hasPrev = i > 0 && !merged.isEmpty
            let hasNext = i + 1 < pending.count
            let prevReachable = hasPrev && current.start - merged[merged.count - 1].end <= maxGapS
            let nextReachable = hasNext && pending[i + 1].start - current.end <= maxGapS
            if (hasPrev || hasNext) && !prevReachable && !nextReachable {
                merged.append(current)
                i += 1
                continue
            }
            let bridgesSame = prevReachable && nextReachable && pending[i - 1].stage == pending[i + 1].stage

            if bridgesSame {
                let prev = merged.removeLast()
                merged.append(Period(stage: prev.stage, start: prev.start, end: pending[i + 1].end))
                i += 2
            } else if nextReachable {
                pending[i + 1] = Period(stage: pending[i + 1].stage,
                                        start: current.start, end: pending[i + 1].end)
                i += 1
            } else if prevReachable {
                let prev = merged.removeLast()
                merged.append(Period(stage: prev.stage, start: prev.start, end: current.end))
                i += 1
            } else {
                i += 1
            }
        }
        return merged
    }

    struct SparseBridgeAttempt: Equatable, Sendable {

        let gapMin: Int

        let activeMin: Int

        let activeCapMin: Int

        let hrInSleepBand: Bool

        let bridged: Bool

        let reason: String
    }

    static func isFragmentedToNothing(_ sleepRunSpansS: [Int], minSleepS: Int) -> Bool {
        sleepRunSpansS.count >= 2
            && !sleepRunSpansS.contains { $0 >= minSleepS }
            && sleepRunSpansS.reduce(0, +) >= minSleepS
    }

    static func bridgeSparseSleepTraced(_ periods: [Period], sparse: Bool, hr: [HRSample],
                                        baseline: Double?) -> ([Period], [SparseBridgeAttempt]) {
        if !sparse || periods.isEmpty { return (periods, []) }
        let bridgeGapS = sparseBridgeGapMin * 60
        let activeMaxS = sparseBridgeActiveMaxMin * 60
        let activeMaxInBandS = sparseBridgeActiveMaxInBandMin * 60
        var out: [Period] = []
        var attempts: [SparseBridgeAttempt] = []

        func consider(_ left: Period, _ right: Period, activeS: Int,
                      dropTrailing: Bool, activeMaxS: Int, activeMaxInBandS: Int = 0) -> Bool {
            let gap = right.start - left.end
            let inBand = hrSleepBandAcross(left.end, right.start, hr: hr, baseline: baseline)

            let activeCapS = inBand ? max(activeMaxS, activeMaxInBandS) : activeMaxS
            let reason: String
            if gap < 0 { reason = "overlap" }
            else if gap > bridgeGapS { reason = "gapTooLong" }
            else if activeS > activeCapS { reason = "activeTooLong" }
            else if !inBand { reason = "hrOutOfBand" }
            else { reason = "bridged" }
            let bridged = reason == "bridged"
            attempts.append(SparseBridgeAttempt(gapMin: gap / 60, activeMin: activeS / 60,
                                                activeCapMin: activeCapS / 60,
                                                hrInSleepBand: inBand, bridged: bridged, reason: reason))
            guard bridged else { return false }
            if dropTrailing { out.removeLast() }
            out[out.count - 1] = Period(stage: "sleep", start: left.start, end: right.end)
            return true
        }

        for p in periods {
            if p.stage == "sleep" {

                if let last = out.last, last.stage == "sleep" {
                    if consider(last, p, activeS: 0, dropTrailing: false, activeMaxS: 0) { continue }
                }

                if out.count >= 2, let last = out.last, last.stage == "active",
                   out[out.count - 2].stage == "sleep" {
                    let prev = out[out.count - 2]
                    if consider(prev, p, activeS: last.end - last.start,
                                dropTrailing: true, activeMaxS: activeMaxS,
                                activeMaxInBandS: activeMaxInBandS) { continue }
                }
            }
            out.append(p)
        }
        return (out, attempts)
    }

    public static let shortStirBridgeMaxMin: Int = 20

    static func bridgeShortStirs(_ periods: [Period], hr: [HRSample], baseline: Double?,
                                 bandSleepState: [(ts: Int, state: Int)]) -> [Period] {
        var out: [Period] = []
        for p in periods {
            if p.stage == "sleep", out.count >= 2, let stir = out.last, stir.stage == "active",
               out[out.count - 2].stage == "sleep",
               stir.end - stir.start <= shortStirBridgeMaxMin * 60,
               hrSleepBandAcross(stir.start, stir.end, hr: hr, baseline: baseline),
               bandUpCut(start: stir.start, end: stir.end, bandSleepState: bandSleepState, hr: hr) == nil {
                out.removeLast()
                out[out.count - 1] = Period(stage: "sleep", start: out[out.count - 1].start, end: p.end)
                continue
            }
            out.append(p)
        }
        return out
    }

    static func bridgeSparseSleep(_ periods: [Period], sparse: Bool,
                                  hr: [HRSample], baseline: Double?) -> [Period] {
        bridgeSparseSleepTraced(periods, sparse: sparse, hr: hr, baseline: baseline).0
    }

    static func rowsBetween<T>(_ rows: [T], start: Int, end: Int, ts: (T) -> Int) -> [T] {
        rows.filter { ts($0) >= start && ts($0) <= end }
    }

    static func hrBaseline(_ hr: [HRSample]) -> Double? {
        let vals = hr.map { Double($0.bpm) }
        guard !vals.isEmpty else { return nil }
        return HRVAnalyzer.median(vals)
    }

    static func confirmSleepWithHR(_ p: Period, hr: [HRSample], baseline: Double?,
                                   grav: [GravitySample] = [], sleepHRBaseline: Double? = nil) -> Bool {
        let effBaseline = sleepHRBaseline ?? baseline
        guard let effBaseline = effBaseline else { return true }
        let seg = rowsBetween(hr, start: p.start, end: p.end) { $0.ts }
        if seg.count < hrRefineMinSamples { return true }

        let medHR = HRVAnalyzer.median(seg.map { Double($0.bpm) })
        let mult = runIsDeeplyQuiescent(p, grav: grav) ? quiescentHRSleepMult : hrSleepBaselineMult
        return medHR <= effBaseline * mult
    }

    public static let quiescentHRSleepMult: Double = 1.30

    public static let quiescentPostureVarG2: Double = 0.05

    public static let quiescentStableFrac: Double = 0.90

    public static let quiescentMinStableMinutes: Int = 20

    static func runIsDeeplyQuiescent(_ p: Period, grav: [GravitySample]) -> Bool {
        if grav.isEmpty || p.end <= p.start { return false }
        var byMinute: [Int: [GravitySample]] = [:]
        for g in grav where g.ts >= p.start && g.ts < p.end { byMinute[g.ts / 60, default: []].append(g) }
        var judged = 0, stable = 0
        for (_, samples) in byMinute {
            guard let v = posturVarianceG2(samples) else { continue }
            judged += 1
            if v < quiescentPostureVarG2 { stable += 1 }
        }
        guard judged >= quiescentMinStableMinutes else { return false }
        return Double(stable) / Double(judged) >= quiescentStableFrac
    }

    static func posturVarianceG2(_ samples: [GravitySample]) -> Double? {
        guard samples.count >= 2 else { return nil }
        let n = Double(samples.count)
        var sx = 0.0, sy = 0.0, sz = 0.0
        for s in samples { sx += s.x; sy += s.y; sz += s.z }
        let mx = sx / n, my = sy / n, mz = sz / n
        var sumSq = 0.0
        for s in samples {
            let dx = s.x - mx, dy = s.y - my, dz = s.z - mz
            sumSq += dx * dx + dy * dy + dz * dz
        }
        return sumSq / n
    }

    public static let adaptiveBaselineFloor: Double = 40.0
    public static func adaptiveOvernightHRBaseline(recentOvernightMedians: [Double]) -> Double? {
        let vals = recentOvernightMedians.filter { $0.isFinite && $0 > 0 }
        guard !vals.isEmpty else { return nil }
        return max(adaptiveBaselineFloor, HRVAnalyzer.median(vals))
    }

    static func isDaytimeCenter(_ p: Period, tzOffsetSeconds: Int) -> Bool {

        let center = p.start + (p.end - p.start) / 2
        let local = center + tzOffsetSeconds
        let secOfDay = ((local % secondsPerDay) + secondsPerDay) % secondsPerDay
        let hour = secOfDay / 3_600
        return hourInBand(hour, start: daytimeBandStartHour, end: daytimeBandEndHour)
    }

    static func hourInBand(_ hour: Int, start: Int, end: Int) -> Bool {
        start <= end ? (hour >= start && hour < end) : (hour >= start || hour < end)
    }

    static func isOvernightOnset(_ start: Int, tzOffsetSeconds: Int) -> Bool {
        let local = start + tzOffsetSeconds
        let secOfDay = ((local % secondsPerDay) + secondsPerDay) % secondsPerDay
        let hour = secOfDay / 3_600
        return !hourInBand(hour, start: daytimeBandStartHour, end: daytimeBandEndHour)
    }

    static func isEveningCenter(_ p: Period, tzOffsetSeconds: Int) -> Bool {
        let center = p.start + (p.end - p.start) / 2
        let secOfDay = ((center + tzOffsetSeconds) % secondsPerDay + secondsPerDay) % secondsPerDay
        return secOfDay / 3_600 >= eveningBandStartHour
    }

    static func followingNightStart(after p: Period, runs: [Period]) -> Int? {
        let gap = nightContinuationGapMin * 60, window = eveningStillnessWindowMin * 60
        return runs.first { r in
            r.stage == "sleep" && r.start - p.end > gap && r.start - p.end <= window
                && (r.end - r.start) > (p.end - p.start)
        }?.start
    }

    static func passesEveningStillnessGuard(_ p: Period, restingHR: Int?, baseline: Double?, nightStart: Int?,
                                            bandSleepState: [(ts: Int, state: Int)] = []) -> Bool {
        guard nightStart != nil else { return true }
        if !passesDaytimeGuard(p, restingHR: restingHR, baseline: baseline) { return false }
        if bandStateConfirmsAsleep(p, bandSleepState: bandSleepState) { return true }
        guard let baseline = baseline, let resting = restingHR else { return false }
        return Double(resting) <= baseline * morningReonsetRestingHRMult
    }

    static func passesDaytimeGuard(_ p: Period, restingHR: Int?, baseline: Double?) -> Bool {
        let daytimeMinSleepS = daytimeMinSleepMin * 60
        if (p.end - p.start) < daytimeMinSleepS { return false }
        guard let baseline = baseline, let resting = restingHR else { return false }
        return Double(resting) <= baseline * daytimeRestingHRMult
    }

    static func passesMorningStillnessGuard(_ p: Period, restingHR: Int?, baseline: Double?,
                                            morningWakeEnd: Int?,
                                            bandSleepState: [(ts: Int, state: Int)] = []) -> Bool {

        guard let wakeEnd = morningWakeEnd, p.start >= wakeEnd,
              (p.start - wakeEnd) <= morningStillnessWindowMin * 60 else {
            return passesDaytimeGuard(p, restingHR: restingHR, baseline: baseline)
        }

        if !passesDaytimeGuard(p, restingHR: restingHR, baseline: baseline) { return false }

        if bandStateConfirmsAsleep(p, bandSleepState: bandSleepState) { return true }

        guard let baseline = baseline, let resting = restingHR else { return false }
        return Double(resting) <= baseline * morningReonsetRestingHRMult
    }

    static func bandStateConfirmsAsleep(_ p: Period, bandSleepState: [(ts: Int, state: Int)]) -> Bool {
        let inBlock = bandSleepState.filter { $0.ts >= p.start && $0.ts <= p.end }
        guard !inBlock.isEmpty else { return false }
        let asleep = inBlock.reduce(0) { $0 + ($1.state == bandStateAsleep ? 1 : 0) }
        return Double(asleep) / Double(inBlock.count) >= morningReonsetBandAsleepFrac
    }

    public static let bandStateUp: Int = 3

    public static let bandUpMinRunS: Int = 120

    static let bandUpMaxGapS: Int = 10

    static let bandUpReturnAsleepS: Int = 120

    static let bandUpReturnSustainedS: Int = 3_600

    static let bandUpHRRiseBpm: Double = 5
    static let bandUpHRAfterS: Int = 300
    static let bandUpHRBeforeS: Int = 1_800
    static let bandUpHRGuardS: Int = 120

    static func hrConfirmsUp(at ts: Int, hr: [HRSample]) -> Bool {
        guard let before = medianBPM(hr, ts - bandUpHRBeforeS, ts - bandUpHRGuardS),
              let after = medianBPM(hr, ts, ts + bandUpHRAfterS) else { return true }
        return after - before >= bandUpHRRiseBpm
    }

    static func medianBPM(_ hr: [HRSample], _ from: Int, _ to: Int) -> Double? {
        let v = hr.filter { $0.ts >= from && $0.ts < to && $0.bpm > 25 && $0.bpm < 230 }
            .map { Double($0.bpm) }.sorted()
        return v.count >= 30 ? v[v.count / 2] : nil
    }

    static let bandUpMoveWindowS: Int = 900
    static let bandUpMoveG: Double = 0.05
    static let bandUpMoveShare: Double = 0.12

    static func moveConfirmsUp(at ts: Int, grav: [GravitySample]) -> Bool {
        let motion = grav.filter { $0.ts >= ts && $0.ts < ts + bandUpMoveWindowS }.compactMap(\.dynAccel)
        guard motion.count >= bandUpMoveWindowS / 3 else { return false }
        return Double(motion.filter { $0 > bandUpMoveG }.count) / Double(motion.count) >= bandUpMoveShare
    }

    static func upConfirmed(at ts: Int, hr: [HRSample], grav: [GravitySample]) -> Bool {
        hrConfirmsUp(at: ts, hr: hr) || moveConfirmsUp(at: ts, grav: grav)
    }

    static let bandReturnHRS: Int = 600

    static func hrConfirmsReturn(up: Int, asleep: Int, hr: [HRSample], sleptFrom: Int? = nil) -> Bool {
        guard let awake = medianBPM(hr, up, asleep),
              let back = medianBPM(hr, asleep, asleep + bandReturnHRS) else { return true }
        if back <= awake { return true }
        guard let from = sleptFrom, up - from >= bandUpReturnSustainedS,
              let slept = medianBPM(hr, from, up) else { return false }
        return back <= slept
    }

    static func bandUpCut(start: Int, end: Int, bandSleepState: [(ts: Int, state: Int)],
                          hr: [HRSample] = [], grav: [GravitySample] = []) -> Int? {
        let inRun = bandSleepState.filter { $0.ts > start && $0.ts <= end }.sorted { $0.ts < $1.ts }
        guard !inRun.isEmpty else { return nil }
        let hrNear = hr.filter { $0.ts >= start - bandUpHRBeforeS && $0.ts <= end + bandReturnHRS }
        let gravNear = grav.filter { $0.ts >= start && $0.ts <= end + bandUpMoveWindowS }
        var cut: Int? = nil
        var rejected: Int? = nil
        var upStart: Int? = nil, upPrev = 0
        var asleepAfterCut = 0, asleepPrev: Int? = nil
        var asleepStart: Int? = nil, rejectedReturn: Int? = nil
        for s in inRun {
            if s.state == bandStateUp {
                if upStart != nil, s.ts - upPrev > bandUpMaxGapS { upStart = nil }
                if upStart == nil { upStart = s.ts }
                upPrev = s.ts

                if cut == nil, let u = upStart, upPrev - u >= bandUpMinRunS, rejected != u {
                    if upConfirmed(at: u, hr: hrNear, grav: gravNear) {
                        cut = u
                        asleepAfterCut = 0
                    } else {
                        rejected = u
                    }
                }
                asleepPrev = nil
            } else {
                upStart = nil
                if cut != nil, s.state == bandStateAsleep {
                    if let a = asleepPrev, s.ts - a <= bandUpMaxGapS { asleepAfterCut += s.ts - a } else { asleepStart = s.ts }
                    asleepPrev = s.ts
                    if asleepAfterCut >= bandUpReturnAsleepS, let c = cut, let a0 = asleepStart, rejectedReturn != a0 {
                        if hrConfirmsReturn(up: c, asleep: a0, hr: hrNear, sleptFrom: start) { cut = nil } else { rejectedReturn = a0 }
                        asleepAfterCut = 0
                    }
                    if let a0 = asleepStart, s.ts - a0 >= bandUpReturnSustainedS { cut = nil }
                } else {
                    asleepPrev = nil
                }
            }
        }
        return cut
    }

    static let bandUpLeadInS: Int = 600

    static let bandUpSettleS: Int = 300

    static func applyBandUpWake(_ stages: [StageSegment], start: Int, end: Int,
                                bandSleepState: [(ts: Int, state: Int)],
                                hr: [HRSample], grav: [GravitySample]) -> [StageSegment] {
        guard !bandSleepState.isEmpty, !stages.isEmpty, end > start else { return stages }
        let band = bandSleepState.filter { $0.ts > start && $0.ts < end }.sorted { $0.ts < $1.ts }

        var runs: [(from: Int, to: Int)] = []
        var runStart: Int? = nil, prev = 0
        for s in band {
            if s.state == bandStateUp {
                if let r = runStart, s.ts - prev > bandUpMaxGapS { runs.append((r, prev)); runStart = nil }
                if runStart == nil { runStart = s.ts }
                prev = s.ts
            } else if let r = runStart {
                runs.append((r, prev)); runStart = nil
            }
        }
        if let r = runStart { runs.append((r, prev)) }
        runs = runs.filter { $0.to - $0.from >= bandUpMinRunS }
        guard !runs.isEmpty else { return stages }

        let moves = grav.filter { ($0.dynAccel ?? 0) > bandUpMoveG }.map(\.ts).sorted()
        var spans: [(from: Int, to: Int)] = []
        for run in runs {

            var asleep = 0, last: Int? = nil
            for s in band where s.ts > run.to {
                if s.state == bandStateAsleep {
                    if let l = last, s.ts - l <= bandUpMaxGapS { asleep += s.ts - l }
                    last = s.ts
                    if asleep >= bandUpReturnAsleepS { break }
                } else { last = nil }
            }
            guard asleep >= bandUpReturnAsleepS else { continue }
            let u = run.from
            let rise: Bool = {
                guard let before = medianBPM(hr, u - bandUpLeadInS - bandUpHRBeforeS, u - bandUpLeadInS),
                      let after = medianBPM(hr, u, u + bandUpHRAfterS) else { return false }
                return after - before >= bandUpHRRiseBpm
            }()
            let window = grav.filter { $0.ts >= u - bandUpLeadInS && $0.ts < u + bandUpMoveWindowS }.compactMap(\.dynAccel)
            let moving = window.count >= bandUpMoveWindowS / 3
                && Double(window.filter { $0 > bandUpMoveG }.count) / Double(window.count) >= bandUpMoveShare
            guard rise || moving else { continue }

            var from = u, to = run.to
            if let first = moves.firstIndex(where: { $0 >= u - bandUpSettleS }), moves[first] <= run.to {
                var i = first
                from = min(u, moves[i])
                while i > 0, moves[i - 1] >= u - bandUpLeadInS - bandUpSettleS, from - moves[i - 1] <= bandUpSettleS {
                    i -= 1; from = moves[i]
                }
                var j = first
                while j + 1 < moves.count, moves[j + 1] <= run.to, moves[j + 1] - moves[j] <= bandUpSettleS { j += 1 }
                to = max(moves[j], u + bandUpMinRunS)
            }
            spans.append((max(from, start), min(to, end)))
        }
        guard !spans.isEmpty else { return stages }

        let n = Int((Double(end - start) / epochS).rounded(.up))
        func epochStart(_ i: Int) -> Int { start + Int(Double(i) * epochS) }
        var labels = (0..<n).map { i -> String in
            let t = epochStart(i)
            return (stages.first(where: { $0.start <= t && t < $0.end }) ?? stages.last!).stage
        }
        guard let onset = labels.firstIndex(where: { $0 != "wake" }),
              let final = labels.lastIndex(where: { $0 != "wake" }), onset < final else { return stages }
        var changed = false
        for i in onset...final where labels[i] != "wake" {
            let t = epochStart(i)
            if spans.contains(where: { t + Int(epochS) > $0.from && t < $0.to }) { labels[i] = "wake"; changed = true }
        }
        guard changed else { return stages }
        var out: [StageSegment] = []
        for i in 0..<n {
            let segEnd = i == n - 1 ? end : epochStart(i + 1)
            if let l = out.last, l.stage == labels[i] { out[out.count - 1].end = segEnd }
            else { out.append(StageSegment(start: epochStart(i), end: segEnd, stage: labels[i])) }
        }
        return out
    }

    public static let bandStateWakeVetoEnabled: Bool = true

    public static let bandStateWakeVetoCutoffTs: Int = 0

    static let bandVetoRecoverStage: String = "light"

    static func bandVetoShadowLine(startTs: Int, recoveredMin: Double, rawEff: Double, shadowEff: Double) -> String {
        "bandVeto(shadow): startTs=\(startTs) recoveredMin=\(Int(recoveredMin.rounded())) "
            + "eff \(Int((rawEff * 100).rounded()))%->\(Int((shadowEff * 100).rounded()))%"
    }

    public static func applyStrapEvidence(_ stages: [StageSegment], start: Int, end: Int,
                                          hr: [HRSample], grav: [GravitySample],
                                          bandSleepState: [(ts: Int, state: Int)],
                                          alarmRings: [Int] = []) -> [StageSegment] {
        let vetoed = applyBandStateWakeVeto(stages, start: start, end: end, bandSleepState: bandSleepState)
        let woken = applyBandUpWake(vetoed, start: start, end: end, bandSleepState: bandSleepState,
                                    hr: hr, grav: grav)
        let refined = InBedWake.refine(woken, start: start, end: end, hr: hr, grav: grav,
                                       bandSleepState: bandSleepState)
        return AlarmWake.apply(refined, start: start, end: end, grav: grav, rings: alarmRings)
    }

    static func applyBandStateWakeVeto(_ stages: [StageSegment], start: Int, end: Int,
                                       bandSleepState: [(ts: Int, state: Int)],
                                       enabled: Bool = bandStateWakeVetoEnabled,
                                       cutoffTs: Int = bandStateWakeVetoCutoffTs) -> [StageSegment] {
        guard enabled, !bandSleepState.isEmpty, !stages.isEmpty, end > start else {
            return stages
        }

        if cutoffTs > 0, start < cutoffTs { return stages }

        let states = sessionEpochSleepState(start: start, end: end, sleepState: bandSleepState)
        if states.isEmpty { return stages }
        let n = states.count

        func epochStart(_ i: Int) -> Int { start + Int(Double(i) * epochS) }
        var labels = [String](repeating: "wake", count: n)
        for i in 0..<n {
            let t = epochStart(i)
            if let seg = stages.first(where: { $0.start <= t && t < $0.end })
                ?? stages.first(where: { $0.start <= t && t <= $0.end }) {
                labels[i] = seg.stage
            }
        }

        guard let onset = labels.firstIndex(where: { $0 != "wake" }),
              let finalWake = labels.lastIndex(where: { $0 != "wake" }), onset <= finalWake else {
            return stages
        }
        var changed = false
        for i in onset...finalWake where labels[i] == "wake" && states[i] == bandStateAsleep {
            labels[i] = bandVetoRecoverStage
            changed = true
        }
        if !changed { return stages }

        var out: [StageSegment] = []
        for i in 0..<n {
            let segStart = epochStart(i)
            let segEnd = (i == n - 1) ? end : epochStart(i + 1)
            if let last = out.last, last.stage == labels[i] {
                out[out.count - 1].end = segEnd
            } else {
                out.append(StageSegment(start: segStart, end: segEnd, stage: labels[i]))
            }
        }
        if !out.isEmpty { out[out.count - 1].end = end }
        return out
    }

    static func offWristHRGapSpans(_ p: Period, hr: [HRSample]) -> [(start: Int, end: Int)] {
        if hr.isEmpty || p.end <= p.start { return [] }

        let sortedAll = hr.sorted { $0.ts < $1.ts }
        let streamSpan = sortedAll[sortedAll.count - 1].ts - sortedAll[0].ts
        if streamSpan >= hrDenseSpacingS && hr.count < streamSpan / hrDenseSpacingS { return [] }
        let gapS = offWristHRGapMin * 60
        let seg = hr.filter { $0.ts >= p.start && $0.ts <= p.end }.sorted { $0.ts < $1.ts }

        if seg.isEmpty { return (p.end - p.start) >= gapS ? [(start: p.start, end: p.end)] : [] }
        var spans: [(start: Int, end: Int)] = []

        if seg[0].ts - p.start >= gapS { spans.append((start: p.start, end: seg[0].ts)) }

        for i in 1..<seg.count where seg[i].ts - seg[i - 1].ts >= gapS {
            spans.append((start: seg[i - 1].ts, end: seg[i].ts))
        }

        if p.end - seg[seg.count - 1].ts >= gapS { spans.append((start: seg[seg.count - 1].ts, end: p.end)) }
        return spans
    }

    static func offWristFraction(_ p: Period, hr: [HRSample], wristOff: [(start: Int, end: Int)]) -> Double {
        let dur = p.end - p.start
        if dur <= 0 { return 0 }

        var spans = offWristHRGapSpans(p, hr: hr)
        for w in wristOff {
            let s = max(w.start, p.start), e = min(w.end, p.end)
            if e > s { spans.append((start: s, end: e)) }
        }
        if spans.isEmpty { return 0 }

        spans.sort { $0.start < $1.start }
        var covered = 0, curStart = spans[0].start, curEnd = spans[0].end
        for sp in spans.dropFirst() {
            if sp.start <= curEnd {
                curEnd = max(curEnd, sp.end)
            } else {
                covered += curEnd - curStart
                curStart = sp.start; curEnd = sp.end
            }
        }
        covered += curEnd - curStart
        return Double(covered) / Double(dur)
    }

    static func offWristUnion(_ p: Period, hr: [HRSample], wristOff: [(start: Int, end: Int)]) -> [(start: Int, end: Int)] {
        var spans = offWristHRGapSpans(p, hr: hr)
        for w in wristOff {
            let s = max(w.start, p.start), e = min(w.end, p.end)
            if e > s { spans.append((start: s, end: e)) }
        }
        if spans.isEmpty { return [] }
        spans.sort { $0.start < $1.start }
        var out: [(start: Int, end: Int)] = []
        var cur = spans[0]
        for sp in spans.dropFirst() {
            if sp.start <= cur.end { cur.end = max(cur.end, sp.end) } else { out.append(cur); cur = sp }
        }
        out.append(cur)
        return out
    }

    static func trimOffWrist(_ runs: [Period], hr: [HRSample], wristOff: [(start: Int, end: Int)],
                             passesEarlierGates: (Period) -> Bool) -> [Period] {
        var out: [Period] = []
        for p in runs {
            guard p.stage == "sleep", passesEarlierGates(p) else { out.append(p); continue }
            let frac = offWristFraction(p, hr: hr, wristOff: wristOff)
            guard frac > 0, frac < maxOffWristSleepFraction else { out.append(p); continue }

            let gapS = offWristHRGapMin * 60
            let cuts = offWristUnion(p, hr: hr, wristOff: wristOff).filter {
                $0.start <= p.start || $0.end >= p.end || ($0.end - $0.start) >= gapS
            }
            guard !cuts.isEmpty else { out.append(p); continue }
            var cursor = p.start
            for span in cuts {
                if span.start > cursor { out.append(Period(stage: p.stage, start: cursor, end: span.start)) }
                cursor = max(cursor, span.end)
            }
            if p.end > cursor { out.append(Period(stage: p.stage, start: cursor, end: p.end)) }
        }
        return out
    }

    public static func detectSleep(hr: [HRSample] = [],
                                   rr: [RRInterval] = [],
                                   resp: [RespSample] = [],
                                   gravity: [GravitySample],
                                   tzOffsetSeconds: Int = 0,
                                   wristOff: [(start: Int, end: Int)] = [],
                                   bandSleepState: [(ts: Int, state: Int)] = [],
                                   useSleepStagerV2: Bool = false,
                                   sleepHRBaseline: Double? = nil,
                                   alarmRings: [Int] = [],
                                   traceSink: ((String) -> Void)? = nil) -> [SleepSession] {

        if let traceSink {
            return detectSleepUncached(hr: hr, rr: rr, resp: resp, gravity: gravity,
                                       tzOffsetSeconds: tzOffsetSeconds, wristOff: wristOff,
                                       bandSleepState: bandSleepState, useSleepStagerV2: useSleepStagerV2,
                                       sleepHRBaseline: sleepHRBaseline, alarmRings: alarmRings,
                                       traceSink: traceSink)
        }

        let key = DetectKey(
            grav: StreamFingerprint.of(gravity, ts: { $0.ts }, quant: {
                StreamFingerprint.gravityQuant(x: $0.x, y: $0.y, z: $0.z)
            }),
            hr: StreamFingerprint.of(hr, ts: { $0.ts }, quant: { Int($0.bpm) }),
            rr: StreamFingerprint.of(rr, ts: { $0.ts }, quant: { Int($0.rrMs) }),
            resp: StreamFingerprint.of(resp, ts: { $0.ts }, quant: { $0.raw }),
            tz: tzOffsetSeconds,
            wristOff: StreamFingerprint.of(wristOff, ts: { $0.start }, quant: { $0.end }),
            band: StreamFingerprint.of(bandSleepState, ts: { $0.ts }, quant: { $0.state }),
            v2: useSleepStagerV2,
            sleepHRBaseline: sleepHRBaseline,
            alarmRings: alarmRings)
        return detectSleepCache.value(key) {
            detectSleepUncached(hr: hr, rr: rr, resp: resp, gravity: gravity,
                                tzOffsetSeconds: tzOffsetSeconds, wristOff: wristOff,
                                bandSleepState: bandSleepState, useSleepStagerV2: useSleepStagerV2,
                                sleepHRBaseline: sleepHRBaseline, alarmRings: alarmRings, traceSink: nil)
        }
    }

    private struct DetectKey: Hashable {
        let grav: StreamFingerprint; let hr: StreamFingerprint
        let rr: StreamFingerprint; let resp: StreamFingerprint
        let tz: Int
        let wristOff: StreamFingerprint; let band: StreamFingerprint
        let v2: Bool
        let sleepHRBaseline: Double?
        let alarmRings: [Int]
    }

    private static let detectSleepCache = AnalyticsMemoCache<DetectKey, [SleepSession]>(capacity: 40)

    private static func detectSleepUncached(hr: [HRSample],
                                            rr: [RRInterval],
                                            resp: [RespSample],
                                            gravity: [GravitySample],
                                            tzOffsetSeconds: Int,
                                            wristOff: [(start: Int, end: Int)],
                                            bandSleepState: [(ts: Int, state: Int)],
                                            useSleepStagerV2: Bool,
                                            sleepHRBaseline: Double? = nil,
                                            alarmRings: [Int] = [],
                                            traceSink: ((String) -> Void)? = nil) -> [SleepSession] {
        let grav = gravity.sorted { $0.ts < $1.ts }
        if grav.count < 2 { return [] }

        let hrS = hr.sorted { $0.ts < $1.ts }
        let rrS = rr.sortedByTsStable()
        let respS = resp.sorted { $0.ts < $1.ts }

        let baseline = hrBaseline(hrS)

        let sparse = isGravitySparse(grav, hr: hrS)

        let deltas = gravityDeltas(grav)
        let flags = classifyStill(grav, deltas)
        var runs = buildRuns(grav, flags, sparse: sparse, hr: hrS, baseline: baseline)
        runs = mergePeriods(runs)
        let minSleepS = minSleepMin * 60

        let fragmentedToNothing = isFragmentedToNothing(
            runs.filter { $0.stage == "sleep" }.map { $0.end - $0.start }, minSleepS: minSleepS)
        let bridgeEnabled = sparse || fragmentedToNothing

        let runsBeforeBridge = traceSink == nil ? 0 : runs.filter { $0.stage == "sleep" }.count

        let bridgeResult = bridgeSparseSleepTraced(runs, sparse: bridgeEnabled, hr: hrS, baseline: baseline)
        let bridgeAttempts = bridgeResult.1
        runs = bridgeResult.0
        if !bridgeEnabled {
            runs = bridgeShortStirs(runs, hr: hrS, baseline: baseline, bandSleepState: bandSleepState)
        }

        if let traceSink, bridgeEnabled {
            let runsAfterBridge = runs.filter { $0.stage == "sleep" }.count

            traceSink(GateTrace.runLine(index: -1, startTs: 0, endTs: 0,
                verdict: runsAfterBridge < runsBeforeBridge ? .kept : .dropped, gate: "sparseBridge",
                detail: "sparse=\(sparse) fragmentedToNothing=\(fragmentedToNothing) "
                    + "gapMin=\(sparseBridgeGapMin) runsBefore=\(runsBeforeBridge) runsAfter=\(runsAfterBridge)"))

            if bridgeAttempts.isEmpty {
                traceSink(GateTrace.runLine(index: -1, startTs: 0, endTs: 0, verdict: .dropped,
                    gate: "sparseBridge",
                    detail: "no candidate pairs (one sleep run, or fragments split by consecutive active runs)"))
            }
            for (i, a) in bridgeAttempts.enumerated() {
                traceSink(GateTrace.runLine(index: -1, startTs: 0, endTs: 0,
                    verdict: a.bridged ? .kept : .dropped, gate: "sparseBridgePair",
                    detail: "pair=\(i) gapMin=\(a.gapMin) activeMin=\(a.activeMin) activeCapMin=\(a.activeCapMin) "
                        + "hrInSleepBand=\(a.hrInSleepBand) reason=\(a.reason)"))
            }
        }

        runs = trimOffWrist(runs, hr: hrS, wristOff: wristOff) { p in
            (p.end - p.start) > minSleepS && (p.end - p.start) <= maxMainSleepSpanS
                && confirmSleepWithHR(p, hr: hrS, baseline: baseline, grav: grav, sleepHRBaseline: sleepHRBaseline)
        }
        var sessions: [SleepSession] = []

        let continuationGapS = nightContinuationGapMin * 60
        var chainPrevEnd: Int? = nil
        var chainFromOvernight = false

        var runIndex = -1

        var sleepRunsSeen = 0
        var minSleepDrops = 0
        var firstSleepStart = Int.max
        var lastSleepEnd = 0
        for var p in runs {
            if p.stage != "sleep" { continue }

            if let up = bandUpCut(start: p.start, end: p.end, bandSleepState: bandSleepState, hr: hrS, grav: grav) {
                p.end = up
            }
            runIndex += 1
            sleepRunsSeen += 1
            firstSleepStart = min(firstSleepStart, p.start)
            lastSleepEnd = max(lastSleepEnd, p.end)
            let spanMin = (p.end - p.start) / 60
            if (p.end - p.start) <= minSleepS {

                let continuesAccepted = chainPrevEnd.map { p.start - $0 <= continuationGapS } ?? false
                guard continuesAccepted else {
                    minSleepDrops += 1
                    traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                        verdict: .dropped, gate: "minSleepMin",
                        detail: "spanMin=\(spanMin) minSleepMin=\(minSleepMin)"))
                    continue
                }
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .kept, gate: "minSleepMinTail",
                    detail: "spanMin=\(spanMin) minSleepMin=\(minSleepMin) "
                        + "gapMin=\((p.start - (chainPrevEnd ?? p.start)) / 60) "
                        + "continuationGapMin=\(nightContinuationGapMin)"))
            }

            if (p.end - p.start) > maxMainSleepSpanS {
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .dropped, gate: "maxMainSleepSpanS",
                    detail: "spanMin=\(spanMin) maxMainSleepSpanMin=\(maxMainSleepSpanS / 60)"))
                continue
            }
            if !confirmSleepWithHR(p, hr: hrS, baseline: baseline, grav: grav, sleepHRBaseline: sleepHRBaseline) {
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .dropped, gate: "hrConfirm",
                    detail: "hrSleepBaselineMult=\(hrSleepBaselineMult) baseline=\(baseline.map { Int($0) } ?? -1)"))
                continue
            }

            let offFrac = offWristFraction(p, hr: hrS, wristOff: wristOff)
            if offFrac >= maxOffWristSleepFraction {
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .dropped, gate: "offWrist",
                    detail: "offWristFrac=\(round2(offFrac)) max=\(maxOffWristSleepFraction)"))
                continue
            }

            let resting = sessionRestingHR(start: p.start, end: p.end, hr: hrS)
            let continuesChain = chainPrevEnd.map { p.start - $0 <= continuationGapS } ?? false
            let isNightTail = continuesChain && chainFromOvernight

            let morningWakeEnd = chainFromOvernight ? chainPrevEnd : nil
            let isDaytime = isDaytimeCenter(p, tzOffsetSeconds: tzOffsetSeconds)

            let passesMorning = isDaytime
                ? passesMorningStillnessGuard(p, restingHR: resting, baseline: baseline,
                                              morningWakeEnd: morningWakeEnd,
                                              bandSleepState: bandSleepState)
                : true
            if isDaytime, !passesMorning, !isNightTail {
                let gateName = (morningWakeEnd != nil) ? "morningStillness" : "daytimeGuard"
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .dropped, gate: gateName,
                    detail: "daytime=true restingHR=\(resting ?? -1) baseline=\(baseline.map { Int($0) } ?? -1) nightTail=false"))
                continue
            }

            if !isDaytime, !isNightTail, isEveningCenter(p, tzOffsetSeconds: tzOffsetSeconds),
               let nightStart = followingNightStart(after: p, runs: runs),
               !passesEveningStillnessGuard(p, restingHR: resting, baseline: baseline, nightStart: nightStart,
                                            bandSleepState: bandSleepState) {
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .dropped, gate: "eveningStillness",
                    detail: "restingHR=\(resting ?? -1) baseline=\(baseline.map { Int($0) } ?? -1) "
                        + "nightGapMin=\((nightStart - p.end) / 60)"))
                continue
            }

            if InBedWake.strapNeverAsleep(bandSleepState, start: p.start, end: p.end) {
                traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                    verdict: .dropped, gate: "strapNeverAsleep", detail: "spanMin=\(spanMin)"))
                continue
            }
            let rawStages = useSleepStagerV2
                ? SleepStagerV2.stageSession(start: p.start, end: p.end, grav: grav,
                                             hr: hrS, rr: rrS, resp: respS)
                : stageSession(start: p.start, end: p.end, grav: grav,
                               hr: hrS, rr: rrS, resp: respS)

            let stages = applyStrapEvidence(rawStages, start: p.start, end: p.end, hr: hrS, grav: grav,
                                            bandSleepState: bandSleepState, alarmRings: alarmRings)
            let eff = efficiency(start: p.start, end: p.end, stages: stages)
            let avgHrv = sessionAvgHRV(start: p.start, end: p.end, rr: rrS)
            sessions.append(SleepSession(start: p.start, end: p.end, efficiency: eff,
                                         stages: stages, restingHR: resting, avgHRV: avgHrv))
            traceSink?(GateTrace.runLine(index: runIndex, startTs: p.start, endTs: p.end,
                verdict: .kept, gate: "accepted",
                detail: "spanMin=\(spanMin) eff=\(round2(eff)) restingHR=\(resting ?? -1) daytime=\(isDaytime)"))

            if let traceSink, !bandStateWakeVetoEnabled, !bandSleepState.isEmpty {

                let shadowStages = applyBandStateWakeVeto(rawStages, start: p.start, end: p.end,
                                                          bandSleepState: bandSleepState,
                                                          enabled: true, cutoffTs: 0)
                let shadowEff = efficiency(start: p.start, end: p.end, stages: shadowStages)
                let recoveredMin = (shadowEff - eff) * Double(p.end - p.start) / 60.0
                if recoveredMin >= 1.0 {
                    traceSink(bandVetoShadowLine(startTs: p.start, recoveredMin: recoveredMin,
                                                 rawEff: eff, shadowEff: shadowEff))
                }
            }

            if !continuesChain { chainFromOvernight = isOvernightOnset(p.start, tzOffsetSeconds: tzOffsetSeconds) }
            chainPrevEnd = p.end
        }
        sessions.sort { $0.start < $1.start }

        if let traceSink {
            let detectedSpanMin = lastSleepEnd > firstSleepStart ? (lastSleepEnd - firstSleepStart) / 60 : 0
            let survivingSpanMin = sessions.reduce(0) { $0 + ($1.end - $1.start) } / 60
            traceSink("sleep-detect summary: sleepRuns=\(sleepRunsSeen) droppedMinSleep=\(minSleepDrops) "
                + "kept=\(sessions.count) detectedSpanMin=\(detectedSpanMin) survivingSpanMin=\(survivingSpanMin) "
                + "sparse=\(sparse) grav=\(grav.count) hr=\(hrS.count)")
        }
        return sessions
    }

    static func efficiency(start: Int, end: Int, stages: [StageSegment]) -> Double {
        let inBed = Double(end - start)
        if inBed <= 0 { return 0 }
        let wake = stages.filter { SleepStageVocabulary.isWake($0.stage) }.reduce(0.0) { $0 + Double($1.end - $1.start) }
        let asleep = max(0.0, inBed - wake)
        return min(1.0, asleep / inBed)
    }

    static func onsetAndFinalWake(_ ckFlags: [Bool]) -> (Int, Int) {
        let n = ckFlags.count
        if n == 0 { return (0, 0) }
        var onset: Int? = nil
        var run = 0
        for (i, s) in ckFlags.enumerated() {
            run = s ? run + 1 : 0
            if run >= onsetPersistEpochs { onset = i - onsetPersistEpochs + 1; break }
        }
        var final: Int? = nil
        for i in stride(from: n - 1, through: 0, by: -1) where ckFlags[i] { final = i; break }
        let o = onset ?? 0
        var f = final ?? (n - 1)
        if f < o { f = n - 1 }
        return (o, f)
    }

    public static func stageSession(start: Int, end: Int, grav: [GravitySample],
                                    hr: [HRSample], rr: [RRInterval], resp: [RespSample]) -> [StageSegment] {

        let key = V1StageKey(
            start: start, end: end,
            grav: StreamFingerprint.of(grav, ts: { $0.ts }, quant: {
                StreamFingerprint.gravityQuant(x: $0.x, y: $0.y, z: $0.z)
            }),
            hr: StreamFingerprint.of(hr, ts: { $0.ts }, quant: { Int($0.bpm) }),
            rr: StreamFingerprint.of(rr, ts: { $0.ts }, quant: { Int($0.rrMs) }),
            resp: StreamFingerprint.of(resp, ts: { $0.ts }, quant: { $0.raw }))
        return stageSessionCache.value(key) {
            stageSessionUncached(start: start, end: end, grav: grav, hr: hr, rr: rr, resp: resp)
        }
    }

    private struct V1StageKey: Hashable {
        let start: Int; let end: Int
        let grav: StreamFingerprint; let hr: StreamFingerprint
        let rr: StreamFingerprint; let resp: StreamFingerprint
    }
    private static let stageSessionCache = AnalyticsMemoCache<V1StageKey, [StageSegment]>(capacity: 32)

    private static func stageSessionUncached(start: Int, end: Int, grav: [GravitySample],
                                             hr: [HRSample], rr: [RRInterval], resp: [RespSample]) -> [StageSegment] {
        let gSeg = rowsBetween(grav, start: start, end: end) { $0.ts }
        if gSeg.count < 2 { return [StageSegment(start: start, end: end, stage: "light")] }

        let gDeltas = gravityDeltas(gSeg)
        let gTimes = gSeg.map { $0.ts }

        let hrSeg = rowsBetween(hr, start: start, end: end) { $0.ts }
        let rrSeg = rowsBetween(rr, start: start, end: end) { $0.ts }
        let respSeg = rowsBetween(resp, start: start, end: end) { $0.ts }

        let grid = buildEpochGrid(start: Double(start), end: Double(end),
                                  gravTimes: gTimes, gravDeltas: gDeltas,
                                  hr: hrSeg, rr: rrSeg, resp: respSeg)
        if grid.nEpochs == 0 { return [StageSegment(start: start, end: end, stage: "light")] }

        let rescaled = rescaleCounts(grid.counts)
        let ckFlags = coleKripke(rescaled)
        let (onsetIdx, finalWakeIdx) = onsetAndFinalWake(ckFlags)

        let dogHR = dogHRVariability(grid.hr)
        let feats = extractFeatures(grid: grid, ckFlags: ckFlags, dogHR: dogHR,
                                    onsetIdx: onsetIdx, finalWakeIdx: finalWakeIdx)

        var labels = classifyEpochs(feats)
        labels = smoothLabels(labels)
        labels = reimposePhysiology(labels, features: feats,
                                    onsetIdx: onsetIdx, finalWakeIdx: finalWakeIdx)

        labels = mergeFragments(labels)

        for i in 0..<labels.count where i < onsetIdx || i > finalWakeIdx { labels[i] = "wake" }

        var segments: [StageSegment] = []
        for (i, stage) in labels.enumerated() {
            let segStart = Int(grid.edges[i].rounded())
            let segEnd = Int(grid.edges[i + 1].rounded())
            if let last = segments.last, last.stage == stage {
                segments[segments.count - 1].end = segEnd
            } else {
                segments.append(StageSegment(start: segStart, end: segEnd, stage: stage))
            }
        }
        if !segments.isEmpty { segments[segments.count - 1].end = end }
        return segments
    }

    public static func sessionEpochMotion(start: Int, end: Int, grav: [GravitySample]) -> [Double] {
        let gSeg = rowsBetween(grav, start: start, end: end) { $0.ts }
        if gSeg.count < 2 { return [] }
        let gDeltas = gravityDeltas(gSeg)
        let gTimes = gSeg.map { $0.ts }
        let grid = buildEpochGrid(start: Double(start), end: Double(end),
                                  gravTimes: gTimes, gravDeltas: gDeltas,
                                  hr: [], rr: [], resp: [])
        return grid.counts
    }

    public static func sessionEpochSleepState(start: Int, end: Int,
                                              sleepState: [(ts: Int, state: Int)]) -> [Int] {
        let seg = rowsBetween(sleepState, start: start, end: end) { $0.ts }.sorted { $0.ts < $1.ts }
        guard !seg.isEmpty, end > start else { return [] }
        let nEpochs = max(1, Int(ceil(Double(end - start) / epochS)))
        var out = [Int](repeating: seg[0].state, count: nEpochs)
        var last = seg[0].state
        var si = 0
        for i in 0..<nEpochs {
            let epochEnd = start + Int(Double(i + 1) * epochS)

            while si < seg.count && seg[si].ts < epochEnd {
                last = seg[si].state
                si += 1
            }
            out[i] = last
        }
        return out
    }

    struct EpochGrid {
        let start: Double
        let end: Double
        let edges: [Double]
        let counts: [Double]
        let moveFrac: [Double]
        let hr: [Double]
        let rr: [[Double]]
        let resp: [[Double]]
        var nEpochs: Int { counts.count }
        func epochMid(_ i: Int) -> Double { edges[i] + epochS / 2.0 }
    }

    static func buildEpochGrid(start: Double, end: Double,
                               gravTimes: [Int], gravDeltas: [Double],
                               hr: [HRSample], rr: [RRInterval], resp: [RespSample]) -> EpochGrid {
        if end <= start {
            return EpochGrid(start: start, end: end, edges: [start], counts: [],
                             moveFrac: [], hr: [], rr: [], resp: [])
        }
        let nEpochs = max(1, Int(ceil((end - start) / epochS)))
        var edges = (0...nEpochs).map { start + Double($0) * epochS }
        edges[nEpochs] = max(edges[nEpochs], end)

        var counts = [Double](repeating: 0, count: nEpochs)
        var moveN = [Int](repeating: 0, count: nEpochs)
        var gravN = [Int](repeating: 0, count: nEpochs)
        var hrSum = [Double](repeating: 0, count: nEpochs)
        var hrCnt = [Int](repeating: 0, count: nEpochs)
        var rrBuckets = [[Double]](repeating: [], count: nEpochs)
        var respBuckets = [[Double]](repeating: [], count: nEpochs)

        func idx(_ ts: Double) -> Int? {
            if ts < start || ts >= end {
                if ts == end { return nEpochs - 1 }
                return nil
            }
            let i = Int((ts - start) / epochS)
            return min(i, nEpochs - 1)
        }

        for (t, d) in zip(gravTimes, gravDeltas) {
            guard let i = idx(Double(t)) else { continue }
            counts[i] += d
            gravN[i] += 1
            if d >= moveDeltaThresholdG { moveN[i] += 1 }
        }
        for r in hr {
            guard let i = idx(Double(r.ts)) else { continue }
            hrSum[i] += Double(r.bpm); hrCnt[i] += 1
        }
        for r in rr {
            guard let i = idx(Double(r.ts)) else { continue }
            rrBuckets[i].append(Double(r.rrMs))
        }
        for r in resp {
            guard let i = idx(Double(r.ts)) else { continue }
            respBuckets[i].append(Double(r.raw))
        }

        let hrMean = (0..<nEpochs).map { hrCnt[$0] > 0 ? hrSum[$0] / Double(hrCnt[$0]) : Double.nan }

        let moveFrac = (0..<nEpochs).map { gravN[$0] > 0 ? Double(moveN[$0]) / Double(gravN[$0]) : 1.0 }

        return EpochGrid(start: start, end: end, edges: edges, counts: counts,
                         moveFrac: moveFrac, hr: hrMean, rr: rrBuckets, resp: respBuckets)
    }

    static func rescaleCounts(_ counts: [Double]) -> [Double] {
        counts.map { min($0 / ckCountDivisor, ckCountClip) }
    }

    static func coleKripke(_ rescaled: [Double]) -> [Bool] {
        let n = rescaled.count
        var flags: [Bool] = []
        flags.reserveCapacity(n)
        for i in 0..<n {
            var si = 0.0
            for (k, w) in ckWeights.enumerated() {
                let j = i - ckBack + k
                let a = (j >= 0 && j < n) ? rescaled[j] : 0.0
                si += w * a
            }
            si *= ckScale
            flags.append(si < 1.0)
        }
        return flags
    }

    static func gaussianKernel(sigmaS: Double, dtS: Double = epochS) -> [Double] {
        let sigma = max(sigmaS / dtS, 1e-6)
        let radius = max(1, Int(ceil(3 * sigma)))
        var k = [Double]()
        for x in -radius...radius { k.append(exp(-0.5 * pow(Double(x) / sigma, 2))) }
        let sum = k.reduce(0, +)
        return k.map { $0 / sum }
    }

    static func convolveReflect(_ x: [Double], _ kernel: [Double]) -> [Double] {
        let r = kernel.count / 2

        if r == 0 || x.count <= r { return x }

        var padded = [Double]()
        padded.reserveCapacity(x.count + 2 * r)
        for i in 0..<r { padded.append(x[r - i]) }
        padded.append(contentsOf: x)
        for i in 0..<r { padded.append(x[x.count - 2 - i]) }

        var out = [Double]()
        out.reserveCapacity(x.count)
        let m = kernel.count

        for i in 0...(padded.count - m) {
            var acc = 0.0
            for j in 0..<m { acc += padded[i + j] * kernel[m - 1 - j] }
            out.append(acc)
            if out.count == x.count { break }
        }
        return out
    }

    static func dogHRVariability(_ hrPerEpoch: [Double]) -> [Double] {
        let n = hrPerEpoch.count
        if n == 0 { return [] }
        let maskIdx = (0..<n).filter { !hrPerEpoch[$0].isNaN }
        if maskIdx.isEmpty { return [Double](repeating: 0, count: n) }

        var filled = [Double](repeating: 0, count: n)
        for i in 0..<n {
            if !hrPerEpoch[i].isNaN { filled[i] = hrPerEpoch[i]; continue }

            if i <= maskIdx.first! { filled[i] = hrPerEpoch[maskIdx.first!]; continue }
            if i >= maskIdx.last! { filled[i] = hrPerEpoch[maskIdx.last!]; continue }
            var lo = maskIdx.first!, hi = maskIdx.last!
            for m in maskIdx { if m <= i { lo = m } ; if m >= i { hi = m; break } }
            if hi == lo { filled[i] = hrPerEpoch[lo] }
            else {
                let frac = Double(i - lo) / Double(hi - lo)
                filled[i] = hrPerEpoch[lo] + frac * (hrPerEpoch[hi] - hrPerEpoch[lo])
            }
        }

        let k1 = gaussianKernel(sigmaS: hrDogSigma1S)
        let k2 = gaussianKernel(sigmaS: hrDogSigma2S)
        let g1 = convolveReflect(filled, k1)
        let g2 = convolveReflect(filled, k2)
        return (0..<n).map { g1[$0] - g2[$0] }
    }

    static func respRateAndRRV(_ respRaw: [Double], dtS: Double = 1.0) -> (Double, Double) {
        let nan = Double.nan
        if respRaw.count < 8 { return (nan, nan) }
        let mean = respRaw.reduce(0, +) / Double(respRaw.count)
        let x = respRaw.map { $0 - mean }
        if x.allSatisfy({ abs($0) < 1e-12 }) { return (nan, nan) }

        let std = standardDeviation(x)
        if std <= 0 { return (nan, nan) }

        let minDistance = max(2, Int((2.0 / dtS).rounded()))
        let peaks = findPeaks(x, distance: minDistance, height: 0.0)
        if peaks.count < 3 { return (nan, nan) }

        var intervals: [Double] = []
        for i in 1..<peaks.count {
            let iv = Double(peaks[i] - peaks[i - 1]) * dtS
            if iv >= 1.5 && iv <= 12.0 { intervals.append(iv) }
        }
        if intervals.count < 2 { return (nan, nan) }
        let rate = 60.0 / HRVAnalyzer.median(intervals)
        let rrv = standardDeviation(intervals)
        return (rate, rrv)
    }

    static func findPeaks(_ x: [Double], distance: Int, height: Double) -> [Int] {
        let n = x.count
        if n < 3 { return [] }
        var candidates: [Int] = []
        var i = 1
        while i < n - 1 {
            if x[i] > x[i - 1] && x[i] >= height {

                var j = i
                while j + 1 < n && x[j + 1] == x[i] { j += 1 }
                if j + 1 < n && x[j + 1] < x[i] {
                    candidates.append((i + j) / 2)
                }
                i = j + 1
            } else {
                i += 1
            }
        }
        if distance <= 1 || candidates.isEmpty { return candidates }

        let byHeight = candidates.sorted { x[$0] != x[$1] ? x[$0] > x[$1] : $0 < $1 }
        var keep = [Bool](repeating: true, count: candidates.count)
        let indexOf = Dictionary(uniqueKeysWithValues: candidates.enumerated().map { ($1, $0) })
        for p in byHeight {
            guard let pi = indexOf[p], keep[pi] else { continue }
            for (qi, q) in candidates.enumerated() where qi != pi && keep[qi] {
                if abs(q - p) < distance { keep[qi] = false }
            }
        }
        return candidates.enumerated().filter { keep[$0.offset] }.map { $0.element }.sorted()
    }

    static let rsaResampleHz = 4.0

    static let rsaDetrendWindowS = 8.0

    static let rsaMinPeakDistanceS = 2.5

    static let rsaWindowS = 300.0

    static let rsaGapToleranceS = 3.0

    static let rsaMinBreathIntervalS = 2.5
    static let rsaMaxBreathIntervalS = 10.0

    static let rsaIntervalBand = 0.4

    static func rsaAnchoredMeanInterval(_ intervals: [Double]) -> Double {
        let med = HRVAnalyzer.median(intervals)
        guard med > 0.0 else { return med }
        var sum = 0.0
        var count = 0
        for iv in intervals where abs(iv - med) <= rsaIntervalBand * med {
            sum += iv
            count += 1
        }
        return count > 0 ? sum / Double(count) : med
    }

    public static let respPlausibleRangeBpm: ClosedRange<Double> = 8.0...25.0

    static func respRateFromRR(_ rr: [RRInterval], start: Int, end: Int) -> Double {
        respRateFromRRDiagnostic(rr, start: start, end: end).rateBpm ?? .nan
    }

    public static func respRateFromRRDiagnostic(_ rr: [RRInterval], start: Int,
                                                end: Int) -> RespRateRRDiagnostic {
        var diagnostic = RespRateRRDiagnostic(inputRowCount: rr.count)
        guard end > start else {
            diagnostic.rejection = .invalidSession
            return diagnostic
        }

        let rawInBedRows = rowsBetween(rr, start: start, end: end) { $0.ts }
            .sortedByTsStable()
        diagnostic.inBedRowCount = rawInBedRows.count
        let inBedRows = rawInBedRows
            .filter { Double($0.rrMs) >= HRVAnalyzer.rrMinMs && Double($0.rrMs) <= HRVAnalyzer.rrMaxMs }
        diagnostic.usableRowCount = inBedRows.count

        if inBedRows.count >= 30 {
            let fraction = HRVAnalyzer.beatAccurateFraction(tsSec: inBedRows.map { $0.ts },
                                                            rrMs: inBedRows.map { Double($0.rrMs) })
            diagnostic.beatAccurateFraction = fraction
            if !HRVAnalyzer.beatValuesAreTrustworthy(beatAccurateFraction: fraction) {
                diagnostic.rejection = .untrustworthyBeatTiming
                return diagnostic
            }
        }

        let filtered = inBedRows.map { Double($0.rrMs) }
        guard filtered.count >= 30 else {
            diagnostic.rejection = .tooFewUsableBeats
            return diagnostic
        }

        var beatTimes = [Double](repeating: 0, count: filtered.count)
        var spliceAtS: [Double] = []
        var acc = 0.0
        for i in filtered.indices {
            if i > 0 {
                let wallStepS = Double(inBedRows[i].ts - inBedRows[i - 1].ts)
                if wallStepS - filtered[i] / 1000.0 > rsaGapToleranceS { spliceAtS.append(acc) }
            }
            acc += filtered[i] / 1000.0
            beatTimes[i] = acc
        }
        diagnostic.spliceCount = spliceAtS.count
        let totalSpanS = beatTimes[beatTimes.count - 1]
        diagnostic.totalSpanSeconds = totalSpanS
        guard totalSpanS >= rsaWindowS / 2.0 else {
            diagnostic.rejection = .tooShortSpan
            return diagnostic
        }

        let dt = 1.0 / rsaResampleHz
        let nGrid = Int(totalSpanS / dt) + 1
        guard nGrid >= 8 else {
            diagnostic.rejection = .insufficientResampleGrid
            return diagnostic
        }
        var grid = [Double](repeating: 0, count: nGrid)
        var seg = 0
        for g in 0..<nGrid {
            let t = Double(g) * dt

            while seg < beatTimes.count - 2 && beatTimes[seg + 1] < t { seg += 1 }
            let t0 = beatTimes[seg]
            let t1 = beatTimes[seg + 1]
            let v0 = filtered[seg]
            let v1 = filtered[seg + 1]
            grid[g] = t1 <= t0 ? v0 : v0 + min(max((t - t0) / (t1 - t0), 0), 1) * (v1 - v0)
        }

        let halfW = max(1, Int((rsaDetrendWindowS * rsaResampleHz / 2.0).rounded()))
        var detrended = [Double](repeating: 0, count: nGrid)
        for i in 0..<nGrid {
            let lo = max(0, i - halfW)
            let hi = min(nGrid - 1, i + halfW)
            var sum = 0.0
            for j in lo...hi { sum += grid[j] }
            detrended[i] = grid[i] - sum / Double(hi - lo + 1)
        }
        guard standardDeviation(detrended) > 1e-9 else {
            diagnostic.rejection = .flatTachogram
            return diagnostic
        }

        let spliceGrid = spliceAtS.map { Int($0 / dt) }
        let minDistSamples = max(2, Int((rsaMinPeakDistanceS * rsaResampleHz).rounded()))
        let windowSamples = max(minDistSamples * 3, Int((rsaWindowS * rsaResampleHz).rounded()))
        var perWindowRates: [Double] = []
        var w = 0
        while w < nGrid {
            diagnostic.totalWindowCount += 1
            let wEnd = min(nGrid, w + windowSamples)

            let spliced = spliceGrid.contains { $0 >= w && $0 < wEnd }
            if spliced {
                diagnostic.skippedSpliceWindowCount += 1
            } else if wEnd - w < minDistSamples * 3 {
                diagnostic.skippedShortWindowCount += 1
            } else {
                let winSeg = Array(detrended[w..<wEnd])

                let peaks = findPeaks(winSeg, distance: minDistSamples, height: 0.0)
                if peaks.count < 3 {
                    diagnostic.skippedPeakWindowCount += 1
                } else {
                    var intervals: [Double] = []
                    for i in 1..<peaks.count {
                        let ivS = Double(peaks[i] - peaks[i - 1]) * dt
                        if ivS >= rsaMinBreathIntervalS && ivS <= rsaMaxBreathIntervalS {
                            intervals.append(ivS)
                        }
                    }
                    if intervals.count >= 2 {
                        let mean = rsaAnchoredMeanInterval(intervals)
                        if mean > 0.0 {
                            perWindowRates.append(60.0 / mean)
                            diagnostic.acceptedWindowCount += 1
                        } else {
                            diagnostic.skippedIntervalWindowCount += 1
                        }
                    } else {
                        diagnostic.skippedIntervalWindowCount += 1
                    }
                }
            }
            w += windowSamples
        }
        guard !perWindowRates.isEmpty else {
            diagnostic.rejection = .noValidWindows
            return diagnostic
        }

        let median = HRVAnalyzer.median(perWindowRates)
        diagnostic.candidateRateBpm = median
        guard respPlausibleRangeBpm.contains(median) else {
            diagnostic.rejection = .implausibleRate
            return diagnostic
        }
        diagnostic.rateBpm = median
        return diagnostic
    }

    struct EpochFeatures {
        let index: Int
        let midTs: Double
        let count: Double
        let moveFrac: Double
        let ckSleep: Bool
        let hr: Double
        let hrVar: Double
        let rmssd: Double
        let sdnn: Double
        let respRate: Double
        let rrv: Double
        let clock: Double
    }

    static func extractFeatures(grid: EpochGrid, ckFlags: [Bool], dogHR: [Double],
                                onsetIdx: Int, finalWakeIdx: Int) -> [EpochFeatures] {
        let n = grid.nEpochs
        let rescaled = rescaleCounts(grid.counts)
        let halfW = Int((featureWindowS / epochS / 2).rounded())
        let span = Double(max(1, finalWakeIdx - onsetIdx))

        var feats: [EpochFeatures] = []
        feats.reserveCapacity(n)
        for i in 0..<n {
            let lo = max(0, i - halfW)
            let hi = min(n, i + halfW + 1)

            let winHR = (lo..<hi).map { grid.hr[$0] }.filter { !$0.isNaN }
            let hrMean = winHR.isEmpty ? Double.nan : winHR.reduce(0, +) / Double(winHR.count)

            let winDog = (lo..<hi).map { dogHR.isEmpty ? 0.0 : dogHR[$0] }
            let hrVar = winDog.count >= 2 ? standardDeviation(winDog) : Double.nan

            var winRR: [Double] = []
            for j in lo..<hi { winRR.append(contentsOf: grid.rr[j]) }
            let filteredRR = HRVAnalyzer.rangeFilter(winRR)
            let rmssd = filteredRR.count >= 5 ? (HRVAnalyzer.rmssdRaw(filteredRR) ?? Double.nan) : Double.nan
            let sdnn = filteredRR.count >= 5 ? (HRVAnalyzer.sdnnRaw(filteredRR) ?? Double.nan) : Double.nan

            var winResp: [Double] = []
            for j in lo..<hi { winResp.append(contentsOf: grid.resp[j]) }
            let (respRate, rrv) = respRateAndRRV(winResp)

            let clock = min(1.0, max(0.0, Double(i - onsetIdx) / span))

            feats.append(EpochFeatures(
                index: i, midTs: grid.epochMid(i), count: rescaled[i],
                moveFrac: grid.moveFrac[i],
                ckSleep: i < ckFlags.count ? ckFlags[i] : true,
                hr: hrMean, hrVar: hrVar, rmssd: rmssd, sdnn: sdnn,
                respRate: respRate, rrv: rrv, clock: clock))
        }
        return feats
    }

    static func percentile(_ values: [Double], _ pct: Double) -> Double? {
        let vals = values.filter { $0.isFinite }.sorted()
        if vals.isEmpty { return nil }
        return StrainScorer.percentile(vals, pct)
    }

    static func classifyEpochs(_ features: [EpochFeatures]) -> [String] {
        let n = features.count
        if n == 0 { return [] }

        let sleepFeats = features.contains { $0.ckSleep } ? features.filter { $0.ckSleep } : features
        let hrLo = percentile(sleepFeats.map { $0.hr }, stageHRLowPct)
        let hrHi = percentile(sleepFeats.map { $0.hr }, stageHRHighPct)
        let rmssdHi = percentile(sleepFeats.map { $0.rmssd }, stageHRVHighPct)
        let hrvarHi = percentile(sleepFeats.map { $0.hrVar }, stageHRVarHighPct)
        let rrvHi = percentile(sleepFeats.map { $0.rrv }, stageRRVHighPct)
        let rrvLo = percentile(sleepFeats.map { $0.rrv }, stageRRVLowPct)
        let cardiacSparse = isCardiacSparse(sleepFeats)

        return features.map {
            classifyOne($0, hrLo: hrLo, hrHi: hrHi, rmssdHi: rmssdHi,
                        hrvarHi: hrvarHi, rrvHi: rrvHi, rrvLo: rrvLo,
                        cardiacSparse: cardiacSparse)
        }
    }

    static func isCardiacSparse(_ sleepFeats: [EpochFeatures]) -> Bool {
        if sleepFeats.isEmpty { return false }
        let sparse = sleepFeats.reduce(0) { $0 + (($1.rmssd.isFinite) ? 0 : 1) }
        return Double(sparse) >= cardiacSparseEpochFrac * Double(sleepFeats.count)
    }

    enum RespEvidence {

        case regular

        case irregular

        case measuredMidBand

        case unmeasured

        case barsDegenerate

        static func of(_ rrv: Double, lowBar: Double?, highBar: Double?) -> RespEvidence {
            guard rrv.isFinite else { return .unmeasured }
            let atOrAboveHigh = highBar.map { rrv >= $0 } ?? false
            let atOrBelowLow = lowBar.map { rrv <= $0 } ?? false
            switch (atOrAboveHigh, atOrBelowLow) {
            case (true, true): return .barsDegenerate
            case (true, false): return .irregular
            case (false, true): return .regular
            case (false, false): return .measuredMidBand
            }
        }

        var contradictsDepth: Bool {
            switch self {
            case .regular, .unmeasured, .barsDegenerate: return false
            case .irregular, .measuredMidBand: return true
            }
        }

        var meetsIrregularBar: Bool {
            switch self {
            case .irregular, .barsDegenerate: return true
            case .regular, .measuredMidBand, .unmeasured: return false
            }
        }
    }

    static func classifyOne(_ f: EpochFeatures, hrLo: Double?, hrHi: Double?,
                            rmssdHi: Double?, hrvarHi: Double?, rrvHi: Double?, rrvLo: Double?,
                            cardiacSparse: Bool = false) -> String {
        let hasHR = f.hr.isFinite
        let hrLow = hasHR && hrLo != nil && f.hr <= hrLo!
        let hrHigh = hasHR && hrHi != nil && f.hr >= hrHi!

        let parasympOK = (!f.rmssd.isFinite) || (rmssdHi != nil && f.rmssd >= rmssdHi!)

        let hrvarHigh = f.hrVar.isFinite && hrvarHi != nil && f.hrVar >= hrvarHi!
        let cardiacActivated = hrHigh || hrvarHigh

        let cardiacActivatedForWake = cardiacSparse ? hrHigh : cardiacActivated

        let resp = RespEvidence.of(f.rrv, lowBar: rrvLo, highBar: rrvHi)

        let still = f.moveFrac <= stageStillMoveFrac
        let moving = f.moveFrac >= stageWakeMoveFrac

        if moving && (cardiacActivatedForWake || !hasHR) { return "wake" }

        if still && parasympOK && hrLow && !resp.contradictsDepth { return "deep" }

        if still && cardiacActivated && resp.meetsIrregularBar { return "rem" }

        if still && hrHigh && hrvarHigh && resp == .unmeasured { return "rem" }
        return "light"
    }

    static func smoothLabels(_ labels: [String], window: Int = smoothEpochs) -> [String] {
        let n = labels.count
        if n == 0 || window <= 1 { return labels }
        var w = window
        if w % 2 == 0 { w += 1 }
        let half = w / 2
        var out: [String] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            let lo = max(0, i - half)
            let hi = min(n, i + half + 1)
            var counts: [String: Int] = [:]
            var order: [String] = []
            for s in labels[lo..<hi] {
                if counts[s] == nil { order.append(s) }
                counts[s, default: 0] += 1
            }
            guard let best = counts.values.max() else { out.append(labels[i]); continue }
            let winners = order.filter { counts[$0] == best }
            out.append(winners.contains(labels[i]) ? labels[i] : winners[0])
        }
        return out
    }

    static func reimposePhysiology(_ labels: [String], features: [EpochFeatures],
                                   onsetIdx: Int, finalWakeIdx: Int) -> [String] {
        var out = labels
        let noREMEpochs = Int((noREMAfterOnsetMin * 60.0 / epochS).rounded())

        let hasEarlyDeep = zip(labels, features).contains { $0.0 == "deep" && $0.1.clock <= deepFirstFraction }
        for (i, f) in features.enumerated() {
            if i < onsetIdx || i > finalWakeIdx { continue }
            if out[i] == "rem" && (i - onsetIdx) < noREMEpochs { out[i] = "light" }
            if out[i] == "deep" && f.clock > deepFirstFraction && hasEarlyDeep { out[i] = "light" }
        }
        return out
    }

    public struct REMFunnelDiagnostic: Equatable, Sendable {

        public let sleepEpochs: Int

        public let remAtClassify: Int

        public let remAfterReimpose: Int

        public let remStrippedByOnsetGuard: Int

        public let respChannelPresent: Bool

        public let blockedNotStill: Int
        public let blockedNoCardiacActivation: Int
        public let blockedRespRegular: Int
        public let blockedNoRespFallbackBar: Int

        public let wonOtherStage: Int

        public init(sleepEpochs: Int, remAtClassify: Int, remAfterReimpose: Int,
                    remStrippedByOnsetGuard: Int, respChannelPresent: Bool,
                    blockedNotStill: Int, blockedNoCardiacActivation: Int,
                    blockedRespRegular: Int, blockedNoRespFallbackBar: Int, wonOtherStage: Int) {
            self.sleepEpochs = sleepEpochs; self.remAtClassify = remAtClassify
            self.remAfterReimpose = remAfterReimpose; self.remStrippedByOnsetGuard = remStrippedByOnsetGuard
            self.respChannelPresent = respChannelPresent
            self.blockedNotStill = blockedNotStill
            self.blockedNoCardiacActivation = blockedNoCardiacActivation
            self.blockedRespRegular = blockedRespRegular
            self.blockedNoRespFallbackBar = blockedNoRespFallbackBar
            self.wonOtherStage = wonOtherStage
        }

        public var isZeroREM: Bool { remAfterReimpose == 0 }

        public var summary: String {
            "REM-funnel: \(sleepEpochs) sleep-epochs, classify=\(remAtClassify) rem, "
            + "final=\(remAfterReimpose) rem (onset-guard stripped \(remStrippedByOnsetGuard)); "
            + "resp=\(respChannelPresent ? "present" : "ABSENT"); "
            + "blocked[notStill=\(blockedNotStill), noCardiac=\(blockedNoCardiacActivation), "
            + "respRegular=\(blockedRespRegular), noRespBar=\(blockedNoRespFallbackBar)], "
            + "otherStage=\(wonOtherStage)"
        }
    }

    enum REMRejectReason { case remEligible, wonOtherStage, notStill, noCardiacActivation, respRegular, noRespFallbackBar }

    static func remRejectReason(_ f: EpochFeatures, hrLo: Double?, hrHi: Double?,
                                rmssdHi: Double?, hrvarHi: Double?, rrvHi: Double?, rrvLo: Double?,
                                cardiacSparse: Bool = false) -> REMRejectReason {

        let hasHR = f.hr.isFinite
        let hrLow = hasHR && hrLo != nil && f.hr <= hrLo!
        let hrHigh = hasHR && hrHi != nil && f.hr >= hrHi!
        let parasympOK = (!f.rmssd.isFinite) || (rmssdHi != nil && f.rmssd >= rmssdHi!)
        let hrvarHigh = f.hrVar.isFinite && hrvarHi != nil && f.hrVar >= hrvarHi!
        let cardiacActivated = hrHigh || hrvarHigh
        let cardiacActivatedForWake = cardiacSparse ? hrHigh : cardiacActivated

        let resp = RespEvidence.of(f.rrv, lowBar: rrvLo, highBar: rrvHi)
        let still = f.moveFrac <= stageStillMoveFrac
        let moving = f.moveFrac >= stageWakeMoveFrac

        if moving && (cardiacActivatedForWake || !hasHR) { return .wonOtherStage }
        if still && parasympOK && hrLow && !resp.contradictsDepth { return .wonOtherStage }

        if still && cardiacActivated && resp.meetsIrregularBar { return .remEligible }
        if still && hrHigh && hrvarHigh && resp == .unmeasured { return .remEligible }

        if !still { return .notStill }
        if !cardiacActivated { return .noCardiacActivation }
        if resp != .unmeasured { return .respRegular }
        return .noRespFallbackBar
    }

    public static func remFunnelDiagnostic(start: Int, end: Int, grav: [GravitySample],
                                           hr: [HRSample], rr: [RRInterval],
                                           resp: [RespSample]) -> REMFunnelDiagnostic? {
        let gSeg = rowsBetween(grav, start: start, end: end) { $0.ts }
        if gSeg.count < 2 { return nil }
        let gDeltas = gravityDeltas(gSeg)
        let gTimes = gSeg.map { $0.ts }
        let hrSeg = rowsBetween(hr, start: start, end: end) { $0.ts }
        let rrSeg = rowsBetween(rr, start: start, end: end) { $0.ts }
        let respSeg = rowsBetween(resp, start: start, end: end) { $0.ts }

        let grid = buildEpochGrid(start: Double(start), end: Double(end),
                                  gravTimes: gTimes, gravDeltas: gDeltas,
                                  hr: hrSeg, rr: rrSeg, resp: respSeg)
        if grid.nEpochs == 0 { return nil }

        let rescaled = rescaleCounts(grid.counts)
        let ckFlags = coleKripke(rescaled)
        let (onsetIdx, finalWakeIdx) = onsetAndFinalWake(ckFlags)
        let dogHR = dogHRVariability(grid.hr)
        let feats = extractFeatures(grid: grid, ckFlags: ckFlags, dogHR: dogHR,
                                    onsetIdx: onsetIdx, finalWakeIdx: finalWakeIdx)

        let sleepFeats = feats.contains { $0.ckSleep } ? feats.filter { $0.ckSleep } : feats
        let hrLo = percentile(sleepFeats.map { $0.hr }, stageHRLowPct)
        let hrHi = percentile(sleepFeats.map { $0.hr }, stageHRHighPct)
        let rmssdHi = percentile(sleepFeats.map { $0.rmssd }, stageHRVHighPct)
        let hrvarHi = percentile(sleepFeats.map { $0.hrVar }, stageHRVarHighPct)
        let rrvHi = percentile(sleepFeats.map { $0.rrv }, stageRRVHighPct)
        let rrvLo = percentile(sleepFeats.map { $0.rrv }, stageRRVLowPct)
        let cardiacSparse = isCardiacSparse(sleepFeats)

        let labels = classifyEpochs(feats)
        let smoothed = smoothLabels(labels)
        let reimposed = reimposePhysiology(smoothed, features: feats,
                                           onsetIdx: onsetIdx, finalWakeIdx: finalWakeIdx)

        let noREMEpochs = Int((noREMAfterOnsetMin * 60.0 / epochS).rounded())
        var sleepEpochs = 0, remAtClassify = 0, remAfterReimpose = 0, remStrippedByOnsetGuard = 0
        var blockedNotStill = 0, blockedNoCardiacActivation = 0, blockedRespRegular = 0
        var blockedNoRespFallbackBar = 0, wonOtherStage = 0
        var respChannelPresent = false

        for i in onsetIdx...max(onsetIdx, finalWakeIdx) where i < feats.count {
            let f = feats[i]
            sleepEpochs += 1
            if f.rrv.isFinite { respChannelPresent = true }

            switch remRejectReason(f, hrLo: hrLo, hrHi: hrHi, rmssdHi: rmssdHi,
                                   hrvarHi: hrvarHi, rrvHi: rrvHi, rrvLo: rrvLo,
                                   cardiacSparse: cardiacSparse) {
            case .remEligible:           remAtClassify += 1
            case .wonOtherStage:         wonOtherStage += 1
            case .notStill:              blockedNotStill += 1
            case .noCardiacActivation:   blockedNoCardiacActivation += 1
            case .respRegular:           blockedRespRegular += 1
            case .noRespFallbackBar:     blockedNoRespFallbackBar += 1
            }

            if reimposed[i] == "rem" { remAfterReimpose += 1 }

            if smoothed[i] == "rem" && (i - onsetIdx) < noREMEpochs { remStrippedByOnsetGuard += 1 }
        }

        return REMFunnelDiagnostic(
            sleepEpochs: sleepEpochs, remAtClassify: remAtClassify, remAfterReimpose: remAfterReimpose,
            remStrippedByOnsetGuard: remStrippedByOnsetGuard, respChannelPresent: respChannelPresent,
            blockedNotStill: blockedNotStill, blockedNoCardiacActivation: blockedNoCardiacActivation,
            blockedRespRegular: blockedRespRegular, blockedNoRespFallbackBar: blockedNoRespFallbackBar,
            wonOtherStage: wonOtherStage)
    }

    static func stageDepthRank(_ stage: String) -> Int {
        switch stage {
        case "light": return 1
        case "rem":   return 2
        case "deep":  return 3
        default:      return 0
        }
    }

    static func mergeFragments(_ labels: [String], thresholdEpochs: Int = fragmentMergeEpochs) -> [String] {
        let n = labels.count
        if n == 0 || thresholdEpochs <= 1 { return labels }

        var runs: [(stage: String, len: Int)] = []
        for s in labels {
            if let last = runs.last, last.stage == s { runs[runs.count - 1].len += 1 }
            else { runs.append((stage: s, len: 1)) }
        }
        if runs.count < 2 { return labels }

        var merged: [(stage: String, len: Int)] = []
        var i = 0
        while i < runs.count {
            let current = runs[i]
            if current.len >= thresholdEpochs { merged.append(current); i += 1; continue }

            let hasPrev = !merged.isEmpty
            let hasNext = i + 1 < runs.count

            if hasPrev && hasNext && merged[merged.count - 1].stage == runs[i + 1].stage {

                merged[merged.count - 1].len += current.len + runs[i + 1].len
                i += 2
            } else if hasPrev && hasNext {

                let prev = merged[merged.count - 1]
                let next = runs[i + 1]
                let winner: String
                if prev.len > next.len { winner = prev.stage }
                else if next.len > prev.len { winner = next.stage }
                else {

                    winner = stageDepthRank(prev.stage) <= stageDepthRank(next.stage) ? prev.stage : next.stage
                }

                if winner == prev.stage {
                    merged[merged.count - 1].len += current.len
                    i += 1
                } else {

                    runs[i + 1] = (stage: next.stage, len: next.len + current.len)
                    i += 1
                }
            } else if hasNext {

                runs[i + 1] = (stage: runs[i + 1].stage, len: runs[i + 1].len + current.len)
                i += 1
            } else if hasPrev {

                merged[merged.count - 1].len += current.len
                i += 1
            } else {

                merged.append(current)
                i += 1
            }
        }

        var out: [String] = []
        out.reserveCapacity(n)
        for r in merged { out.append(contentsOf: repeatElement(r.stage, count: r.len)) }
        return out
    }

    public static func rhrBinGateLogLine(day: String, sessions: [(Int, Int)], hr: [HRSample],
                                         shippedFloor: Int, minBinSamples: Int = rhrMinBinSamples,
                                         minPlausibleBpm: Double = rhrMinPlausibleBpm) -> String? {
        let windowS = 5 * 60
        var bins = 0, thin = 0, implausible = 0, ungatedN = 0
        var ungated: Double?
        var gated: Double?
        for (start, end) in sessions {
            let seg = hr.filter { $0.ts >= start && $0.ts <= end }
            if seg.isEmpty { continue }
            var t = start
            repeat {
                let isFinal = t + windowS >= end
                let win = seg.filter { $0.ts >= t && (isFinal || $0.ts < t + windowS) }
                if !win.isEmpty {
                    bins += 1
                    let mean = Double(win.reduce(0) { $0 + $1.bpm }) / Double(win.count)
                    if win.count < minBinSamples { thin += 1 }
                    if mean < minPlausibleBpm { implausible += 1 }
                    if ungated == nil || mean < ungated! { ungated = mean; ungatedN = win.count }
                    if win.count >= minBinSamples, mean >= minPlausibleBpm,
                       gated == nil || mean < gated! { gated = mean }
                }
                t += windowS
            } while t < end
        }
        if bins == 0 { return nil }
        let ungatedFloor = ungated.map { Int($0.rounded()) }

        let moved = ungatedFloor != nil && ungatedFloor != shippedFloor
        if !moved { return nil }
        let gatedFloor = gated.map { Int($0.rounded()) }
        return "rhr bins day=\(day) bins=\(bins) thin=\(thin) implausible=\(implausible) "
            + "winnerN=\(ungatedN) ungated=\(ungatedFloor.map(String.init) ?? "nil") "
            + "gated=\(gatedFloor.map(String.init) ?? "nil") shipped=\(shippedFloor) gateMoved=\(moved)"
    }

    static func sessionRestingHR(start: Int, end: Int, hr: [HRSample]) -> Int? {
        let seg = hr.filter { $0.ts >= start && $0.ts <= end }
        guard !seg.isEmpty else { return nil }
        let windowS = 5 * 60

        var gatedMeans: [Double] = []
        var allMeans: [Double] = []
        var t = start
        repeat {

            let isFinal = t + windowS >= end
            let win = seg.filter { $0.ts >= t && (isFinal || $0.ts < t + windowS) }
            if !win.isEmpty {
                let mean = Double(win.reduce(0) { $0 + $1.bpm }) / Double(win.count)
                allMeans.append(mean)
                if win.count >= rhrMinBinSamples && mean >= rhrMinPlausibleBpm { gatedMeans.append(mean) }
            }
            t += windowS
        } while t < end
        if let m = gatedMeans.min() { return Int(m.rounded()) }
        if let m = allMeans.min() { return Int(m.rounded()) }
        let all = Double(seg.reduce(0) { $0 + $1.bpm }) / Double(seg.count)
        return Int(all.rounded())
    }

    public struct HrvWindow: Sendable {
        public let startTs: Int
        public let stage: String
        public let cleanBeats: Int
        public let rmssd: Double?
    }

    static func sessionAvgHRV(start: Int, end: Int, rr: [RRInterval]) -> Double? {
        let vals = sessionHrvWindows(start: start, end: end, rr: rr, stages: []).compactMap { $0.rmssd }
        if vals.isEmpty { return nil }

        guard !sessionHrvOverCounted(start: start, end: end, rr: rr) else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    static func sessionHrvOverCounted(start: Int, end: Int, rr: [RRInterval]) -> Bool {
        let seg = rr.filter { $0.ts >= start && $0.ts <= end }
        let segTs = seg.map { $0.ts }
        let segMs = seg.map { Double($0.rrMs) }
        let coverage = HRVAnalyzer.rrCoverage(tsSec: segTs, rrMs: segMs)

        let verdict = HRVAnalyzer.classifyCoverage(coverage: coverage, collapsed: coverage)
        return !HRVAnalyzer.successiveDiffIsTrustworthy(verdict)
    }

    static func sessionHrvWindows(start: Int, end: Int, rr: [RRInterval], stages: [StageSegment]) -> [HrvWindow] {

        let seg = rr.filter { $0.ts >= start && $0.ts <= end }
        guard !seg.isEmpty else { return [] }
        let windowS = 5 * 60
        var out: [HrvWindow] = []
        var t = start

        var i = seg.startIndex
        repeat {

            let isFinal = t + windowS >= end

            while i < seg.endIndex && seg[i].ts < t { i += 1 }
            var j = i
            if isFinal {

                j = seg.endIndex
            } else {
                let upper = t + windowS
                while j < seg.endIndex && seg[j].ts < upper { j += 1 }
            }
            let bucket = seg[i..<j].map { Double($0.rrMs) }
            if !isFinal { i = j }

            let cleaned = HRVAnalyzer.cleanRRGapAware(bucket)

            let rmssd: Double? = (cleaned.nn.count >= HRVAnalyzer.minBeats)
                ? HRVAnalyzer.rmssdGapAware(cleaned.nn, cleaned.contiguous) : nil
            let center = t + windowS / 2
            let stage = stages.first { center >= $0.start && center < $0.end }?.stage ?? "?"
            out.append(HrvWindow(startTs: t, stage: stage, cleanBeats: cleaned.nn.count, rmssd: rmssd))
            t += windowS
        } while t < end
        return out
    }

    static func lastDeepRun(_ windows: [HrvWindow]) -> [HrvWindow] {
        var lastRun: [HrvWindow] = []
        var cur: [HrvWindow] = []
        for w in windows {
            if w.stage == "deep" { cur.append(w) } else if !cur.isEmpty { lastRun = cur; cur.removeAll() }
        }
        if !cur.isEmpty { lastRun = cur }
        return lastRun
    }

    public struct HypnogramMetrics: Equatable, Sendable {
        public let tibS: Double
        public let tstS: Double
        public let sptS: Double
        public let solS: Double
        public let remLatencyS: Double
        public let wasoS: Double
        public let efficiency: Double
        public let disturbances: Int
        public let deepMin: Double
        public let remMin: Double
        public let lightMin: Double
        public let deepPct: Double
        public let remPct: Double
        public let lightPct: Double
    }

    public static func hypnogramMetrics(_ session: SleepSession) -> HypnogramMetrics {
        let segs = session.stages.sorted { $0.start < $1.start }
        let tib = max(0.0, Double(session.end - session.start))

        func dur(_ s: StageSegment) -> Double { Double(s.end - s.start) }
        let sleepSegs = segs.filter { $0.stage == "light" || $0.stage == "deep" || $0.stage == "rem" }
        let tst = sleepSegs.reduce(0.0) { $0 + dur($1) }
        let deepS = segs.filter { $0.stage == "deep" }.reduce(0.0) { $0 + dur($1) }
        let remS = segs.filter { $0.stage == "rem" }.reduce(0.0) { $0 + dur($1) }
        let lightS = segs.filter { $0.stage == "light" }.reduce(0.0) { $0 + dur($1) }

        let onset: Double, sptEnd: Double, sol: Double
        if let first = sleepSegs.first, let last = sleepSegs.last {
            onset = Double(first.start)
            sptEnd = Double(last.end)
            sol = max(0.0, onset - Double(session.start))
        } else {
            onset = Double(session.end)
            sptEnd = Double(session.end)
            sol = tib
        }

        let remSegs = segs.filter { $0.stage == "rem" }
        let remLatency = remSegs.first.map { Double($0.start) - onset } ?? Double.nan

        var waso = 0.0
        var disturbances = 0
        for s in segs where SleepStageVocabulary.isWake(s.stage) {
            let w0 = max(Double(s.start), onset)
            let w1 = min(Double(s.end), sptEnd)
            if w1 > w0 { waso += (w1 - w0); disturbances += 1 }
        }

        let se = tib > 0 ? tst / tib : 0.0
        func pct(_ x: Double) -> Double { tst > 0 ? x / tst * 100.0 : 0.0 }

        return HypnogramMetrics(
            tibS: tib, tstS: tst, sptS: max(0.0, sptEnd - onset), solS: sol,
            remLatencyS: remLatency, wasoS: waso, efficiency: min(1.0, se),
            disturbances: disturbances, deepMin: deepS / 60.0, remMin: remS / 60.0,
            lightMin: lightS / 60.0, deepPct: pct(deepS), remPct: pct(remS), lightPct: pct(lightS))
    }

    static func standardDeviation(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        var ss = 0.0
        for v in values { let d = v - mean; ss += d * d }
        return (ss / Double(values.count)).squareRoot()
    }
}
