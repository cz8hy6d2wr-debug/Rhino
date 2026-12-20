import Foundation
import StrandAnalytics

enum BiofeedbackPrefs {

    private static let d = UserDefaults.standard

    private enum K {
        static let lockedPace   = "biofeedback.resonanceBpm"
        static let lockedDate   = "biofeedback.resonanceLockedAt"

        static let checkInOn    = "biofeedback.stressCheckIn"
        static let autoNudge    = "biofeedback.stressAutoNudge"
        static let quietHours   = "biofeedback.stressQuietHours"
        static let quietStart   = "biofeedback.stressQuietStartMin"
        static let quietEnd     = "biofeedback.stressQuietEndMin"

        static let stBaseline   = "biofeedback.stOnsetBaseline"
        static let stWasBelow   = "biofeedback.stOnsetWasBelow"
        static let stLastFire   = "biofeedback.stOnsetLastFire"
        static let stPendingEdge = "biofeedback.stOnsetPendingEdge"
    }

    static var lockedPace: Double? {
        let v = d.double(forKey: K.lockedPace)
        return v > 0 ? v : nil
    }

    static var lockedPaceDate: Date? {
        let t = d.double(forKey: K.lockedDate)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static func saveLockedPace(_ bpm: Double, date: Date) {
        d.set(bpm, forKey: K.lockedPace)
        d.set(date.timeIntervalSince1970, forKey: K.lockedDate)
    }

    static var checkInEnabled: Bool {
        get { d.object(forKey: K.checkInOn) as? Bool ?? false }
        set { d.set(newValue, forKey: K.checkInOn) }
    }
    static var autoNudge: Bool {
        get { d.object(forKey: K.autoNudge) as? Bool ?? false }
        set { d.set(newValue, forKey: K.autoNudge) }
    }
    static var quietHoursEnabled: Bool {
        get { d.object(forKey: K.quietHours) as? Bool ?? true }
        set { d.set(newValue, forKey: K.quietHours) }
    }

    static func checkInLockedPace(useResonance: Bool, locked: Double?) -> Double? {
        useResonance ? locked : nil
    }

    static var quietStartMinutes: Int {
        get { d.object(forKey: K.quietStart) as? Int ?? 22 * 60 }
        set { d.set(newValue, forKey: K.quietStart) }
    }
    static var quietEndMinutes: Int {
        get { d.object(forKey: K.quietEnd) as? Int ?? 7 * 60 }
        set { d.set(newValue, forKey: K.quietEnd) }
    }

    static func stressConfig() -> StressOnsetDetector.Config {
        StressOnsetDetector.Config(
            enabled: checkInEnabled,
            autoNudge: autoNudge,
            quietHoursEnabled: quietHoursEnabled,
            quietStartMinutes: quietStartMinutes,
            quietEndMinutes: quietEndMinutes,
            buzzLoops: 1)
    }

    static func loadStressState() -> StressOnsetDetector.State {
        StressOnsetDetector.State(
            baselineRMSSD: d.double(forKey: K.stBaseline),
            wasBelow: d.bool(forKey: K.stWasBelow),
            lastFireAt: d.integer(forKey: K.stLastFire),
            pendingEdgeAt: d.integer(forKey: K.stPendingEdge))
    }

    static func saveStressState(_ s: StressOnsetDetector.State) {
        d.set(s.baselineRMSSD, forKey: K.stBaseline)
        d.set(s.wasBelow, forKey: K.stWasBelow)
        d.set(s.lastFireAt, forKey: K.stLastFire)
        d.set(s.pendingEdgeAt, forKey: K.stPendingEdge)
    }
}
