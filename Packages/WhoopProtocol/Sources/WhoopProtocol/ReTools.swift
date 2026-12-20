import Foundation

public enum ReTools {

    public struct Record: Equatable {
        public let frame: ParsedFrame
        public let bytes: [UInt8]
        public let tsMs: Int?
        public let hr: Int?
        public init(frame: ParsedFrame, bytes: [UInt8], tsMs: Int? = nil, hr: Int? = nil) {
            self.frame = frame; self.bytes = bytes; self.tsMs = tsMs; self.hr = hr
        }
    }

    public static func groupKey(_ f: ParsedFrame) -> String {
        if f.typeName == "HISTORICAL_DATA", let v = f.seq { return "HISTORICAL_DATA/v\(v)" }
        return f.typeName
    }

    private static func coveredOffsets(_ f: ParsedFrame) -> Set<Int> {
        var s = Set<Int>()
        for field in f.fields where field.len > 0 {
            for o in field.off ..< (field.off + field.len) { s.insert(o) }
        }
        return s
    }

    private static func modalLength(_ recs: [Record]) -> Int {
        var counts: [Int: Int] = [:]
        for r in recs { counts[r.bytes.count, default: 0] += 1 }
        return counts.max { a, b in a.value != b.value ? a.value < b.value : a.key < b.key }?.key ?? 0
    }

    public struct ByteStat: Equatable {
        public let offset: Int
        public let distinctValues: Int
        public let minValue: Int
        public let maxValue: Int
        public let sampleCount: Int

        public var constant: Bool { distinctValues <= 1 }
    }

    public struct GroupCoverage: Equatable {
        public let key: String
        public let frameCount: Int
        public let frameLen: Int
        public let coveredBytes: Int
        public let totalBytes: Int

        public let unknownBytes: [ByteStat]

        public let unknownEntropyBits: Double

        public let unknownSampleCount: Int
        public var coveragePct: Double { totalBytes == 0 ? 0 : Double(coveredBytes) / Double(totalBytes) * 100 }

        public var likelyEncrypted: Bool { unknownEntropyBits >= 7.5 && unknownSampleCount >= 256 }
    }

    private static func shannonBits(_ bytes: [UInt8]) -> Double {
        guard !bytes.isEmpty else { return 0 }
        var counts = [Int](repeating: 0, count: 256)
        for b in bytes { counts[Int(b)] += 1 }
        let n = Double(bytes.count)
        var h = 0.0
        for c in counts where c > 0 {
            let p = Double(c) / n
            h -= p * (log(p) / log(2))
        }
        return h
    }

    public static func coverage(_ records: [Record]) -> [GroupCoverage] {
        let groups = Dictionary(grouping: records, by: { groupKey($0.frame) })
        var out: [GroupCoverage] = []
        for (key, recs) in groups {
            let len = modalLength(recs)
            let sized = recs.filter { $0.bytes.count == len }
            guard len > 0, !sized.isEmpty else {
                out.append(GroupCoverage(key: key, frameCount: recs.count, frameLen: len,
                                         coveredBytes: 0, totalBytes: len, unknownBytes: [],
                                         unknownEntropyBits: 0, unknownSampleCount: 0))
                continue
            }

            var covered = Set<Int>()
            for r in sized { covered.formUnion(coveredOffsets(r.frame)) }
            var unknown: [ByteStat] = []
            var offsetEntropies: [Double] = []
            for off in 0 ..< len where !covered.contains(off) {
                var distinct = Set<Int>(); var lo = Int.max; var hi = Int.min
                var column: [UInt8] = []; column.reserveCapacity(sized.count)
                for r in sized {
                    let byte = r.bytes[off]; let v = Int(byte); distinct.insert(v)
                    lo = min(lo, v); hi = max(hi, v); column.append(byte)
                }
                offsetEntropies.append(shannonBits(column))
                unknown.append(ByteStat(offset: off, distinctValues: distinct.count,
                                        minValue: lo, maxValue: hi, sampleCount: sized.count))
            }
            let meanEntropy = offsetEntropies.isEmpty
                ? 0 : offsetEntropies.reduce(0, +) / Double(offsetEntropies.count)
            let coveredInLen = covered.filter { $0 < len }.count
            out.append(GroupCoverage(key: key, frameCount: recs.count, frameLen: len,
                                     coveredBytes: coveredInLen, totalBytes: len,
                                     unknownBytes: unknown.sorted { $0.offset < $1.offset },
                                     unknownEntropyBits: meanEntropy, unknownSampleCount: sized.count))
        }
        return out.sorted { $0.key < $1.key }
    }

