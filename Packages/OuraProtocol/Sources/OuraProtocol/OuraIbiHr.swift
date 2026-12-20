import Foundation

public enum OuraIbiHr {

    public static func perRecordMedianHR(_ ibis: [OuraIBI]) -> [OuraHR] {
        var byRingTime: [UInt32: [Int]] = [:]
        for ibi in ibis where ibi.ibiMs >= 300 && ibi.ibiMs <= 2000 {
            byRingTime[ibi.ringTimestamp, default: []].append(ibi.ibiMs)
        }
        var out: [OuraHR] = []
        for rt in byRingTime.keys.sorted() {
            guard let intervals = byRingTime[rt], !intervals.isEmpty else { continue }
            let medIbi = Self.median(intervals)
            let bpm = Int((60_000.0 / Double(medIbi)).rounded())
            guard bpm >= 30 && bpm <= 220 else { continue }
            out.append(OuraHR(ringTimestamp: rt, bpm: bpm, ibiMs: medIbi))
        }
        return out
    }

    static func median(_ xs: [Int]) -> Int {
        let s = xs.sorted()
        let n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }
}
