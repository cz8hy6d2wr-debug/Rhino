import Foundation
import Combine
import StrandAnalytics

@MainActor
final class InactivityPrefs: ObservableObject {

    @Published var enabled: Bool        { didSet { d.set(enabled, forKey: K.enabled) } }

    @Published var thresholdMinutes: Int { didSet { d.set(thresholdMinutes, forKey: K.threshold) } }

    @Published var reNudgeMinutes: Int   { didSet { d.set(reNudgeMinutes, forKey: K.reNudge) } }

    @Published var buzzLoops: Int        { didSet { d.set(buzzLoops, forKey: K.buzzLoops) } }

    @Published var activeHoursEnabled: Bool { didSet { d.set(activeHoursEnabled, forKey: K.activeOn) } }

    @Published var activeStartMinutes: Int  { didSet { d.set(activeStartMinutes, forKey: K.activeStart) } }

    @Published var activeEndMinutes: Int    { didSet { d.set(activeEndMinutes, forKey: K.activeEnd) } }

    private let d = UserDefaults.standard
    private enum K {
        static let enabled     = "inactivity.enabled"
        static let threshold   = "inactivity.thresholdMinutes"
        static let reNudge     = "inactivity.reNudgeMinutes"
        static let buzzLoops   = "inactivity.buzzLoops"
        static let activeOn    = "inactivity.activeHoursEnabled"
        static let activeStart = "inactivity.activeStartMinutes"
        static let activeEnd   = "inactivity.activeEndMinutes"

        static let lastProcessedTs = "inactivity.lastProcessedGravityTs"
        static let lastBuzzAt      = "inactivity.lastBuzzAt"
        static let lastBoutStart   = "inactivity.lastBuzzedBoutStart"
        static let lastBoutEnd     = "inactivity.lastBuzzedBoutEnd"
    }

    init() {
        enabled            = d.object(forKey: K.enabled) as? Bool ?? false
        thresholdMinutes   = d.object(forKey: K.threshold) as? Int ?? SedentaryDetector.defaultThresholdMinutes
        reNudgeMinutes     = d.object(forKey: K.reNudge) as? Int ?? SedentaryDetector.defaultReNudgeMinutes
        buzzLoops          = d.object(forKey: K.buzzLoops) as? Int ?? SedentaryDetector.defaultBuzzLoops
        activeHoursEnabled = d.object(forKey: K.activeOn) as? Bool ?? true
        activeStartMinutes = d.object(forKey: K.activeStart) as? Int ?? SedentaryDetector.defaultActiveStartMin
        activeEndMinutes   = d.object(forKey: K.activeEnd) as? Int ?? SedentaryDetector.defaultActiveEndMin
    }

    private enum NotifK {
        static let master     = "notif.masterEnabled"
        static let worn       = "notif.onlyWhenWorn"
        static let quiet      = "notif.quietHoursEnabled"
        static let quietStart = "notif.quietStartMinutes"
        static let quietEnd   = "notif.quietEndMinutes"
    }

    static func loadConfig(_ d: UserDefaults = .standard) -> SedentaryConfig {
        SedentaryConfig(
            enabled: d.object(forKey: K.enabled) as? Bool ?? false,
            notificationsMasterOn: d.object(forKey: NotifK.master) as? Bool ?? false,
            thresholdMinutes: d.object(forKey: K.threshold) as? Int ?? SedentaryDetector.defaultThresholdMinutes,
            reNudgeMinutes: d.object(forKey: K.reNudge) as? Int ?? SedentaryDetector.defaultReNudgeMinutes,
            buzzLoops: d.object(forKey: K.buzzLoops) as? Int ?? SedentaryDetector.defaultBuzzLoops,
            activeHoursEnabled: d.object(forKey: K.activeOn) as? Bool ?? true,
            activeStartMinutes: d.object(forKey: K.activeStart) as? Int ?? SedentaryDetector.defaultActiveStartMin,
            activeEndMinutes: d.object(forKey: K.activeEnd) as? Int ?? SedentaryDetector.defaultActiveEndMin,
            quietHoursEnabled: d.object(forKey: NotifK.quiet) as? Bool ?? false,
            quietStartMinutes: d.object(forKey: NotifK.quietStart) as? Int ?? SedentaryDetector.defaultQuietStartMin,
            quietEndMinutes: d.object(forKey: NotifK.quietEnd) as? Int ?? SedentaryDetector.defaultQuietEndMin,
            onlyWhenWorn: d.object(forKey: NotifK.worn) as? Bool ?? true
        )
    }

    static func isEnabled(_ d: UserDefaults = .standard) -> Bool {
        d.object(forKey: K.enabled) as? Bool ?? false
    }

    static func loadState(_ d: UserDefaults = .standard) -> SedentaryState {
        SedentaryState(
            lastProcessedGravityTs: d.object(forKey: K.lastProcessedTs) as? Int ?? 0,
            lastBuzzAt: d.object(forKey: K.lastBuzzAt) as? Int ?? 0,
            lastBuzzedBoutStart: d.object(forKey: K.lastBoutStart) as? Int ?? 0,
            lastBuzzedBoutEnd: d.object(forKey: K.lastBoutEnd) as? Int ?? 0
        )
    }

    static func saveState(_ s: SedentaryState, to d: UserDefaults = .standard) {
        d.set(s.lastProcessedGravityTs, forKey: K.lastProcessedTs)
        d.set(s.lastBuzzAt, forKey: K.lastBuzzAt)
        d.set(s.lastBuzzedBoutStart, forKey: K.lastBoutStart)
        d.set(s.lastBuzzedBoutEnd, forKey: K.lastBoutEnd)
    }

    static func tzOffsetSec(_ epochSec: Int) -> Int {
        TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(epochSec)))
    }
}
