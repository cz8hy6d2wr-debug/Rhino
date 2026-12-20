import Foundation
import StrandAnalytics
import UserNotifications

enum StrainTargetNotifier {
    private static let lastDayKey = "behavior.strainTargetLastDay"

    enum StrainTargetPolicy {

        static func shouldNotify(enabled: Bool,
                                 dayStrain: Double?,
                                 target: Double?,
                                 lastNotifiedDay: String?,
                                 today: String) -> Bool {
            guard enabled, let dayStrain, let target else { return false }
            return dayStrain >= target && lastNotifiedDay != today
        }

        static func copy(target: Int) -> (title: String, body: String) {
            (String(localized: "Optimal strain reached"),
             String(localized: "You've hit today's optimal strain target of \(target). Nice work — your recovery earned it."))
        }
    }

    static func auraTarget(recovery: Double?) -> ClosedRange<Double>? {
        guard let r = recovery else { return nil }
        if let band = WhoopStrain.targetStrain21(recovery: r)?.band {
            let lower = StrainScorer.effortValue(fromWhoopStrain: band.lowerBound)
            let upper = StrainScorer.effortValue(fromWhoopStrain: band.upperBound)
            return lower...upper
        }
        let mid = 25 + 45 * min(1, max(0, r / 100))
        return (mid - 9)...(mid + 9)
    }

    static func onAuraDayUpdate(day: String, effort: Double?, recovery: Double?, enabled: Bool, scale: EffortScale) {
        let d = UserDefaults.standard
        let low = auraTarget(recovery: recovery)?.lowerBound
        guard StrainTargetPolicy.shouldNotify(enabled: enabled, dayStrain: effort, target: low,
                                              lastNotifiedDay: d.string(forKey: lastDayKey), today: day),
              let low else { return }
        let shown = UnitFormatter.effortDisplay(low, scale: scale)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Effort target reached")
            content.opens("strain", from: "today")
            content.body = String(localized: "Today's Effort has reached \(shown), the low end of what your recovery allows.")
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "strain-target", content: content, trigger: nil))
            UserDefaults.standard.set(day, forKey: lastDayKey)
        }
    }

    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func onDayUpdate(day: String, dayStrain21: Double?, target21: Int?, enabled: Bool) {
        let d = UserDefaults.standard
        guard StrainTargetPolicy.shouldNotify(enabled: enabled,
                                              dayStrain: dayStrain21,
                                              target: target21.map(Double.init),
                                              lastNotifiedDay: d.string(forKey: lastDayKey),
                                              today: day) else { return }

        let copy = StrainTargetPolicy.copy(target: target21!)
        let center = UNUserNotificationCenter.current()

        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = copy.title
            content.opens("strain", from: "today")
            content.body = copy.body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "strain-target", content: content, trigger: nil))
            UserDefaults.standard.set(day, forKey: lastDayKey)
        }
    }
}
