import Foundation

public enum StoreProbeTally {

    public static func logLine(_ probes: [(name: String, calls: Int, seconds: Double)]) -> String {
        let parts = probes.map { "\($0.name)=\($0.calls)/\(millis($0.seconds))ms" }
        let total = probes.reduce(0.0) { $0 + $1.seconds }
        return "analyzeRecent storeProbes total=\(millis(total))ms "
            + (parts.isEmpty ? "(no probes)" : parts.joined(separator: " "))
    }

    private static func millis(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int((seconds * 1000).rounded())
    }
}
