import Foundation

enum SyncReminderPolicy {

    static let identifier = "noop.syncReminder"

    static let quietInterval: TimeInterval = 3 * 60 * 60

    static func fireDate(enabled: Bool, lastSyncedAt: TimeInterval?, now: Date) -> Date? {
        guard enabled, lastSyncedAt != nil else { return nil }
        return now.addingTimeInterval(quietInterval)
    }

    static func content(lastSyncedAt: TimeInterval, now: Date, calendar: Calendar = .current) -> (title: String, body: String) {
        let last = Date(timeIntervalSince1970: lastSyncedAt)
        let time = last.formatted(date: .omitted, time: .shortened)
        let day = calendar.isDate(last, inSameDayAs: now) ? nil
            : calendar.isDate(last, inSameDayAs: calendar.date(byAdding: .day, value: -1, to: now) ?? now)
                ? String(localized: "yesterday")
                : last.formatted(.dateTime.weekday(.wide))

        let title = day.map { String(localized: "Last synced \($0), \(time)") } ?? String(localized: "Last synced \(time)")
        return (title, String(localized: "Your strap is still recording. Open Noop and it catches up."))
    }
}
