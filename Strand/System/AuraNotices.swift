#if os(iOS)
import Foundation
import UIKit
import UserNotifications
import StrandAnalytics
import WhoopStore
import StrandFitness

@MainActor
enum AuraNotices {

    enum Kind: String, CaseIterable {
        case morning = "notices.morning"
        case bedtime = "notices.bedtime"
        case best = "notices.best"
        case weekly = "notices.weekly"
        case backup = "notices.backup"
        case yearInSport = "notices.yearInSport"
        case streak = "notices.streak"
        case goalsWeek = "notices.goalsWeek"
        case water = "notices.water"
        case waterActivity = "notices.waterActivity"
        case bodyAgeWeek = "notices.bodyAgeWeek"

        var defaultOn: Bool {
            switch self {
            case .morning, .backup, .yearInSport, .streak, .goalsWeek, .water, .waterActivity, .bodyAgeWeek: true
            case .bedtime, .best, .weekly: false
            }
        }
    }

    static func isOn(_ kind: Kind) -> Bool {
        UserDefaults.standard.object(forKey: kind.rawValue) as? Bool ?? kind.defaultOn
    }

    static func set(_ kind: Kind, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: kind.rawValue)
        if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }

    static func hasChoice(_ kind: Kind) -> Bool {
        UserDefaults.standard.object(forKey: kind.rawValue) != nil
    }

    private static func recentWakes(_ sleeps: [CachedSleepSession], now: Date) -> [NoticeRules.Wake] {
        let cal = Calendar.current
        let since = now.timeIntervalSince1970 - 42 * 86_400
        return sleeps.filter { Double($0.endTs) > since && $0.endTs - $0.effectiveStartTs >= 3 * 3600 }
            .map { s -> NoticeRules.Wake in
                let end = Date(timeIntervalSince1970: TimeInterval(s.endTs))
                let c = cal.dateComponents([.weekday, .hour, .minute], from: end)
                return NoticeRules.Wake(weekday: c.weekday ?? 1, minute: (c.hour ?? 0) * 60 + (c.minute ?? 0))
            }
    }

    static func shouldOfferBedtime(sleeps: [CachedSleepSession], now: Date = Date()) -> Bool {
        !hasChoice(.bedtime) && recentWakes(sleeps, now: now).count >= NoticeRules.nightsNeeded
    }

    private static let bedtimePrefix = "noop.bedtime."
    private static let weeklyId = "noop.weekly"
    private static let backupId = "noop.backup"
    private static let yearId = "noop.yearInSport"
    private static let streakRiskId = "noop.streak.risk"
    private static let goalsWeekId = "noop.goals.week"
    private static let bodyAgeWeekId = "noop.bodyAge.week"
    private static let earnedRestDayKey = "notices.streak.restDay"
    private static let streakInDayKey = "notices.streak.inDay"
    private static let morningDayKey = "notices.morning.lastDay"
    private static let morningPlannedKey = "notices.morning.plannedAt"
    private static let bestDayKey = "notices.best.lastDay"

    static func refresh(repo: Repository, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        let days = repo.days.sorted { $0.day < $1.day }
        let active = UIApplication.shared.applicationState == .active

        best(days: days, now: now, appActive: active, mayNotify: status == .authorized || status == .provisional,
             center: center)
        guard status == .authorized || status == .provisional else { return }
        await NoopGoalsStore.shared.refresh(repo: repo, now: now)
        morning(days: days, sleeps: repo.sleeps, now: now, appActive: active, center: center)
        stacksAfterWake(days: days, sleeps: repo.sleeps, now: now)
        bedtime(days: days, sleeps: repo.sleeps, now: now, center: center)
        weekly(days: days, now: now, center: center)
        bodyAgeWeek(now: now, center: center)
        backup(days: days, now: now, center: center)
        yearInSport(now: now, center: center)
        await streakAndGoals(repo: repo, now: now, appActive: active, center: center)
        await WaterReminders.plan(repo: repo, sex: AppModel.shared?.profile.sex ?? "", now: now)
        #if DEBUG
        for r in await center.pendingNotificationRequests() where r.identifier.hasPrefix("noop.") {
            let at = (r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
            NSLog("AuraNotices: \(r.identifier) at \(at.map { $0.formatted() } ?? "now") — \(r.content.title) / \(r.content.body)")
        }
        #endif
    }

    private static func morning(days: [DailyMetric], sleeps: [CachedSleepSession], now: Date, appActive: Bool,
                                center: UNUserNotificationCenter) {
        let today = Repository.localDayKey(now)
        let d = UserDefaults.standard
        guard isOn(.morning), d.string(forKey: morningDayKey) != today,
              let night = days.last, night.day == today,
              let asleep = night.totalSleepMin, asleep >= 180, let charge = night.recovery else { return }
        let hour = Calendar.current.component(.hour, from: now)
        guard (4..<13).contains(hour) else { return }

        guard !appActive else {
            d.set(today, forKey: morningDayKey)
            center.removePendingNotificationRequests(withIdentifiers: ["noop.morning"])
            return
        }

        if let planned = d.object(forKey: morningPlannedKey) as? Date, planned <= now,
           Repository.localDayKey(planned) == today {
            d.set(today, forKey: morningDayKey)
            return
        }
        var stages: [String] = []
        if let deep = night.deepMin, deep > 0 { stages.append(String(localized: "Deep \(duration(deep))")) }
        if let rem = night.remMin, rem > 0 { stages.append(String(localized: "REM \(duration(rem))")) }
        var body = (stages.isEmpty ? "" : stages.joined(separator: ", ") + ". ") + String(localized: "Your day is ready to read.")

        if isOn(.streak), let r = NoopGoalsStore.shared.streak, r.current > 0, r.todayCover == .earnedRest {
            body = (stages.isEmpty ? "" : stages.joined(separator: ", ") + ". ")
                + String(localized: "Recovery is low, so resting keeps your \(r.current)-day streak.")
        }
        let title = String(localized: "\(duration(asleep)) asleep · Recovery \(Int(charge.rounded()))")
        if isUp(days: days, sleeps: sleeps, now: now) {
            d.set(today, forKey: morningDayKey)
            d.removeObject(forKey: morningPlannedKey)
            post(id: "noop.morning", title: title, body: body, level: .active, center: center)
        } else if let usual = usualWakeToday(sleeps, now: now) {

            let at = Calendar.current.startOfDay(for: now).addingTimeInterval(TimeInterval((usual + 45) * 60))
            guard at > now else { return }
            d.set(at, forKey: morningPlannedKey)
            post(id: "noop.morning", title: title, body: body, at: at, level: .active, center: center)
        }
    }

    private static func stacksAfterWake(days: [DailyMetric], sleeps: [CachedSleepSession], now: Date) {
        let stacks = NoopStacksStore.shared

        guard (stacks.remind && stacks.afterWake) || stacks.followUp, isUp(days: days, sleeps: sleeps, now: now),
              let end = sleeps.map(\.endTs).max() else { return }
        let woke = Date(timeIntervalSince1970: TimeInterval(end))
        guard Calendar.current.isDate(woke, inSameDayAs: now) else { return }
        stacks.wokeUp(at: woke)
    }

    private static func usualWakeToday(_ sleeps: [CachedSleepSession], now: Date) -> Int? {
        NoticeRules.usualWake(recentWakes(sleeps, now: now))[Calendar.current.component(.weekday, from: now)]
    }

    private static func isUp(days: [DailyMetric], sleeps: [CachedSleepSession], now: Date) -> Bool {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: now)
        return NoticeRules.isAwake(
            minutesSinceNightEnded: sleeps.map(\.endTs).max().map { (now.timeIntervalSince1970 - Double($0)) / 60 },
            stepsToday: days.last.flatMap { $0.day == Repository.localDayKey(now) ? $0.steps : nil },
            minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0),
            usualWakeMinute: usualWakeToday(sleeps, now: now))
    }

    private static func bedtime(days: [DailyMetric], sleeps: [CachedSleepSession], now: Date,
                                center: UNUserNotificationCenter) {
        let ids = (0..<7).map { "\(bedtimePrefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard isOn(.bedtime) else { return }
        let cal = Calendar.current

        let usual = NoticeRules.usualWake(recentWakes(sleeps, now: now))
        guard !usual.isEmpty else { return }
        let need = NoticeRules.sleepNeed(days.suffix(42).map {
            NoticeRules.Night(asleepMinutes: $0.totalSleepMin ?? 0, charge: $0.recovery)
        })
        let midnight = cal.startOfDay(for: now)
        for offset in 0..<7 {
            guard let evening = cal.date(byAdding: .day, value: offset, to: midnight),
                  let morning = cal.date(byAdding: .day, value: 1, to: evening),
                  let wake = usual[cal.component(.weekday, from: morning)] else { continue }
            let plan = NoticeRules.bedtime(wakeMinute: wake, need: need)
            let fire = evening.addingTimeInterval(TimeInterval(plan.nudge * 60))
            guard fire > now.addingTimeInterval(60) else { continue }
            let bed = evening.addingTimeInterval(TimeInterval(plan.bedtime * 60))
            let wakeAt = morning.addingTimeInterval(TimeInterval(wake * 60))
            post(id: ids[offset],
                 title: String(localized: "Wind down for \(clock(bed))"),
                 body: String(localized: "In bed by \(clock(bed)) gives you \(duration(Double(need))) asleep before your usual \(clock(wakeAt))."),
                 at: fire, level: .active, sound: false, center: center)
        }
    }

    private static func best(days: [DailyMetric], now: Date, appActive: Bool, mayNotify: Bool,
                             center: UNUserNotificationCenter) {
        let d = UserDefaults.standard
        guard let last = days.last else { return }
        let today = Repository.localDayKey(now)
        let yesterday = Repository.localDayKey(now.addingTimeInterval(-86_400))
        guard last.day == today || last.day == yesterday, d.string(forKey: bestDayKey) != last.day else { return }
        let prior = days.dropLast().suffix(90)
        typealias Check = (value: Double?, prior: [Double], higher: Bool, margin: Double,
                           title: String, unit: String)
        let checks: [Check] = [
            (last.avgHrv, prior.compactMap(\.avgHrv), true, 2, String(localized: "Highest HRV in three months"), "ms"),
            (last.restingHr.map(Double.init), prior.compactMap { $0.restingHr.map(Double.init) }, false, 1,
             String(localized: "Lowest resting pulse in three months"), "bpm"),
            (last.recovery, prior.compactMap(\.recovery), true, 2, String(localized: "Highest recovery in three months"), "")
        ]
        for c in checks {
            guard let value = c.value,
                  let previous = NoticeRules.previousBest(value, prior: c.prior, higherIsBetter: c.higher,
                                                          margin: c.margin) else { continue }
            d.set(last.day, forKey: bestDayKey)
            let unit = c.unit.isEmpty ? "" : " \(c.unit)"
            let body = String(localized: "\(Int(value.rounded()))\(unit) last night, past your best of \(Int(previous.rounded()))\(unit) before it.")
            AlertInbox.post(.best, title: c.title, message: body, quiet: true, now: now)
            guard isOn(.best), mayNotify, !appActive else { return }
            post(id: "noop.best", title: c.title, body: body, level: .active, center: center)
            return
        }
    }

    private static func weekly(days: [DailyMetric], now: Date, center: UNUserNotificationCenter) {
        center.removePendingNotificationRequests(withIdentifiers: [weeklyId])
        guard isOn(.weekly), days.count >= 14 else { return }
        let cal = Calendar.current
        var next = cal.nextDate(after: now, matching: DateComponents(hour: 19, minute: 0, weekday: 1),
                                matchingPolicy: .nextTime) ?? now
        if next <= now { next = next.addingTimeInterval(7 * 86_400) }
        let thisWeek = days.suffix(7), lastWeek = days.dropLast(7).suffix(7)
        let a = NoticeRules.week(asleep: thisWeek.map(\.totalSleepMin), charge: thisWeek.map(\.recovery),
                                 sessions: thisWeek.compactMap(\.exerciseCount).reduce(0, +))
        let b = NoticeRules.week(asleep: lastWeek.map(\.totalSleepMin), charge: lastWeek.map(\.recovery),
                                 sessions: lastWeek.compactMap(\.exerciseCount).reduce(0, +))
        var parts: [String] = []
        if let s = a.asleepMinutes {
            let delta = b.asleepMinutes.map { Int((s - $0).rounded()) }
            parts.append(String(localized: "\(duration(s)) asleep a night") + (delta.map { $0 == 0 ? "" : String(localized: " (\($0 > 0 ? "+" : "−")\(abs($0)) min)") } ?? ""))
        }
        if let c = a.charge {
            let delta = b.charge.map { Int((c - $0).rounded()) }
            parts.append(String(localized: "Recovery \(Int(c.rounded()))") + (delta.map { $0 == 0 ? "" : " (\($0 > 0 ? "+" : "−")\(abs($0)))" } ?? ""))
        }
        parts.append(a.sessions == 1 ? "1 session" : String(localized: "\(a.sessions) sessions"))
        post(id: weeklyId, title: String(localized: "Your week"), body: parts.joined(separator: ", ") + ".",
             at: next, level: .passive, sound: false, center: center)
    }

    private static func bodyAgeWeek(now: Date, center: UNUserNotificationCenter) {
        center.removePendingNotificationRequests(withIdentifiers: [bodyAgeWeekId])
        guard isOn(.bodyAgeWeek), let recap = AgesWeekRecap.load(),
              now.timeIntervalSince(recap.end) < 7 * 86_400 else { return }
        let cal = Calendar.current
        var next = cal.nextDate(after: now, matching: DateComponents(hour: 18, minute: 0, weekday: 1),
                                matchingPolicy: .nextTime) ?? now
        if next <= now { next = next.addingTimeInterval(7 * 86_400) }
        let age = recap.bodyAge.formatted(.number.precision(.fractionLength(1)))
        let amount = abs(recap.change).formatted(.number.precision(.fractionLength(1)))
        let title: String
        var body: String
        if abs(recap.change) < 0.05 {
            title = String(localized: "Body age held at \(age)")
            body = String(localized: "The same as last week.")
        } else if recap.change < 0 {
            title = String(localized: "Body age down \(amount) this week")
            body = String(localized: "Now \(age).")
            if let m = recap.mover { body += " " + String(localized: "\(m) did the most.") }
        } else {
            title = String(localized: "Body age up \(amount) this week")
            body = String(localized: "Now \(age).")
            if let m = recap.mover { body += " " + String(localized: "\(m) moved it most. Your ages shows what would bring it back.") }
        }
        post(id: bodyAgeWeekId, title: title, body: body, at: next, level: .passive, center: center)
    }

    private static func yearInSport(now: Date, center: UNUserNotificationCenter) {
        center.removePendingNotificationRequests(withIdentifiers: [yearId])
        let cal = Calendar.current
        let year = cal.component(.year, from: now)
        guard isOn(.yearInSport), let at = cal.date(from: DateComponents(year: year, month: 12, day: 20, hour: 10)),
              at > now else { return }
        post(id: yearId, title: String(localized: "Your \(String(year)) in sport is ready"),
             body: String(localized: "Your year, chapter by chapter: the map, the records, the heaviest lift. On Fitness until 31 December."),
             at: at, level: .active, center: center)
    }

    private static func streakAndGoals(repo: Repository, now: Date, appActive: Bool, center: UNUserNotificationCenter) async {
        center.removePendingNotificationRequests(withIdentifiers: [streakRiskId, goalsWeekId])
        StreakCheckBackgroundScheduler.cancel()
        guard isOn(.streak) || isOn(.goalsWeek) else {
            StreakLiveActivityController.shared.update(streak: nil, enabled: false, now: now)
            await StreakAlarm.plan(days: nil, atRisk: false, now: now)
            return
        }
        let store = NoopGoalsStore.shared
        await store.refresh(repo: repo, now: now)
        let cal = NoopGoalsStore.cal
        StreakLiveActivityController.shared.update(streak: store.streak, enabled: isOn(.streak), now: now, calendar: cal)

        await StreakAlarm.plan(days: store.streak?.current, atRisk: store.streak?.atRisk ?? false, now: now, calendar: cal)

        if isOn(.streak), let r = store.streak, r.current > 0 {

            if r.atRisk, let at = cal.date(bySettingHour: 20, minute: 0, second: 0, of: now), at > now {
                let challenge = store.challenge.map(\.target)
                post(id: streakRiskId, title: String(localized: "Keep your \(r.current)-day streak"),
                     body: challenge.map { String(localized: "It ends at midnight, and your \($0)-day challenge with it. A 15-minute walk keeps both.") }
                        ?? String(localized: "It ends at midnight. A 15-minute walk keeps it."),
                     at: at, level: .timeSensitive, center: center)

                StreakCheckBackgroundScheduler.schedule(before: at, now: now)
            } else if r.atRisk {

                StreakCheckBackgroundScheduler.schedule(before: now.addingTimeInterval(StreakCheckBackgroundScheduler.lead + 30 * 60), now: now)
            }
            let today = Repository.localDayKey(now)

            if r.todayCover == .trained, !appActive, store.streakGrewUnseen(),
               UserDefaults.standard.string(forKey: streakInDayKey) != today {
                UserDefaults.standard.set(today, forKey: streakInDayKey)
                let milestone = ActivityStreak.milestones.contains(r.current)
                post(id: "noop.streak.in", title: String(localized: "Day \(r.current) is in"),
                     body: milestone ? String(localized: "That is \(r.current) days in a row. Open Aura to celebrate it.")
                                     : String(localized: "Your session kept the streak going. Tap to see it grow."),
                     level: .active, center: center)
            }

            let hour = cal.component(.hour, from: now)
            if r.todayCover == .earnedRest, (6..<13).contains(hour),
               UserDefaults.standard.string(forKey: earnedRestDayKey) != today,
               isUp(days: repo.days.sorted { $0.day < $1.day }, sleeps: repo.sleeps, now: now) || appActive {
                UserDefaults.standard.set(today, forKey: earnedRestDayKey)
                if !appActive, !isOn(.morning) {
                    post(id: "noop.streak.rest", title: String(localized: "Today counts as rest"),
                         body: String(localized: "Recovery is low, so resting keeps your \(r.current)-day streak. Take it easy."),
                         level: .active, center: center)
                }
            }
        }

        let r = store.streak
        if isOn(.goalsWeek), store.goalsOn, !store.goals.isEmpty || (r?.current ?? 0) > 0 {
            var next = cal.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 2),
                                    matchingPolicy: .nextTime) ?? now
            if next <= now { next = next.addingTimeInterval(7 * 86_400) }

            let week = cal.dateInterval(of: .weekOfYear, for: now)
            let kept = week.map { w in (r?.days ?? []).filter { w.contains($0.date) && ($0.day.counts || $0.day == .paused || $0.day == .frozen) }.count } ?? 0
            let weekGoals = store.readings.filter { $0.goal.period == .week }
            let hit = weekGoals.filter(\.progress.complete).count
            var parts: [String] = []
            if r != nil { parts.append(kept >= 7 ? String(localized: "A perfect week: all seven days kept.") : String(localized: "You kept \(kept) of 7 days.")) }
            if !weekGoals.isEmpty { parts.append(String(localized: "\(hit) of \(weekGoals.count) week goals done.")) }
            let ageTargets = AgesTargets.shared.snapshot
            if !ageTargets.isEmpty {
                let reached = ageTargets.filter(\.reached).count
                parts.append(String(localized: "\(reached) of \(ageTargets.count) body age targets reached."))
            }
            parts.append(String(localized: "Set this week up on Goals."))
            let body = parts.joined(separator: " ")
            post(id: goalsWeekId, title: String(localized: "Your week in goals"), body: body, at: next, level: .passive, center: center)
        }
    }

    private static func backup(days: [DailyMetric], now: Date, center: UNUserNotificationCenter) {
        center.removePendingNotificationRequests(withIdentifiers: [backupId])
        guard isOn(.backup), days.count >= 14 else { return }
        let folder = TimeInterval(FolderBackup.lastBackupMs) / 1000
        let export = UserDefaults.standard.double(forKey: DataBackup.lastExportKey)
        let last = max(folder, export)
        let cal = Calendar.current

        let phoneOnly = FolderBackup.isPhoneOnly
        let copied = FolderBackup.lastCopy.map { $0.addingTimeInterval(7 * 86_400) }
        let due = phoneOnly ? max(now.addingTimeInterval(7 * 86_400), copied ?? .distantPast)
            : last > 0 ? Date(timeIntervalSince1970: last).addingTimeInterval(30 * 86_400)
            : now.addingTimeInterval(2 * 86_400)

        let base = max(due, now.addingTimeInterval(3600))
        guard let fire = cal.date(bySettingHour: 18, minute: 0, second: 0, of: base) else { return }
        let when = fire < now ? fire.addingTimeInterval(86_400) : fire
        let body = phoneOnly && FolderBackup.pickerFailed
            ? String(localized: "Deleting Aura deletes them too. Save a copy to iCloud Drive: Settings › Your data › Backups.")
            : phoneOnly
            ? String(localized: "Deleting Aura deletes them too. Move them to iCloud Drive: Settings › Your data › Backups.")
            : last > 0
            ? String(localized: "Your last backup is a month old. Back up to a folder in iCloud Drive: Settings › Your data › Backups.")
            : String(localized: "It has never been backed up. Choose a folder in iCloud Drive: Settings › Your data › Backups.")
        post(id: backupId, title: phoneOnly ? String(localized: "Your backups are on this phone only") : String(localized: "Your record lives only on this phone"), body: body,
             at: when, level: .passive, sound: false, center: center)
    }

    private static func post(id: String, title: String, body: String, at date: Date? = nil,
                             level: UNNotificationInterruptionLevel, sound: Bool = true,
                             center: UNUserNotificationCenter) {
        let content = UNMutableNotificationContent()
        content.title = title
        switch id {
        case backupId: content.opens("backup", from: "data")
        case weeklyId, yearId: content.opens("fitness")
        case bodyAgeWeekId: content.opens("weekly-digest", from: "trends")
        case _ where id.hasPrefix("noop.wind"): content.opens("tonight")
        default: content.opens("today")
        }
        content.body = body
        content.interruptionLevel = level
        if sound { content.sound = .default }
        let trigger = date.map {
            UNTimeIntervalNotificationTrigger(timeInterval: max(1, $0.timeIntervalSinceNow), repeats: false)
        }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        if m < 60 { return String(localized: "\(m) min") }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }

    private static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
#endif
