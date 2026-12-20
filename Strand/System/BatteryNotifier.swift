import Foundation
import UserNotifications
import StrandAnalytics

enum BatteryNotifier {
    private static let lowAlertedKey = "behavior.batteryLowAlerted"
    private static let fullAlertedKey = "behavior.batteryFullAlerted"
    private static let runtimeAlertedKey = "behavior.batteryRuntimeAlerted"

    private static let criticalAlertedKey = "behavior.batteryCriticalAlerted"
    private static let bedtimeAlertedKey = "behavior.batteryBedtimeAlerted"

    private static let staleAlertedTsKey = "behavior.batteryStaleAlertedTs"

    enum StaleBatteryAlertPolicy {

        static let staleAfterSeconds = 2 * 60 * 60

        struct Decision: Equatable {
            let fire: Bool
            let ageSeconds: Int
        }

        static func ageLabel(_ seconds: Int) -> String {
            let hours = seconds / 3600
            return hours >= 48 ? "\(hours / 24)d" : "\(hours)h"
        }

        private static let no = Decision(fire: false, ageSeconds: 0)

        static func evaluate(lastSocPct: Int?,
                             lastTsSec: Int?,
                             lastCharging: Bool?,
                             nowSec: Int,
                             connected: Bool,
                             alertedForTs: Int?,
                             lowThreshold: Int = BatteryAlertPolicy.lowThreshold,
                             staleAfterSeconds: Int = staleAfterSeconds) -> Decision {
            if connected { return no }
            guard let lastSocPct, let lastTsSec else { return no }

            if lastCharging == true { return no }
            if lastSocPct > lowThreshold { return no }
            let age = nowSec - lastTsSec

            if age < staleAfterSeconds { return no }
            if alertedForTs == lastTsSec { return no }
            return Decision(fire: true, ageSeconds: age)
        }
    }

    enum BatteryAlertPolicy {
        static let lowThreshold = 15
        static let lowRearmAbove = 25
        static let fullThreshold = 100

        static func evaluate(pct: Int,
                             charging: Bool?,
                             lowAlerted: Bool,
                             fullAlerted: Bool)
            -> (fireLow: Bool, fireFull: Bool, clearFull: Bool, newLowAlerted: Bool, newFullAlerted: Bool) {
            var low = lowAlerted
            var full = fullAlerted

            let clearFull = fullAlerted && pct < fullThreshold

            if pct >= lowRearmAbove { low = false }
            if pct < fullThreshold { full = false }

            let fireLow = !low && pct <= lowThreshold && charging != true
            let fireFull = !full && pct >= fullThreshold
            if fireLow { low = true }
            if fireFull { full = true }
            return (fireLow, fireFull, clearFull, low, full)
        }
    }

    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func onBatteryUpdate(pct: Int, charging: Bool?, enabled: Bool) {
        guard enabled else { return }
        let d = UserDefaults.standard
        let result = BatteryAlertPolicy.evaluate(
            pct: pct,
            charging: charging,
            lowAlerted: d.bool(forKey: lowAlertedKey),
            fullAlerted: d.bool(forKey: fullAlertedKey))

        setFlag(result.newLowAlerted, lowAlertedKey, in: d)
        setFlag(result.newFullAlerted, fullAlertedKey, in: d)
        if result.fireLow {
            AlertInbox.post(.batteryLow,
                            title: String(localized: "Low battery"),
                            message: String(localized: "Recharge your WHOOP before tonight."))
            post(identifier: "battery-low",
                 title: String(localized: "Low battery"),
                 body: String(localized: "Recharge your WHOOP before tonight."))
        }
        if result.fireFull {
            AlertInbox.post(.batteryFull,
                            title: String(localized: "Strap fully charged"),
                            message: String(localized: "Your WHOOP is at 100%."))
            post(identifier: "battery-full",
                 title: String(localized: "Strap fully charged"),
                 body: String(localized: "Your WHOOP is at 100%."))
        }

        if result.clearFull {
            let center = UNUserNotificationCenter.current()
            center.removeDeliveredNotifications(withIdentifiers: ["battery-full"])
            center.removePendingNotificationRequests(withIdentifiers: ["battery-full"])
        }
    }

