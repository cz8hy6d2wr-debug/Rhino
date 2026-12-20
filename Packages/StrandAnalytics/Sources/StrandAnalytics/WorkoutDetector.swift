import Foundation
import WhoopProtocol
import WhoopStore

public struct UserProfile: Equatable, Sendable {
    public var weightKg: Double
    public var heightCm: Double
    public var age: Double
    public var sex: String

    public var stepTicksPerStep: Double
    public init(weightKg: Double = 70.0, heightCm: Double = 170.0,
                age: Double = 30.0, sex: String = "nonbinary",
                stepTicksPerStep: Double = 1.0) {
        self.weightKg = weightKg; self.heightCm = heightCm
        self.age = age; self.sex = sex
        self.stepTicksPerStep = stepTicksPerStep
    }

    public var cacheKey: String {
        "w=\(weightKg.bitPattern),h=\(heightCm.bitPattern),a=\(age.bitPattern),s=\(sex),t=\(stepTicksPerStep.bitPattern)"
    }
}

public struct ExerciseSession: Equatable, Sendable, Codable {
    public let start: Int
    public let end: Int
    public let avgHR: Double
    public let peakHR: Int
    public let strain: Double?
    public let durationS: Double

    public let zoneTimePct: [Int: Double]

    public let avgHRRPct: Double?

    public let hrmax: Double?

    public let hrmaxSource: String
    public let caloriesKcal: Double?
    public let caloriesKJ: Double?

    public let hrCoveragePct: Double?

    public init(start: Int, end: Int, avgHR: Double, peakHR: Int, strain: Double?,
                durationS: Double, zoneTimePct: [Int: Double], avgHRRPct: Double?,
                hrmax: Double?, hrmaxSource: String,
                caloriesKcal: Double?, caloriesKJ: Double?,
                hrCoveragePct: Double? = nil) {
        self.start = start; self.end = end; self.avgHR = avgHR; self.peakHR = peakHR
        self.strain = strain; self.durationS = durationS; self.zoneTimePct = zoneTimePct
        self.avgHRRPct = avgHRRPct; self.hrmax = hrmax; self.hrmaxSource = hrmaxSource
        self.caloriesKcal = caloriesKcal; self.caloriesKJ = caloriesKJ
        self.hrCoveragePct = hrCoveragePct
    }
}

public enum WorkoutDetector {

    public static let minExerciseMin: Double = 5.0
    public static let hrMarginBPM: Double = 15.0
    public static let motionThreshold: Double = 0.20
    public static let motionSmoothS: Double = 10.0
    public static let mergeGapS: Double = 150.0
    public static let minIntensityZ2Plus: Double = 0.50
    public static let alignToleranceS: Double = 5.0
    public static let restingPercentile: Double = 10.0

    public static let bridgeGapS: Double = 300.0

    public struct ActivityPoint: Equatable, Sendable {
        public let ts: Int
        public let intensity: Double
    }

    public static func activitySeries(_ gravity: [GravitySample]) -> [ActivityPoint] {
        if gravity.isEmpty { return [] }
        let rows = gravity.sorted { $0.ts < $1.ts }
        var series: [ActivityPoint] = []
        series.reserveCapacity(rows.count)
        var prev: GravitySample? = nil
        for (i, row) in rows.enumerated() {
            let intensity: Double
            if i == 0 { intensity = 0.0 }
            else if let p = prev {
                let dx = row.x - p.x, dy = row.y - p.y, dz = row.z - p.z
                intensity = (dx * dx + dy * dy + dz * dz).squareRoot()
            } else { intensity = 0.0 }
            series.append(ActivityPoint(ts: row.ts, intensity: intensity))
            prev = row
        }
        return series
    }

    static func cleanHR(_ hr: [HRSample]) -> [(ts: Int, bpm: Double)] {
        hr.map { (ts: $0.ts, bpm: Double($0.bpm)) }.sorted { $0.ts < $1.ts }
    }