    public struct OffsetDiff: Equatable {
        public let offset: Int
        public let covered: Bool
        public let aValues: [Int]
        public let bValues: [Int]

        public var disjoint: Bool { Set(aValues).isDisjoint(with: Set(bValues)) }
    }

    public struct GroupDiff: Equatable {
        public let key: String
        public let inA: Bool
        public let inB: Bool

        public let lenA: Int
        public let lenB: Int

        public let changedOffsets: [OffsetDiff]

        public var lengthDiffers: Bool { inA && inB && lenA != lenB }
    }

    public static func diff(_ a: [Record], _ b: [Record]) -> [GroupDiff] {
        let ga = Dictionary(grouping: a, by: { groupKey($0.frame) })
        let gb = Dictionary(grouping: b, by: { groupKey($0.frame) })
        var out: [GroupDiff] = []
        for key in Set(ga.keys).union(gb.keys) {
            let ra = ga[key], rb = gb[key]
            guard let ra, let rb else {
                out.append(GroupDiff(key: key, inA: ra != nil, inB: rb != nil,
                                     lenA: ra.map(modalLength) ?? 0, lenB: rb.map(modalLength) ?? 0,
                                     changedOffsets: []))
                continue
            }
            let lenA = modalLength(ra), lenB = modalLength(rb)
            let sa = ra.filter { $0.bytes.count == lenA }, sb = rb.filter { $0.bytes.count == lenB }

            var coveredA = Set<Int>()
            for r in sa { coveredA.formUnion(coveredOffsets(r.frame)) }
            var changed: [OffsetDiff] = []
            for off in 0 ..< min(lenA, lenB) {
                let va = Set(sa.map { Int($0.bytes[off]) })
                let vb = Set(sb.map { Int($0.bytes[off]) })
                if va != vb {
                    changed.append(OffsetDiff(offset: off, covered: coveredA.contains(off),
                                              aValues: va.sorted(), bValues: vb.sorted()))
                }
            }
            out.append(GroupDiff(key: key, inA: true, inB: true, lenA: lenA, lenB: lenB, changedOffsets: changed))
        }
        return out.sorted { $0.key < $1.key }
    }

    public struct GroupInventory: Equatable {
        public let key: String
        public let count: Int

        public let intactCount: Int

        public let parsableCount: Int

        public let crcOkCount: Int
        public let firstTsMs: Int?
        public let lastTsMs: Int?
        public let minLen: Int
        public let maxLen: Int
    }

