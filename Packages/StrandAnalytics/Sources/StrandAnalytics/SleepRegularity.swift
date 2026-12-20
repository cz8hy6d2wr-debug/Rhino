import Foundation

public enum SleepRegularity {

    public static let minimumDays = 7

    static let binSeconds = 60

    public static func index(sessions: [(start: Int, end: Int)], windowDays: Int = 14) -> Double? {
        let valid = sessions.filter { $0.end > $0.start }
        guard let newest = valid.map(\.end).max(), let oldest = valid.map(\.start).min() else { return nil }

        let windowSeconds = windowDays * 86_400
        let start = max(oldest, newest - windowSeconds)
        let spannedDays = (newest - start) / 86_400
        guard spannedDays >= minimumDays else { return nil }

        let binCount = (newest - start) / binSeconds
        guard binCount > 0 else { return nil }
        var asleep = [Bool](repeating: false, count: binCount)
        for session in valid {
            let from = max(session.start, start)
            let to = min(session.end, newest)
            guard to > from else { continue }
            let firstBin = (from - start) / binSeconds
            let lastBin = min((to - start) / binSeconds, binCount - 1)
            guard firstBin <= lastBin else { continue }
            for bin in firstBin...lastBin { asleep[bin] = true }
        }

        let dayBins = 86_400 / binSeconds
        guard binCount > dayBins else { return nil }
        var matches = 0
        for bin in 0..<(binCount - dayBins) where asleep[bin] == asleep[bin + dayBins] {
            matches += 1
        }
        let comparisons = binCount - dayBins
        let agreement = Double(matches) / Double(comparisons)
        return 100 * (2 * agreement - 1)
    }

    public static func consistency(sessions: [(start: Int, end: Int)], windowDays: Int = 14) -> Double? {
        index(sessions: sessions, windowDays: windowDays).map { min(max($0 / 100, 0), 1) }
    }

    public static func observedIndex(sessions: [(start: Int, end: Int)], windowDays: Int = 14) -> Double? {
        let valid = sessions.filter { $0.end > $0.start }
        guard windowDays > 1, let newest = valid.map(\.end).max() else { return nil }
        let start = newest - windowDays * 86_400
        let dayBins = 86_400 / binSeconds
        var asleep = [Bool](repeating: false, count: windowDays * dayBins)
        var recorded = [Bool](repeating: false, count: windowDays)
        for session in valid {
            let from = max(session.start, start)
            let to = min(session.end, newest)
            guard to > from else { continue }
            for bin in ((from - start) / binSeconds)...min((to - start) / binSeconds, asleep.count - 1) { asleep[bin] = true }
            for day in ((from - start) / 86_400)...min((to - 1 - start) / 86_400, windowDays - 1) { recorded[day] = true }
        }
        var matches = 0, comparisons = 0, pairs = 0
        for day in 0..<(windowDays - 1) where recorded[day] && recorded[day + 1] {
            pairs += 1
            comparisons += dayBins
            for bin in 0..<dayBins where asleep[day * dayBins + bin] == asleep[(day + 1) * dayBins + bin] { matches += 1 }
        }
        guard pairs >= minimumDays - 1 else { return nil }
        return 100 * (2 * Double(matches) / Double(comparisons) - 1)
    }

    public static func observedConsistency(sessions: [(start: Int, end: Int)], windowDays: Int = 14) -> Double? {
        observedIndex(sessions: sessions, windowDays: windowDays).map { min(max($0 / 100, 0), 1) }
    }

    public static func observedConsistency(sessions: [(start: Int, end: Int)], through dayEnd: Int,
                                           windowDays: Int = 14) -> Double? {
        observedConsistency(sessions: sessions.filter { $0.end <= dayEnd }, windowDays: windowDays)
    }

    public static func dayEnd(_ dayKey: String, offsetSec: Int) -> Int? {
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let midnight = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return Int(midnight.timeIntervalSince1970) - offsetSec + 86_400
    }
}
