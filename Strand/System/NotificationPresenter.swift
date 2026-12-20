import Foundation
import UserNotifications

final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {

    static let shared = NotificationPresenter()

    private override init() { super.init() }

    var onCoachBriefTapped: (() -> Void)?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {

        if notification.request.content.categoryIdentifier == "noop.lift.rest" {
            completionHandler([.sound])
            return
        }

        if notification.request.identifier == SyncReminderPolicy.identifier {
            completionHandler([.list])
            return
        }
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {

        if WaterReminders.handle(response, completion: completionHandler) { return }

        if NoopPlanAlerts.handle(response) {
            completionHandler()
            return
        }
        if response.notification.request.content.categoryIdentifier == CoachBriefScheduler.notificationCategoryId {
            onCoachBriefTapped?()
        }
        let info = response.notification.request.content.userInfo
        if let start = info["activityStart"] as? Int {

            deliver(UNMutableNotificationContent.link(route: "activity", item: String(start)))
        } else if let link = (info[UNMutableNotificationContent.linkKey] as? String).flatMap(URL.init(string:)) {
            deliver(link)
        }
        completionHandler()
    }

    static let linkArrived = Notification.Name("noop.openLinkArrived")

    private let lock = NSLock()
    private var pendingLink: URL?

    func deliver(_ url: URL) {
        lock.withLock { pendingLink = url }
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.linkArrived, object: nil) }
    }

    func takePendingLink() -> URL? {
        lock.withLock {
            defer { pendingLink = nil }
            return pendingLink
        }
    }
}

extension UNMutableNotificationContent {
    static let linkKey = "link"

    static func link(route: String, parent: String? = nil, item: String? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "noop"
        components.host = "open"
        components.path = "/" + route
        var items: [URLQueryItem] = []
        if let parent { items.append(URLQueryItem(name: "from", value: parent)) }
        if let item { items.append(URLQueryItem(name: "item", value: item)) }
        if !items.isEmpty { components.queryItems = items }
        return components.url ?? URL(string: "noop://open/today")!
    }

    func opens(_ route: String, from parent: String? = nil) {
        userInfo[Self.linkKey] = Self.link(route: route, parent: parent).absoluteString
    }
}