    public static func inventory(_ records: [Record]) -> [GroupInventory] {
        let groups = Dictionary(grouping: records, by: { groupKey($0.frame) })
        return groups.map { key, recs in
            let ts = recs.compactMap { $0.tsMs }
            let lens = recs.map { $0.bytes.count }
            return GroupInventory(
                key: key, count: recs.count,
                intactCount: recs.filter { $0.frame.ok }.count,
                parsableCount: recs.filter { $0.frame.isParsable }.count,
                crcOkCount: recs.filter { $0.frame.crcOK == true }.count,
                firstTsMs: ts.min(), lastTsMs: ts.max(),
                minLen: lens.min() ?? 0, maxLen: lens.max() ?? 0)
        }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.key < $1.key }
    }

    public struct TruthPoint: Equatable {
        public let tsMs: Int
        public let value: Double
        public init(tsMs: Int, value: Double) { self.tsMs = tsMs; self.value = value }
    }

    public struct Residual: Equatable {
        public let tsMs: Int
        public let truth: Double
        public let decoded: Double?
        public let dtMs: Int
    }

    public struct Score: Equatable {
        public let fieldName: String
        public let n: Int
        public let meanAbsError: Double?
        public let bias: Double?
        public let pearson: Double?
        public let residuals: [Residual]
    }

    public static func groundTruth(records: [Record], truth: [TruthPoint],
                                   fieldName: String, maxDtMs: Int = 60_000) -> Score {

        let candidates: [(ts: Int, value: Double)] = records.compactMap { r in
            guard let ts = r.tsMs, let v = r.frame.parsed[fieldName]?.doubleValue else { return nil }
            return (ts, v)
        }
        var residuals: [Residual] = []
        for t in truth.sorted(by: { $0.tsMs < $1.tsMs }) {
            var bestValue: Double?; var bestDt = Int.max
            for c in candidates {
                let dt = abs(c.ts - t.tsMs)
                if dt < bestDt { bestDt = dt; bestValue = c.value }
            }
            let decoded = (bestValue != nil && bestDt <= maxDtMs) ? bestValue : nil
            residuals.append(Residual(tsMs: t.tsMs, truth: t.value, decoded: decoded, dtMs: bestDt))
        }
        let pairs = residuals.compactMap { r in r.decoded.map { (t: r.truth, d: $0) } }
        guard !pairs.isEmpty else {
            return Score(fieldName: fieldName, n: 0, meanAbsError: nil, bias: nil, pearson: nil,
                         residuals: residuals)
        }
        let n = Double(pairs.count)
        let mae = pairs.reduce(0.0) { $0 + abs($1.d - $1.t) } / n
        let bias = pairs.reduce(0.0) { $0 + ($1.d - $1.t) } / n
        return Score(fieldName: fieldName, n: pairs.count, meanAbsError: mae, bias: bias,
                     pearson: pearson(pairs), residuals: residuals)
    }

    public struct GravityAxisPair: Equatable {
        public let axis: String
        public let n: Int
        public let meanPrimary: Double
        public let meanSecond: Double
        public let meanDelta: Double
        public let maxAbsDelta: Double
        public let correlation: Double?
    }

    public struct GravityPairReport: Equatable {
        public let key: String
        public let sampleCount: Int
        public let axes: [GravityAxisPair]

        public let excludedOffWrist: Int

        public let identicalToPrimary: Bool
    }

    public static func gravityPair(_ records: [Record], epsilon: Double = 1e-4) -> [GravityPairReport] {
        let groups = Dictionary(grouping: records, by: { groupKey($0.frame) })
        var out: [GravityPairReport] = []
        for (key, recs) in groups {
            var report: [String: (p: [Double], s: [Double])] = ["x": ([], []), "y": ([], []), "z": ([], [])]
            var excluded = 0
            for r in recs {

                if r.frame.parsed["skin_contact"]?.intValue == 0 { excluded += 1; continue }
                for axis in ["x", "y", "z"] {
                    guard let p = r.frame.parsed["gravity_\(axis)"]?.doubleValue,
                          let s = r.frame.parsed["gravity2_\(axis)"]?.doubleValue else { continue }
                    report[axis]!.p.append(p); report[axis]!.s.append(s)
                }
            }
            var axes: [GravityAxisPair] = []
            var allIdentical = true
            for axis in ["x", "y", "z"] {
                let p = report[axis]!.p, s = report[axis]!.s
                guard !p.isEmpty else { continue }
                let n = Double(p.count)
                let deltas = zip(p, s).map { $0.1 - $0.0 }
                let maxAbs = deltas.map(abs).max() ?? 0
                if maxAbs > epsilon { allIdentical = false }
                axes.append(GravityAxisPair(
                    axis: axis, n: p.count,
                    meanPrimary: p.reduce(0, +) / n, meanSecond: s.reduce(0, +) / n,
                    meanDelta: deltas.reduce(0, +) / n, maxAbsDelta: maxAbs,
                    correlation: pearson(Array(zip(p, s).map { (t: $0.0, d: $0.1) }))))
            }
            guard !axes.isEmpty else { continue }
            out.append(GravityPairReport(key: key, sampleCount: axes.map { $0.n }.max() ?? 0,
                                         axes: axes, excludedOffWrist: excluded,
                                         identicalToPrimary: allIdentical))
        }
        return out.sorted { $0.key < $1.key }
    }

    private static func pearson(_ pairs: [(t: Double, d: Double)]) -> Double? {
        guard pairs.count >= 2 else { return nil }
        let n = Double(pairs.count)
        let mt = pairs.reduce(0.0) { $0 + $1.t } / n
        let md = pairs.reduce(0.0) { $0 + $1.d } / n
        var cov = 0.0, vt = 0.0, vd = 0.0
        for p in pairs {
            let dt = p.t - mt, dd = p.d - md
            cov += dt * dd; vt += dt * dt; vd += dd * dd
        }
        guard vt > 0, vd > 0 else { return nil }
        return cov / (vt.squareRoot() * vd.squareRoot())
    }
}
