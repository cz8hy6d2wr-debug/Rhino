import Foundation

enum LiveHeartRateResubscribe {

    static let silenceSeconds: TimeInterval = 90

    static func confirmedBeforeBond(isNotifying: Bool, encryptedBond: Bool, isWhoop5: Bool) -> Bool {
        isWhoop5 && isNotifying && !encryptedBond
    }

    static func shouldRenewSilent(now: Date, confirmedAt: Date?, lastValueAt: Date?,
                                  alreadyTried: Bool, silence: TimeInterval = silenceSeconds) -> Bool {
        guard !alreadyTried, let confirmedAt else { return false }
        let quietSince = max(confirmedAt, lastValueAt ?? confirmedAt)
        return now.timeIntervalSince(quietSince) > silence
    }
}
