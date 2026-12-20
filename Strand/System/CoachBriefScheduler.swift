import Foundation
import UserNotifications
#if os(iOS)
import BackgroundTasks
import WidgetKit
#endif

@MainActor
enum CoachBriefScheduler {

    private enum K {
        static let enabled = "coachBrief.enabled"
        static let time = "coachBrief.timeMinutes"
        static let lastRun = "coachBrief.lastRunDayKey"
        static let storedBrief = "coachBrief.storedText"
        static let hasUnconsumed = "coachBrief.hasUnconsumedBrief"

        static let widgetBriefKey = "coachBrief.widgetText"
        static let widgetBriefDateKey = "coachBrief.widgetDate"
    }

    static let defaultTimeMinutes = 7 * 60
    private static let minutesPerDay = 24 * 60

    static let notificationCategoryId = "coach-brief"
    private static let requestIdPrefix = "coach-brief-"

    static var isEnabled: Bool {

        false
    }

    #if os(iOS)

    static func retireIOSScheduleIfNeeded() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: K.enabled) { defaults.set(false, forKey: K.enabled) }
        if defaults.bool(forKey: K.hasUnconsumed) { defaults.set(false, forKey: K.hasUnconsumed) }

        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: bgTaskIdentifier)

        let center = UNUserNotificationCenter.current()
        let prefix = requestIdPrefix
        let category = notificationCategoryId
        center.getPendingNotificationRequests { requests in
            let ids = requests.filter {
                $0.identifier.hasPrefix(prefix) && $0.content.categoryIdentifier == category
            }.map(\.identifier)
            if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
        }
        center.getDeliveredNotifications { notifications in
            let ids = notifications.map(\.request).filter {
                $0.identifier.hasPrefix(prefix) && $0.content.categoryIdentifier == category
            }.map(\.identifier)
            if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
        }

        if widgetBriefText != nil || widgetBriefDate != nil {
            publishToWidget(nil)
        }
    }
    #endif

    static var coachMasterEnabled: Bool {
        #if os(iOS)

        guard UserDefaults.standard.bool(forKey: "noop.ai.companion") else { return false }
        #endif
        guard UserDefaults.standard.object(forKey: "noop.coachEnabled") != nil else { return true }
        return UserDefaults.standard.bool(forKey: "noop.coachEnabled")
    }

    static func applyMasterSwitch(_ on: Bool) {
        guard !on else { return }
        cancel()

        let centre = UNUserNotificationCenter.current()
        centre.getDeliveredNotifications { delivered in
            let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(requestIdPrefix) }
            guard !ids.isEmpty else { return }
            centre.removeDeliveredNotifications(withIdentifiers: ids)
        }
        centre.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter { $0.hasPrefix(requestIdPrefix) }
            guard !ids.isEmpty else { return }
            centre.removePendingNotificationRequests(withIdentifiers: ids)
        }
        #if os(iOS)
        publishToWidget(nil)
        #endif
    }

    #if os(iOS)

    static var widgetBriefText: String? {
        UserDefaults(suiteName: WidgetSnapshot.suiteName)?.string(forKey: K.widgetBriefKey)
    }
    static var widgetBriefDate: Date? {
        UserDefaults(suiteName: WidgetSnapshot.suiteName)?.object(forKey: K.widgetBriefDateKey) as? Date
    }
    #endif

    static var timeMinutes: Int {
        let v = UserDefaults.standard.object(forKey: K.time) as? Int ?? defaultTimeMinutes
        return min(max(v, 0), minutesPerDay - 1)
    }

    static var storedBrief: String? { UserDefaults.standard.string(forKey: K.storedBrief) }

    static var hasUnconsumedBrief: Bool { UserDefaults.standard.bool(forKey: K.hasUnconsumed) }

    static func consumeStoredBrief() -> String? {
        guard hasUnconsumedBrief, let text = storedBrief else { return nil }
        UserDefaults.standard.set(false, forKey: K.hasUnconsumed)
        return text
    }

    #if os(iOS)

    static func publishToWidget(_ text: String?) {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshot.suiteName) else { return }
        if let text {
            defaults.set(text, forKey: K.widgetBriefKey)
            defaults.set(Date(), forKey: K.widgetBriefDateKey)
        } else {
            defaults.removeObject(forKey: K.widgetBriefKey)
            defaults.removeObject(forKey: K.widgetBriefDateKey)
        }

        WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
    }
    #endif

    static let widgetKind = "CoachBriefWidget"

    enum EnableOutcome { case scheduled, denied, off }

    static func setEnabled(_ on: Bool,
                            generateBrief: @escaping () async -> String?,
                            completion: (@MainActor (EnableOutcome) -> Void)? = nil) {

        retireIOSScheduleIfNeeded()
        completion?(.off)
        return
    }

    static func setTimeMinutes(_ minutes: Int, generateBrief: @escaping () async -> String?) {
        UserDefaults.standard.set(min(max(minutes, 0), minutesPerDay - 1), forKey: K.time)
        if isEnabled { scheduleNext(generateBrief: generateBrief) }
    }

    static func activateIfEnabled(generateBrief: @escaping () async -> String?) {
        guard isEnabled else { return }
        scheduleNext(generateBrief: generateBrief)
        Task { await catchUpIfDue(generateBrief: generateBrief) }
    }

    @discardableResult
    static func generateNow(generateBrief: () async -> String?) async -> String? {
        await generateBrief()
    }

    @MainActor private static var generationInFlight = false

    @MainActor private static func claimGeneration() -> Bool {
        guard !generationInFlight else { return false }
        generationInFlight = true
        return true
    }

    @MainActor private static func releaseGeneration() { generationInFlight = false }

    @discardableResult
    static func catchUpIfDue(generateBrief: () async -> String?) async -> Bool {
        guard isEnabled else { return true }
        let now = Date()
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        guard nowMinutes >= timeMinutes else { return true }
        guard UserDefaults.standard.string(forKey: K.lastRun) != dayKey(now) else { return true }

        guard await claimGeneration() else { return true }
        let generated = await generateBrief()
        await releaseGeneration()

        guard let text = generated else {

            postNotification(title: String(localized: "Coach brief unavailable"),
                              body: String(localized: "Couldn't generate today's brief. Tap to try again in Coach."),
                              isRetry: true)
            return false
        }

        UserDefaults.standard.set(dayKey(now), forKey: K.lastRun)
        UserDefaults.standard.set(text, forKey: K.storedBrief)
        UserDefaults.standard.set(true, forKey: K.hasUnconsumed)
        #if os(iOS)
        publishToWidget(text)
        #endif
        postNotification(title: String(localized: "Today's coaching brief"),
                          body: oneLineSummary(from: text))
        return true
    }

    static func oneLineSummary(from brief: String, maxLength: Int = 120) -> String {
        let firstLine = brief
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? brief
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength else { return trimmed }
        let cut = trimmed.index(trimmed.startIndex, offsetBy: maxLength)
        return trimmed[..<cut].trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func postNotification(title: String, body: String, isRetry: Bool = false) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = notificationCategoryId

        let request = UNNotificationRequest(identifier: requestIdPrefix + dayKey(Date()),
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func secondsToNextOccurrence(_ minuteOfDay: Int, now: Date = Date()) -> TimeInterval {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = minuteOfDay / 60
        comps.minute = minuteOfDay % 60
        comps.second = 0
        var target = cal.date(from: comps) ?? now
        if target <= now { target = cal.date(byAdding: .day, value: 1, to: target) ?? target }
        return max(1, target.timeIntervalSince(now))
    }

    private static var macTimer: DispatchSourceTimer?

    private static func scheduleNext(generateBrief: @escaping () async -> String?) {
        submitBackgroundRequest()
    }

    private static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: bgTaskIdentifier)
    }

    #if os(iOS)

    static let bgTaskIdentifier = (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".coachbrief"
    private static var logBackgroundFailure: ((String) -> Void)?

    static func register(generateBrief: @escaping () async -> String?, log: @escaping (String) -> Void) {
        logBackgroundFailure = log
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskIdentifier, using: nil) { task in
            let completion = TaskCompletionGuard(task: task)
            let worker = Task { @MainActor in
                task.expirationHandler = { completion.finish(success: false) }
                guard isEnabled else {
                    completion.finish(success: true)
                    return
                }
                let succeeded = await catchUpIfDue(generateBrief: generateBrief)

                submitBackgroundRequest()
                completion.finish(success: succeeded)
            }
            task.expirationHandler = { worker.cancel(); completion.finish(success: false) }
        }
    }

    private final class TaskCompletionGuard: @unchecked Sendable {
        private let task: BGTask
        private let lock = NSLock()
        private var finished = false

        init(task: BGTask) { self.task = task }

        func finish(success: Bool) {
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: success)
            task.expirationHandler = nil
        }
    }

    private static func submitBackgroundRequest() {
        guard isEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: bgTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: secondsToNextOccurrence(timeMinutes))
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logBackgroundFailure?("coach brief: background request refused (\(error.localizedDescription))")
        }
    }
    #endif
}