    static func deriveRestingHR(_ hrSeg: [(ts: Int, bpm: Double)]) -> Double {
        let bpms = hrSeg.map { $0.bpm }.sorted()
        precondition(!bpms.isEmpty, "deriveRestingHR called with empty segment")
        let rank = max(1, Int(ceil(restingPercentile / 100.0 * Double(bpms.count))))
        return bpms[rank - 1]
    }

    public struct DetectionFunnel: Equatable, Sendable, Codable {

        public var hrSamples = 0
        public var motionSamples = 0

        public var restingHR: Double? = nil
        public var hrFloor: Double? = nil

        public var motionPassed = 0

        public var hrMissing = 0

        public var hrTooLow = 0

        public var active = 0

        public var runs = 0
        public var bridged = 0

        public var longestRunS = 0
        public var meanRunS = 0

        public var droppedShort = 0
        public var droppedNoHR = 0
        public var droppedLowIntensity = 0
        public var kept = 0

        public init() {}
    }

    public static func detectionFunnelLine(day: String, funnel f: DetectionFunnel) -> String {
        "workout detect day=\(day) hr=\(f.hrSamples) motion=\(f.motionSamples) "
            + "restHR=\(round0(f.restingHR)) floor=\(round0(f.hrFloor)) "
            + "motionOK=\(f.motionPassed) hrMissing=\(f.hrMissing) hrTooLow=\(f.hrTooLow) "
            + "active=\(f.active) runs=\(f.runs) bridged=\(f.bridged) "
            + "longestRunS=\(f.longestRunS) meanRunS=\(f.meanRunS) "
            + "short=\(f.droppedShort) noHR=\(f.droppedNoHR) lowIntensity=\(f.droppedLowIntensity) "
            + "kept=\(f.kept)"
    }

    public static func hrCoveragePct(sampleTs: [Int], start: Int, end: Int,
                                     bucketSeconds: Int = 60) -> Double? {
        guard end > start, bucketSeconds > 0 else { return nil }

        let buckets = max(1, ((end - start) + bucketSeconds - 1) / bucketSeconds)
        var seen = Set<Int>()
        for ts in sampleTs where ts >= start && ts < end {
            seen.insert((ts - start) / bucketSeconds)
        }
        return Double(seen.count) / Double(buckets) * 100.0
    }

    public static func boutCalibrationLine(day: String, durMin: Int, hrmax: Double?, hrmaxSource: String,
                                           avgHRRPct: Double?, hrCoveragePct: Double?,
                                           strain: Double?) -> String {
        return "effort bout day=\(day) durMin=\(durMin) hrmax=\(round0(hrmax)) src=\(hrmaxSource) "
            + "avgHRR=\(round0(avgHRRPct)) cover=\(round0(hrCoveragePct)) effort=\(round1(strain))"
    }

    static let printableMagnitudeLimit = 1e15

    static func round0(_ v: Double?) -> String {
        guard let v, v.isFinite, abs(v) < printableMagnitudeLimit else { return "nil" }
        return (v < 0 ? "-" : "") + String(Int(abs(v).rounded()))
    }

    static func round1(_ v: Double?) -> String {
        guard let v, v.isFinite, abs(v) < printableMagnitudeLimit else { return "nil" }
        let t = Int((abs(v) * 10).rounded())
        return "\(v < 0 ? "-" : "")\(t / 10).\(t % 10)"
    }

    static func nearest(_ sortedTs: [Int], _ values: [Double], _ ts: Int, _ tol: Double) -> Double? {
        if sortedTs.isEmpty { return nil }

        var lo = 0, hi = sortedTs.count
        while lo < hi { let mid = (lo + hi) / 2; if sortedTs[mid] < ts { lo = mid + 1 } else { hi = mid } }
        let i = lo
        var bestV: Double? = nil
        var bestD = tol
        for j in [i - 1, i] where j >= 0 && j < sortedTs.count {
            let d = abs(Double(sortedTs[j] - ts))
            if d <= bestD { bestD = d; bestV = values[j] }
        }
        return bestV
    }

