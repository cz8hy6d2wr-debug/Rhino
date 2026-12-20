import Foundation
import WhoopProtocol

public enum SleepStagerV2 {

    public static func stageSession(start: Int, end: Int, grav: [GravitySample],
                                    hr: [HRSample], rr: [RRInterval], resp: [RespSample]) -> [StageSegment] {

        let stableOrder: (Int, (Int) -> Int) -> [Int]? = { count, tsAt in
            if count < 2 { return nil }
            var hasInversion = false
            for i in 1..<count where tsAt(i - 1) > tsAt(i) {
                hasInversion = true
                break
            }
            if !hasInversion { return nil }
            return (0..<count).sorted { lhs, rhs in
                let lts = tsAt(lhs), rts = tsAt(rhs)
                return lts == rts ? lhs < rhs : lts < rts
            }
        }
        let gravO = stableOrder(grav.count, { grav[$0].ts }).map { $0.map { grav[$0] } } ?? grav
        let hrO = stableOrder(hr.count, { hr[$0].ts }).map { $0.map { hr[$0] } } ?? hr
        let rrO = stableOrder(rr.count, { rr[$0].ts }).map { $0.map { rr[$0] } } ?? rr
        let gravW = clipToWindow(gravO,
                                 lo: start - Self.padLo, hi: end + Self.padHi, ts: { $0.ts })
        let hrW = clipToWindow(hrO,
                               lo: start - Self.padLo, hi: end + Self.padHi, ts: { $0.ts })
        let rrW = clipToWindow(rrO,
                               lo: start - Self.padLo, hi: end + Self.padHi, ts: { $0.ts })
        let key = V2Key(
            start: start, end: end,
            grav: StreamFingerprint.of(gravW, ts: { $0.ts }, quant: {
                StreamFingerprint.gravityQuant(x: $0.x, y: $0.y, z: $0.z)
            }),
            hr: StreamFingerprint.of(hrW, ts: { $0.ts }, quant: { Int($0.bpm) }),
            rr: StreamFingerprint.of(rrW, ts: { $0.ts }, quant: { Int($0.rrMs) }))
        return stageCache.value(key) {
            stageSessionUncached(start: start, end: end, grav: gravW, hr: hrW, rr: rrW, resp: resp)
        }
    }

    static let padLo = 330
    static let padHi = 390

    private static func clipToWindow<T>(_ samples: [T], lo: Int, hi: Int, ts: (T) -> Int) -> [T] {
        if samples.isEmpty { return samples }

        if ts(samples[0]) >= lo && ts(samples[samples.count - 1]) < hi { return samples }

        var l = 0, h = samples.count
        while l < h { let m = (l + h) / 2; if ts(samples[m]) < lo { l = m + 1 } else { h = m } }
        let start = l

        l = start; h = samples.count
        while l < h { let m = (l + h) / 2; if ts(samples[m]) < hi { l = m + 1 } else { h = m } }
        if start == 0 && l == samples.count { return samples }
        return Array(samples[start..<l])
    }

    private struct V2Key: Hashable {
        let start: Int; let end: Int
        let grav: StreamFingerprint; let hr: StreamFingerprint; let rr: StreamFingerprint
    }

    private static let stageCache = AnalyticsMemoCache<V2Key, [StageSegment]>(capacity: 24)

    private static func stageSessionUncached(start: Int, end: Int, grav: [GravitySample],
                                             hr: [HRSample], rr: [RRInterval], resp: [RespSample]) -> [StageSegment] {

        let feats = features(start: start, end: end, grav: grav, hr: hr, rr: rr)
        if feats.isEmpty { return [StageSegment(start: start, end: end, stage: "light")] }
        let labels = stageEpochs(feats)

        var segments: [StageSegment] = []
        for (i, f) in feats.enumerated() {
            let stage = labels[i] == "awake" ? "wake" : labels[i]
            let segStart = i == 0 ? start : f.start
            let segEnd = i == feats.count - 1 ? end : feats[i + 1].start
            if let last = segments.last, last.stage == stage {
                segments[segments.count - 1].end = segEnd
            } else {
                segments.append(StageSegment(start: segStart, end: segEnd, stage: stage))
            }
        }
        return segments
    }

    static let stageNames = ["deep", "rem", "light", "awake"]

    static let baseLogPrior: [String: Double] = [
        "light": log(0.50), "deep": log(0.15), "rem": log(0.22), "awake": log(0.14)]

    static let deepGateThresh = 0.15
    static let deepGateSlope = 5.0

    static let jerkFloorMoveMult = 38.0

    static let jerkFloorGateMult = 55.0
    static let motionGateBoost = 2.0

