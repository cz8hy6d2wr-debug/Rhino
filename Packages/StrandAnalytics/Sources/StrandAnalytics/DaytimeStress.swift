import Foundation
import WhoopProtocol

public enum DaytimeStress {

    public static let minHourHRSamples: Int = 300

    public static let bucketSeconds: Int = 3_600

    public static let timelineStepSeconds: Int = 1_800

    public static let highBandFloor: Double = 2.0

    public static let sustainedHours: Int = 3

    public static let wakingStartHour: Int = 6
    public static let wakingEndHour: Int = 22

    public static let activityMaskFraction: Double = 0.30

    public static let postActivityShadowBPM: Double = 8.0

    public static let baselineRelativeHighMarginBPM: Double = 15.0

    public static let sleepCalmLevel: Double = 0.5

    public static let daytimeRMSSDScoringEnabled: Bool = false

    public enum ScoringMode: Equatable, Sendable {

        case dayRelative

        case baselineRelative(hr: BaselineState, rmssd: BaselineState?)
    }

    public struct HourPoint: Equatable, Sendable {

        public let hour: Int

        public let startTs: Int

        public let level: Double?

        public let meanHR: Double?

        public let rmssd: Double?

        public let maskedForActivity: Bool

        public var hasData: Bool { level != nil }

        public init(hour: Int, startTs: Int, level: Double?, meanHR: Double?, rmssd: Double?,
                    maskedForActivity: Bool = false) {
            self.hour = hour
            self.startTs = startTs
            self.level = level
            self.meanHR = meanHR
            self.rmssd = rmssd
            self.maskedForActivity = maskedForActivity
        }
    }

    public struct Result: Equatable, Sendable {

        public let hours: [HourPoint]

        public let sustainedHigh: Bool

        public let sustainedRun: Int

        public let dayMean: Double?

        public let peak: HourPoint?

        public let activityMaskedHours: Int

        public let highStressMinutes: Int

        public let hrOnlyFallback: Bool

        public let timeline: [HourPoint]

        public init(hours: [HourPoint], sustainedHigh: Bool, sustainedRun: Int,
                    dayMean: Double?, peak: HourPoint?, activityMaskedHours: Int = 0,
                    highStressMinutes: Int = 0, hrOnlyFallback: Bool = false,
                    timeline: [HourPoint]? = nil) {
            self.hours = hours
            self.timeline = timeline ?? hours
            self.sustainedHigh = sustainedHigh
            self.sustainedRun = sustainedRun
            self.dayMean = dayMean
            self.peak = peak
            self.activityMaskedHours = activityMaskedHours
            self.highStressMinutes = highStressMinutes
            self.hrOnlyFallback = hrOnlyFallback
        }

        public var scored: [HourPoint] { hours.filter { $0.level != nil } }

        public static let empty = Result(hours: [], sustainedHigh: false, sustainedRun: 0,
                                         dayMean: nil, peak: nil, activityMaskedHours: 0,
                                         highStressMinutes: 0, hrOnlyFallback: false)
    }

    static func mean(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        return xs.reduce(0, +) / Double(xs.count)
    }

    static func std(_ xs: [Double], mean m: Double?) -> Double {
        guard let m, xs.count > 1 else { return 0 }
        let v = xs.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(xs.count)
        return v.squareRoot()
    }

    static func rawScore(hr: Double?, meanHR: Double?, sdHR: Double,
                         rmssd: Double?, meanRMSSD: Double?, sdRMSSD: Double) -> Double {
        var sum = 0.0
        if let h = hr, let m = meanHR, sdHR > 0.0001 {
            sum += (h - m) / sdHR
        }
        if let r = rmssd, let m = meanRMSSD, sdRMSSD > 0.0001 {
            sum += (m - r) / sdRMSSD
        }
        return sum
    }

    static func squash(_ raw: Double) -> Double {
        let s = 3.0 / (1.0 + exp(-raw))
        return min(max(s, 0), 3)
    }

    static func marginToSigma(marginBPM: Double, atBand band: Double) -> Double {
        let ratio = 3.0 / band - 1.0
        guard ratio > 0, marginBPM > 0 else { return max(marginBPM, 1e-9) }
        return marginBPM / (-log(ratio))
    }

