import Foundation
import WhoopProtocol

public enum StrainScorer {

    public struct CardioLoadResult: Equatable, Sendable {
        public let trimp: Double
        public let effort: Double
        public let sampleCount: Int
        public let spanSeconds: Int

        public init(trimp: Double, effort: Double, sampleCount: Int, spanSeconds: Int) {
            self.trimp = trimp
            self.effort = effort
            self.sampleCount = sampleCount
            self.spanSeconds = spanSeconds
        }
    }

    public static let minReadings: Int = 600

    public static let minSparseReadings: Int = 20

    public static let minSpanSeconds: Int = 600

    public static let maxStrain: Double = 100.0

    public static let whoopMaxStrain: Double = 21.0

    public static func effortValue(fromWhoopStrain value: Double) -> Double {
        value * (maxStrain / whoopMaxStrain)
    }

    public static let strainDenominator: Double = 7201.0
    static var lnStrainDenominator: Double { log(strainDenominator) }

    static func banisterDailyCeiling(b: Double) -> Double {
        24.0 * 60.0 * 1.0 * banisterScale(forB: b) * exp(b)
    }

    public static let banisterSedentaryHRR: Double = 0.10

    static func banisterBaselineRatePerMinute(b: Double) -> Double {
        banisterScale(forB: b) * banisterSedentaryHRR * exp(b * banisterSedentaryHRR)
    }

    static func banisterBaseline(minutes: Double, b: Double) -> Double {
        banisterBaselineRatePerMinute(b: b) * minutes
    }

    public static func logMapDenominator(method: Method, sex: String) -> Double {
        switch method {
        case .edwards, .curve:
            return strainDenominator
        case .banister:
            let b = sex.lowercased().hasPrefix("f") ? banisterBWomen : banisterBMen

            return banisterDailyCeiling(b: b) - banisterBaseline(minutes: 24.0 * 60.0, b: b) + 1.0
        }
    }

    static let fallbackSampleMin: Double = 1.0 / 60.0

    public static let defaultAge: Int = 30
    public static let defaultRestingHR: Double = 60

    public static let hrmaxMinSamples: Int = 600

    public static let hrmaxPercentile: Double = 99.5

    public static let banisterScale: Double = 0.64
    public static let banisterBMen: Double = 1.92
    public static let banisterBWomen: Double = 1.67

    public static let banisterScaleWomen: Double = 0.86

    static func banisterScale(forB b: Double) -> Double { b == banisterBWomen ? banisterScaleWomen : banisterScale }

    public static let effortCurveA: Double = 5.4591
    public static let effortCurveK: Double = 12.2245
    public static let effortWeightBeta: Double = 0.5646
    public static let effortWeightReference: Double = 55
    public static let effortFloor: Double = 20
    public static let effortFloorWidth: Double = 3
    public static let effortCapExponent: Double = 8

    public static let effortStrengthLoadPerRPEMinute: Double = 0.11

    public static func strengthLoad(rpe: Double, minutes: Double) -> Double {
        guard rpe.isFinite, minutes.isFinite, rpe > 0, minutes > 0 else { return 0 }
        return effortStrengthLoadPerRPEMinute * min(rpe, 10) * minutes
    }

    public static func effortLoad(forEffortValue value: Double) -> Double {
        let s = max(0, min(value, maxStrain - 0.01)) / maxStrain * whoopMaxStrain
        guard s > 0 else { return 0 }
        let p = effortCapExponent
        let b = s * 21 / pow(pow(21, p) - pow(s, p), 1 / p)
        return effortCurveK * expm1(b / effortCurveA)
    }

    public static func effortValue(_ value: Double, addingStrengthLoad load: Double) -> Double {
        guard load > 0 else { return value }
        return effortValue(load: effortLoad(forEffortValue: value) + load)
    }

    public static func effortWeight(pctHRR x: Double) -> Double {
        let z = max(-50, min(50, (x - effortFloor) / effortFloorWidth))
        return exp(effortWeightBeta * (x - effortWeightReference) / 10) / (1 + exp(-z))
    }