    static func onRuntimeEstimate(remainingHours: Double?, charging: Bool?, enabled: Bool) {
        guard enabled, let remainingHours else { return }
        let d = UserDefaults.standard
        let result = BatteryEstimator.runtimeAlert(remainingHours: remainingHours,
                                                   charging: charging,
                                                   alerted: d.bool(forKey: runtimeAlertedKey))
        setFlag(result.newAlerted, runtimeAlertedKey, in: d)
        if result.fire {
            let message = String(localized: "\(BatteryEstimator.label(hours: remainingHours)) left on your WHOOP — recharge tonight.")
            AlertInbox.post(.batteryRuntime,
                            title: String(localized: "Strap battery low"),
                            message: message)
            post(identifier: "battery-runtime",
                 title: String(localized: "Strap battery low"),
                 body: message)
        }
    }

    static func onStrapNotSeen(lastSocPct: Int?,
                               lastTsSec: Int?,
                               lastCharging: Bool?,
                               nowSec: Int,
                               connected: Bool,
                               enabled: Bool) {
        guard enabled else { return }
        let d = UserDefaults.standard
        let decision = StaleBatteryAlertPolicy.evaluate(
            lastSocPct: lastSocPct,
            lastTsSec: lastTsSec,
            lastCharging: lastCharging,
            nowSec: nowSec,
            connected: connected,
            alertedForTs: d.object(forKey: staleAlertedTsKey) as? Int)
        guard decision.fire, let lastSocPct, let lastTsSec else { return }
        let age = StaleBatteryAlertPolicy.ageLabel(decision.ageSeconds)
        post(identifier: "battery-stale",
             title: String(localized: "WHOOP last seen low"),
             body: String(localized: "\(lastSocPct)% when NOOP last heard from it, \(age) ago. Charge it before tonight."),
             interruptionLevel: .timeSensitive)

        d.set(lastTsSec, forKey: staleAlertedTsKey)
    }

    static func onCriticalBattery(pct: Int, charging: Bool?, enabled: Bool) {
        guard enabled else { return }
        let d = UserDefaults.standard
        let result = BatteryEstimator.criticalAlert(pct: pct,
                                                    charging: charging,
                                                    alerted: d.bool(forKey: criticalAlertedKey))
        setFlag(result.newAlerted, criticalAlertedKey, in: d)
        if result.fire {
            let title = String(localized: "Charge your WHOOP now")
            let message = String(localized: "\(pct)% left. The strap stops recording near 10% — it won't capture tonight unless you charge it.")
            AlertInbox.post(.batteryCritical, title: title, message: message)
            post(identifier: "battery-critical",
                 title: title,
                 body: message,
                 interruptionLevel: .timeSensitive)
        }
    }

    static func onBedtimeRunway(nowSecOfDay: Int,
                                habitualMidsleepSec: Int?,
                                typicalSleepHours: Double?,
                                usableRemainingHours: Double?,
                                charging: Bool?,
                                enabled: Bool) {
        guard enabled else { return }
        let d = UserDefaults.standard
        let result = BatteryEstimator.bedtimeAlert(nowSecOfDay: nowSecOfDay,
                                                   habitualMidsleepSec: habitualMidsleepSec,
                                                   typicalSleepHours: typicalSleepHours,
                                                   usableRemainingHours: usableRemainingHours,
                                                   charging: charging,
                                                   alerted: d.bool(forKey: bedtimeAlertedKey))
        setFlag(result.newAlerted, bedtimeAlertedKey, in: d)
        if result.fire, let runway = result.runway {
            let title = String(localized: "Won't last the night")
            let message = String(localized: "\(BatteryEstimator.label(hours: runway.usableHours)) of recording left, but tonight needs about \(BatteryEstimator.label(hours: runway.requiredHours)). Charge before bed.")
            AlertInbox.post(.batteryBedtime, title: title, message: message)
            post(identifier: "battery-bedtime",
                 title: title,
                 body: message,
                 interruptionLevel: .timeSensitive)
        }
    }

    private static func setFlag(_ value: Bool, _ key: String, in d: UserDefaults) {
        if d.bool(forKey: key) != value { d.set(value, forKey: key) }
    }

    private static func post(identifier: String, title: String, body: String,
                             interruptionLevel: UNNotificationInterruptionLevel = .active) {
        let center = UNUserNotificationCenter.current()

        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.opens("strap", from: "you")
            content.body = body
            content.sound = .default

            content.interruptionLevel = interruptionLevel
            center.add(UNNotificationRequest(identifier: identifier,
                                             content: content, trigger: nil))
        }
    }
}
