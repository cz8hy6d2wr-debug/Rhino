import Foundation
import WhoopProtocol

public enum HeldPeak {

    public static let window = 30

    public static let minimumDensity = 0.8

    public static let maximumGap = 5

    public static let plausible = 40...230

    public static func heldPeak(_ samples: [HRSample], window: Int = window) -> Int? {
        let s = samples.filter { plausible.contains($0.bpm) }.sorted { $0.ts < $1.ts }
        guard s.count >= 2 else { return nil }
        let needed = Int((Double(window) * minimumDensity).rounded(.up))
        var best: Int?
        var lo = 0

        var deque: [Int] = []
        var head = 0
        for hi in s.indices {

            if hi > 0, s[hi].ts - s[hi - 1].ts > maximumGap {
                lo = hi
                deque.removeAll(keepingCapacity: true)
                head = 0
            }
            while deque.count > head, s[deque[deque.count - 1]].bpm >= s[hi].bpm { deque.removeLast() }
            deque.append(hi)
            while s[hi].ts - s[lo].ts > window - 1 { lo += 1 }
            while head < deque.count, deque[head] < lo { head += 1 }
            let span = s[hi].ts - s[lo].ts + 1
            guard span >= window - 1, hi - lo + 1 >= needed, head < deque.count else { continue }
            let held = s[deque[head]].bpm
            if best.map({ held > $0 }) ?? true { best = held }
        }
        return best
    }
}

public enum MaxHRSuggestion {

    public struct Peak: Equatable, Sendable {
        public let day: String
        public let bpm: Int
        public init(day: String, bpm: Int) { self.day = day; self.bpm = bpm }
    }

    public static let margin = 3

    public static let daysNeeded = 2

    public static func suggestion(peaks: [Peak], current: Int, declined: Int?) -> Int? {
        var byDay: [String: Int] = [:]
        for p in peaks { byDay[p.day] = max(byDay[p.day] ?? 0, p.bpm) }
        let ranked = byDay.values.sorted(by: >)
        guard ranked.count >= daysNeeded else { return nil }
        let offer = ranked[daysNeeded - 1]
        guard offer >= current + margin else { return nil }
        if let declined, offer <= declined { return nil }
        return offer
    }
}

public enum ReserveZones {

    public static let fractions: [Double] = [0.50, 0.60, 0.70, 0.80, 0.90]

    public static let nightsNeeded = 14

    public static func lowerBounds(resting: Double, maxHR: Double) -> [Double]? {
        guard resting >= 30, maxHR > resting + 40 else { return nil }
        return fractions.map { (resting + $0 * (maxHR - resting)).rounded() }
    }

    public static func restingFloor(nightly: [Int]) -> Double? {
        let recent = nightly.suffix(nightsNeeded).filter { (30...110).contains($0) }.sorted()
        guard recent.count >= nightsNeeded else { return nil }
        let mid = recent.count / 2
        return recent.count.isMultiple(of: 2)
            ? Double(recent[mid - 1] + recent[mid]) / 2 : Double(recent[mid])
    }
}
