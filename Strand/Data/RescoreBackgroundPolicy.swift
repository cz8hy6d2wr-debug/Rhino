import Foundation

enum RescoreBackgroundPolicy {

    enum Decision: Equatable {

        case run

        case deferToBackgroundTask(reason: String)
    }

    static let backgroundRestPerWorkSecond: Double = 1.0

    static let maxBackgroundRestSeconds: Double = 30

    static let backgroundWorkQuantumSeconds: Double = 10

    static func restSeconds(afterWorkSeconds workSeconds: Double, isBackground: Bool) -> Double {
        guard isBackground, workSeconds.isFinite, workSeconds >= backgroundWorkQuantumSeconds else { return 0 }
        return min(workSeconds * backgroundRestPerWorkSecond, maxBackgroundRestSeconds)
    }

    static func decide(isBackground: Bool,
                       isRealUpdate: Bool = true,
                       rescoreAlreadyOwed: Bool,
                       passInProgress: Bool = false,
                       secondsSinceLastAttempt: Double? = nil) -> Decision {
        guard isBackground else { return .run }

        guard isRealUpdate else {
            return .deferToBackgroundTask(
                reason: "the backstop tick does not re-score while backgrounded; offloads run their own")
        }

        if rescoreAlreadyOwed, !passInProgress,
           let since = secondsSinceLastAttempt, since >= 0, since < interruptedRetryCooldownSeconds {
            return .deferToBackgroundTask(
                reason: "a re-score is already outstanding from an earlier trigger")
        }

        if !passInProgress, let since = secondsSinceLastAttempt, since >= 0, since < backgroundSpacingSeconds {
            return .deferToBackgroundTask(
                reason: "the last pass started \(Int(since / 60)) min ago; a backgrounded offload re-scores"
                    + " at most every \(Int(backgroundSpacingSeconds / 60)) min")
        }

        return .run
    }

    static let interruptedRetryCooldownSeconds: Double = 30 * 60

    static let backgroundSpacingSeconds: Double = 30 * 60
}
