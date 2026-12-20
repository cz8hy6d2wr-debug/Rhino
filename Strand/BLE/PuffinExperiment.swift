import Foundation
import StrandAnalytics

enum PuffinExperiment {

    static let defaultsKey = "noopPuffinExperiments"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }

    static let deepDataKey = "noopWhoop5DeepData"

    static var deepDataEnabled: Bool { UserDefaults.standard.bool(forKey: deepDataKey) }

    static let broadcastHrKey = "noopBroadcastHr"

    static var broadcastHrEnabled: Bool { UserDefaults.standard.bool(forKey: broadcastHrKey) }

    static let ecgRawDataKey = "noopEcgRawDataGate"

    static var ecgRawDataEnabled: Bool { UserDefaults.standard.bool(forKey: ecgRawDataKey) }

    static let spo2CandidateDisplayKey = "noopSpo2CandidateDisplay"

    static var spo2CandidateDisplayEnabled: Bool { UserDefaults.standard.bool(forKey: spo2CandidateDisplayKey) }

    static let spo2CandidateHealthWriteKey = "noopSpo2CandidateHealthWrite"

    static var spo2CandidateHealthWriteEnabled: Bool {
        spo2CandidateDisplayEnabled && UserDefaults.standard.bool(forKey: spo2CandidateHealthWriteKey)
    }

    static let stressPersonalBaselineKey = "noopStressPersonalBaseline"

    static var stressPersonalBaselineEnabled: Bool { UserDefaults.standard.bool(forKey: stressPersonalBaselineKey) }

    static let banisterEffortKey = "noopBanisterEffort"

    static let effortStrengthBonusKey = "noopEffortStrengthBonus"
    static var effortStrengthBonusEnabled: Bool { UserDefaults.standard.bool(forKey: effortStrengthBonusKey) }

    static var banisterEffortEnabled: Bool { UserDefaults.standard.bool(forKey: banisterEffortKey) }

    static var effortMethod: StrainScorer.Method { banisterEffortEnabled ? .banister : .edwards }

    static let keepRealtimeForDataKey = "noopContinuousHrv"

    static var keepRealtimeForDataEnabled: Bool { UserDefaults.standard.bool(forKey: keepRealtimeForDataKey) }

    static let continuousHrvOvernightOnlyKey = "noopContinuousHrvOvernightOnly"

    static var continuousHrvOvernightOnlyEnabled: Bool {
        UserDefaults.standard.object(forKey: continuousHrvOvernightOnlyKey) as? Bool ?? true
    }

    static func migrateContinuousHrvOvernightDefault() {
        let defaults = UserDefaults.standard
        guard shouldPinLegacyOvernightDefault(
            hasOvernightChoice: defaults.object(forKey: continuousHrvOvernightOnlyKey) != nil,
            hasUsedContinuousHrv: defaults.object(forKey: keepRealtimeForDataKey) != nil) else { return }
        defaults.set(false, forKey: continuousHrvOvernightOnlyKey)
    }

    static func shouldPinLegacyOvernightDefault(hasOvernightChoice: Bool,
                                                hasUsedContinuousHrv: Bool) -> Bool {
        !hasOvernightChoice && hasUsedContinuousHrv
    }

    static let powerSavingKey = "noopPowerSaving"
    static var powerSavingEnabled: Bool { UserDefaults.standard.bool(forKey: powerSavingKey) }

    static let lowRefreshKey = "noopLowRefresh"
    static var lowRefreshEnabled: Bool { UserDefaults.standard.bool(forKey: lowRefreshKey) }

    static let powerSavingBatteryPctKey = "noopPowerSavingBatteryPct"
    static var powerSavingBatteryPct: Int {
        let v = UserDefaults.standard.integer(forKey: powerSavingBatteryPctKey)
        return v == 0 ? 20 : v
    }

    static let pauseHrvDisabledKey = "noopPowerSavingPauseHrvDisabled"
    static var pauseHrvOnPowerSaveEnabled: Bool { !UserDefaults.standard.bool(forKey: pauseHrvDisabledKey) }

    static let experimentalSleepV2Key = "noopExperimentalSleepV2"

    static var experimentalSleepV2Enabled: Bool {
        UserDefaults.standard.object(forKey: experimentalSleepV2Key) == nil
            ? true
            : UserDefaults.standard.bool(forKey: experimentalSleepV2Key)
    }

    static let ppgHrSubLagInterpKey = "noopPpgHrSubLagInterp"

    static var ppgHrSubLagInterpEnabled: Bool { UserDefaults.standard.bool(forKey: ppgHrSubLagInterpKey) }

    static let hrvReadinessKey = "noopHrvReadiness"

    static let autoDetectWorkoutsKey = "noopAutoDetectWorkouts"

    static var autoDetectWorkoutsEnabled: Bool { UserDefaults.standard.bool(forKey: autoDetectWorkoutsKey) }

    static let journalReminderKey = "noopJournalReminder"

    static var journalReminderEnabled: Bool {
        UserDefaults.standard.object(forKey: journalReminderKey) as? Bool ?? true
    }

    static let motionAwareWakeKey = "noopMotionAwareWake"

    static var motionAwareWakeEnabled: Bool { UserDefaults.standard.bool(forKey: motionAwareWakeKey) }

    static let ecgKey = "noopWhoop5Ecg"

    static var ecgEnabled: Bool { UserDefaults.standard.bool(forKey: ecgKey) }

    static let fiveMGGatedKeys: [String] = [
        defaultsKey,
        deepDataKey,
        broadcastHrKey,

        ecgKey,
        ecgRawDataKey,
        PuffinFrameRecorder.enabledKey,
    ]

    static func resetFiveMGGatedProbes() {
        for key in fiveMGGatedKeys { UserDefaults.standard.set(false, forKey: key) }
    }
}
