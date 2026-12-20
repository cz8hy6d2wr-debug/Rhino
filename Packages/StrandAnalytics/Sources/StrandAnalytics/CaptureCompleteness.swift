import Foundation

public enum CaptureStatus: String, Sendable, Codable, Equatable {
    case ok
    case incomplete
}

public struct CaptureCheck: Sendable, Codable, Equatable {
    public let domain: String
    public let status: CaptureStatus
    public let count: Int
    public let tokens: [String]
    public init(domain: String, status: CaptureStatus, count: Int, tokens: [String]) {
        self.domain = domain; self.status = status; self.count = count; self.tokens = tokens
    }
}

public enum CaptureCompleteness {

    public static let tokens: [TestDomain: [String]] = [

        .sleep:      ["gate run=", "sleepProvenance", "sleep day="],
        .connection: ["clockDrift", "bondState"],
        .workouts:   ["autoDetect", "session event=", "detectedBout"],
        .display:    ["dataVolume", "frameSummary"],
        .dataImport: ["import stage=", "rowsIn="],
        .steps:      ["stepsRaw", "stepsCal"],
        .battery:    ["bank soc=", "socSeries"],

        .recovery:   ["charge day="],
        .hrv:        ["hrv rmssd=", "hrv result=", "hrv nightSummary"],
        .universal:  ["dayOwner ", "strapClock "],
    ]

    public static func expectedTokens(for domain: TestDomain) -> [String] {
        tokens[domain] ?? []
    }

    static func countMatches(reportText: String, tokens: [String]) -> Int {
        guard !tokens.isEmpty else { return 0 }
        var n = 0
        for line in reportText.split(separator: "\n", omittingEmptySubsequences: false) {
            if tokens.contains(where: { line.contains($0) }) { n += 1 }
        }
        return n
    }

    public static func evaluate(activeDomains: Set<TestDomain>, reportText: String) -> [CaptureCheck] {

        let ordered = TestDomain.allCases.filter { $0 != .universal } + [.universal]
        return ordered.compactMap { domain -> CaptureCheck? in
            guard activeDomains.contains(domain) else { return nil }
            let toks = expectedTokens(for: domain)
            guard !toks.isEmpty else { return nil }
            let count = countMatches(reportText: reportText, tokens: toks)
            return CaptureCheck(domain: domain.id,
                                status: count > 0 ? .ok : .incomplete,
                                count: count, tokens: toks)
        }
    }

    public static func reportSection(_ checks: [CaptureCheck]) -> String {
        guard !checks.isEmpty else { return "" }
        var lines = ["", String(repeating: "-", count: 40), "Capture check"]
        for c in checks {
            switch c.status {
            case .ok:
                lines.append("  [OK] \(c.domain): \(c.count) trace line\(c.count == 1 ? "" : "s") "
                             + "(\(c.tokens.joined(separator: " / ")))")
            case .incomplete:
                lines.append("  [INCOMPLETE] \(c.domain): mode was on but produced NO trace "
                             + "(expected \(c.tokens.joined(separator: " / ")))")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func anyIncomplete(_ checks: [CaptureCheck]) -> Bool {
        checks.contains { $0.status == .incomplete }
    }
}