    public static func effortScore21(load: Double) -> Double {
        let b = effortCurveA * log1p(max(0, load) / effortCurveK)
        guard b > 0 else { return 0 }
        let p = effortCapExponent, m = max(b, 21)
        return min(21 * b / (m * pow(pow(b / m, p) + pow(21 / m, p), 1 / p)), (21.0).nextDown)
    }

    public static func effortValue(load: Double) -> Double {
        let value = effortScore21(load: load) / whoopMaxStrain * maxStrain
        return min((value * 100).rounded() / 100, maxStrain - 0.01)
    }

    static func effortLoad(_ hr: [HRSample], restingHR: Double, hrReserve: Double, durations: [Double]) -> Double {
        var load = 0.0
        for i in hr.indices {
            load += effortWeight(pctHRR: pctHRR(Double(hr[i].bpm), restingHR: restingHR, hrReserve: hrReserve))
                * durations[i]
        }
        return load
    }

    static let edwardsZones: [(threshold: Double, weight: Int)] = [
        (90.0, 5), (80.0, 4), (70.0, 3), (60.0, 2), (50.0, 1),
    ]

    public enum Method: Sendable, Hashable {
        case edwards, banister, curve

        public var forWorkout: Method { self == .edwards ? .curve : self }
    }

    public static func tanakaHRmax(age: Double) -> Double { 208.0 - 0.7 * age }

    public static func defaultMaxHR(age: Int = defaultAge) -> Int { 220 - age }

    static func percentile(_ sortedValues: [Double], _ pct: Double) -> Double {
        let n = sortedValues.count
        if n == 0 { return 0 }
        if n == 1 { return sortedValues[0] }
        let position = (pct / 100.0) * Double(n - 1)
        let lower = Int(position)
        let upper = min(lower + 1, n - 1)
        let frac = position - Double(lower)
        return sortedValues[lower] + frac * (sortedValues[upper] - sortedValues[lower])
    }

    public static func estimateHRmax(_ hrHistory: [Double], age: Double?) -> (Double, String) {
        let n = hrHistory.count
        let tanaka = age.map { tanakaHRmax(age: $0) }

        if n >= hrmaxMinSamples {
            let observed = percentile(hrHistory.sorted(), hrmaxPercentile)
            guard let t = tanaka else { return (observed, "observed") }
            return observed >= t ? (observed, "observed") : (t, "tanaka")
        }
        if let t = tanaka { return (t, "tanaka") }
        return (0.0, "unknown")
    }

    public static func pctHRR(_ bpm: Double, restingHR: Double, hrReserve: Double) -> Double {
        let pct = (bpm - restingHR) / hrReserve * 100.0
        if pct < 0 { return 0 }
        if pct > 100 { return 100 }
        return pct
    }

    public static func zoneWeight(_ bpm: Double, restingHR: Double, hrReserve: Double) -> Int {
        let pct = (bpm - restingHR) / hrReserve * 100.0
        for (threshold, weight) in edwardsZones where pct >= threshold { return weight }
        return 0
    }

    public static let maxSampleGapMin: Double = 2.0

    public static func effectiveEffort(live: Double?, stored: Double?) -> Double? {
        guard let live else { return stored }
        guard let stored else { return live }
        if live == 0.0 && stored == 0.0 { return 0.0 }
        return Swift.max(live, stored)
    }

    static func sampleDurationMinutes(_ hr: [HRSample]) -> Double {
        guard hr.count >= 2 else { return fallbackSampleMin }
        let deltaS = abs(Double(hr[1].ts - hr[0].ts))
        return deltaS > 0 ? deltaS / 60.0 : fallbackSampleMin
    }

    static func sampleDurationsMinutes(_ hr: [HRSample]) -> [Double] {
        if hr.isEmpty { return [] }
        if hr.count == 1 { return [fallbackSampleMin] }
        var out: [Double] = []
        out.reserveCapacity(hr.count)
        for i in 0..<(hr.count - 1) {
            let deltaS = abs(Double(hr[i + 1].ts - hr[i].ts))
            let minutes = deltaS > 0 ? deltaS / 60.0 : fallbackSampleMin
            out.append(min(minutes, maxSampleGapMin))
        }
        out.append(out[out.count - 1])
        return out
    }