    private static func bucketOf(_ localTs: Int, phase: Int) -> Int {
        floorDiv(localTs - phase, bucketSeconds) * bucketSeconds + phase
    }

    public static func analyze(hr: [HRSample], rr: [RRInterval],
                               gravity: [GravitySample] = [],
                               tzOffsetSeconds: Int = 0,
                               mode: ScoringMode = .dayRelative,
                               includeTimeline: Bool = false,
                               asleep: [ClosedRange<Int>] = []) -> Result {

        let modeKey: ModeKey
        switch mode {
        case .dayRelative:
            modeKey = .dayRelative
        case .baselineRelative(let hrBaseline, let rmssdBaseline):
            modeKey = .baselineRelative(hrBaseline: hrBaseline.baseline, hrSpread: hrBaseline.spread,
                                        rmssdBaseline: rmssdBaseline?.baseline, rmssdSpread: rmssdBaseline?.spread)
        }
        let key = StressKey(
            hr: StreamFingerprint.of(hr, ts: { $0.ts }, quant: { Int($0.bpm) }),
            rr: StreamFingerprint.of(rr, ts: { $0.ts }, quant: { Int($0.rrMs) }),

            gravity: StreamFingerprint.of(gravity, ts: { $0.ts }, quant: {
                Int(($0.x * 128).rounded()) &+ Int(($0.y * 128).rounded()) &* 257
                    &+ Int(($0.z * 128).rounded()) &* 66_049
            }),

            tz: tzOffsetSeconds, mode: modeKey, includeTimeline: includeTimeline,
            asleep: asleep.map { [$0.lowerBound, $0.upperBound] })
        return analyzeCache.value(key) {
            analyzeUncached(hr: hr, rr: rr, gravity: gravity, tzOffsetSeconds: tzOffsetSeconds,
                            mode: mode, includeTimeline: includeTimeline, asleep: asleep)
        }
    }

    private struct StressKey: Hashable {
        let hr: StreamFingerprint; let rr: StreamFingerprint; let gravity: StreamFingerprint
        let tz: Int; let mode: ModeKey; let includeTimeline: Bool
        let asleep: [[Int]]
    }

    private enum ModeKey: Hashable {
        case dayRelative
        case baselineRelative(hrBaseline: Double, hrSpread: Double, rmssdBaseline: Double?, rmssdSpread: Double?)
    }

    private static let analyzeCache = AnalyticsMemoCache<StressKey, Result>(capacity: 8)

