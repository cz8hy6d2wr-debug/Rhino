import Foundation

public enum AnalysisPhaseTally {

    public static func logLine(scope: String, _ phases: [(name: String, seconds: Double)]) -> String {
        let parts = phases.map { "\($0.name)=\(millis($0.seconds))ms" }
        let total = phases.reduce(0.0) { $0 + $1.seconds }
        return "analyzeRecent \(scope) total=\(millis(total))ms "
            + (parts.isEmpty ? "(no phases)" : parts.joined(separator: " "))
    }

    private static func millis(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int((seconds * 1000).rounded())
    }
}
