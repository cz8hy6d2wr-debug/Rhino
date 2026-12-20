import Foundation
import UserNotifications

struct NoopPlan: Codable, Identifiable, Equatable, Sendable {
    enum Repeat: String, Codable, CaseIterable, Sendable {
        case once, daily, weekdays, weekly
    }

    var id = UUID()
    var title: String

    var item: String?

    var symbol: String?

    var day: String

    var minute: Int?

    var length: Int?
    var repeats = Repeat.once

    var alerts: [Int] = [0]

    var doneDays: [String] = []

    var skippedDays: [String] = []

    var logged: [String: String] = [:]

    static let atEnd = -1

    func occurs(on key: String) -> Bool {
        guard key >= day, !skippedDays.contains(key) else { return false }
        switch repeats {
        case .once: return key == day
        case .daily: return true
        case .weekdays:
            guard let date = NoopPlan.date(key) else { return false }
            return !Calendar.current.isDateInWeekend(date)
        case .weekly:
            guard let date = NoopPlan.date(key), let first = NoopPlan.date(day) else { return false }
            return Calendar.current.component(.weekday, from: date) == Calendar.current.component(.weekday, from: first)
        }
    }

    func isDone(on key: String) -> Bool { doneDays.contains(key) }

    func start(on key: String) -> Int? {
        guard let minute, let date = NoopPlan.date(key) else { return nil }
        return Int(date.timeIntervalSince1970) + minute * 60
    }

    func end(on key: String) -> Int? {
        guard let from = start(on: key) else { return nil }
        return from + (length ?? 0) * 60
    }

    static func date(_ key: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: key)
    }

    static func key(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

@MainActor
final class NoopPlanStore: ObservableObject {
    static let shared = NoopPlanStore()
    private static let key = "noop.plans"

    @Published private(set) var plans: [NoopPlan] = []

    private init() {
        plans = Self.load()

        NoopPlanAlerts.reschedule(plans)
    }

    private static func load() -> [NoopPlan] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([NoopPlan].self, from: data) else { return [] }
        return list
    }

    func refresh() { plans = Self.load() }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(plans), forKey: Self.key)
        NoopPlanAlerts.reschedule(plans)
    }

    func plans(on key: String) -> [NoopPlan] {
        plans.filter { $0.occurs(on: key) }
            .sorted { ($0.minute ?? 2000, $0.title) < ($1.minute ?? 2000, $1.title) }
    }

    func upsert(_ plan: NoopPlan) {
        if let at = plans.firstIndex(where: { $0.id == plan.id }) { plans[at] = plan } else { plans.append(plan) }
        save()
    }

    func remove(_ id: UUID) {
        plans.removeAll { $0.id == id }
        save()
    }

    func skip(_ id: UUID, on key: String) {
        guard let at = plans.firstIndex(where: { $0.id == id }) else { return }
        if plans[at].repeats == .once { plans.remove(at: at) } else { plans[at].skippedDays.append(key) }
        save()
    }

    func setDone(_ id: UUID, on key: String, _ done: Bool, logged entry: String? = nil) {
        guard let at = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[at].doneDays.removeAll { $0 == key }
        if done { plans[at].doneDays.append(key) }
        plans[at].logged[key] = done ? entry ?? plans[at].logged[key] : nil
        save()
    }

    func recordLogged(_ id: UUID, on key: String, entry: String) {
        guard let at = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[at].logged[key] = entry
        UserDefaults.standard.set(try? JSONEncoder().encode(plans), forKey: Self.key)
    }

    func snooze(_ id: UUID, on key: String, minutes: Int) {
        guard let plan = plans.first(where: { $0.id == id }), let start = plan.start(on: key) else { return }
        NoopPlanAlerts.remind(plan, on: key, at: Date(timeIntervalSince1970: TimeInterval(max(start, Int(Date().timeIntervalSince1970)) + minutes * 60)))
    }

    nonisolated static func markDoneFromAlert(_ id: UUID, on key: String) {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              var list = try? JSONDecoder().decode([NoopPlan].self, from: data),
              let at = list.firstIndex(where: { $0.id == id }), !list[at].doneDays.contains(key) else { return }
        list[at].doneDays.append(key)
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: Self.key)
        Task { @MainActor in shared.refresh() }
    }
}

enum NoopPlanAlerts {
    static let category = "noop.plan"
    static let doneAction = "noop.plan.done"
    static let laterAction = "noop.plan.later"
    private static let prefix = "plan-"

    private static let budget = 40

    static var actionCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: category,
                               actions: [
                                   UNNotificationAction(identifier: doneAction, title: String(localized: "Done"), options: []),
                                   UNNotificationAction(identifier: laterAction, title: String(localized: "In 10 min"), options: []),
                               ],
                               intentIdentifiers: [], options: [])
    }

    static func reschedule(_ plans: [NoopPlan], now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            var requests: [UNNotificationRequest] = []
            for offset in 0..<7 {
                guard let date = Calendar.current.date(byAdding: .day, value: offset, to: now) else { continue }
                let key = NoopPlan.key(date)
                for plan in plans where plan.occurs(on: key) && !plan.isDone(on: key) {
                    guard let start = plan.start(on: key) else { continue }
                    for alert in plan.alerts {
                        let fire = alert == NoopPlan.atEnd ? (plan.end(on: key) ?? start) : start - alert * 60
                        guard fire > Int(now.timeIntervalSince1970) else { continue }
                        requests.append(request(plan, key: key, alert: alert, at: Date(timeIntervalSince1970: TimeInterval(fire))))
                    }
                }
            }
            for request in requests.sorted(by: { fireDate($0) < fireDate($1) }).prefix(budget) { center.add(request) }
        }
    }

    static func remind(_ plan: NoopPlan, on key: String, at date: Date) {
        UNUserNotificationCenter.current().add(request(plan, key: key, alert: 0, at: date, id: "\(prefix)\(plan.id)-\(key)-later"))
    }

    private static func fireDate(_ request: UNNotificationRequest) -> Date {
        (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
    }

    private static func request(_ plan: NoopPlan, key: String, alert: Int, at date: Date, id: String? = nil) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = plan.title
        let clock = { (ts: Int) in Date(timeIntervalSince1970: TimeInterval(ts)).formatted(date: .omitted, time: .shortened) }
        let start = plan.start(on: key) ?? Int(date.timeIntervalSince1970)
        if alert == NoopPlan.atEnd {
            content.body = String(localized: "Time's up. Tick it off when it's done.")
        } else if alert == 0 {
            content.body = plan.length.map { String(localized: "Now, until \(clock(start + $0 * 60))") } ?? String(localized: "Now")
        } else {
            content.body = String(localized: "In \(alert) min, at \(clock(start))")
        }
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = ["plan": plan.id.uuidString, "day": key]
        content.opens("journal")
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return UNNotificationRequest(identifier: id ?? "\(prefix)\(plan.id)-\(key)-\(alert)", content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    @discardableResult
    static func handle(_ response: UNNotificationResponse) -> Bool {
        let info = response.notification.request.content.userInfo
        guard response.notification.request.content.categoryIdentifier == category,
              let raw = info["plan"] as? String, let id = UUID(uuidString: raw), let key = info["day"] as? String else { return false }
        switch response.actionIdentifier {
        case doneAction:
            NoopPlanStore.markDoneFromAlert(id, on: key)
        case laterAction:
            Task { @MainActor in NoopPlanStore.shared.snooze(id, on: key, minutes: 10) }
        default:
            return false
        }
        return true
    }

    static func askIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }
}