    static func edwardsTRIMP(_ hr: [HRSample], restingHR: Double, hrReserve: Double,
                             durations: [Double]) -> Double {
        var acc = 0.0
        for i in hr.indices {
            acc += Double(zoneWeight(Double(hr[i].bpm), restingHR: restingHR, hrReserve: hrReserve))
                * durations[i]
        }
        return acc
    }

    static func zoneMinutes(_ hr: [HRSample], restingHR: Double, hrReserve: Double,
                            durations: [Double]) -> [Double] {
        var out = [Double](repeating: 0.0, count: 6)
        for i in hr.indices {
            out[zoneWeight(Double(hr[i].bpm), restingHR: restingHR, hrReserve: hrReserve)] += durations[i]
        }
        return out
    }

    static func banisterTRIMP(_ hr: [HRSample], restingHR: Double, hrReserve: Double,
                              durations: [Double], b: Double,
                              floorRatePerMinute: Double = 0.0) -> Double {
        var acc = 0.0
        for i in hr.indices {
            let x = pctHRR(Double(hr[i].bpm), restingHR: restingHR, hrReserve: hrReserve) / 100.0
            if x > 0 {
                let rate = x * banisterScale(forB: b) * exp(b * x)
                acc += durations[i] * max(rate - floorRatePerMinute, 0.0)
            }
        }
        return acc
    }

    public static func trimpToStrain(_ trimp: Double, denominator: Double = strainDenominator) -> Double {
        if trimp <= 0 { return 0 }

        guard denominator > 1 else { return 0 }
        let value = maxStrain * log(trimp + 1.0) / log(denominator)
        return (value * 100).rounded() / 100
    }

    public static func fitStrainDenominator(_ pairs: [(trimp: Double, strain: Double)]) throws -> Double {
        let usable = pairs.filter { $0.trimp > 0 && $0.strain > 0 }
        guard usable.count >= 2 else { throw StrainError.tooFewPairs }
        var sumXX = 0.0, sumXY = 0.0
        for (trimp, strain) in usable {
            let x = log(trimp + 1.0)
            sumXX += x * x
            sumXY += x * strain
        }
        guard sumXY > 0 && sumXX > 0 else { throw StrainError.degenerate }
        return exp(maxStrain * sumXX / sumXY)
    }

    public enum StrainError: Error, Equatable, Sendable {
        case tooFewPairs
        case degenerate
    }

    public static func strain(_ hr: [HRSample],
                              maxHR: Double? = nil,
                              restingHR: Double = defaultRestingHR,
                              method: Method = .edwards,
                              sex: String = "male",
                              denominator: Double? = nil,

                              diag: ((String) -> Void)? = nil,
                              day: String = "") -> Double? {

        let resolvedDenominator = denominator ?? logMapDenominator(method: method, sex: sex)

        let key = StrainKey(
            hr: StreamFingerprint.of(hr, ts: { $0.ts }, quant: { Int($0.bpm) }),
            maxHR: maxHR, restingHR: restingHR, method: method,
            sexF: sex.lowercased().hasPrefix("f"), denom: resolvedDenominator)

        guard diag == nil else {
            return strainUncached(hr, maxHR: maxHR, restingHR: restingHR, method: method, sex: sex,
                                  denominator: resolvedDenominator, diag: diag, day: day)
        }
        return strainCache.value(key) {
            strainUncached(hr, maxHR: maxHR, restingHR: restingHR, method: method, sex: sex,
                           denominator: resolvedDenominator, diag: nil, day: day)
        }
    }

    public static func cardioLoad(_ hr: [HRSample], maxHR: Double? = nil,
                                  restingHR: Double = defaultRestingHR,
                                  method: Method = .edwards, sex: String = "male") -> CardioLoadResult? {
        let effMax = maxHR ?? Double(defaultMaxHR())
        let span = max(0, (hr.map(\.ts).max() ?? 0) - (hr.map(\.ts).min() ?? 0))
        let enough = hr.count >= minReadings || (hr.count >= minSparseReadings && span >= minSpanSeconds)
        guard enough, effMax > restingHR else { return nil }
        let durations = sampleDurationsMinutes(hr)
        let reserve = effMax - restingHR
        let trimp: Double
        let denominator = logMapDenominator(method: method, sex: sex)
        switch method {
        case .edwards, .curve:
            trimp = edwardsTRIMP(hr, restingHR: restingHR, hrReserve: reserve, durations: durations)
        case .banister:
            let b = sex.lowercased().hasPrefix("f") ? banisterBWomen : banisterBMen
            trimp = banisterTRIMP(hr, restingHR: restingHR, hrReserve: reserve, durations: durations,
                                  b: b, floorRatePerMinute: banisterBaselineRatePerMinute(b: b))
        }
        return CardioLoadResult(trimp: trimp, effort: trimpToStrain(trimp, denominator: denominator),
                                sampleCount: hr.count, spanSeconds: span)
    }

