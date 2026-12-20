import Foundation
import StrandAnalytics

enum StressDayCurve {

    private struct Memo {
        let count: Int
        let maxTs: Int
        let day: Int
        let personalBaseline: Bool
        let asleep: ClosedRange<Int>?
        let result: DaytimeStress.Result
    }

    @MainActor private static var memos: [Bool: Memo] = [:]

    @MainActor
    static func today(repo: Repository, now: Date = Date(),
                      calendar: Calendar = .current,
                      personalBaseline: Bool = false,
                      asleep: ClosedRange<Int>? = nil,
                      dayStart: Date? = nil) async -> (result: DaytimeStress.Result, day: Int)? {

        let startOfDay = dayStart.map(calendar.startOfDay) ?? calendar.startOfDay(for: now)
        let from = Int(startOfDay.timeIntervalSince1970)
        let to = Int(now.timeIntervalSince1970)
        let day = localDayNumber(startOfDay, calendar: calendar)

        guard let fingerprint = await repo.hrFingerprint(from: from, to: to) else { return nil }

        if let memo = memos[personalBaseline], memo.day == day, memo.asleep == asleep,
           memo.count == fingerprint.count, memo.maxTs == fingerprint.maxTs {
            return (memo.result, day)
        }

        let hr = await repo.hrSamples(from: from, to: to, limit: 200_000)
        var scored: DaytimeStress.Result = .empty
        if hr.count >= DaytimeStress.minHourHRSamples {
            let rr = await repo.rrIntervals(from: from, to: to, limit: 200_000)

            let gravity = await repo.gravitySamplesUnion(from: from, to: to, limit: 200_000)
            let tz = TimeZone.current.secondsFromGMT(for: now)
            let mode = await DaytimeStressMode.selected(
                repo: repo,
                startOfToday: startOfDay,
                calendar: calendar,
                personalBaseline: personalBaseline
            )

            scored = await runUnescalated {
                DaytimeStress.analyze(hr: hr, rr: rr, gravity: gravity,
                                      tzOffsetSeconds: tz, mode: mode,
                                      includeTimeline: true, asleep: asleep.map { [$0] } ?? [])
            }
        }

        memos[personalBaseline] = Memo(count: fingerprint.count, maxTs: fingerprint.maxTs, day: day,
                                       personalBaseline: personalBaseline, asleep: asleep, result: scored)
        return (scored, day)
    }

    static func localDayNumber(_ date: Date, calendar: Calendar = .current) -> Int {
        let epoch = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        return calendar.dateComponents([.day], from: epoch,
                                       to: calendar.startOfDay(for: date)).day ?? 0
    }

    @MainActor
    static func resetForTest() { memos.removeAll() }
}
