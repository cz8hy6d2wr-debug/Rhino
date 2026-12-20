import Foundation
import Combine
import StrandAnalytics

enum HRCeilingThresholdMode: String, CaseIterable {
    case zone, bpm
}

enum HRCeilingScope: String, CaseIterable {
    case always, workout
}

@MainActor
final class BehaviorStore: ObservableObject {

    @Published var doubleTapAction: MacActionKind { didSet { d.set(doubleTapAction.rawValue, forKey: K.dtAction) } }
    @Published var doubleTapShortcut: String { didSet { d.set(doubleTapShortcut, forKey: K.dtShortcut) } }

    @Published var doubleTapLogItem: String { didSet { d.set(doubleTapLogItem, forKey: K.dtLogItem) } }

    @Published var doubleTapSnooze: Bool { didSet { d.set(doubleTapSnooze, forKey: K.dtSnooze) } }

    @Published var autoLockOnWristOff: Bool { didSet { d.set(autoLockOnWristOff, forKey: K.autoLock) } }

    @Published var wristOffShortcut: String { didSet { d.set(wristOffShortcut, forKey: K.wristOffShortcut) } }

    @Published var wristOnShortcut: String { didSet { d.set(wristOnShortcut, forKey: K.wristOnShortcut) } }

    @Published var zoneCoaching: Bool { didSet { d.set(zoneCoaching, forKey: K.zoneCoaching) } }

    @Published var hrCeilingThresholdMode: HRCeilingThresholdMode {
        didSet { d.set(hrCeilingThresholdMode.rawValue, forKey: K.hrCeilingThresholdMode) }
    }

    @Published var hrCeilingAllowedZone: Int {
        didSet { d.set(min(max(hrCeilingAllowedZone, 1), 4), forKey: K.hrCeilingAllowedZone) }
    }

    @Published var hrCeilingBPM: Int {
        didSet { d.set(min(max(hrCeilingBPM, 40), 220), forKey: K.hrCeilingBPM) }
    }

    @Published var hrCeilingScope: HRCeilingScope {
        didSet { d.set(hrCeilingScope.rawValue, forKey: K.hrCeilingScope) }
    }

    @Published var hrCeilingReminderMode: HRCeilingReminderMode {
        didSet { d.set(hrCeilingReminderMode.rawValue, forKey: K.hrCeilingReminderMode) }
    }

    @Published var stressCheckIn: Bool { didSet { d.set(stressCheckIn, forKey: K.stressCheckIn) } }
    @Published var stressAutoNudge: Bool { didSet { d.set(stressAutoNudge, forKey: K.stressAutoNudge) } }
    @Published var stressQuietHours: Bool { didSet { d.set(stressQuietHours, forKey: K.stressQuietHours) } }
    @Published var stressUseResonancePace: Bool { didSet { d.set(stressUseResonancePace, forKey: K.stressUseResonance) } }

    @Published var smartAlarmEnabled: Bool { didSet { d.set(smartAlarmEnabled, forKey: K.alarmOn) } }

    @Published var smartAlarmMinutes: Int { didSet { d.set(smartAlarmMinutes, forKey: K.alarmTime) } }

    @Published var smartAlarmWeekdays: Set<Int> { didSet { d.set(Array(smartAlarmWeekdays).sorted(), forKey: K.alarmWeekdays) } }

    @Published var wakeWindowEnabled: Bool { didSet { d.set(wakeWindowEnabled, forKey: K.wakeWindowOn) } }

    @Published var wakeWindowMinutes: Int { didSet { d.set(wakeWindowMinutes, forKey: K.wakeWindowMinutes) } }

    @Published var illnessWatch: Bool { didSet { d.set(illnessWatch, forKey: K.illness) } }

    @Published var batteryAlerts: Bool { didSet { d.set(batteryAlerts, forKey: K.batteryAlerts) } }

    @Published var batteryPredictiveAlerts: Bool { didSet { d.set(batteryPredictiveAlerts, forKey: K.batteryPredictiveAlerts) } }

    @Published var wearAlerts: Bool { didSet { d.set(wearAlerts, forKey: K.wearAlerts) } }

    @Published var strainTargetNudge: Bool { didSet { d.set(strainTargetNudge, forKey: K.strainTargetNudge) } }

    @Published var syncReminder: Bool { didSet { d.set(syncReminder, forKey: K.syncReminder) } }

    private let d: UserDefaults
    private enum K {
        static let dtAction = "behavior.doubleTapAction"
        static let dtShortcut = "behavior.doubleTapShortcut"
        static let dtLogItem = "behavior.doubleTapLogItem"
        static let dtSnooze = "behavior.doubleTapSnooze"
        static let autoLock = "behavior.autoLockOnWristOff"
        static let wristOffShortcut = "behavior.wristOffShortcut"
        static let wristOnShortcut = "behavior.wristOnShortcut"
        static let zoneCoaching = "behavior.zoneCoaching"
        static let hrCeilingThresholdMode = "behavior.hrCeilingThresholdMode"
        static let hrCeilingAllowedZone = "behavior.hrCeilingAllowedZone"
        static let hrCeilingBPM = "behavior.hrCeilingBPM"
        static let hrCeilingScope = "behavior.hrCeilingScope"
        static let hrCeilingReminderMode = "behavior.hrCeilingReminderMode"

