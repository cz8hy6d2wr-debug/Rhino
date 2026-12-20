import Foundation
import UserNotifications
import UIKit
import StrandAnalytics

@MainActor
enum WaterReminders {

    nonisolated static let category = "noop.water"
    nonisolated static let logAction = "noop.water.log"
    nonisolated static let laterAction = "noop.water.later"
    private static let prefix = "noop.water."
    private static let laterId = "noop.water.later"

    private static let plannedKey = "notices.water.planned"
    private static let laterKey = "notices.water.later"
    private static let laterMinutes = 30.0

    static var actionCategory: UNNotificationCategory {
        UNNotificationCategory(identifier: category,
                               actions: [
                                   UNNotificationAction(identifier: logAction, title: String(localized: "Log a glass"), options: []),
                                   UNNotificationAction(identifier: laterAction, title: String(localized: "In 30 min"), options: []),
                               ],
                               intentIdentifiers: [], options: [])
    }

    static func plan(repo: Repository, sex: String, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let ids = (0..<HydrationEngine.maxRemindersPerDay).map { "\(prefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)

        save(sentToday(now: now))
        let recent = loggedRecently(repo: repo, now: now)
        let remind = AuraNotices.isOn(.water) && recent
        let live = AuraNotices.isOn(.waterActivity) && recent
        let day = remind || live ? await repo.hydrationDay(sex: sex, now: now) : nil

        WaterLiveActivityController.shared.update(day: day, enabled: live, now: now)
        guard remind, let day else {
            dropLater(center)
            return
        }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let start = NoopCycleDay.dayStart(for: now)

        var later = UserDefaults.standard.object(forKey: laterKey) as? Date
        if let at = later, at <= now || day.status(at: now).deficitML <= Double(day.glassMl) {
            dropLater(center)
            later = nil
        }

        if day.status(at: now).deficitML <= Double(day.glassMl) {
            center.removeDeliveredNotifications(withIdentifiers: ids + [laterId])
        }
        let sent = sentToday(now: now)

        let earliest = HydrationDay.hour(now) + (UIApplication.shared.applicationState == .active ? 0.25 : 0)
        let hours = HydrationEngine.reminderHours(
            totalML: day.totalMl, needML: day.need.totalML, hour: earliest, window: day.window,
            shape: day.shape, glassML: Double(day.glassMl),
            sentHours: (sent + [later].compactMap { $0 }).map { HydrationDay.hour($0) })
        var planned = sent
        for (i, h) in hours.enumerated() {
            let at = start.addingTimeInterval(h * 3600)
            let behind = Double(day.need.totalML) * HydrationEngine.paceShare(hour: h, window: day.window, shape: day.shape) - day.totalMl
            add(id: "\(prefix)\(i)", at: at, content: content(behindMl: behind, day: day), center: center)
            planned.append(at)
        }
        save(planned)
    }

    nonisolated static func handle(_ response: UNNotificationResponse, completion: @escaping @Sendable () -> Void) -> Bool {
        let content = response.notification.request.content
        guard content.categoryIdentifier == category,
              [logAction, laterAction].contains(response.actionIdentifier) else { return false }
        let log = response.actionIdentifier == logAction
        let title = content.title, body = content.body
        Task { @MainActor in
            if log {

                _ = await DrinkLoggingHook.log(HydrationDrink.water.rawValue, ml: nil)
            } else {
                let at = Date().addingTimeInterval(laterMinutes * 60)
                add(id: laterId, at: at, content: notice(title: title, body: body), center: .current())
                UserDefaults.standard.set(at, forKey: laterKey)
            }
            completion()
        }
        return true
    }

    private static func content(behindMl: Double, day: HydrationDay) -> UNMutableNotificationContent {
        func litres(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(1))) }
        let behind = Int((behindMl / 10).rounded()) * 10
        return notice(title: String(localized: "Your water is \(behind) ml behind"),
                      body: String(localized: "\(litres(day.totalMl)) of \(litres(Double(day.need.totalML))) L so far. A glass now puts you back on pace."))
    }

    private static func notice(title: String, body: String) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.categoryIdentifier = category
        c.threadIdentifier = category
        c.interruptionLevel = .active
        c.sound = .default
        c.opens("hydration", from: "nutrition")
        return c
    }

    private static func add(id: String, at: Date, content: UNMutableNotificationContent, center: UNUserNotificationCenter) {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private static func dropLater(_ center: UNUserNotificationCenter) {
        guard let at = UserDefaults.standard.object(forKey: laterKey) as? Date else { return }
        center.removePendingNotificationRequests(withIdentifiers: [laterId])
        UserDefaults.standard.removeIfPresent(forKey: laterKey)

        if at <= Date() { save(sentToday(now: Date()) + [at]) }
    }

    private static func sentToday(now: Date) -> [Date] {
        let stored = UserDefaults.standard.array(forKey: plannedKey) as? [Date] ?? []
        return stored.filter { $0 <= now && Calendar.current.isDate($0, inSameDayAs: now) }
    }

    private static func save(_ dates: [Date]) {
        UserDefaults.standard.setIfChanged(dates, forKey: plannedKey)
    }

    private static func loggedRecently(repo: Repository, now: Date) -> Bool {
        (0..<3).contains { k in
            guard let d = Calendar.current.date(byAdding: .day, value: -k, to: now) else { return false }
            return !repo.hydrationEntries(day: Repository.localDayKey(d)).isEmpty
        }
    }
}
