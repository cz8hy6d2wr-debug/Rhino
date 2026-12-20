import Foundation

public enum HRCeilingReminderMode: String, CaseIterable, Sendable {
    case standard
    case everyTwoSeconds
}

public struct HRCeilingAlertEngine {

    public static let recoveryDwellSec = 15
    public static let repeatAfterSec = 60
    public static let frequentRepeatAfterSec = 2
    public static let maxWarningsPerEpisode = 3
    public static let recoveryHysteresisBPM = 3.0
    public static let maxSampleGapSec = 5

    public enum Cue: Equatable, Sendable {
        case warning
        case recovered
    }

    private var recoverySince: Int?
    private var lastWarningAt: Int?
    private var lastSampleAt: Int?
    private(set) public var warningCount = 0

    public init() {}

    public var episodeActive: Bool { warningCount > 0 }

    public mutating func update(now: Int, bpm: Int?, ceilingBPM: Double, enabled: Bool,
                                reminderMode: HRCeilingReminderMode = .standard) -> Cue? {
        guard enabled, ceilingBPM >= 40, ceilingBPM <= 220 else {
            reset()
            return nil
        }
        guard let bpm, bpm >= 30, bpm <= 220 else {
            recoverySince = nil

            lastSampleAt = now
            if episodeActive { lastWarningAt = now }
            return nil
        }

        if let lastSampleAt, now - lastSampleAt > Self.maxSampleGapSec {
            recoverySince = nil

            if episodeActive { lastWarningAt = now }
        }
        lastSampleAt = now

        let value = Double(bpm)
        if !episodeActive {
            recoverySince = nil
            guard value >= ceilingBPM else { return nil }
            warningCount = 1
            lastWarningAt = now
            return .warning
        }

        let recoveryCeiling = ceilingBPM - Self.recoveryHysteresisBPM
        if value <= recoveryCeiling {
            if recoverySince == nil { recoverySince = now }
            if let since = recoverySince, now - since >= Self.recoveryDwellSec {
                reset()
                return .recovered
            }
            return nil
        }

        recoverySince = nil
        let mayRepeat = reminderMode == .everyTwoSeconds || warningCount < Self.maxWarningsPerEpisode
        let repeatInterval = reminderMode == .everyTwoSeconds
            ? Self.frequentRepeatAfterSec
            : Self.repeatAfterSec
        guard value >= ceilingBPM,
              mayRepeat,
              let lastWarningAt,
              now - lastWarningAt >= repeatInterval else { return nil }
        warningCount += 1
        self.lastWarningAt = now
        return .warning
    }

    public mutating func reset() {
        recoverySince = nil
        lastWarningAt = nil
        lastSampleAt = nil
        warningCount = 0
    }

    public static func profileZoneCeiling(zoneSet: HRZoneSet, allowedZone: Int) -> Double? {
        guard (1...4).contains(allowedZone), zoneSet.zones.count == 5 else { return nil }
        return zoneSet.zones[allowedZone].lower
    }
}