    static let awakeHRWeight = 1.1

    static let awakeMoveWeight = 2.0

    static let remRatioWeight = -0.4
    static let awakeMoveFloorZ = 1.0
    static let awakeMoveHalfEpochs = 15

    static func rollingMean(_ vals: [Double], halfEpochs: Int) -> [Double] {
        vals.indices.map { i in
            let w = vals[max(0, i - halfEpochs)...min(vals.count - 1, i + halfEpochs)]
            return w.reduce(0, +) / Double(w.count)
        }
    }

    static let respWeight = 0.0

    static let remHRBaselineHalfEpochs = 120
    static let remRMSSDBaselineHalfEpochs = 60
    static let remRMSSDWeight = -0.8

    static func rollingRelative(_ vals: [Double?], halfEpochs: Int) -> [Double?] {
        vals.indices.map { i in
            guard let v = vals[i] else { return nil }
            let w = vals[max(0, i - halfEpochs)...min(vals.count - 1, i + halfEpochs)].compactMap { $0 }.sorted()
            if w.isEmpty { return nil }
            let m = w.count % 2 == 1 ? w[w.count / 2] : 0.5 * (w[w.count / 2 - 1] + w[w.count / 2])
            return v - m
        }
    }

    static let transition: [String: [String: Double]] = [
        "deep":  ["deep": 0.86, "rem": 0.007, "light": 0.126, "awake": 0.007],
        "rem":   ["deep": 0.005, "rem": 0.88, "light": 0.10, "awake": 0.015],
        "light": ["deep": 0.06, "rem": 0.06, "light": 0.85, "awake": 0.03],
        "awake": ["deep": 0.0, "rem": 0.0, "light": 0.10, "awake": 0.90]]

    struct Epoch {
        let start: Int
        let hr: Double?
        let hrVar: Double?
        let hrFlat11: Double?
        let moveFrac: Double
        let jerkMax: Double
        let respReg: Double?
        let clock: Double
        let jerkScale: Double

        let minutesSinceOnset: Double

        var rmssd: Double? = nil

        var vagalRatio: Double? = nil
    }

