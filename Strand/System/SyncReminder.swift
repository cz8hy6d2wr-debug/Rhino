#if os(iOS)
import Foundation
import UserNotifications

@MainActor
enum SyncReminder {

    private static var armLogged = false

    static func rearm(enabled: Bool, lastSyncedAt: TimeInterval?, log: (String) -> Void) {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        guard let fire = SyncReminderPolicy.fireDate(enabled: enabled, lastSyncedAt: lastSyncedAt, now: now),
              let lastSyncedAt else {
            center.removePendingNotificationRequests(withIdentifiers: [SyncReminderPolicy.identifier])
            return
        }

        let words = SyncReminderPolicy.content(lastSyncedAt: lastSyncedAt, now: fire)
        let content = UNMutableNotificationContent()
        content.title = words.title
        content.opens("today")
        content.body = words.body
        content.interruptionLevel = .passive
        content.threadIdentifier = SyncReminderPolicy.identifier
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
        center.add(UNNotificationRequest(identifier: SyncReminderPolicy.identifier, content: content, trigger: trigger))
        if !armLogged {
            armLogged = true
            log("Sync reminder: armed for \(fire.formatted(date: .omitted, time: .shortened)); every sync moves it 3 h on")
        }
    }

    private static let closedNoticeId = "noop.closed"
    static let closedByUserKey = "noop.closedByUser"

    static func armClosedNotice(enabled: Bool) {
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Noop Aura was closed"
        content.opens("today")
        content.body = "Open it to keep your scores up to date. Your strap keeps recording in the meantime."

        content.interruptionLevel = .timeSensitive
        UserDefaults.standard.set(true, forKey: closedByUserKey)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: closedNoticeId, content: content, trigger: trigger))
        Thread.sleep(forTimeInterval: 0.1)
    }

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    static func clearDelivered() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [SyncReminderPolicy.identifier, closedNoticeId])
    }
}
#endif
