import Foundation
import UserNotifications

enum WearNotifier {
    static let identifier = "noop.strap.offWrist"
    static let delaySeconds: TimeInterval = 10 * 60

    static func wristChanged(worn: Bool, charging: Bool?, enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        guard !worn, enabled, charging != true else {
            withdraw()
            return
        }
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = "Your strap is off your wrist"
            content.opens("strap", from: "you")
            content.body = "Put it back on to keep your heart rate, sleep and Charge recording."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delaySeconds, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    static func withdraw() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}
