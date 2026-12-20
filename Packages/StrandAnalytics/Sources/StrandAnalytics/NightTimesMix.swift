import Foundation
import WhoopProtocol

public enum NightTimesMix {

    static let minSessionS = 2 * 3600

    static let leadS = 2 * 3600
    static let tailS = 3 * 3600

    static let minSharedSleep = 0.5

    public static func apply(_ session: SleepSession, hr: [HRSample], rr: [RRInterval], gravity: [GravitySample],
                             band: [(ts: Int, state: Int)], steps: [StepSample], skinTemp: [SkinTempSample],
                             phone: [(start: Int, end: Int)]) -> SleepSession {
        guard !session.hrOnly, session.end - session.start >= minSessionS,
              band.contains(where: { $0.ts >= session.start && $0.ts <= session.end }) else { return session }
        let from = session.start - leadS
        let minutes = NightEvents.minutes(from: from, to: session.end + tailS, hr: hr, gravity: gravity, band: band,
                                          steps: steps, skinTemp: skinTemp, rr: rr, phone: phone)
        guard minutes.count >= 120 else { return session }
        let night = NightEvents.decode(minutes)
        guard night.wake > night.onset else { return session }
        return mixed(session, layDown: from + 60 * night.layDown, onset: from + 60 * night.onset,
                     woke: from + 60 * night.wake, hr: hr, rr: rr)
    }

    static func mixed(_ s: SleepSession, layDown: Int, onset: Int, woke: Int,
                      hr: [HRSample], rr: [RRInterval]) -> SleepSession {
        let asleepSegments = s.stages.filter { !SleepStageVocabulary.isWake($0.stage) }
        guard let asleep = asleepSegments.map(\.start).min(),
              let sessionWoke = asleepSegments.map(\.end).max() else { return s }
        let shared = min(woke, sessionWoke) - max(onset, asleep)
        guard Double(shared) >= minSharedSleep * Double(sessionWoke - asleep) else { return s }

        let start = min(layDown / 30 * 30, asleep)
        let wake = min(woke / 30 * 30, s.end)
        guard wake > asleep else { return s }

        var stages: [StageSegment] = []
        func add(_ a: Int, _ b: Int, _ stage: String) {
            guard b > a else { return }
            if let last = stages.last, last.stage == stage, last.end == a {
                stages[stages.count - 1].end = b
            } else {
                stages.append(StageSegment(start: a, end: b, stage: stage))
            }
        }
        add(start, s.start, "wake")
        for seg in s.stages.sorted(by: { $0.start < $1.start }) {
            let a = max(seg.start, start)
            let trailingWake = SleepStageVocabulary.isWake(seg.stage) && a >= sessionWoke
            add(a, min(seg.end, wake), trailingWake ? "light" : seg.stage)
            add(max(a, wake), seg.end, "wake")
        }
        guard start != s.start || stages != s.stages else { return s }

        let moved = start != s.start
        let resting = moved ? SleepStager.sessionRestingHR(start: start, end: s.end, hr: hr) ?? s.restingHR : s.restingHR
        let hrv = moved ? SleepStager.sessionAvgHRV(start: start, end: s.end, rr: rr.sortedByTsStable()) ?? s.avgHRV
                        : s.avgHRV
        return SleepSession(start: start, end: s.end,
                            efficiency: SleepStager.efficiency(start: start, end: s.end, stages: stages),
                            stages: stages, restingHR: resting, avgHRV: hrv, hrOnly: s.hrOnly)
    }
}
