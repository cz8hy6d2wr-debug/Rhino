import Foundation
import UserNotifications

enum IllnessNotifier {
    private static let lastDayKey = "behavior.illnessLastNotifiedDay"

    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(_ message: String) {
        let day = dayKey(Date())
        let d = UserDefaults.standard
        guard d.string(forKey: lastDayKey) != day else { return }

        d.set(day, forKey: lastDayKey)
        AlertInbox.post(.illness,
                        title: String(localized: "Early warning: take it easy"),
                        message: message)
        let center = UNUserNotificationCenter.current()

        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Early warning: take it easy")
            content.opens("recovery", from: "today")
            content.subtitle = String(localized: "On-device estimate (approximate), not a diagnosis.")
            content.body = message
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "illness-watch",
                                             content: content, trigger: nil))
        }
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
