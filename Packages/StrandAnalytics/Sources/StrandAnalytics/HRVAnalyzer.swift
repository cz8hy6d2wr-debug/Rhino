import Foundation
import WhoopProtocol

public enum HRVAnalyzer {

    public enum SdnnExportRejection: String, Equatable, Sendable {
        case insufficientCleanBeats
        case duplicateBeatCoverage
        case inaccurateBeatTiming
    }

    public struct TrustedSdnnResult: Equatable, Sendable {
        public let sdnn: Double?
        public let rejection: SdnnExportRejection?
        public let nInput: Int
        public let nClean: Int
        public let coverage: Double
        public let collapsedCoverage: Double
        public let beatAccurateFraction: Double
        public init(sdnn: Double?, rejection: SdnnExportRejection?, nInput: Int, nClean: Int,
                    coverage: Double, collapsedCoverage: Double, beatAccurateFraction: Double) {
            self.sdnn = sdnn
            self.rejection = rejection
            self.nInput = nInput
            self.nClean = nClean
            self.coverage = coverage
            self.collapsedCoverage = collapsedCoverage
            self.beatAccurateFraction = beatAccurateFraction
        }
    }

    public static func trustedSdnnForExport(_ rr: [RRInterval]) -> TrustedSdnnResult {
        let ts = rr.map(\.ts)
        let values = rr.map { Double($0.rrMs) }
        let analysis = analyze(rawRR: values)
        let coverage = rrCoverage(tsSec: ts, rrMs: values)
        let collapsed = collapsedCoverage(tsSec: ts, rrMs: values)
        let accurate = beatAccurateFraction(tsSec: ts, rrMs: values)

        guard let sdnn = analysis.sdnn else {
            return .init(sdnn: nil, rejection: .insufficientCleanBeats,
                         nInput: analysis.nInput, nClean: analysis.nClean,
                         coverage: coverage, collapsedCoverage: collapsed,
                         beatAccurateFraction: accurate)
        }
        guard beatSpreadIsTrustworthy(classifyCoverage(coverage: coverage, collapsed: collapsed)) else {
            return .init(sdnn: nil, rejection: .duplicateBeatCoverage,
                         nInput: analysis.nInput, nClean: analysis.nClean,
                         coverage: coverage, collapsedCoverage: collapsed,
                         beatAccurateFraction: accurate)
        }
        guard beatValuesAreTrustworthy(beatAccurateFraction: accurate) else {
            return .init(sdnn: nil, rejection: .inaccurateBeatTiming,
                         nInput: analysis.nInput, nClean: analysis.nClean,
                         coverage: coverage, collapsedCoverage: collapsed,
                         beatAccurateFraction: accurate)
        }
        return .init(sdnn: sdnn, rejection: nil,
                     nInput: analysis.nInput, nClean: analysis.nClean,
                     coverage: coverage, collapsedCoverage: collapsed,
                     beatAccurateFraction: accurate)
    }

    public static let rrMinMs: Double = 300

    public static let rrMaxMs: Double = 2000

    public static let minBeats: Int = 20

    public static let ectopicThreshold: Double = 0.20

    public static let ectopicWindowRadius: Int = 2

    public static let defaultSpotMaxRejectedFraction: Double = 0.35

    public struct HRVResult: Equatable, Sendable {

        public let rmssd: Double?

        public let sdnn: Double?

        public let meanNN: Double?

        public let pnn50: Double?

        public let nInput: Int

        public let nClean: Int

        public init(rmssd: Double?, sdnn: Double?, meanNN: Double?, pnn50: Double?,
                    nInput: Int, nClean: Int) {
            self.rmssd = rmssd
            self.sdnn = sdnn
            self.meanNN = meanNN
            self.pnn50 = pnn50
            self.nInput = nInput
            self.nClean = nClean
        }

        static func empty(nInput: Int) -> HRVResult {
            HRVResult(rmssd: nil, sdnn: nil, meanNN: nil, pnn50: nil,
                      nInput: nInput, nClean: 0)
        }
    }