    static func smoothedIntensity(_ motion: [ActivityPoint], windowS: Double) -> [Double] {
        let ts = motion.map { $0.ts }
        let raw = motion.map { $0.intensity.isFinite ? $0.intensity : 0.0 }
        var out: [Double] = []
        out.reserveCapacity(motion.count)
        var lo = 0
        var running = 0.0
        for i in 0..<motion.count {
            running += raw[i]
            while Double(ts[i] - ts[lo]) > windowS { running -= raw[lo]; lo += 1 }
            out.append(running / Double(i - lo + 1))
        }
        return out
    }

    static func boutIntensity(_ hrSeries: [(ts: Int, bpm: Double)],
                              restingHR: Double, maxHR: Double) -> ([Int: Double], Double?) {
        if hrSeries.isEmpty || maxHR <= restingHR { return ([:], nil) }
        let hrReserve = maxHR - restingHR
        var zoneCounts = [Int: Int]()
        for z in 0...5 { zoneCounts[z] = 0 }
        var hrrVals: [Double] = []
        for r in hrSeries {
            let z = StrainScorer.zoneWeight(r.bpm, restingHR: restingHR, hrReserve: hrReserve)
            zoneCounts[z, default: 0] += 1
            hrrVals.append(StrainScorer.pctHRR(r.bpm, restingHR: restingHR, hrReserve: hrReserve))
        }
        let n = Double(hrSeries.count)
        var zonePct = [Int: Double]()
        for (z, c) in zoneCounts { zonePct[z] = ((Double(c) / n * 100.0) * 10).rounded() / 10 }
        let avgHRR = ((hrrVals.reduce(0, +) / n) * 10).rounded() / 10
        return (zonePct, avgHRR)
    }

    static func bridgeRuns(_ runs: [(Int, Int)],
                           hrSeg: [(ts: Int, bpm: Double)],
                           hrFloor: Double) -> [(Int, Int)] {
        guard runs.count > 1 else { return runs }
        var merged: [(Int, Int)] = []
        var curStart = runs[0].0
        var curEnd = runs[0].1
        for next in runs.dropFirst() {
            let gap = Double(next.0 - curEnd)
            var bridge = false
            if gap <= bridgeGapS {

                let gapHR = hrSeg.filter { $0.ts > curEnd && $0.ts < next.0 }.map { $0.bpm }
                if gapHR.isEmpty {
                    bridge = true
                } else {
                    let meanGapHR = gapHR.reduce(0, +) / Double(gapHR.count)
                    bridge = meanGapHR > hrFloor
                }
            }
            if bridge {
                curEnd = max(curEnd, next.1)
            } else {
                merged.append((curStart, curEnd))
                curStart = next.0
                curEnd = next.1
            }
        }
        merged.append((curStart, curEnd))
        return merged
    }

    static func backdatedStart(_ coreStart: Int, _ motionTs: [Int], _ smooth: [Double]) -> Int {
        var i = motionTs.firstIndex(where: { $0 >= coreStart }) ?? motionTs.count
        guard i < motionTs.count else { return coreStart }
        var start = coreStart
        var prevTs = motionTs[i]
        while i > 0 {
            i -= 1
            if smooth[i] <= motionThreshold { break }
            if Double(prevTs - motionTs[i]) > mergeGapS { break }
            start = motionTs[i]
            prevTs = motionTs[i]
        }
        return start
    }

