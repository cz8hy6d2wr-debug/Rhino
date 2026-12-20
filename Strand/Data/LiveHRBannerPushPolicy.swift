import Foundation

enum LiveHRBannerPushPolicy {

    static let minimumSpacing: TimeInterval = 2

    static let offScreenSpacing: TimeInterval = 15

    static func due<Content: Equatable>(shown: Content?, next: Content, reading: KeyPath<Content, Int?>,
                                        sinceLastPush: TimeInterval, staleAfter: TimeInterval,
                                        spacing: TimeInterval = minimumSpacing) -> Bool {
        if let shown, (shown[keyPath: reading] == nil) != (next[keyPath: reading] == nil) { return true }
        guard sinceLastPush > spacing else { return false }
        return shown != next || sinceLastPush >= staleAfter / 2
    }
}
