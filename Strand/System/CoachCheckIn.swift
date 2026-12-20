import Foundation
import UserNotifications
import StrandAnalytics
import WhoopStore

extension Notification.Name {

    static let noopOpenCoachCheckIn = Notification.Name("noop.openCoachCheckIn")
}

@MainActor
enum CoachCheckIn {

    private static let requestId = "coach-checkin"

    private enum K {
        static let enabled = "coachCheckIn.enabled"
        static let time = "coachCheckIn.timeMinutes"
        static let mode = "coachCheckIn.mode"

        static let resolvedWake = "coachCheckIn.resolvedWakeMinutes"
    }

    enum Mode: String { case fixed, afterWake }

    static var mode: Mode {
        (UserDefaults.standard.string(forKey: K.mode)).flatMap(Mode.init(rawValue:)) ?? .fixed
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: K.enabled) }

    static func isCurrentlyAuthorized() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    static var timeMinutes: Int {
        let v = UserDefaults.standard.object(forKey: K.time) as? Int ?? 8 * 60
        return min(max(v, 0), 24 * 60 - 1)
    }

    enum EnableOutcome { case scheduled, denied, off }

    static func setEnabled(_ on: Bool, completion: (@MainActor (EnableOutcome) -> Void)? = nil) {
        guard CoachFeaturePrefs.isEnabled || !on else {
            completion?(.off)
            return
        }
        guard on else {
            UserDefaults.standard.set(false, forKey: K.enabled)
            UNUserNotificationCenter.current()
                .removePendingNotificationRequests(withIdentifiers: [requestId])
            completion?(.off)
            return
        }

        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    UserDefaults.standard.set(true, forKey: K.enabled)
                    schedule()
                    completion?(.scheduled)
                case .notDetermined:
                    UNUserNotificationCenter.current()
                        .requestAuthorization(options: [.alert, .sound]) { granted, _ in
                            Task { @MainActor in
                                if granted {
                                    UserDefaults.standard.set(true, forKey: K.enabled)
                                    schedule()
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

    static func setTimeMinutes(_ minutes: Int) {
        UserDefaults.standard.set(min(max(minutes, 0), 24 * 60 - 1), forKey: K.time)
        if isEnabled { schedule() }
    }

    static func setMode(_ newMode: Mode) {
        UserDefaults.standard.set(newMode.rawValue, forKey: K.mode)
        if isEnabled { schedule() }
    }

    static var effectiveMinutes: Int {
        switch mode {
        case .fixed:
            return timeMinutes
        case .afterWake:
            if let resolved = UserDefaults.standard.object(forKey: K.resolvedWake) as? Int {
                return min(max(resolved, 0), 24 * 60 - 1)
            }
            return timeMinutes
        }
    }

    static var timeAsDate: Date {
        Calendar.current.date(
            bySettingHour: timeMinutes / 60, minute: timeMinutes % 60, second: 0, of: Date()
        ) ?? Date()
    }

    static func setTime(from date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        setTimeMinutes((c.hour ?? 8) * 60 + (c.minute ?? 0))
    }

    enum Action {
        static let category = "coach-checkin"
        static let snooze = "coach-checkin-snooze"
        static let skipToday = "coach-checkin-skip"

        static let snoozeMinutes = 120
    }

    static func registerCategory() {
        let snooze = UNNotificationAction(identifier: Action.snooze,
                                          title: String(localized: "Remind me in 2 hours"),
                                          options: [])
        let skip = UNNotificationAction(identifier: Action.skipToday,
                                        title: String(localized: "Not today"),
                                        options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Action.category,
                                   actions: [snooze, skip],
                                   intentIdentifiers: [],
                                   options: []),
            NoopPlanAlerts.actionCategory,
            WaterReminders.actionCategory,
        ])
    }

    static func snooze() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your coach has today's brief")
        content.opens("coach")
        content.body = String(localized: "Open Noop for your readiness and today's plan.")
        content.sound = .default
        content.categoryIdentifier = Action.category

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(Action.snoozeMinutes * 60), repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "\(requestId)-snoozed", content: content, trigger: trigger))
    }

    private static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestId])

        let content = UNMutableNotificationContent()

        content.title = String(localized: "Your coach has today's brief")
        content.body = String(localized: "Open Noop for your readiness and today's plan.")
        content.sound = .default
        content.categoryIdentifier = Action.category

        let minute = effectiveMinutes
        var comps = DateComponents()
        comps.hour = minute / 60
        comps.minute = minute % 60

        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        center.add(UNNotificationRequest(identifier: requestId, content: content, trigger: trigger))
    }

    private static let wakeWindowNights = 14

    static var resolvedWakeMinutes: Int? {
        UserDefaults.standard.object(forKey: K.resolvedWake) as? Int
    }

    static func refreshDynamicScheduleIfNeeded(repo: Repository) async {
        guard isEnabled, mode == .afterWake else { return }
        await refreshDynamicSchedule(repo: repo)
    }

    static func refreshDynamicSchedule(repo: Repository) async {
        let sessions = await repo.allSleepSessions(days: wakeWindowNights + 5)
        let blocks = sessions.map { (start: $0.effectiveStartTs, end: $0.endTs) }
        let habitualMidsleep = await repo.habitualMidsleepSec()
        let localWakeMinutes = mainNightWakeMinutes(blocks: blocks, nights: wakeWindowNights,
                                                     habitualMidsleepSec: habitualMidsleep)

        guard let resolved = habitualWakeMinutes(fromLocalMinutes: localWakeMinutes) else {

            if isEnabled, mode == .afterWake { schedule() }
            return
        }
        UserDefaults.standard.set(resolved, forKey: K.resolvedWake)
        if isEnabled, mode == .afterWake { schedule() }
    }

    nonisolated static func mainNightWakeMinutes(
        blocks: [(start: Int, end: Int)], nights: Int, habitualMidsleepSec: Int?,
        offsetSec: (Int) -> Int = { ts in
            TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(ts)))
        }
    ) -> [Int] {
        guard !blocks.isEmpty else { return [] }
        var byDay: [String: [(start: Int, end: Int)]] = [:]
        for b in blocks {
            guard b.end > b.start else { continue }
            byDay[AnalyticsEngine.dayString(b.end, offsetSec: offsetSec(b.end)), default: []].append(b)
        }
        let recentDays = byDay.keys.sorted().suffix(nights)

        var wakeMinutes: [Int] = []
        for day in recentDays {
            guard let dayBlocks = byDay[day] else { continue }
            let dayOffset = offsetSec(dayBlocks.map(\.end).max() ?? 0)
            let nightBlocks = dayBlocks.map { SleepStageTotals.NightBlock(start: $0.start, end: $0.end) }
            guard let groupIdx = SleepStageTotals.mainNightGroupIndices(
                nightBlocks, offsetSec: dayOffset, habitualMidsleepSec: habitualMidsleepSec) else { continue }
            let wakeEnd = groupIdx.map { dayBlocks[$0].end }.max() ?? 0
            let secondsPerDay = 86_400
            let wakeOffset = offsetSec(wakeEnd)
            let localSec = (((wakeEnd + wakeOffset) % secondsPerDay) + secondsPerDay) % secondsPerDay
            wakeMinutes.append(localSec / 60)
        }
        return wakeMinutes
    }

    nonisolated static func habitualWakeMinutes(fromLocalMinutes minutes: [Int],
                                                minimumNights: Int = 3) -> Int? {
        let valid = minutes.filter { (0..<24 * 60).contains($0) }.sorted()
        guard valid.count >= minimumNights else { return nil }
        let mid = valid.count / 2
        if valid.count % 2 == 1 {
            return valid[mid]
        }
        return (valid[mid - 1] + valid[mid]) / 2
    }
}