    static func features(start: Int, end: Int, grav: [GravitySample],
                         hr: [HRSample], rr: [RRInterval]) -> [Epoch] {
        if end <= start { return [] }
        let span = Double(max(1, end - start))

        var hrSum = [Int: Double](), hrCnt = [Int: Int]()
        for s in hr { hrSum[s.ts, default: 0] += Double(s.bpm); hrCnt[s.ts, default: 0] += 1 }
        var secHR = [Int: Double](); secHR.reserveCapacity(hrSum.count)
        for (k, v) in hrSum { secHR[k] = v / Double(hrCnt[k]!) }

        var gxSum = [Int: Double](), gySum = [Int: Double](), gzSum = [Int: Double](), gCnt = [Int: Int]()
        for g in grav {
            gxSum[g.ts, default: 0] += g.x; gySum[g.ts, default: 0] += g.y
            gzSum[g.ts, default: 0] += g.z; gCnt[g.ts, default: 0] += 1
        }
        var secG = [Int: (Double, Double, Double)](); secG.reserveCapacity(gCnt.count)
        for (k, c) in gCnt { let d = Double(c); secG[k] = (gxSum[k]! / d, gySum[k]! / d, gzSum[k]! / d) }

        var rrBy = [Int: [Double]]()
        for r in rr { rrBy[r.ts, default: []].append(Double(r.rrMs)) }

        let gridLo = secHR.keys.min()
        let gridHi = secHR.keys.max()
        var pCnt = [Int](), pSum = [Double](), pSq = [Double]()
        if let g0 = gridLo, let g1 = gridHi {
            let n = g1 - g0 + 1
            pCnt = [Int](repeating: 0, count: n + 1)
            pSum = [Double](repeating: 0, count: n + 1)
            pSq = [Double](repeating: 0, count: n + 1)
            for i in 0..<n {
                let v = secHR[g0 + i]
                pCnt[i + 1] = pCnt[i] + (v == nil ? 0 : 1)
                pSum[i + 1] = pSum[i] + (v ?? 0)
                pSq[i + 1] = pSq[i] + (v.map { $0 * $0 } ?? 0)
            }
        }

        func stdOfSeconds(_ lo: Int, _ hi: Int) -> Double? {
            guard let g0 = gridLo, let g1 = gridHi else { return nil }
            let a = max(lo, g0) - g0
            let b = min(hi, g1 + 1) - g0
            if b <= a { return nil }
            let cnt = pCnt[b] - pCnt[a]
            if cnt < 2 { return nil }
            let n = Double(cnt)
            let sv = pSum[b] - pSum[a]
            let sq = pSq[b] - pSq[a]
            let m = sv / n
            let v = (sq - 2 * m * sv + n * m * m) / n
            return (v < 0 ? 0 : v).squareRoot()
        }

        struct Raw {
            let start: Int; let hr: Double?; let hrVar: Double?; let hrFlat11: Double?
            let jerks: [Double]; let gapSec: Int; let jerkMax: Double; let respReg: Double?; let clock: Double
            let minutes: Double; let rmssd: Double?; let vagalRatio: Double?
        }
        var raws: [Raw] = []
        var allJerks: [Double] = []

        var respDFT: [Int: RespDFT] = [:]
        let firstE = ((start + 29) / 30) * 30
        var e = firstE
        while e < end {
            var hrs: [Double] = []
            var gseq: [(Double, Double, Double)] = []
            for s in e..<(e + 30) {
                if let h = secHR[s] { hrs.append(h) }
                if let g = secG[s] { gseq.append(g) }
            }
            if hrs.isEmpty && gseq.isEmpty { e += 30; continue }

            var jerks: [Double] = []
            for i in 1..<max(1, gseq.count) {
                let a = gseq[i - 1], b = gseq[i]
                let dx = a.0 - b.0, dy = a.1 - b.1, dz = a.2 - b.2
                jerks.append((dx * dx + dy * dy + dz * dz).squareRoot())
            }
            allJerks.append(contentsOf: jerks)
            let jerkMax = jerks.max() ?? 0.0

            let hrMean = hrs.isEmpty ? nil : hrs.reduce(0, +) / Double(hrs.count)
            let hrVar = stdOfSeconds(e - 150, e + 30 + 150)
            let hrFlat11 = stdOfSeconds(e - 330, e + 30 + 360)

            var beats: [(Double, Double)] = []
            for s in (e - 90)..<(e + 120) {
                if let vs = rrBy[s] { for v in vs { beats.append((Double(s), min(max(v, 300), 2000))) } }
            }
            beats.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
            let respReg = respRegularity(beats, dft: &respDFT)

            var ibis: [Double] = []
            for s in (e - 45)..<(e + 75) { if let vs = rrBy[s] { ibis += vs.filter { $0 >= 300 && $0 <= 2000 }.sorted() } }
            var sqSum = 0.0, diffs = 0
            for i in 1..<max(1, ibis.count) {
                let d = ibis[i] - ibis[i - 1]
                if abs(d) < 200 { sqSum += d * d; diffs += 1 }
            }
            let rmssd: Double? = diffs >= 20 ? (sqSum / Double(diffs)).squareRoot() : nil

            var ratioBeats: [Double] = []
            for s in (e - 120)..<(e + 150) { if let vs = rrBy[s] { ratioBeats += vs.filter { $0 >= 300 && $0 <= 2000 }.sorted() } }
            var vagalRatio: Double? = nil
            if ratioBeats.count >= 40 {
                var sq = 0.0, n = 0
                for i in 1..<ratioBeats.count {
                    let d = ratioBeats[i] - ratioBeats[i - 1]
                    if abs(d) < 200 { sq += d * d; n += 1 }
                }
                let mean = ratioBeats.reduce(0, +) / Double(ratioBeats.count)
                let sd = (ratioBeats.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(ratioBeats.count)).squareRoot()
                if n >= 20 && sd > 0 { vagalRatio = (sq / Double(n)).squareRoot() / sd }
            }

            raws.append(Raw(start: e, hr: hrMean, hrVar: hrVar, hrFlat11: hrFlat11,
                            jerks: jerks, gapSec: max(1, gseq.count - 1), jerkMax: jerkMax,
                            respReg: respReg, clock: Double(e + 15 - start) / span,
                            minutes: Double(e + 15 - start) / 60.0, rmssd: rmssd, vagalRatio: vagalRatio))
            e += 30
        }

        let jerkScale: Double = {
            if allJerks.isEmpty { return 1e-6 }
            let s = allJerks.sorted(); let n = s.count
            return n % 2 == 1 ? s[n / 2] : 0.5 * (s[n / 2 - 1] + s[n / 2])
        }()
        let moveThr = jerkScale * jerkFloorMoveMult

        var feats: [Epoch] = []
        feats.reserveCapacity(raws.count)
        for r in raws {
            let moves = r.jerks.reduce(0) { $0 + ($1 > moveThr ? 1 : 0) }
            feats.append(Epoch(
                start: r.start, hr: r.hr, hrVar: r.hrVar, hrFlat11: r.hrFlat11,
                moveFrac: Double(moves) / Double(r.gapSec), jerkMax: r.jerkMax, respReg: r.respReg,
                clock: r.clock, jerkScale: jerkScale, minutesSinceOnset: r.minutes, rmssd: r.rmssd, vagalRatio: r.vagalRatio))
        }
        return feats
    }

