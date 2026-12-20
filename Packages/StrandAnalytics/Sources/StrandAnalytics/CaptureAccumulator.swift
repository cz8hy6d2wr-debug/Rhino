import Foundation

public enum CaptureAccumulator {

    enum DayMarker: Equatable {
        case dayKey(tokens: [String])
        case epoch(tokens: [String])
    }

    static let markers: [TestDomain: DayMarker] = [
        .sleep:     .dayKey(tokens: ["sleep day=", "gate run="]),
        .steps:     .dayKey(tokens: ["stepsRaw", "stepsEst day="]),
        .recovery:  .dayKey(tokens: ["charge "]),
        .battery:   .epoch(tokens: ["bank soc="]),
        .universal: .dayKey(tokens: ["dayOwner "]),
    ]

    private static let dayKeyRegex = try? NSRegularExpression(pattern: "day=([0-9]{4}-[0-9]{2}-[0-9]{2})")
    private static let epochRegex = try? NSRegularExpression(pattern: "\\bt=([0-9]{6,})s")

    public static func capturedDays(domain: TestDomain, reportText: String, tzOffsetSeconds: Int) -> Int {
        capturedDayKeys(domain: domain, reportText: reportText, tzOffsetSeconds: tzOffsetSeconds).count
    }

    static func capturedDayKeys(domain: TestDomain, reportText: String, tzOffsetSeconds: Int) -> Set<String> {
        guard let marker = markers[domain] else { return [] }
        var days = Set<String>()
        for rawLine in reportText.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            switch marker {
            case let .dayKey(tokens):
                guard tokens.contains(where: { line.contains($0) }) else { continue }
                if let key = firstDayKey(in: line) { days.insert(key) }
            case let .epoch(tokens):
                guard tokens.contains(where: { line.contains($0) }) else { continue }
                if let unix = firstEpoch(in: line) {
                    days.insert(AnalyticsEngine.dayString(unix, offsetSec: tzOffsetSeconds))
                }
            }
        }
        return days
    }

    private static func firstDayKey(in line: String) -> String? {
        guard let re = dayKeyRegex else { return nil }
        let ns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func firstEpoch(in line: String) -> Int? {
        guard let re = epochRegex else { return nil }
        let ns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return Int(ns.substring(with: m.range(at: 1)))
    }
}
