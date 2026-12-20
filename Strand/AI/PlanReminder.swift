import Foundation
import UserNotifications

@MainActor
enum PlanReminder {

    private enum K {
        static let enabled = "planReminder.enabled"
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: K.enabled) }

    enum EnableOutcome { case scheduled, denied, off }

    static func setEnabled(_ on: Bool, completion: (@MainActor (EnableOutcome) -> Void)? = nil) {
        guard on else {
            UserDefaults.standard.set(false, forKey: K.enabled)
            cancelAll()
            completion?(.off)
            return
        }

        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    UserDefaults.standard.set(true, forKey: K.enabled)
                    completion?(.scheduled)
                case .notDetermined:
                    UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert, .sound]) { granted, _ in
                            Task { @MainActor in
                                if granted {
                                    UserDefaults.standard.set(true, forKey: K.enabled)
                                    completion?(.scheduled)
                                } else {
                                    UserDefaults.standard.set(false, forKey: K.enabled)
                                    completion?(.denied)
                                }
                            }
                        }
                default:
                    UserDefaults.standard.set(false, forKey: K.enabled)
                    completion?(.denied)
                }
            }
        }
    }

    private static func identifier(for id: UUID) -> String { "plan-reminder-\(id.uuidString)" }

    static func schedule(for proposal: PlanProposal) {
        let id = identifier(for: proposal.id)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        guard isEnabled, proposal.status.isCommitment,
              let time = proposal.time, time > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Time for your planned session")
        content.opens("fitness")
        content.body = proposal.summary()
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel(for id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: id)])
    }

    private static func cancelAll() {
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix("plan-reminder-") }
            guard !ids.isEmpty else { return }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    }
}