    private static func analyzeUncached(hr: [HRSample], rr: [RRInterval],
                                        gravity: [GravitySample],
                                        tzOffsetSeconds: Int, mode: ScoringMode,
                                        includeTimeline: Bool,
                                        asleep: [ClosedRange<Int>] = []) -> Result {
        guard !hr.isEmpty else { return .empty }

        func isAsleep(_ bucket: Int) -> Bool {
            guard !asleep.isEmpty else { return false }
            let start = bucket - tzOffsetSeconds, end = start + bucketSeconds
            return asleep.contains { r in
                min(end, r.upperBound) - max(start, r.lowerBound) >= bucketSeconds / 2
            }
        }

        func hrBuckets(_ phase: Int) -> [Int: [Double]] {
            var m: [Int: [Double]] = [:]
            for s in hr { m[bucketOf(s.ts + tzOffsetSeconds, phase: phase), default: []].append(Double(s.bpm)) }
            return m
        }
        func rrBuckets(_ phase: Int) -> [Int: [Double]] {
            var m: [Int: [Double]] = [:]
            for s in rr { m[bucketOf(s.ts + tzOffsetSeconds, phase: phase), default: []].append(Double(s.rrMs)) }
            return m
        }
        let hrByBucket = hrBuckets(0)
        let rrByBucket = rrBuckets(0)

        struct HourAgg { let bucket: Int; let meanHR: Double?; let rmssd: Double?; let nHR: Int }
        func aggregate(_ hrGrid: [Int: [Double]], _ rrGrid: [Int: [Double]]) -> [HourAgg] {
            let ordered = hrGrid.keys.sorted()
            var out: [HourAgg] = []
            out.reserveCapacity(ordered.count)
            for b in ordered {
                let hrs = hrGrid[b] ?? []
                let mHR = hrs.count >= minHourHRSamples ? mean(hrs) : nil
                let rrRes = HRVAnalyzer.analyze(rawRR: rrGrid[b] ?? [])
                out.append(HourAgg(bucket: b, meanHR: mHR, rmssd: rrRes.rmssd, nHR: hrs.count))
            }
            return out
        }
        let aggs = aggregate(hrByBucket, rrByBucket)

        let activity = gravity.isEmpty ? [] : WorkoutDetector.activitySeries(gravity)
        func activeFractions(_ phase: Int) -> [Int: Double] {
            var out: [Int: Double] = [:]
            guard !activity.isEmpty else { return out }
            var counts: [Int: (active: Int, total: Int)] = [:]
            for p in activity {
                let bucket = bucketOf(p.ts + tzOffsetSeconds, phase: phase)
                var e = counts[bucket] ?? (0, 0)
                e.total += 1
                if p.intensity > WorkoutDetector.motionThreshold { e.active += 1 }
                counts[bucket] = e
            }
            for (b, e) in counts where e.total > 0 {
                out[b] = Double(e.active) / Double(e.total)
            }
            return out
        }
        let activeFracByBucket = activeFractions(0)
        func isAmbulatory(_ bucket: Int) -> Bool {
            (activeFracByBucket[bucket] ?? 0) >= activityMaskFraction
        }

        let refHR: Double?
        let sdHR: Double
        let refRMSSD: Double?
        let sdRMSSD: Double
        let hrOnlyFallback: Bool
        switch mode {
        case .dayRelative:

            let referenceAggs = aggs.filter { isWakingHour($0.bucket) && !isAsleep($0.bucket) && !isAmbulatory($0.bucket) }
            let hrMeans = referenceAggs.compactMap { $0.meanHR }
            let rmssdVals = referenceAggs.compactMap { $0.rmssd }
            refHR = calmReference(hrMeans, calmIsLow: true)
            refRMSSD = calmReference(rmssdVals, calmIsLow: false)
            sdHR = std(hrMeans, mean: mean(hrMeans))
            sdRMSSD = std(rmssdVals, mean: mean(rmssdVals))
            hrOnlyFallback = false

        case .baselineRelative(let hrBaseline, let rmssdBaseline):

            refHR = hrBaseline.baseline

            sdHR = Self.marginToSigma(marginBPM: baselineRelativeHighMarginBPM, atBand: highBandFloor)
            if let rmssdBaseline {
                refRMSSD = rmssdBaseline.baseline

                sdRMSSD = Baselines.sigma(rmssdBaseline)
                hrOnlyFallback = false
            } else {

                refRMSSD = nil
                sdRMSSD = 0
                hrOnlyFallback = true
            }
        }

        let sleepAggs = aggs.filter { isAsleep($0.bucket) && !isAmbulatory($0.bucket) }
        let sleepHR = sleepAggs.compactMap { $0.meanHR }
        let sleepRMSSD = sleepAggs.compactMap { $0.rmssd }
        let sleepRefHR = calmReference(sleepHR, calmIsLow: true)
        let sleepRefRMSSD = calmReference(sleepRMSSD, calmIsLow: false)
        let sleepSdHR = max(std(sleepHR, mean: mean(sleepHR)), Baselines.daytimeHRCfg.floorSpread)
        let sleepSdRMSSD = max(std(sleepRMSSD, mean: mean(sleepRMSSD)), Baselines.metricCfg["daytime_rmssd"]!.floorSpread)

        func scoreGrid(_ gridAggs: [HourAgg], _ activeFrac: [Int: Double]) -> [HourPoint] {
            func ambulatory(_ bucket: Int) -> Bool {
                (activeFrac[bucket] ?? 0) >= activityMaskFraction
            }
            var points: [HourPoint] = []
            points.reserveCapacity(gridAggs.count)
            for a in gridAggs {
            guard isWakingHour(a.bucket) || isAsleep(a.bucket) else { continue }
            let hourOfDay = floorDiv(a.bucket, bucketSeconds) % 24

            let wallStart = a.bucket - tzOffsetSeconds

            let shadow = ambulatory(a.bucket - bucketSeconds)
                && a.meanHR != nil && refHR != nil && a.meanHR! > refHR! + postActivityShadowBPM
            let masked = a.meanHR != nil && (ambulatory(a.bucket) || shadow)

            let asleepHour = isAsleep(a.bucket)
            let level: Double? = (a.meanHR != nil && !masked)
                ? squash(asleepHour
                    ? rawScore(hr: a.meanHR, meanHR: sleepRefHR, sdHR: sleepSdHR,
                               rmssd: a.rmssd, meanRMSSD: sleepRefRMSSD, sdRMSSD: sleepSdRMSSD)
                        - log(3 / sleepCalmLevel - 1)
                    : rawScore(hr: a.meanHR, meanHR: refHR, sdHR: sdHR,
                               rmssd: a.rmssd, meanRMSSD: refRMSSD, sdRMSSD: sdRMSSD))
                : nil
            points.append(HourPoint(hour: hourOfDay, startTs: wallStart,
                                    level: level, meanHR: a.meanHR, rmssd: a.rmssd,
                                    maskedForActivity: masked))
            }
            return points
        }
        let points = scoreGrid(aggs, activeFracByBucket)
        let activityMaskedHours = points.reduce(0) { $0 + ($1.maskedForActivity ? 1 : 0) }

        let timeline: [HourPoint] = {
            guard includeTimeline,
                  timelineStepSeconds > 0, timelineStepSeconds < bucketSeconds else { return points }
            let midAggs = aggregate(hrBuckets(timelineStepSeconds), rrBuckets(timelineStepSeconds))
            return (points + scoreGrid(midAggs, activeFractions(timelineStepSeconds)))
                .sorted { $0.startTs < $1.startTs }
        }()

        let scored = points.compactMap { p -> (HourPoint, Double)? in p.level.map { (p, $0) } }
        guard !scored.isEmpty else {

            return points.isEmpty ? .empty
                : Result(hours: points, sustainedHigh: false, sustainedRun: 0,
                         dayMean: nil, peak: nil, activityMaskedHours: activityMaskedHours,
                         highStressMinutes: 0, hrOnlyFallback: hrOnlyFallback, timeline: timeline)
        }

        var run = 0
        for (_, lvl) in scored.reversed() {
            if lvl >= highBandFloor { run += 1 } else { break }
        }
        let sustained = run >= sustainedHours

        let dayMean = mean(scored.map { $0.1 })
        let peak = scored.max { $0.1 < $1.1 }?.0

        let highStressMinutes = scored.filter { $0.1 >= highBandFloor }.count * (bucketSeconds / 60)

        return Result(hours: points, sustainedHigh: sustained, sustainedRun: run,
                      dayMean: dayMean, peak: peak, activityMaskedHours: activityMaskedHours,
                      highStressMinutes: highStressMinutes, hrOnlyFallback: hrOnlyFallback,
                      timeline: timeline)
    }

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b, r = a % b
        return (r != 0 && (r < 0) != (b < 0)) ? q - 1 : q
    }

    static func isWakingHour(_ bucket: Int) -> Bool {
        let hourOfDay = floorDiv(bucket, bucketSeconds) % 24
        return hourOfDay >= wakingStartHour && hourOfDay < wakingEndHour
    }

    static func calmReference(_ xs: [Double], calmIsLow: Bool) -> Double? {
        guard !xs.isEmpty else { return nil }
        guard xs.count >= 4 else { return mean(xs) }
        let s = xs.sorted()
        return calmIsLow ? quantile(s, 0.25) : quantile(s, 0.75)
    }

    static func quantile(_ sorted: [Double], _ q: Double) -> Double {
        let n = sorted.count
        guard n > 0 else { return 0 }
        if n == 1 { return sorted[0] }
        let pos = q * Double(n - 1)
        let lo = Int(pos), hi = min(lo + 1, n - 1)
        let frac = pos - Double(lo)
        return sorted[lo] + frac * (sorted[hi] - sorted[lo])
    }
}
