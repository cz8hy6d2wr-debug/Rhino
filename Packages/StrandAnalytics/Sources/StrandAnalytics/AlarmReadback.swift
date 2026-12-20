import Foundation

public enum AlarmReadback {

    public static let toleranceS = 120

    public enum Verdict: Equatable {

        case matches

        case mismatch

        case differentStrap

        case unattributed

        case staleReadback
    }

    public static func verdict(
        sentEpoch: Int,
        reportedEpoch: Int,
        sentDeviceId: String?,
        reportedDeviceId: String?,

        toleranceS: Int = AlarmReadback.toleranceS,
        sentAt: Double? = nil,
        reportedAt: Double? = nil
    ) -> Verdict {
        guard let sentDeviceId, !sentDeviceId.isEmpty,
              let reportedDeviceId, !reportedDeviceId.isEmpty else { return .unattributed }
        guard sentDeviceId == reportedDeviceId else { return .differentStrap }

        if let sentAt, let reportedAt, sentAt > 0, reportedAt > 0, reportedAt < sentAt {
            return .staleReadback
        }
        return abs(reportedEpoch - sentEpoch) > toleranceS ? .mismatch : .matches
    }

    public static func suffix(_ verdict: Verdict) -> String {
        switch verdict {
        case .matches: return "  ✓ matches"
        case .mismatch: return "  ⚠️ MISMATCH — strap didn't accept the time"
        case .differentStrap: return "  (readback is from a different strap — not comparable)"
        case .unattributed: return "  (no strap recorded for one of these — not comparable)"
        case .staleReadback: return "  (readback predates this arm — not comparable)"
        }
    }

    public static func countsAsRejection(_ verdict: Verdict) -> Bool { verdict == .mismatch }

    public static func clearsRejectionStreak(_ verdict: Verdict) -> Bool { verdict == .matches }
}