    public static func detect(hr: [HRSample],
                              gravity: [GravitySample],
                              restingHR: Double? = nil,
                              maxHR: Double? = nil,
                              age: Double? = nil,
                              profile: UserProfile? = nil,

                              effortMethod: StrainScorer.Method = .edwards,

                              funnel: ((DetectionFunnel) -> Void)? = nil) -> [ExerciseSession] {

        var f = DetectionFunnel()
        defer { funnel?(f) }

        let hrSeg = cleanHR(hr)
        let motion = activitySeries(gravity)
        f.hrSamples = hrSeg.count
        f.motionSamples = motion.count
        if hrSeg.isEmpty || motion.isEmpty { return [] }

        let restHR = restingHR ?? deriveRestingHR(hrSeg)
        let hrFloor = restHR + hrMarginBPM
        f.restingHR = restHR
        f.hrFloor = hrFloor

        let effMaxHR: Double?
        let hrmaxSource: String
        if let m = maxHR {
            effMaxHR = m; hrmaxSource = "caller"
        } else {
            let (est, src) = StrainScorer.estimateHRmax(hrSeg.map { $0.bpm }, age: age)
            effMaxHR = est == 0.0 ? nil : est
            hrmaxSource = src
        }

        let hrTs = hrSeg.map { $0.ts }
        let hrBpm = hrSeg.map { $0.bpm }
        let smooth = smoothedIntensity(motion, windowS: motionSmoothS)
        let motionTs = motion.map { $0.ts }

        var activeTs: [Int] = []
        for (p, inten) in zip(motion, smooth) {
            if inten <= motionThreshold { continue }
            f.motionPassed += 1

            guard let bpm = nearest(hrTs, hrBpm, p.ts, alignToleranceS) else { f.hrMissing += 1; continue }
            guard bpm > hrFloor else { f.hrTooLow += 1; continue }
            activeTs.append(p.ts)
        }
        f.active = activeTs.count
        if activeTs.isEmpty { return [] }

        var runs: [(Int, Int)] = []
        var runStart = activeTs[0]
        var prev = activeTs[0]
        for ts in activeTs.dropFirst() {
            if Double(ts - prev) > mergeGapS { runs.append((runStart, prev)); runStart = ts }
            prev = ts
        }
        runs.append((runStart, prev))
        f.runs = runs.count

        runs = bridgeRuns(runs, hrSeg: hrSeg, hrFloor: hrFloor)
        f.bridged = runs.count

        if !runs.isEmpty {
            let durs = runs.map { max(0, $0.1 - $0.0) }
            f.longestRunS = durs.max() ?? 0
            f.meanRunS = durs.reduce(0, +) / durs.count
        }

        let minDurS = minExerciseMin * 60.0
        var sessions: [ExerciseSession] = []
        for (idx, run) in runs.enumerated() {
            let (start, end) = run

            if Double(end - start) < minDurS - motionSmoothS { f.droppedShort += 1; continue }

            let core = hrSeg.filter { $0.ts >= start && $0.ts <= end }
            if core.isEmpty { f.droppedNoHR += 1; continue }

            var zonePct: [Int: Double] = [:]
            var avgHRR: Double? = nil
            if let m = effMaxHR, m > restHR {
                (zonePct, avgHRR) = boutIntensity(core, restingHR: restHR, maxHR: m)
            }

            if !zonePct.isEmpty {
                let z2plus = (2...5).reduce(0.0) { $0 + (zonePct[$1] ?? 0.0) } / 100.0
                if z2plus < minIntensityZ2Plus { f.droppedLowIntensity += 1; continue }
            }

            let floor = idx > 0 ? runs[idx - 1].1 + 1 : Int.min
            let effStart = max(Self.backdatedStart(start, motionTs, smooth), floor)
            let window = hrSeg.filter { $0.ts >= effStart && $0.ts <= end }
            if window.isEmpty { f.droppedNoHR += 1; continue }
            let bpms = window.map { $0.bpm }
            let hrSamples = window.map { HRSample(ts: $0.ts, bpm: Int($0.bpm.rounded())) }

            var kcal: Double? = nil
            var kj: Double? = nil
            if let profile = profile {
                let (k, j) = Calories.estimateBoutCalories(hrSamples, profile: profile,
                                                           hrmax: effMaxHR, restingHR: restHR)
                kcal = k; kj = j
            }

            guard !bpms.isEmpty else { f.droppedNoHR += 1; continue }
            let avg = bpms.reduce(0, +) / Double(bpms.count)
            let peak = Int(bpms.max()!.rounded())
            let strain = StrainScorer.strain(hrSamples, maxHR: effMaxHR, restingHR: restHR,
                                             method: effortMethod.forWorkout, sex: profile?.sex ?? "male")

            sessions.append(ExerciseSession(
                start: effStart, end: end, avgHR: avg, peakHR: peak, strain: strain,
                durationS: Double(end - effStart), zoneTimePct: zonePct, avgHRRPct: avgHRR,
                hrmax: effMaxHR, hrmaxSource: hrmaxSource, caloriesKcal: kcal, caloriesKJ: kj,
                hrCoveragePct: hrCoveragePct(sampleTs: hrSamples.map { $0.ts },
                                             start: effStart, end: end)))
        }
        f.kept = sessions.count
        return sessions
    }