    public static func rmssdRaw(_ nn: [Double]) -> Double? {
        guard nn.count >= 2 else { return nil }
        var sumSq = 0.0
        for i in 1..<nn.count {
            let d = nn[i] - nn[i - 1]
            sumSq += d * d
        }
        return (sumSq / Double(nn.count - 1)).squareRoot()
    }

    public static func sdnnRaw(_ nn: [Double]) -> Double? {
        guard nn.count >= 2 else { return nil }
        let mean = nn.reduce(0, +) / Double(nn.count)
        var ss = 0.0
        for v in nn { let d = v - mean; ss += d * d }
        return (ss / Double(nn.count - 1)).squareRoot()
    }

    public static func rangeFilter(_ rr: [Double]) -> [Double] {
        rr.filter { $0 >= rrMinMs && $0 <= rrMaxMs }
    }

    public static func rejectEctopic(_ nn: [Double]) -> [Double] {
        guard nn.count > ectopicWindowRadius else { return nn }
        var kept: [Double] = []
        kept.reserveCapacity(nn.count)
        var neighbours: [Double] = []
        neighbours.reserveCapacity(2 * ectopicWindowRadius)
        for i in 0..<nn.count {
            let lo = max(0, i - ectopicWindowRadius)
            let hi = min(nn.count - 1, i + ectopicWindowRadius)
            neighbours.removeAll(keepingCapacity: true)
            for j in lo...hi where j != i { neighbours.append(nn[j]) }
            guard neighbours.count >= 2 else { kept.append(nn[i]); continue }
            let med = median(neighbours)
            if med <= 0 { kept.append(nn[i]); continue }
            let deviation = abs(nn[i] - med) / med
            if deviation <= ectopicThreshold {
                kept.append(nn[i])
            }

        }
        return kept
    }

    public static func cleanRR(_ rr: [Double]) -> [Double] {
        rejectEctopic(rangeFilter(rr))
    }

    public struct CleanSeries: Equatable, Sendable {
        public let nn: [Double]
        public let contiguous: [Bool]
    }

    public static func cleanRRGapAware(_ rr: [Double]) -> CleanSeries {

        var rangedIdx: [Int] = []; rangedIdx.reserveCapacity(rr.count)
        var rangedVal: [Double] = []; rangedVal.reserveCapacity(rr.count)
        for i in 0..<rr.count {
            let v = rr[i]
            if v >= rrMinMs && v <= rrMaxMs { rangedIdx.append(i); rangedVal.append(v) }
        }

        var keptOrig: [Int] = []; keptOrig.reserveCapacity(rangedVal.count)
        var keptVal: [Double] = []; keptVal.reserveCapacity(rangedVal.count)
        if rangedVal.count <= ectopicWindowRadius {

            for k in 0..<rangedVal.count { keptOrig.append(rangedIdx[k]); keptVal.append(rangedVal[k]) }
        } else {
            var neighbours: [Double] = []
            neighbours.reserveCapacity(2 * ectopicWindowRadius)
            for i in 0..<rangedVal.count {
                let lo = max(0, i - ectopicWindowRadius)
                let hi = min(rangedVal.count - 1, i + ectopicWindowRadius)
                neighbours.removeAll(keepingCapacity: true)
                for j in lo...hi where j != i { neighbours.append(rangedVal[j]) }
                let keep: Bool
                if neighbours.count < 2 {
                    keep = true
                } else {
                    let med = median(neighbours)
                    keep = med <= 0 ? true : abs(rangedVal[i] - med) / med <= ectopicThreshold
                }
                if keep { keptOrig.append(rangedIdx[i]); keptVal.append(rangedVal[i]) }
            }
        }

        var contiguous: [Bool] = []; contiguous.reserveCapacity(keptVal.count)
        for i in 0..<keptVal.count { contiguous.append(i > 0 && keptOrig[i] == keptOrig[i - 1] + 1) }
        return CleanSeries(nn: keptVal, contiguous: contiguous)
    }

    public static func rmssdGapAware(_ nn: [Double], _ contiguous: [Bool]) -> Double? {
        precondition(nn.count == contiguous.count, "nn and contiguous must be the same length")
        var sumSq = 0.0
        var count = 0
        var i = 1
        while i < nn.count {
            if contiguous[i] {
                let d = nn[i] - nn[i - 1]
                sumSq += d * d
                count += 1
            }
            i += 1
        }
        return count < 1 ? nil : (sumSq / Double(count)).squareRoot()
    }