    public static func edwardsTrainingLoad(_ hr: [HRSample], maxHR: Double? = nil) -> CardioLoadResult? {
        let effectiveMax = maxHR ?? Double(defaultMaxHR())
        guard effectiveMax > 0 else { return nil }
        let ordered = hr.sorted { $0.ts < $1.ts }
        let span = max(0, (ordered.last?.ts ?? 0) - (ordered.first?.ts ?? 0))
        let enough = ordered.count >= minReadings
            || (ordered.count >= minSparseReadings && span >= minSpanSeconds)
        guard enough else { return nil }

        var durations = [Double](repeating: fallbackSampleMin, count: ordered.count)
        if ordered.count > 1 {
            for index in 0..<(ordered.count - 1) {
                let gap = ordered[index + 1].ts - ordered[index].ts
                durations[index] = gap > 0 && Double(gap) <= maxSampleGapMin * 60
                    ? Double(gap) / 60 : 0
            }
            durations[ordered.count - 1] = durations.dropLast().last(where: { $0 > 0 }) ?? fallbackSampleMin
        }

        var trimp = 0.0
        for index in ordered.indices {
            let percentage = Double(ordered[index].bpm) / effectiveMax
            let weight: Double
            if percentage >= 0.90 { weight = 5 }
            else if percentage >= 0.80 { weight = 4 }
            else if percentage >= 0.70 { weight = 3 }
            else if percentage >= 0.60 { weight = 2 }
            else if percentage >= 0.50 { weight = 1 }
            else { weight = 0 }
            trimp += weight * durations[index]
        }
        return CardioLoadResult(trimp: trimp, effort: trimpToStrain(trimp),
                                sampleCount: ordered.count, spanSeconds: span)
    }

    public static func dayCalibrationLine(day: String, hrmax: Double?, hrmaxSource: String,
                                          tanaka: Double?, observedPeak: Double?,
                                          restingHR: Double) -> String {

        var out = "effort calib day=\(day) hrmax=\(WorkoutDetector.round0(hrmax))"
        out += " src=\(hrmaxSource) tanaka=\(WorkoutDetector.round0(tanaka))"
        out += " peak=\(WorkoutDetector.round0(observedPeak)) rhr=\(WorkoutDetector.round0(restingHR))"
        return out
    }

    public static func sustainedPeakField(_ sustainedPeak: Double?) -> String {
        " sustained=\(WorkoutDetector.round0(sustainedPeak))"
    }

    public static let sustainedPeakSamples = 5
    public static let sustainedPeakWindowS = 60

    public static func sustainedPeak(_ hr: [HRSample],
                                     samples: Int = sustainedPeakSamples,
                                     windowS: Int = sustainedPeakWindowS) -> Double? {
        guard samples > 0, hr.count >= samples else { return nil }

        let sorted = hr.sorted { ($0.ts, $0.bpm) < ($1.ts, $1.bpm) }
        var best: Int?
        for i in 0 ... (sorted.count - samples) {
            let last = i + samples - 1
            guard sorted[last].ts - sorted[i].ts <= windowS else { continue }
            let held = sorted[i ... last].lazy.map { $0.bpm }.min() ?? sorted[i].bpm
            best = max(best ?? held, held)
        }
        return best.map(Double.init)
    }

    public static func sustainedPeakSpanField(_ spanS: Int?) -> String {
        " span=\(spanS.map(String.init) ?? "nil")"
    }

