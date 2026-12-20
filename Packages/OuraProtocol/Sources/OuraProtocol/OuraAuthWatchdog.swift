import Foundation

public enum OuraAuthWatchdog {

    public static let nonceTimeout: TimeInterval = 10

    public enum Step: Equatable, Sendable {

        case wait

        case resendNonce

        case toggleNotify

        case dropLink
    }

    public static func step(secondsSinceNonceRequest: TimeInterval, attempt: Int) -> Step {
        guard secondsSinceNonceRequest >= nonceTimeout else { return .wait }
        switch attempt {
        case ..<1: return .resendNonce
        case 1:    return .toggleNotify
        default:   return .dropLink
        }
    }
}
