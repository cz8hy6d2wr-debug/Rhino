import Foundation

enum LiftBannerPushPolicy {

    static let interval: TimeInterval = 30

    static let step = 2

    static let presenceInterval: TimeInterval = 5

    static func heartRateDue(shown: Int?, latest: Int?, sinceLastPush: TimeInterval) -> Bool {
        switch (shown, latest) {
        case let (shown?, latest?):
            return abs(latest - shown) >= step && sinceLastPush >= interval
        case (nil, nil):
            return false
        default:
            return sinceLastPush >= presenceInterval
        }
    }
}