    public static func sustainedPeakSpan(_ hr: [HRSample],
                                         samples: Int = sustainedPeakSamples,
                                         windowS: Int = sustainedPeakWindowS) -> Int? {
        guard samples > 0, hr.count >= samples else { return nil }
        let sorted = hr.sorted { ($0.ts, $0.bpm) < ($1.ts, $1.bpm) }
        var best: (held: Int, span: Int)?
        for i in 0 ... (sorted.count - samples) {
            let last = i + samples - 1
            let span = sorted[last].ts - sorted[i].ts
            guard span <= windowS else { continue }
            let held = sorted[i ... last].lazy.map { $0.bpm }.min() ?? sorted[i].bpm
            if let b = best, (b.held, b.span) >= (held, span) { continue }
            best = (held, span)
        }
        return best?.span
    }

    public static func scoreFunnelLine(day: String, hrSamples: Int, enough: Bool,
                                       maxHR: Double, maxHRProvided: Bool, restingHR: Double,
                                       method: Method, trimp: Double?, strain: Double?,
                                       zoneMinutes: [Double]? = nil) -> String {
        func r1(_ v: Double) -> String { String(format: "%.1f", v) }

        let src: String = maxHRProvided ? "provided" : "default"
        let trimpText: String = trimp.map(r1) ?? "n/a"
        let strainText: String = strain.map(r1) ?? "n/a"
        var out = "effort score day=\(day) hr=\(hrSamples) enough=\(enough)"
        out += " hrMax=\(r1(maxHR))(\(src))"
        out += " rhr=\(r1(restingHR)) reserve=\(r1(maxHR - restingHR))"

        out += " method=\(method)"
        out += " trimp=\(trimpText) strain=\(strainText)"

        if let zones = zoneMinutes, zones.count == 6 {
            for i in 0..<6 { out += " z\(i)=\(r1(zones[i]))" }
        } else {
            out += " zones=n/a"
        }
        return out
    }

    private struct StrainKey: Hashable {
        let hr: StreamFingerprint
        let maxHR: Double?; let restingHR: Double; let method: Method
        let sexF: Bool; let denom: Double
    }
    private static let strainCache = AnalyticsMemoCache<StrainKey, Double?>(capacity: 48)

    private static func strainUncached(_ hr: [HRSample], maxHR: Double?, restingHR: Double,
                                       method: Method, sex: String, denominator: Double,
                                       diag: ((String) -> Void)? = nil, day: String = "") -> Double? {
        let effMax = maxHR ?? Double(defaultMaxHR())

        let enoughData: Bool
        if hr.count >= minReadings {
            enoughData = true
        } else if hr.count >= minSparseReadings {
            let tss = hr.map { $0.ts }
            enoughData = ((tss.max() ?? 0) - (tss.min() ?? 0)) >= minSpanSeconds
        } else {
            enoughData = false
        }
        if !enoughData || effMax <= restingHR {

            diag?(scoreFunnelLine(day: day, hrSamples: hr.count, enough: enoughData, maxHR: effMax,
                                  maxHRProvided: maxHR != nil, restingHR: restingHR, method: method,
                                  trimp: nil, strain: nil))
            return nil
        }

        let durations = sampleDurationsMinutes(hr)
        let hrReserve = effMax - restingHR

        let trimp: Double
        switch method {
        case .banister:
            let b = sex.lowercased().hasPrefix("f") ? banisterBWomen : banisterBMen

            trimp = banisterTRIMP(hr, restingHR: restingHR, hrReserve: hrReserve,
                                  durations: durations, b: b,
                                  floorRatePerMinute: banisterBaselineRatePerMinute(b: b))
        case .edwards:
            trimp = edwardsTRIMP(hr, restingHR: restingHR, hrReserve: hrReserve,
                                 durations: durations)
        case .curve:
            trimp = effortLoad(hr, restingHR: restingHR, hrReserve: hrReserve, durations: durations)
        }
        let scored = method == .curve ? effortValue(load: trimp) : trimpToStrain(trimp, denominator: denominator)

        let zones: [Double]? = diag == nil ? nil
            : zoneMinutes(hr, restingHR: restingHR, hrReserve: hrReserve, durations: durations)
        diag?(scoreFunnelLine(day: day, hrSamples: hr.count, enough: enoughData, maxHR: effMax,
                              maxHRProvided: maxHR != nil, restingHR: restingHR, method: method,
                              trimp: trimp, strain: scored, zoneMinutes: zones))
        return scored
    }
}