        static let stressCheckIn = "biofeedback.stressCheckIn"
        static let stressAutoNudge = "biofeedback.stressAutoNudge"
        static let stressQuietHours = "biofeedback.stressQuietHours"
        static let stressUseResonance = "biofeedback.stressUseResonancePace"
        static let alarmOn = "behavior.smartAlarmEnabled"
        static let alarmTime = "behavior.smartAlarmMinutes"
        static let alarmWeekdays = "behavior.smartAlarmWeekdays"

        static let wakeWindowOn = "behavior.wakeWindowEnabled"
        static let wakeWindowMinutes = "behavior.wakeWindowMinutes"
        static let illness = "behavior.illnessWatch"
        static let batteryAlerts = "behavior.batteryAlerts"
        static let wearAlerts = "behavior.wearAlerts"
        static let batteryPredictiveAlerts = "behavior.batteryPredictiveAlerts"
        static let strainTargetNudge = "behavior.strainTargetNudge"
        static let syncReminder = "behavior.syncReminder"
    }

    init(defaults: UserDefaults = .standard) {
        d = defaults
        doubleTapAction = MacActionKind(rawValue: d.string(forKey: K.dtAction) ?? "") ?? .none
        doubleTapShortcut = d.string(forKey: K.dtShortcut) ?? ""
        doubleTapLogItem = d.string(forKey: K.dtLogItem) ?? "coffee"
        doubleTapSnooze = d.object(forKey: K.dtSnooze) as? Bool ?? false
        autoLockOnWristOff = d.object(forKey: K.autoLock) as? Bool ?? false
        wristOffShortcut = d.string(forKey: K.wristOffShortcut) ?? ""
        wristOnShortcut = d.string(forKey: K.wristOnShortcut) ?? ""
        zoneCoaching = d.object(forKey: K.zoneCoaching) as? Bool ?? false
        hrCeilingThresholdMode = HRCeilingThresholdMode(
            rawValue: d.string(forKey: K.hrCeilingThresholdMode) ?? "") ?? .zone
        hrCeilingAllowedZone = min(max(d.object(forKey: K.hrCeilingAllowedZone) as? Int ?? 4, 1), 4)
        hrCeilingBPM = min(max(d.object(forKey: K.hrCeilingBPM) as? Int ?? 150, 40), 220)
        hrCeilingScope = HRCeilingScope(rawValue: d.string(forKey: K.hrCeilingScope) ?? "") ?? .always
        hrCeilingReminderMode = HRCeilingReminderMode(
            rawValue: d.string(forKey: K.hrCeilingReminderMode) ?? "") ?? .standard
        stressCheckIn = d.object(forKey: K.stressCheckIn) as? Bool ?? false
        stressAutoNudge = d.object(forKey: K.stressAutoNudge) as? Bool ?? false
        stressQuietHours = d.object(forKey: K.stressQuietHours) as? Bool ?? true
        stressUseResonancePace = d.object(forKey: K.stressUseResonance) as? Bool ?? true
        smartAlarmEnabled = d.object(forKey: K.alarmOn) as? Bool ?? false
        smartAlarmMinutes = d.object(forKey: K.alarmTime) as? Int ?? 7 * 60

        smartAlarmWeekdays = Set((d.array(forKey: K.alarmWeekdays) as? [Int] ?? []).filter { (1...7).contains($0) })
        wakeWindowEnabled = d.object(forKey: K.wakeWindowOn) as? Bool ?? false
        wakeWindowMinutes = min(max(d.object(forKey: K.wakeWindowMinutes) as? Int ?? 30,
                                    WakeWindow.minWindowMinutes), WakeWindow.maxWindowMinutes)
        illnessWatch = d.object(forKey: K.illness) as? Bool ?? false
        batteryAlerts = d.object(forKey: K.batteryAlerts) as? Bool ?? true

        wearAlerts = d.object(forKey: K.wearAlerts) as? Bool ?? true
        batteryPredictiveAlerts = d.object(forKey: K.batteryPredictiveAlerts) as? Bool ?? true
        strainTargetNudge = d.object(forKey: K.strainTargetNudge) as? Bool ?? false
        syncReminder = d.object(forKey: K.syncReminder) as? Bool ?? true
    }

    var chargeBaselineEpoch: Double { Baselines.recoveryBaselineEpoch(d) }

    var didRecalibrateCharge: Bool { chargeBaselineEpoch > 0 }

    func recalibrateChargeBaseline(now: Double = Date().timeIntervalSince1970) {
        Baselines.recalibrateRecoveryBaselines(now: now, defaults: d)
    }
}
