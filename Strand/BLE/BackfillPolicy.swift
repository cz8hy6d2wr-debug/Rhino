import Foundation

enum BackfillTrigger {
    case periodic
    case connect
    case foreground
    case manual
    case strap
    case autoContinue

}

enum BackfillPolicy {
    static let periodicFloorSeconds: TimeInterval = 900
    static let eventFloorSeconds: TimeInterval = 90
    static let emptyBackoffThreshold = 3
    static let maxEmptyBackoff: Double = 4

    static func shouldRun(trigger: BackfillTrigger, now: TimeInterval,
                          lastBackfillAt: TimeInterval?, emptyStreak: Int = 0,
                          clockUntrusted: Bool = false,
                          automaticFloorSeconds: TimeInterval = 0) -> Bool {
        guard let last = lastBackfillAt else { return true }
        let elapsed = now - last
        let backoff: Double = emptyStreak >= emptyBackoffThreshold
            ? min(pow(2.0, Double(emptyStreak - emptyBackoffThreshold + 1)), maxEmptyBackoff)
            : 1.0
        switch trigger {

        case .manual, .autoContinue: return true
        case .connect, .foreground:  return elapsed >= eventFloorSeconds

        case .strap:
            return !clockUntrusted && elapsed >= max(eventFloorSeconds * backoff, automaticFloorSeconds)
        case .periodic:
            return !clockUntrusted && elapsed >= max(periodicFloorSeconds * backoff, automaticFloorSeconds)
        }
    }
}