    public static func backfillWorkout(_ real: WorkoutRow, avgBpm: Int, peakHR: Int, caloriesKcal: Double?, strain: Double?) -> WorkoutRow {
        WorkoutRow(
            startTs: real.startTs, endTs: real.endTs, sport: real.sport, source: real.source,
            durationS: real.durationS,
            energyKcal: real.energyKcal ?? caloriesKcal,
            avgHr: real.avgHr ?? avgBpm,
            maxHr: real.maxHr ?? peakHR,
            strain: real.strain ?? strain,
            distanceM: real.distanceM, zonesJSON: real.zonesJSON, notes: real.notes,
            steps: real.steps)
    }
}

public enum Calories {

    public struct DayEnergyEstimate: Equatable, Sendable {
        public let restingKcal: Double
        public let activeKcal: Double
        public let observedSeconds: Double

        public var totalKcal: Double { restingKcal + activeKcal }
    }

    struct Coeffs: Equatable {
        let restingAlpha: Double
        let restingWeight: Double
        let restingHeight: Double
        let restingAge: Double

        let workoutHR: Double
        let workoutWeight: Double
        let workoutAge: Double
        let workoutAlpha: Double

        let fitHR: Double
        let fitVO2: Double
        let fitWeight: Double
        let fitAge: Double
        let fitAlpha: Double
    }

    static let male = Coeffs(restingAlpha: 88.362, restingWeight: 13.397, restingHeight: 479.9,
                             restingAge: 5.677, workoutHR: 0.6, workoutWeight: 0.19,
                             workoutAge: 0.2, workoutAlpha: -50.0,
                             fitHR: 0.634, fitVO2: 0.404, fitWeight: 0.394, fitAge: 0.271,
                             fitAlpha: -95.7735)
    static let female = Coeffs(restingAlpha: 447.593, restingWeight: 9.247, restingHeight: 309.8,
                               restingAge: 4.33, workoutHR: 0.4, workoutWeight: -0.13,
                               workoutAge: 0.07, workoutAlpha: -15.0,
                               fitHR: 0.450, fitVO2: 0.380, fitWeight: 0.103, fitAge: 0.274,
                               fitAlpha: -59.3954)

    static let nonbinary = Coeffs(restingAlpha: 267.9775, restingWeight: 11.322, restingHeight: 394.85,
                                  restingAge: 5.0035, workoutHR: 0.5, workoutWeight: 0.03,
                                  workoutAge: 0.135, workoutAlpha: -32.5,
                                  fitHR: 0.542, fitVO2: 0.392, fitWeight: 0.2485, fitAge: 0.2725,
                                  fitAlpha: -77.58445)

    static let activeHRRFraction = 0.30

    static let dayActiveHRRFraction = 0.50

    static let dayMaxObservedGapS: Double = 60.0
    static let dayMaxObservedSpanS: Double = 86_400.0
    static let workoutDivisor = 251.04