    public static func pnn50GapAware(_ nn: [Double], _ contiguous: [Bool]) -> Double? {
        precondition(nn.count == contiguous.count, "nn and contiguous must be the same length")
        var nn50 = 0
        var pairs = 0
        var i = 1
        while i < nn.count {
            if contiguous[i] {
                if abs(nn[i] - nn[i - 1]) > 50.0 { nn50 += 1 }
                pairs += 1
            }
            i += 1
        }
        return pairs < 1 ? nil : Double(nn50) / Double(pairs) * 100.0
    }

    public static func analyze(_ rr: [RRInterval],
                               windowStart: Int? = nil,
                               windowEnd: Int? = nil) -> HRVResult {
        let inWindow = rr.filter { sample in
            if let s = windowStart, sample.ts < s { return false }
            if let e = windowEnd, sample.ts > e { return false }
            return true
        }
        let raw = inWindow.map { Double($0.rrMs) }
        return analyze(rawRR: raw)
    }

    public static func analyze(rawRR: [Double], maxRejectedFraction: Double? = nil) -> HRVResult {
        let nInput = rawRR.count
        let cleaned = cleanRRGapAware(rawRR)
        let clean = cleaned.nn
        guard clean.count >= minBeats else {
            return .empty(nInput: nInput)
        }

        if let maxRejectedFraction, nInput > 0 {
            let rejectedFraction = 1.0 - Double(clean.count) / Double(nInput)
            if rejectedFraction > maxRejectedFraction {
                return .empty(nInput: nInput)
            }
        }

        let rmssd = rmssdGapAware(cleaned.nn, cleaned.contiguous)
        let sdnn = sdnnRaw(clean)
        let mean = clean.reduce(0, +) / Double(clean.count)
        let pnn50 = pnn50GapAware(cleaned.nn, cleaned.contiguous)

        return HRVResult(rmssd: rmssd, sdnn: sdnn, meanNN: mean, pnn50: pnn50,
                         nInput: nInput, nClean: clean.count)
    }

    public static func sdnnIndex(_ rr: [RRInterval], segmentSec: Int = 300) -> Double? {
        guard segmentSec > 0, let first = rr.map(\.ts).min(), let last = rr.map(\.ts).max(),
              last >= first else { return nil }
        var segStart = first
        var segmentSDNNs: [Double] = []
        while segStart <= last {
            let segment = rr.filter { $0.ts >= segStart && $0.ts < segStart + segmentSec }.sortedByTsStable()
            let times = segment.map(\.ts)
            let values = segment.map { Double($0.rrMs) }
            let coverage = rrCoverage(tsSec: times, rrMs: values)

            let verdict = classifyCoverage(coverage: coverage, collapsed: coverage)
            let accurate = beatAccurateFraction(tsSec: times, rrMs: values)
            if beatSpreadIsTrustworthy(verdict), beatValuesAreTrustworthy(beatAccurateFraction: accurate),
               let sd = analyze(rawRR: values).sdnn {
                segmentSDNNs.append(sd)
            }
            segStart += segmentSec
        }
        guard !segmentSDNNs.isEmpty else { return nil }
        return segmentSDNNs.reduce(0, +) / Double(segmentSDNNs.count)
    }

    public struct RollingRmssdPoint: Equatable, Sendable {

        public let ts: Int

        public let rmssd: Double
        public init(ts: Int, rmssd: Double) { self.ts = ts; self.rmssd = rmssd }
    }

