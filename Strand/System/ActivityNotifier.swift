import Foundation
import UserNotifications
import WhoopStore

enum ActivityNotifier {

    static let enabledKey = "fitness.activityNotifications"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private static let loggedKey = "fitness.activityNotified.logged"

    private static let sameBoutS = 20 * 60

    static func logged(_ row: WorkoutRow) {
        guard enabled, claim(row.startTs, key: loggedKey) else { return }
        let minutes = max(1, (row.endTs - row.startTs) / 60)
        let named = row.sport.lowercased() != "detected"
        let title = named
            ? String(localized: "Activity detected: \(minutes) min, looks like \(row.sport)")
            : String(localized: "Activity detected: \(minutes) min")
        post(id: "activity-logged-\(row.startTs)", title: title,
             body: String(localized: "\(clock(row.startTs))–\(clock(row.endTs)). Tap to confirm it, change it, or throw out a false alarm."),
             start: row.startTs)
    }

    private static func claim(_ start: Int, key: String) -> Bool {
        let d = UserDefaults.standard
        var seen = (d.array(forKey: key) as? [Int]) ?? []
        guard !seen.contains(where: { abs($0 - start) < sameBoutS }) else { return false }
        seen.append(start)
        d.set(Array(seen.suffix(30)), forKey: key)
        return true
    }

    private static func clock(_ ts: Int) -> String {
        AppClock.hourMinuteFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    private static func post(id: String, title: String, body: String, start: Int? = nil) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let send = {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.opens("fitness")
                if let start { content.userInfo["activityStart"] = start }
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            }
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: send()
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in if granted { send() } }
            default: break
            }
        }
    }
}
