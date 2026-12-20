import Foundation

public func skippedSleepDaysLine(_ skipped: [(day: String, hrSamples: Int)], minHrSamples: Int) -> String? {
    if skipped.isEmpty { return nil }
    var byCount: [Int: [String]] = [:]
    for entry in skipped { byCount[entry.hrSamples, default: []].append(entry.day) }
    let groups = byCount.keys.sorted().map { count -> String in
        let days = byCount[count]!.sorted()
        return "hrSamples=\(count) on \(days.count) day(s): \(days.joined(separator: ", "))"
    }
    return "sleep SKIPPED \(skipped.count) day(s) — need ≥\(minHrSamples) hrSamples: "
        + groups.joined(separator: "; ")
}
