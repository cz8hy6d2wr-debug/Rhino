import Foundation
import WhoopProtocol

public enum WearStreak {

    public static let minOffSeconds = 120

    public enum Reading: Equatable, Sendable {

        case wornSince(Int)

        case offNow

        case noTakeOffSince(Int)
    }

    public static func reading(events: [(ts: Int, kind: String)], hr: [HRSample], readFrom: Int,
                               now: Int, minOffSeconds: Int = WearStreak.minOffSeconds) -> Reading {
        let wear = events.filter { $0.kind.hasPrefix("WRIST_OFF") || $0.kind.hasPrefix("WRIST_ON") }
            .sorted { $0.ts < $1.ts }
        var spans: [(start: Int, end: Int)] = []
        var offStart: Int?
        var lastOff: Int?
        for e in wear where e.ts <= now {
            if e.kind.hasPrefix("WRIST_OFF") {
                if offStart == nil { offStart = e.ts }
                lastOff = e.ts
            } else if let s = offStart {
                if e.ts > s { spans.append((s, e.ts)) }
                offStart = nil
            }
        }
        if let s = offStart {
            guard let back = WristWearRecovery.firstSustainedHR(hr, after: lastOff ?? s, before: now + 1) else {
                return .offNow
            }
            spans.append((s, back))
        }
        guard let last = spans.last(where: { $0.end - $0.start >= minOffSeconds }) else {
            return .noTakeOffSince(readFrom)
        }
        return .wornSince(last.end)
    }

    public static func label(seconds: Int) -> String {
        let minutes = max(1, seconds / 60)
        let days = minutes / 1_440, hours = (minutes % 1_440) / 60, mins = minutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}
