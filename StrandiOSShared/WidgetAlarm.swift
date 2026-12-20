import Foundation
#if canImport(AppIntents)
import AppIntents
#endif

public struct WidgetAlarm: Codable, Equatable, Sendable {
    public static let kind = "AlarmWidget"
    public static let controlKind = "com.noop.control.alarm"
    private static let key = "noop.widget.alarm"

    public var next: Date?

    public var phoneAt: Date?

    public var skipped: Date?

    public init(next: Date?, phoneAt: Date?, skipped: Date?) {
        self.next = next
        self.phoneAt = phoneAt
        self.skipped = skipped
    }

    public static func load() -> WidgetAlarm? {
        guard let data = UserDefaults(suiteName: WidgetSnapshot.suiteName)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetAlarm.self, from: data)
    }

    @discardableResult
    public func saveIfChanged() -> Bool {
        guard Self.load() != self, let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName) else { return false }
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
        return true
    }

    public static func day(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return String(localized: "Today") }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: t) {
            return String(localized: "Tomorrow")
        }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }
}

#if os(iOS) && canImport(AppIntents)

public struct OpenAlarmIntent: AppIntent {
    public static let title: LocalizedStringResource = "Open the alarm"
    public static let isDiscoverable = false
    public static let openAppWhenRun = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: .noopOpenWidgetLink,
                                            object: WidgetLink(route: "alarm", parent: "tonight").url)
        }
        return .result()
    }
}
#endif