    static func resolveCoeffs(_ sex: String) -> Coeffs {
        switch sex.lowercased() {
        case "male": return male
        case "female": return female
        case "nonbinary": return nonbinary
        default: return nonbinary
        }
    }

    static func restingKcalPerS(_ c: Coeffs, weightKg: Double, heightCm: Double, age: Double) -> Double {
        max(0.0, bmrKcalPerDay(c, weightKg: weightKg, heightCm: heightCm, age: age)) / 86_400.0
    }

    static func bmrKcalPerDay(_ c: Coeffs, weightKg: Double, heightCm: Double, age: Double) -> Double {
        let heightM = heightCm / 100.0
        return c.restingAlpha + c.restingWeight * weightKg + c.restingHeight * heightM - c.restingAge * age
    }

    public static func bmrKcalPerDay(profile: UserProfile) -> Double? {
        guard profile.weightKg > 0, profile.heightCm > 0, profile.age > 0 else { return nil }
        let value = bmrKcalPerDay(resolveCoeffs(profile.sex),
                                  weightKg: profile.weightKg,
                                  heightCm: profile.heightCm,
                                  age: profile.age)
        return value > 0 ? value : nil
    }

    public static func vo2maxFor(hrmax: Double, restingHR: Double?) -> Double? {
        guard let rhr = restingHR, rhr > 0, hrmax > 0 else { return nil }
        return 15.3 * hrmax / rhr
    }

    static func activeKcalPerS(_ c: Coeffs, hr: Double, hrmax: Double, weightKg: Double, age: Double,
                               vo2max: Double? = nil) -> Double {

        if vo2max == nil, c == nonbinary {
            return (activeKcalPerS(male, hr: hr, hrmax: hrmax, weightKg: weightKg, age: age)
                    + activeKcalPerS(female, hr: hr, hrmax: hrmax, weightKg: weightKg, age: age)) / 2
        }
        let eeKjMin: Double
        if let vo2 = vo2max {
            eeKjMin = c.fitHR * min(hr, hrmax) + c.fitVO2 * vo2 + c.fitWeight * weightKg
                + c.fitAge * age + c.fitAlpha
        } else {
            eeKjMin = c.workoutHR * min(hr, hrmax) + c.workoutWeight * weightKg
                + c.workoutAge * age + c.workoutAlpha
        }
        return max(0.0, eeKjMin) / workoutDivisor
    }

    public static func estimateBoutCalories(_ hrSamples: [HRSample],
                                            profile: UserProfile,
                                            hrmax: Double?,
                                            restingHR: Double?) -> (Double, Double) {
        let weightKg = profile.weightKg > 0 ? profile.weightKg : 70.0
        let heightCm = profile.heightCm > 0 ? profile.heightCm : 170.0
        let age = profile.age > 0 ? profile.age : 30.0
        let coeffs = resolveCoeffs(profile.sex)

        let effHRmax = hrmax ?? 220.0
        let effResting = restingHR ?? 60.0
        let activeThreshold = effResting + activeHRRFraction * (effHRmax - effResting)

        let restingRate = restingKcalPerS(coeffs, weightKg: weightKg, heightCm: heightCm, age: age)

        let vo2max = vo2maxFor(hrmax: effHRmax, restingHR: restingHR)

        let ordered = hrSamples.sorted { $0.ts < $1.ts }
        var totalKcal = 0.0
        for i in ordered.indices {
            let bpm = Double(ordered[i].bpm)
            let dur: Double
            if i < ordered.count - 1 {
                let gap = Double(ordered[i + 1].ts - ordered[i].ts)
                dur = gap > 0 ? min(gap, WorkoutDetector.mergeGapS) : 1.0
            } else {
                dur = 1.0
            }
            if bpm < activeThreshold {
                totalKcal += restingRate * dur
            } else {
                totalKcal += activeKcalPerS(coeffs, hr: bpm, hrmax: effHRmax, weightKg: weightKg, age: age, vo2max: vo2max) * dur
            }
        }
        return (totalKcal, totalKcal * 4.184)
    }