    public static func rollingRmssd(rr: [RRInterval],
                                    windowSec: Int,
                                    stepSec: Int = 0,
                                    minBeatsPerWindow: Int = 8) -> [RollingRmssdPoint] {
        guard windowSec > 0, rr.count >= minBeatsPerWindow else { return [] }

        let sorted = rr.sortedByTsStable()
        var out: [RollingRmssdPoint] = []
        var lastEmitTs: Int? = nil
        var left = 0
        for right in 0..<sorted.count {
            let edgeTs = sorted[right].ts

            while left < right && edgeTs - sorted[left].ts >= windowSec { left += 1 }

            if stepSec > 0, let last = lastEmitTs, edgeTs - last < stepSec { continue }

            let windowRaw = sorted[left...right].map { Double($0.rrMs) }
            let cleaned = cleanRRGapAware(windowRaw)
            guard cleaned.nn.count >= minBeatsPerWindow,
                  let r = rmssdGapAware(cleaned.nn, cleaned.contiguous) else { continue }
            out.append(RollingRmssdPoint(ts: edgeTs, rmssd: r))
            lastEmitTs = edgeTs
        }
        return out
    }

    public enum RrCoverageVerdict: String, Equatable, Sendable {

        case plausible

        case underCovered

        case sameSecondOverCount

        case crossSecondOverCount

        case unmeasurable
    }

    public static func beatSpreadIsTrustworthy(_ verdict: RrCoverageVerdict) -> Bool {
        switch verdict {
        case .sameSecondOverCount, .crossSecondOverCount:
            return false
        case .plausible, .underCovered, .unmeasurable:
            return true
        }
    }

    public static func successiveDiffIsTrustworthy(_ verdict: RrCoverageVerdict) -> Bool {
        switch verdict {
        case .sameSecondOverCount, .crossSecondOverCount:
            return false
        case .plausible, .underCovered, .unmeasurable:
            return true
        }
    }

    public static func spotCaptureOverCounted(beatTimeMs: Double, captureMs: Double) -> Bool {
        captureMs > 0 && beatTimeMs > captureMs * coveragePlausibleCeiling
    }

    public static func beatAccurateFraction(tsSec: [Int], rrMs: [Double]) -> Double {
        guard tsSec.count == rrMs.count, tsSec.count >= 2 else { return 1.0 }
        var accurate = 0
        for i in 1..<tsSec.count {
            let gapS = Double(tsSec[i] - tsSec[i - 1])
            if abs(gapS - rrMs[i] / 1000.0) <= beatAccuracyToleranceS { accurate += 1 }
        }
        return Double(accurate) / Double(tsSec.count - 1)
    }

    public static let beatAccuracyToleranceS: Double = 0.5

    public static let beatAccuracyMinFraction: Double = 0.5

    public static func beatValuesAreTrustworthy(beatAccurateFraction: Double) -> Bool {

        !(beatAccurateFraction < beatAccuracyMinFraction)
    }

    public static let coveragePlausibleFloor: Double = 1.0 - (coveragePlausibleCeiling - 1.0)

    public static let coveragePlausibleCeiling: Double = 1.10

    public static func classifyCoverage(coverage: Double, collapsed: Double) -> RrCoverageVerdict {
        guard coverage > 0 else { return .unmeasurable }

        guard coverage >= coveragePlausibleFloor else { return .underCovered }
        guard coverage > coveragePlausibleCeiling else { return .plausible }
        return collapsed > coveragePlausibleCeiling ? .crossSecondOverCount : .sameSecondOverCount
    }

    public static func rrCoverage(tsSec: [Int], rrMs: [Double]) -> Double {
        guard tsSec.count >= 2, !rrMs.isEmpty, let lo = tsSec.min(), let hi = tsSec.max() else { return 0 }
        let spanMs = Double(hi - lo) * 1000
        guard spanMs > 0 else { return 0 }
        return rrMs.reduce(0, +) / spanMs
    }

    public static func duplicateBeatCount(tsSec: [Int], rrMs: [Double]) -> Int {
        struct Key: Hashable { let ts: Int; let rr: Double }
        let n = min(tsSec.count, rrMs.count)
        var seen = Set<Key>()
        var dups = 0
        for i in 0..<n where !seen.insert(Key(ts: tsSec[i], rr: rrMs[i])).inserted { dups += 1 }
        return dups
    }

