import Foundation
import WhoopProtocol

public enum WorkoutHeartRate {

    public enum Origin: String, Sendable { case strap, watch }

    public struct Reading: Equatable, Sendable {
        public let avg: Int
        public let peak: Int
        public let effort: Double?
        public let origin: Origin
    }

    public static let minCoverage = 0.8

    public static let restingWindowDays = 3

    public static func coverage(_ samples: [HRSample], start: Int, end: Int) -> Double {
        let minutes = max(1, (end - start + 59) / 60)
        let covered = Set(samples.lazy.filter { $0.ts >= start && $0.ts < end }.map { ($0.ts - start) / 60 })
        return Double(covered.count) / Double(minutes)
    }

    public static func choose(strap: [HRSample], watch: [HRSample], start: Int, end: Int)
        -> (samples: [HRSample], origin: Origin)? {
        let inWindow: ([HRSample]) -> [HRSample] = { $0.filter { $0.ts >= start && $0.ts < end } }
        let s = inWindow(strap), w = inWindow(watch)
        if coverage(s, start: start, end: end) >= minCoverage { return (s, .strap) }
        if coverage(w, start: start, end: end) >= minCoverage { return (w, .watch) }
        return nil
    }

    public static func restingRate(day: String, byDay: [String: Double]) -> Double? {
        if let own = byDay[day] { return own }
        for offset in 1...restingWindowDays {
            for d in [-offset, offset] {
                if let key = ChargeBaselines.dayKey(day, plus: d), let r = byDay[key] { return r }
            }
        }
        return nil
    }

    public static func read(strap: [HRSample], watch: [HRSample], start: Int, end: Int, resting: Double?,
                            maxHR: Double?, method: StrainScorer.Method, sex: String) -> Reading? {
        guard let chosen = choose(strap: strap, watch: watch, start: start, end: end), !chosen.samples.isEmpty else {
            return nil
        }
        let bpm = chosen.samples.map(\.bpm)
        let avg = Int((Double(bpm.reduce(0, +)) / Double(bpm.count)).rounded())
        let effort = resting.flatMap {
            StrainScorer.strain(chosen.samples, maxHR: maxHR, restingHR: $0, method: method.forWorkout, sex: sex)
        }
        return Reading(avg: avg, peak: bpm.max() ?? avg, effort: effort, origin: chosen.origin)
    }
}