    public static func estimateDayEnergy(_ hrSamples: [HRSample],
                                         profile: UserProfile,
                                         hrmax: Double?,
                                         restingHR: Double?) -> DayEnergyEstimate {
        if hrSamples.isEmpty {
            return DayEnergyEstimate(restingKcal: 0, activeKcal: 0, observedSeconds: 0)
        }

        let weightKg = profile.weightKg > 0 ? profile.weightKg : 70.0
        let heightCm = profile.heightCm > 0 ? profile.heightCm : 170.0
        let age = profile.age > 0 ? profile.age : 30.0
        let coeffs = resolveCoeffs(profile.sex)

        let effHRmax = hrmax ?? 220.0
        let effResting = restingHR ?? 60.0

        let activeThreshold = effResting + dayActiveHRRFraction * (effHRmax - effResting)

        let restingRate = restingKcalPerS(coeffs, weightKg: weightKg, heightCm: heightCm, age: age)

        let vo2max = vo2maxFor(hrmax: effHRmax, restingHR: restingHR)

        let ordered = hrSamples.sorted { $0.ts != $1.ts ? $0.ts < $1.ts : $0.bpm > $1.bpm }
        let positiveGaps = sortedPositiveGaps(ordered.map(\.ts))
        let nominalSampleS = nominalSampleSeconds(positiveGaps)
        let observedSeconds = Calories.observedSeconds(positiveGaps)
        let restingKcal = restingRate * observedSeconds

        var activeKcal = 0.0
        for i in ordered.indices {
            let durationS: Double

            if i < ordered.count - 1 {
                let gap = Double(ordered[i + 1].ts - ordered[i].ts)
                durationS = gap > 0 ? min(gap, nominalSampleS) : 0.0
            } else {
                durationS = nominalSampleS
            }
            let bpm = Double(ordered[i].bpm)
            guard bpm >= activeThreshold else { continue }
            let grossRate = activeKcalPerS(coeffs, hr: bpm, hrmax: effHRmax,
                                           weightKg: weightKg, age: age, vo2max: vo2max)
            activeKcal += max(0.0, grossRate - restingRate) * durationS
        }
        return DayEnergyEstimate(restingKcal: restingKcal, activeKcal: activeKcal,
                                 observedSeconds: observedSeconds)
    }

    public static func wornSeconds(_ hrSamples: [HRSample]) -> Double {
        guard !hrSamples.isEmpty else { return 0 }
        return observedSeconds(sortedPositiveGaps(hrSamples.map(\.ts).sorted()))
    }

    static func sortedPositiveGaps(_ sortedTs: [Int]) -> [Double] {
        zip(sortedTs, sortedTs.dropFirst()).map { Double($1 - $0) }.filter { $0 > 0 }.sorted()
    }

    static func nominalSampleSeconds(_ positiveGaps: [Double]) -> Double {
        guard !positiveGaps.isEmpty else { return 1.0 }
        let mid = positiveGaps.count / 2
        let median = positiveGaps.count.isMultiple(of: 2)
            ? (positiveGaps[mid - 1] + positiveGaps[mid]) / 2.0
            : positiveGaps[mid]
        return min(median, dayMaxObservedGapS)
    }

    static func observedSeconds(_ positiveGaps: [Double]) -> Double {
        min(dayMaxObservedSpanS, positiveGaps.reduce(nominalSampleSeconds(positiveGaps)) { $0 + min($1, dayMaxObservedGapS) })
    }

    public static func estimateDayCalories(_ hrSamples: [HRSample],
                                           profile: UserProfile,
                                           hrmax: Double?,
                                           restingHR: Double?) -> Double {
        estimateDayEnergy(hrSamples, profile: profile, hrmax: hrmax,
                          restingHR: restingHR).totalKcal
    }
}