    public static func collapseOverCount(tsSec: [Int], rrMs: [Double], rrTolMs: Double = 40, windowSec: Int = 0)
        -> (tsSec: [Int], rrMs: [Double]) {
        let n = min(tsSec.count, rrMs.count)
        guard n >= 2 else { return (tsSec, rrMs) }
        let order = (0..<n).sorted { a, b in (tsSec[a], rrMs[a], a) < (tsSec[b], rrMs[b], b) }
        var keptTs: [Int] = []
        var keptRr: [Double] = []
        for idx in order {
            let t = tsSec[idx]
            let r = rrMs[idx]
            var dup = false
            var j = keptTs.count - 1
            while j >= 0 && t - keptTs[j] <= windowSec {
                if abs(keptRr[j] - r) <= rrTolMs { dup = true; break }
                j -= 1
            }
            if !dup { keptTs.append(t); keptRr.append(r) }
        }
        return (keptTs, keptRr)
    }

    public static func collapsedCoverage(tsSec: [Int], rrMs: [Double], rrTolMs: Double = 30) -> Double {
        let n = min(tsSec.count, rrMs.count)
        guard n >= 2 else { return 0 }
        let order = (0..<n).sorted { a, b in
            (tsSec[a], rrMs[a], a) < (tsSec[b], rrMs[b], b)
        }
        var keptTs: [Int] = []
        var keptRr: [Double] = []
        for idx in order {
            let t = tsSec[idx]
            let r = rrMs[idx]
            var dup = false
            var j = keptTs.count - 1
            while j >= 0 && keptTs[j] == t {
                if abs(keptRr[j] - r) <= rrTolMs { dup = true; break }
                j -= 1
            }
            if !dup { keptTs.append(t); keptRr.append(r) }
        }
        return rrCoverage(tsSec: keptTs, rrMs: keptRr)
    }

    final class SecondTally {
        var knownRows = 0
        var ms = 0.0
        var deliveries = 0
    }

    public static func deliveryHistogram(tsSec: [Int], rrMs: [Double], ords: [Int?]) -> String {
        let n = min(tsSec.count, rrMs.count)
        guard n > 0 else { return "" }

        var bySec: [Int: SecondTally] = [:]
        var unknown = 0
        var known = 0
        var knownMs = 0.0
        for i in 0 ..< n {
            let tally: SecondTally
            if let existing = bySec[tsSec[i]] {
                tally = existing
            } else {
                tally = SecondTally()
                bySec[tsSec[i]] = tally
            }
            if i < ords.count, let o = ords[i] {
                known += 1
                knownMs += rrMs[i]
                tally.knownRows += 1
                tally.ms += rrMs[i]
                if o == 0 { tally.deliveries += 1 }
            } else {
                unknown += 1
            }
        }
        var hist = [0, 0, 0, 0]
        var multiSecs = 0
        var multiRows = 0
        var multiMs = 0.0
        var maxDeliv = 0
        var secs = 0
        for (_, tally) in bySec where tally.deliveries > 0 {
            secs += 1
            hist[min(tally.deliveries, 4) - 1] += 1
            if tally.deliveries > maxDeliv { maxDeliv = tally.deliveries }
            if tally.deliveries >= 2 {
                multiSecs += 1
                multiRows += tally.knownRows
                multiMs += tally.ms
            }
        }

        let secsNoStart = bySec.count - secs
        return "rr deliveries secs[1/2/3/4+]=\(hist[0])/\(hist[1])/\(hist[2])/\(hist[3])"
            + " multiSec=\(pct(multiSecs, secs))% multiRows=\(pct(multiRows, known))%"
            + " multiMs=\(pct(msToInt(multiMs), msToInt(knownMs)))%"
            + " maxDeliv=\(maxDeliv) secsNoStart=\(secsNoStart) ordUnknown=\(unknown)"
    }

    final class PairTally {
        var count = 0
        var first = 0
        var second = 0
        var allOrdZero = true
        var qualifies: Bool { count == 2 && allOrdZero }
        func add(ms: Int, ord: Int) {
            count += 1
            if count == 1 { first = ms } else if count == 2 { second = ms }
            if ord != 0 { allOrdZero = false }
        }
    }

