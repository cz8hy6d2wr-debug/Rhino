import Foundation

enum PostBackfillPacing {

    static let quietSeconds: TimeInterval = 10

    static let maxWaitSeconds: TimeInterval = 1_800

    static let pollSeconds: TimeInterval = 0.5

    static func keepWaiting(now: TimeInterval, waitStartedAt: TimeInterval, lastChunkAt: TimeInterval?) -> Bool {
        guard let lastChunkAt else { return false }
        return now - lastChunkAt < quietSeconds && now - waitStartedAt < maxWaitSeconds
    }
}
