import Foundation

public enum SleepEditGuard {

    public static let maxAutoCorrectNightSec: TimeInterval = 16 * 3600

    public static func autoCorrectedBed(previousBed: Date, candidateBed: Date, originalWake: Date?,
                                        now: Date, calendar: Calendar = .current) -> Date {
        guard calendar.isDate(candidateBed, inSameDayAs: previousBed) else { return candidateBed }
        guard let decremented = calendar.date(byAdding: .day, value: -1, to: candidateBed),
              decremented <= now else { return candidateBed }
        let futureViolation = candidateBed > now
        let wakeViolation: Bool = {
            guard let wake = originalWake, candidateBed >= wake else { return false }

            return decremented < wake && wake.timeIntervalSince(decremented) <= maxAutoCorrectNightSec
        }()
        guard futureViolation || wakeViolation else { return candidateBed }
        return decremented
    }

    public static func isDisjoint(newStart: Int, newEnd: Int,
                                  coverageStart: Int, coverageEnd: Int) -> Bool {
        newEnd <= coverageStart || newStart >= coverageEnd
    }

    public static let maxEditWindowSec: Int = 24 * 3600

    public static func clampedEditWindow(start: Int, end: Int, now: Int,
                                         slackSec: Int = 300) -> (start: Int, end: Int)? {
        let cappedEnd = min(end, now + slackSec)
        guard cappedEnd > start, cappedEnd - start <= maxEditWindowSec else { return nil }
        return (start, cappedEnd)
    }
}