    public static func duplicatePairRatios(tsSec: [Int], rrMs: [Double], ords: [Int?]) -> String {
        let n = min(tsSec.count, rrMs.count, ords.count)
        guard n > 0 else { return "" }

        var bySec: [Int: PairTally] = [:]
        for i in 0 ..< n {
            guard let o = ords[i] else { continue }
            let ms = msToInt(rrMs[i])
            guard ms > 0 else { continue }
            let tally: PairTally
            if let t = bySec[tsSec[i]] { tally = t } else { tally = PairTally(); bySec[tsSec[i]] = tally }
            tally.add(ms: ms, ord: o)
        }
        var ppts: [Int] = []
        for (_, t) in bySec where t.qualifies {
            let lo = min(t.first, t.second), hi = max(t.first, t.second)
            guard lo > 0 else { continue }

            ppts.append(Int((Int64(hi) * 1_000 + Int64(lo) / 2) / Int64(lo)))
        }
        guard !ppts.isEmpty else { return "rr dupPairs n=0" }
        ppts.sort()

        let same = ppts.filter { $0 <= 1_005 }.count
        let tick = ppts.filter { $0 >= 1_019 && $0 <= 1_029 }.count
        let med = ppts.count % 2 == 1
            ? ppts[ppts.count / 2]
            : (ppts[ppts.count / 2 - 1] + ppts[ppts.count / 2]) / 2
        return "rr dupPairs n=\(ppts.count) same=\(same) tick=\(tick)"
            + " other=\(ppts.count - same - tick) medPPT=\(med) spread=\(ppts[0])-\(ppts[ppts.count - 1])"
    }

    static func msToInt(_ ms: Double) -> Int { ms > 0 ? Int(ms + 0.5) : 0 }

    static func pct(_ part: Int, _ total: Int) -> Int {
        total > 0 ? Int((Int64(part) * 200 + Int64(total)) / (Int64(total) * 2)) : 0
    }

    public static func densestSecondWindowSample(
        tsSec: [Int],
        rrMs: [Double],
        srcCodes: [Int?],
        ords: [Int?] = [],
        halfWindowSec: Int = 3,
        maxRowsPerSecond: Int = 24
    ) -> String {
        let n = min(tsSec.count, rrMs.count)
        guard n >= 2 else { return "" }

        var perSec: [Int: Int] = [:]
        for i in 0..<n { perSec[tsSec[i], default: 0] += 1 }
        let occ = perSec.count
        var maxInSec = 0
        var t0 = tsSec[0]

        for t in perSec.keys.sorted() where perSec[t]! > maxInSec { maxInSec = perSec[t]!; t0 = t }
        let beatsPerSec = occ > 0 ? Double(n) / Double(occ) : 0

        var codes = Set<Int>()
        for i in 0..<n where i < srcCodes.count { if let c = srcCodes[i] { codes.insert(c) } }
        let srcField = codes.isEmpty ? "none" : codes.sorted().map { String($0) }.joined(separator: "/")

        var out = ""

        let bpsX100 = Int(beatsPerSec * 100.0 + 0.5)
        out += "beatsPerSec=\(bpsX100 / 100)."
        let frac = bpsX100 % 100
        if frac < 10 { out += "0" }
        out += "\(frac)"
        out += " maxInSec=\(maxInSec) occSec=\(occ) totBeats=\(n) src=\(srcField) | t0=\(t0)"
        for offset in -halfWindowSec...halfWindowSec {
            let t = t0 + offset

            let rows = (0..<n).filter { tsSec[$0] == t }
                .sorted { a, b in (rrMs[a], a) < (rrMs[b], b) }
            if rows.isEmpty { continue }
            out += " " + (offset > 0 ? "+" : "") + "\(offset)s["
            let shown = min(rows.count, maxRowsPerSecond)
            for k in 0..<shown {
                if k > 0 { out += "," }
                let idx = rows[k]
                out += "\(Int(rrMs[idx] + 0.5))"
                if idx < srcCodes.count, let c = srcCodes[idx] { out += "@\(c)" }

                if idx < ords.count, let o = ords[idx] { out += "#\(o)" }
            }
            if rows.count > shown { out += ",+\(rows.count - shown)" }
            out += "]"
        }
        return out
    }

    static func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        let n = s.count
        if n == 0 { return 0 }
        if n % 2 == 1 { return s[n / 2] }
        return (s[n / 2 - 1] + s[n / 2]) / 2.0
    }
}
