import Foundation
import WhoopProtocol

public enum DayStrainScorer {

    public static func score(_ hr: [HRSample],
                             maxHR: Double? = nil,
                             restingHR: Double = StrainScorer.defaultRestingHR,
                             method: StrainScorer.Method = .edwards,
                             sex: String = "male",
                             diag: ((String) -> Void)? = nil,
                             day: String = "",
                             tables: WhoopStrain.Tables? = WhoopStrain.tables,
                             endTimestamp: Double? = nil) -> Double? {
        let fallbackReason: String
        if tables == nil {
            fallbackReason = "tables absent"
        } else if maxHR == nil {
            fallbackReason = "HRmax unavailable"
        } else if let maxHR, !maxHR.isFinite || !restingHR.isFinite || maxHR <= restingHR {
            fallbackReason = "invalid HRmax/resting HR"
        } else if let maxHR {
            let strain21 = WhoopStrain.dayStrain21(hr, restingHR: restingHR,
                                                  hrMax: maxHR, tables: tables,
                                                  endTimestamp: endTimestamp)
            if let strain21 {
                diag?("effort method: local tables")
                return StrainScorer.effortValue(fromWhoopStrain: strain21)
            }
            diag?("effort method: local tables (no usable HR)")
            return nil
        } else {
            fallbackReason = "HRmax unavailable"
        }
        let fallbackHR = endTimestamp.map { end in hr.filter { Double($0.ts) < end } } ?? hr
        let result = StrainScorer.strain(fallbackHR, maxHR: maxHR, restingHR: restingHR,
                                         method: method, sex: sex, diag: diag, day: day)
        if method == .edwards, tables == nil, result != nil, let maxHR, maxHR.isFinite, maxHR > restingHR {
            diag?("effort method: aura day scale (tables absent)")
            return auraDayValue(fallbackHR, maxHR: maxHR, restingHR: restingHR)
        }
        diag?("effort method: \(methodName(method)) (fallback: \(fallbackReason))")
        return result
    }

    static let auraDayIntercept = -2.2852
    static let auraDayPeakSlope = 0.1015
    static let auraDayMeanSlope = 0.3952
    static let auraDaySessionWeight = 0.2883

    static let auraDayWornGapMinutes = 15

    public static func auraDayValue(_ hr: [HRSample], maxHR: Double, restingHR: Double) -> Double? {
        guard maxHR > restingHR, !hr.isEmpty else { return nil }
        let reserve = maxHR - restingHR
        let mean = hr.reduce(0.0) { $0 + Double($1.bpm) } / Double(hr.count)
        var minutes: [Int: [Int]] = [:]
        for sample in hr { minutes[sample.ts / 60, default: []].append(sample.bpm) }

        let readMinutes = minutes.keys.sorted()
        let worn = zip(readMinutes, readMinutes.dropFirst()).reduce(1) { $0 + min($1.1 - $1.0, auraDayWornGapMinutes) }
        let coverage = min(Double(worn) / 1_440, 1)
        let strain = auraDayIntercept
            + auraDayPeakSlope * min(100 * (auraDayPeak(minutes) - restingHR) / reserve, 100)
            + auraDayMeanSlope * coverage * 100 * (mean - restingHR) / reserve
        return StrainScorer.effortValue(fromWhoopStrain: min(max(strain, 0), StrainScorer.whoopMaxStrain))
    }

    private static func auraDayPeak(_ minutes: [Int: [Int]]) -> Double {
        func median(_ values: [Int]) -> Double {
            let sorted = values.sorted(), mid = sorted.count / 2
            return sorted.count % 2 == 0 ? Double(sorted[mid - 1] + sorted[mid]) / 2 : Double(sorted[mid])
        }
        let usual = median(minutes.values.map(\.count))
        let peaks = minutes.values.filter { Double($0.count) >= usual / 2 }.map(median).sorted(by: >)
        return peaks[min(2, peaks.count - 1)]
    }

    static func sessionsValue(_ scores: [Double]) -> Double {
        StrainScorer.effortValue(load: scores.reduce(0) { $0 + StrainScorer.effortLoad(forEffortValue: $1) })
    }

    public static func adding(_ day: Double?, workouts: [Double?], counted: [Double?] = []) -> Double? {
        let new = workouts.compactMap { $0 }, old = counted.compactMap { $0 }
        guard !new.isEmpty else { return day }
        let base = max((day ?? 0) - auraDaySessionWeight * sessionsValue(old), 0)
        let held = base + auraDaySessionWeight * sessionsValue(old + new)
        return min(max(max(held, day ?? 0), (old + new).max() ?? 0), StrainScorer.maxStrain - 0.01)
    }

    public static func holding(_ day: Double?, workouts: [Double?], counted: [Double?] = [],
                               method: StrainScorer.Method,
                               tables: WhoopStrain.Tables? = WhoopStrain.tables) -> Double? {
        method == .edwards && tables == nil
            ? adding(day, workouts: workouts, counted: counted)
            : atLeast(day, workouts: workouts)
    }

    public static func atLeast(_ day: Double?, workouts: [Double?]) -> Double? {
        workouts.reduce(day) { best, workout in
            guard let workout else { return best }
            return max(best ?? workout, workout)
        }
    }

    public static func cacheIdentity(method: StrainScorer.Method = .edwards,
                                     tables: WhoopStrain.Tables? = WhoopStrain.tables) -> String {
        let prefix = "day-strain-v9:fallback=\(methodName(method))"
        guard let tables else { return prefix + ":tables=absent" }
        var hash: UInt64 = 14_695_981_039_346_656_037
        func append(_ bits: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                hash = (hash ^ ((bits >> shift) & 0xff)) &* 1_099_511_628_211
            }
        }
        append(UInt64(tables.scale.count))
        for row in tables.scale {
            append(row.raw.bitPattern)
            append(row.strain.bitPattern)
        }
        if let targets = tables.targets {
            append(1)
            append(UInt64(targets.count))
            for row in targets {
                append(UInt64(bitPattern: Int64(row.recovery)))
                append(row.lower.bitPattern)
                append(row.target.bitPattern)
                append(row.upper.bitPattern)
            }
        } else {
            append(0)
        }
        return prefix + ":tables=" + String(hash, radix: 16)
    }

    private static func methodName(_ method: StrainScorer.Method) -> String {
        switch method {
        case .edwards: return "edwards"
        case .curve: return "curve"
        case .banister: return "banister"
        }
    }
}
