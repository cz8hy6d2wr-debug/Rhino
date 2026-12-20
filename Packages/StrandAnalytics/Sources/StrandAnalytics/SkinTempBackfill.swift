import Foundation
import WhoopProtocol

public enum SkinTempBackfill {

    public struct NightCandidate: Equatable, Sendable {
        public let day: String
        public let from: Int
        public let to: Int
        public let owner: String
        public init(day: String, from: Int, to: Int, owner: String) {
            self.day = day; self.from = from; self.to = to; self.owner = owner
        }
    }

    public struct NightResult: Equatable, Sendable {
        public let day: String

        public let skinTempC: Double?

        public let declineReason: String?
        public init(day: String, skinTempC: Double?, declineReason: String? = nil) {
            self.day = day; self.skinTempC = skinTempC; self.declineReason = declineReason
        }
    }

    public static func sessionsForDay(_ sessions: [SleepSession], dayStart: Int) -> [SleepSession] {
        let dayEnd = dayStart + 86_400
        return sessions.filter { $0.end >= dayStart && $0.end < dayEnd }
    }

    public static func resolveAnchor(family: DeviceFamily, windowAnchorRaw: Double?) -> Double? {
        switch family {
        case .whoop4:

            return windowAnchorRaw
        case .whoop5:

            return nil
        }
    }

    public static func computeNight(
        candidate: NightCandidate,
        sessions: [SleepSession],
        hr: [HRSample],
        skinTemp: [SkinTempSample],
        family: DeviceFamily,
        windowAnchorRaw: Double?,
        dayStart: Int,
        wornToleranceSec: Int = 0
    ) -> NightResult {

        let matched = sessionsForDay(sessions, dayStart: dayStart)
        if matched.isEmpty {
            return NightResult(day: candidate.day, skinTempC: nil,
                               declineReason: "no sleep session ends on this day")
        }

        let anchor = resolveAnchor(family: family, windowAnchorRaw: windowAnchorRaw)
        if family == .whoop4 && anchor == nil {
            return NightResult(day: candidate.day, skinTempC: nil,
                               declineReason: "no per-device 4.0 anchor from the current window (rule 3: decline, not global fallback)")
        }

        let diag = AnalyticsEngine.skinTempFunnel(
            matched, hr: hr, skinTemp: skinTemp, family: family,
            anchorRaw: anchor, wornToleranceSec: wornToleranceSec)
        if let mean = diag.mean {
            return NightResult(day: candidate.day, skinTempC: mean)
        }

        let reason = diag.kept < diag.minSamples
            ? "only \(diag.kept)/\(diag.minSamples) worn samples"
            : "funnel returned no mean"
        return NightResult(day: candidate.day, skinTempC: nil, declineReason: reason)
    }

    public static func page(_ candidates: [NightCandidate], page: Int, pageSize: Int = 50) -> [NightCandidate] {
        let start = page * pageSize
        guard start < candidates.count else { return [] }
        let end = min(start + pageSize, candidates.count)
        return Array(candidates[start..<end])
    }
}