    struct RespDFT {
        let kLo: Int
        let cosines: [[Double]]
        let sines: [[Double]]

        init(n: Int, kLo: Int, kHi: Int) {
            self.kLo = kLo
            var cosines: [[Double]] = []
            var sines: [[Double]] = []
            for k in kLo...kHi {
                let w = -2.0 * Double.pi * Double(k) / Double(n)
                var c = [Double](repeating: 0, count: n)
                var s = [Double](repeating: 0, count: n)
                for j in 0..<n { let a = w * Double(j); c[j] = cos(a); s[j] = sin(a) }
                cosines.append(c)
                sines.append(s)
            }
            self.cosines = cosines
            self.sines = sines
        }
    }

    static func respRegularity(_ beats: [(Double, Double)], dft: inout [Int: RespDFT]) -> Double? {
        if beats.count < 12 { return nil }
        let t0 = beats.first!.0, tN = beats.last!.0
        if tN <= t0 { return nil }
        let n = Int(ceil((tN - t0) / 0.25 - 1e-9))
        if n < 16 { return nil }

        var y = [Double](repeating: 0, count: n)
        var seg = 0
        for i in 0..<n {
            let t = t0 + 0.25 * Double(i)
            while seg < beats.count - 2 && beats[seg + 1].0 < t { seg += 1 }
            let ta = beats[seg].0, tb = beats[seg + 1].0
            let va = beats[seg].1, vb = beats[seg + 1].1
            y[i] = tb <= ta ? va : va + min(max((t - ta) / (tb - ta), 0), 1) * (vb - va)
        }
        let mean = y.reduce(0, +) / Double(n)
        for i in 0..<n { y[i] -= mean }

        let kLo = Int(ceil(0.15 * 0.25 * Double(n)))
        let kHi = Int(floor(0.40 * 0.25 * Double(n)))
        if kHi < kLo || kLo < 0 { return nil }
        let table: RespDFT
        if let cached = dft[n] {
            table = cached
        } else {
            table = RespDFT(n: n, kLo: kLo, kHi: kHi)
            dft[n] = table
        }
        var maxP = 0.0, sumP = 0.0
        for k in kLo...kHi {
            var re = 0.0, im = 0.0
            let c = table.cosines[k - kLo], s = table.sines[k - kLo]
            for j in 0..<n { re += y[j] * c[j]; im += y[j] * s[j] }
            let p = re * re + im * im
            sumP += p
            if p > maxP { maxP = p }
        }
        if sumP == 0 { return nil }
        return maxP / sumP
    }

    static let remLatencyPenalty = 3.0

    static let remLatencyMinutes = 60.0

    static func remLatencyGuard(_ minutesSinceOnset: Double) -> Double {
        remLatencyPenalty * min(1.0, max(0.0, 1.0 - minutesSinceOnset / remLatencyMinutes))
    }

    static let deepLatencyPenalty = 3.0

    static let deepLatencyMinutes = 20.0

    static func deepLatencyGuard(_ minutesSinceOnset: Double) -> Double {
        deepLatencyPenalty * min(1.0, max(0.0, 1.0 - minutesSinceOnset / deepLatencyMinutes))
    }

    static func cyclePrior(_ c: Double, _ minutesSinceOnset: Double) -> [String: Double] {
        ["deep": 1.2 * max(0.0, 1.0 - c / 0.55),
         "rem": 1.0 * c - remLatencyGuard(minutesSinceOnset),
         "light": 0.0, "awake": 0.0]
    }

    static let onsetSustainedEpochs = 10

    static func sustainedSleepOnset(_ labels: [String]) -> Int? {
        var run = 0
        for i in labels.indices {
            if labels[i] == "awake" { run = 0; continue }
            run += 1
            if run >= onsetSustainedEpochs { return i - onsetSustainedEpochs + 1 }
        }
        return nil
    }

