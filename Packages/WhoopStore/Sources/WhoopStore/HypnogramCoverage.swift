import Foundation

public enum HypnogramCoverage {

    public static let minCoverage: Double = 0.95

    public static func fraction(coveredSeconds: Double, spanSeconds: Double) -> Double? {
        guard spanSeconds > 0, coveredSeconds > 0 else { return nil }
        return min(1.0, coveredSeconds / spanSeconds)
    }

    public static func fraction(stagesJSON: String?, spanSeconds: Double) -> Double? {
        fraction(coveredSeconds: coveredSeconds(stagesJSON: stagesJSON), spanSeconds: spanSeconds)
    }

    public static func coveredSeconds(stagesJSON: String?) -> Double {
        guard let json = stagesJSON?.trimmingCharacters(in: .whitespacesAndNewlines),
              !json.isEmpty, json != "[]",
              let data = json.data(using: .utf8),
              let segs = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        else { return 0 }
        var covered = 0.0
        for seg in segs {
            guard let s = (seg["start"] as? NSNumber)?.doubleValue,
                  let e = (seg["end"] as? NSNumber)?.doubleValue, e > s else { continue }
            covered += e - s
        }
        return covered
    }

    public static func groupFraction(_ fragments: [(stagesJSON: String?, spanSeconds: Double)]) -> Double? {
        var covered = 0.0, span = 0.0
        for f in fragments {
            span += f.spanSeconds
            covered += coveredSeconds(stagesJSON: f.stagesJSON)
        }
        return fraction(coveredSeconds: covered, spanSeconds: span)
    }

    public static func groupFraction(_ sessions: [CachedSleepSession]) -> Double? {
        groupFraction(sessions.map { (stagesJSON: $0.stagesJSON,
                                      spanSeconds: Double($0.endTs - $0.startTs)) })
    }

    public static func isHoledGroup(_ sessions: [CachedSleepSession]) -> Bool {
        guard let f = groupFraction(sessions) else { return false }
        return f < minCoverage
    }

    public static func isHoled(stagesJSON: String?, spanSeconds: Double) -> Bool {
        guard let f = fraction(stagesJSON: stagesJSON, spanSeconds: spanSeconds) else { return false }
        return f < minCoverage
    }

    public static func isHoled(_ s: CachedSleepSession) -> Bool {
        isHoled(stagesJSON: s.stagesJSON, spanSeconds: Double(s.endTs - s.startTs))
    }
}
