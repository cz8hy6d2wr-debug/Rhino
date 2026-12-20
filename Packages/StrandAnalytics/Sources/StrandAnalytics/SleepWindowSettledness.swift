import Foundation

public enum SleepWindowSettledness {

    public enum Verdict: String, Equatable, Sendable {

        case settled

        case awaitingSync

        case wakeLooksEarly
    }

    public static let truncationToleranceSeconds = 120

    public static let staleTruncationSeconds = 45 * 60

    public static let dataOverrunSeconds = 60 * 60

    public static let habitDeviationSeconds = 90 * 60

    public static func verdict(sessionEndTs: Int,
                               lastHrSampleTs: Int?,
                               nowTs: Int,
                               habitualWakeSec: Int?,
                               offsetSec: Int) -> Verdict {
        if let lastHrSampleTs {
            let dataEndsAtWake = abs(lastHrSampleTs - sessionEndTs) <= truncationToleranceSeconds
            let longEnoughAgo = nowTs - sessionEndTs >= staleTruncationSeconds
            if dataEndsAtWake && longEnoughAgo { return .awaitingSync }
            if lastHrSampleTs - sessionEndTs >= dataOverrunSeconds { return .wakeLooksEarly }
        }
        if let habitualWakeSec, wakeIsEarlierThanHabit(sessionEndTs: sessionEndTs,
                                                      habitualWakeSec: habitualWakeSec,
                                                      offsetSec: offsetSec) {
            return .wakeLooksEarly
        }
        return .settled
    }

    static func wakeIsEarlierThanHabit(sessionEndTs: Int, habitualWakeSec: Int, offsetSec: Int) -> Bool {
        let day = 86_400
        let wake = ((sessionEndTs + offsetSec) % day + day) % day

        var delta = wake - habitualWakeSec
        if delta > day / 2 { delta -= day }
        if delta < -day / 2 { delta += day }
        return delta <= -habitDeviationSeconds
    }
}
