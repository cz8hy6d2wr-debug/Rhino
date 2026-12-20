import Foundation

public struct OuraHistoryDrain: Sendable, Equatable {

    public static let maxPlausibleResumeTicks: UInt32 = 500_000_000

    public static let maxStallSummaries = 3

    public static let maxDrainSeconds: TimeInterval = 300

    public static let ringTicksPerSecond: Double = 10

    public static let anchorContinuityMaxPauseSeconds: Double = 20

    public static let anchorContinuityMinGapSeconds: Double = 10

    private var minBytesLeftSeen: UInt32 = .max
    private var stallCount = 0

    public private(set) var maxStoredRingTime: UInt32 = 0

    public private(set) var maxSeenRingTime: UInt32 = 0

    public private(set) var eventsSinceLastRequest: UInt32 = 0

    public private(set) var sawPreResumeData = false

    public init() {}

    public mutating func reset() {
        minBytesLeftSeen = .max
        stallCount = 0
        maxStoredRingTime = 0
        maxSeenRingTime = 0
        eventsSinceLastRequest = 0
        sawPreResumeData = false
    }

    public mutating func onSummary(bytesLeft: UInt32, moreData: Bool, elapsedSeconds: TimeInterval) -> Bool {
        guard moreData else { return false }
        if bytesLeft < minBytesLeftSeen {
            minBytesLeftSeen = bytesLeft
            stallCount = 0
        } else {
            stallCount += 1
            if stallCount >= Self.maxStallSummaries { return false }
        }
        if elapsedSeconds > Self.maxDrainSeconds { return false }
        return true
    }

    public mutating func noteStoredRingTime(_ rt: UInt32, resumeCursorAtFetchStart: UInt32) {
        guard rt <= Self.maxPlausibleResumeTicks else { return }
        if rt > maxStoredRingTime { maxStoredRingTime = rt }
        if Self.predatesResume(ringTime: rt, resumeCursorAtFetchStart: resumeCursorAtFetchStart) { sawPreResumeData = true }
    }

    public static func predatesResume(ringTime: UInt32, resumeCursorAtFetchStart: UInt32) -> Bool {
        resumeCursorAtFetchStart > 0 && ringTime < resumeCursorAtFetchStart
    }

    public mutating func noteSeenRingTime(_ rt: UInt32) {
        guard rt <= Self.maxPlausibleResumeTicks else { return }
        if rt > maxSeenRingTime { maxSeenRingTime = rt }
        eventsSinceLastRequest &+= 1
    }

    public mutating func continuationCursor(lastRequestCursor: UInt32) -> UInt32? {
        guard eventsSinceLastRequest > 0 else { return nil }
        let next = maxSeenRingTime &+ 1
        guard next > lastRequestCursor else { return nil }
        eventsSinceLastRequest = 0
        return next
    }

    public func resumeCursorAtDrainEnd(currentCursor: UInt32, resolvesUnderAnchor: Bool,
                                        anchorConfirmsContinuity: Bool = false) -> UInt32 {
        if sawPreResumeData, !anchorConfirmsContinuity { return 0 }
        if maxStoredRingTime > currentCursor, resolvesUnderAnchor { return maxStoredRingTime }
        return currentCursor
    }

    public static func anchorsAreContinuous(previous: (ringTicks: UInt32, unixSeconds: Int64),
                                             current: (ringTicks: UInt32, unixSeconds: Int64)) -> Bool {
        let wallDelta = Double(current.unixSeconds - previous.unixSeconds)
        guard wallDelta >= anchorContinuityMinGapSeconds, current.ringTicks >= previous.ringTicks else {
            return false
        }
        let ringSeconds = Double(current.ringTicks - previous.ringTicks) / ringTicksPerSecond
        let fellBehindBy = wallDelta - ringSeconds
        return fellBehindBy <= anchorContinuityMaxPauseSeconds
    }

    public static func sanitizeLoadedCursor(_ persisted: UInt32) -> UInt32 {
        persisted <= maxPlausibleResumeTicks ? persisted : 0
    }
}