    static func viterbi(_ emSeq: [[String: Double]]) -> [String] {
        if emSeq.isEmpty { return [] }

        let logT = transition.mapValues { row in row.mapValues { log(max($0, 1e-9)) } }
        var V = emSeq[0]
        var back: [[String: String]] = []
        for t in 1..<emSeq.count {
            var newV = [String: Double](), bp = [String: String]()
            for s in stageNames {
                var bestPrev = stageNames[0]
                var bestVal = V[bestPrev]! + logT[bestPrev]![s]!
                for p in stageNames.dropFirst() {
                    let val = V[p]! + logT[p]![s]!
                    if val > bestVal { bestVal = val; bestPrev = p }
                }
                newV[s] = bestVal + emSeq[t][s]!
                bp[s] = bestPrev
            }
            V = newV; back.append(bp)
        }
        var last = stageNames[0], lastV = V[last]!
        for s in stageNames.dropFirst() where V[s]! > lastV { lastV = V[s]!; last = s }
        var path = [last]
        for bp in back.reversed() { last = bp[last]!; path.append(last) }
        return path.reversed()
    }

    static func stageEpochs(_ feats: [Epoch]) -> [String] {
        if feats.isEmpty { return [] }

        func zfun(_ vals: [Double?]) -> (Double?) -> Double {
            let present = vals.compactMap { $0 }
            if present.isEmpty { return { _ in 0.0 } }
            let m = present.reduce(0, +) / Double(present.count)
            let sd0 = (present.reduce(0.0) { $0 + ($1 - m) * ($1 - m) } / Double(present.count)).squareRoot()
            let sd = sd0 == 0 ? 1.0 : sd0
            return { v in v == nil ? 0.0 : (v! - m) / sd }
        }
        let zhr = zfun(feats.map { $0.hr })
        let zhv = zfun(feats.map { $0.hrVar })
        let zmv = zfun(feats.map { Optional($0.moveFrac) })
        let zrg = zfun(feats.map { $0.respReg })

        let remHRRel = rollingRelative(feats.map { $0.hr }, halfEpochs: remHRBaselineHalfEpochs)
        let zremHR = zfun(remHRRel)
        let rmssdRel = rollingRelative(feats.map { $0.rmssd }, halfEpochs: remRMSSDBaselineHalfEpochs)
        let zrmssd = zfun(rmssdRel)
        let zratio = zfun(feats.map { $0.vagalRatio })

        let fsorted = feats.compactMap { $0.hrFlat11 }.sorted()
        func fpct(_ v: Double?) -> Double {
            guard let v = v, !fsorted.isEmpty else { return 0.5 }
            var lo = 0, hi = fsorted.count
            while lo < hi { let mid = (lo + hi) / 2; if fsorted[mid] <= v { lo = mid + 1 } else { hi = mid } }
            return Double(lo) / Double(fsorted.count)
        }

        var seq: [[String: Double]] = []
        seq.reserveCapacity(feats.count)
        let moveContext = rollingMean(feats.map { log(max($0.jerkMax, 1e-5) / max($0.jerkScale, 1e-5)) },
                                      halfEpochs: awakeMoveHalfEpochs)
        let zmoveContext = zfun(moveContext.map { Optional($0) })

        for (fi, f) in feats.enumerated() {
            let zhrv = zhr(f.hr), zhvv = zhv(f.hrVar), zmvv = zmv(f.moveFrac)
            let gate = deepGateSlope * max(0.0, fpct(f.hrFlat11) - deepGateThresh)
            var em: [String: Double] = [
                "deep": -1.1 * zhvv - 0.5 * zmvv - gate + baseLogPrior["deep"]!,
                "rem": 0.6 * zhvv - 0.3 * zmvv + 0.8 * zremHR(remHRRel[fi]) + remRMSSDWeight * zrmssd(rmssdRel[fi])
                    + remRatioWeight * zratio(f.vagalRatio) + baseLogPrior["rem"]!,
                "light": baseLogPrior["light"]!,
                "awake": 1.3 * zmvv + 0.8 * zhvv + awakeHRWeight * zremHR(remHRRel[fi]) + baseLogPrior["awake"]!
                    + awakeMoveWeight * max(0.0, zmoveContext(moveContext[fi]) - awakeMoveFloorZ),
            ]

            let pr = cyclePrior(f.clock, .infinity)
            for s in stageNames { em[s]! += pr[s]! }
            if f.jerkMax > f.jerkScale * jerkFloorGateMult { em["awake"]! += motionGateBoost }
            if let rg = f.respReg { let z = zrg(rg); em["deep"]! += respWeight * z; em["rem"]! -= respWeight * z }
            seq.append(em)
        }

        let provisional = viterbi(seq)

        let originMin = sustainedSleepOnset(provisional).map { feats[$0].minutesSinceOnset } ?? 0.0

        for i in feats.indices {
            seq[i]["rem"]! -= remLatencyGuard(feats[i].minutesSinceOnset - originMin)
            seq[i]["deep"]! -= deepLatencyGuard(feats[i].minutesSinceOnset - originMin)
        }
        return viterbi(seq)
    }
}
