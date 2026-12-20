import Foundation
import WhoopStore

struct WakeSchedule: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()

    var minutes: Int

    var weekdays: Set<Int>
    var enabled = true
}

enum WakeSchedules {
    private static let extrasKey = "alarm.extraSchedules"
    private static let oneOffKey = "alarm.oneOff"
    private static let skippedKey = "alarm.skippedWake"
    static let snoozeMinutesKey = "alarm.snoozeMinutes"
    static let snoozeChoices = [5, 9, 10, 15]

    static var extras: [WakeSchedule] {
        get {
            guard let data = UserDefaults.standard.data(forKey: extrasKey),
                  let list = try? JSONDecoder().decode([WakeSchedule].self, from: data) else { return [] }
            return list.filter { (0..<1440).contains($0.minutes) }
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: extrasKey) }
    }

    static var oneOff: Date? {
        get { date(oneOffKey) }
        set { set(newValue, oneOffKey) }
    }

    static var skipped: Date? {
        get { date(skippedKey) }
        set { set(newValue, skippedKey) }
    }

    static var snoozeMinutes: Int {
        get {
            let raw = UserDefaults.standard.object(forKey: snoozeMinutesKey) as? Int ?? 10
            return snoozeChoices.contains(raw) ? raw : 10
        }
        set { UserDefaults.standard.set(newValue, forKey: snoozeMinutesKey) }
    }

    struct WakeRecord: Codable, Equatable, Sendable {
        var firedAt: Date
        var snoozes = 0
        var stoppedAt: Date?
        var stoppedOn: String?
    }

    private static let lastWakeKey = "alarm.lastWake"

    static var lastWake: WakeRecord? {
        get {
            guard let data = UserDefaults.standard.data(forKey: lastWakeKey) else { return nil }
            return try? JSONDecoder().decode(WakeRecord.self, from: data)
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: lastWakeKey) }
    }

    private static func openWake(at now: Date) -> WakeRecord {
        if let last = lastWake, last.stoppedAt == nil, now.timeIntervalSince(last.firedAt) < 7200 { return last }
        return WakeRecord(firedAt: now)
    }

    static func recordFired(at now: Date = Date()) { lastWake = openWake(at: now) }

    static func recordSnooze(at now: Date = Date()) {
        var wake = openWake(at: now)
        wake.snoozes += 1
        lastWake = wake
    }

    static func recordStop(source: String, at now: Date = Date()) {
        var wake = openWake(at: now)
        wake.stoppedAt = now
        wake.stoppedOn = source
        lastWake = wake
        logStop(at: now)
    }

    struct WakeLogEntry: Codable, Equatable, Sendable {
        var alarm: Date
        var buzz: Date?
        var phone: Date?
        var stoppedAt: Date?
    }

    private static let wakeLogKey = "alarm.wakeLog"
    private static let wakeLogLimit = 60

    static var wakeLog: [WakeLogEntry] {
        get {
            guard let data = UserDefaults.standard.data(forKey: wakeLogKey) else { return [] }
            return (try? JSONDecoder().decode([WakeLogEntry].self, from: data)) ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(Array(newValue.suffix(wakeLogLimit))), forKey: wakeLogKey) }
    }

    static func logPlanned(_ wake: WakeTiming.Targets, at now: Date = Date()) {
        var log = wakeLog
        if let i = log.lastIndex(where: { $0.alarm == wake.alarm }) {
            guard [log[i].buzz, log[i].phone].compactMap({ $0 }).min().map({ $0 > now }) ?? true else { return }
            log[i].buzz = wake.buzz
            log[i].phone = wake.phone
        } else {
            log.append(WakeLogEntry(alarm: wake.alarm, buzz: wake.buzz, phone: wake.phone))
        }
        wakeLog = log
    }

    private static func logStop(at now: Date) {
        var log = wakeLog
        guard let i = log.lastIndex(where: { entry in
            entry.stoppedAt == nil && ([entry.buzz, entry.phone].compactMap { $0 }.min() ?? entry.alarm) <= now.addingTimeInterval(60)
        }) else { return }
        log[i].stoppedAt = now
        wakeLog = log
    }

    static func tidy(now: Date = Date()) {
        if let oneOff, oneOff <= now { self.oneOff = nil }
        if let skipped, skipped <= now { self.skipped = nil }
    }

    nonisolated static func next(main: (minutes: Int, weekdays: Set<Int>, overrides: [Int: Int])?,
                                 extras: [WakeSchedule],
                                 oneOff: Date?,
                                 skipped: Date?,
                                 from now: Date = Date(),
                                 calendar: Calendar = .current) -> Date? {
        var repeating: [(minutes: Int, weekdays: Set<Int>, overrides: [Int: Int])] = []
        if let main { repeating.append(main) }
        repeating += extras.filter(\.enabled).map { ($0.minutes, $0.weekdays, [:]) }

        var candidates: [Date] = repeating.compactMap { rule in
            guard var wake = AppModel.nextSmartAlarmDate(minutes: rule.minutes, weekdays: rule.weekdays,
                                                         overrides: rule.overrides, from: now, calendar: calendar)
            else { return nil }
            if let skipped, abs(wake.timeIntervalSince(skipped)) < 30,
               let after = AppModel.nextSmartAlarmDate(minutes: rule.minutes, weekdays: rule.weekdays,
                                                       overrides: rule.overrides, from: wake, calendar: calendar) {
                wake = after
            }
            return wake
        }
        if let oneOff, oneOff > now { candidates.append(oneOff) }

        return candidates.min()
    }

    private static func date(_ key: String) -> Date? {
        guard let t = UserDefaults.standard.object(forKey: key) as? Double else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private static func set(_ value: Date?, _ key: String) {
        if let value { UserDefaults.standard.set(value.timeIntervalSince1970, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }
}

enum WakeTiming {
    static let phoneRingsKey = "alarm.phoneRings"
    static let strapOffsetKey = "alarm.strapOffsetMinutes"
    static let strapOffsets = [-30, -15, -5, 0, 5, 15, 30]
    private static let legacyPhoneDelayKey = "alarm.phoneDelayMinutes"
    private static let migratedKey = "alarm.timingMigrated"

    static var phoneRings: Bool { UserDefaults.standard.object(forKey: phoneRingsKey) as? Bool ?? true }

    static var strapOffset: Int {
        let raw = UserDefaults.standard.object(forKey: strapOffsetKey) as? Int ?? 0
        return (-60...60).contains(raw) ? raw : 0
    }

    struct Targets: Equatable {
        let alarm: Date

        let buzz: Date?

        let phone: Date?

        var first: Date { [buzz, phone].compactMap { $0 }.min() ?? alarm }

        var last: Date { [buzz, phone].compactMap { $0 }.max() ?? alarm }
    }

    static func targets(alarm: Date, buzzes: Bool, phoneRings: Bool, offset: Int) -> Targets {
        guard buzzes else { return Targets(alarm: alarm, buzz: nil, phone: alarm) }
        guard phoneRings else { return Targets(alarm: alarm, buzz: alarm, phone: nil) }
        return Targets(alarm: alarm, buzz: alarm.addingTimeInterval(TimeInterval(offset * 60)), phone: alarm)
    }

    static func current(now: Date, tail: TimeInterval, stoppedAt: Date?,
                        next: (Date) -> Date?, targets: (Date) -> Targets) -> Date? {
        guard var wake = next(now.addingTimeInterval(-tail)) else { return nil }
        for _ in 0..<3 {
            let t = targets(wake)
            let stopped = stoppedAt.map { $0 >= t.first.addingTimeInterval(-60) } ?? false
            if t.last > now && !stopped { return wake }
            guard let after = next(wake) else { return nil }
            wake = after
        }
        return wake
    }

    static func legacyShift(delay: Int?, buzzed: Bool) -> Int? {
        let d = delay ?? 2
        return buzzed && d > 0 ? d : nil
    }

    static func shift(minutes: Int, weekdays: Set<Int>, by delta: Int) -> (minutes: Int, weekdays: Set<Int>) {
        let total = minutes + delta
        guard total >= 24 * 60 else { return (total, weekdays) }
        return (total - 24 * 60, Set(weekdays.map { $0 % 7 + 1 }))
    }

    static func shift(overrides: [Int: Int], by delta: Int) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for (day, minutes) in overrides {
            let moved = shift(minutes: minutes, weekdays: [day], by: delta)
            out[moved.weekdays.first ?? day] = moved.minutes
        }
        return out
    }

    static func migrateOnce(buzzed: Bool, defaults d: UserDefaults = .standard) -> Int? {
        guard !d.bool(forKey: migratedKey) else { return nil }
        d.set(true, forKey: migratedKey)
        let delay = d.object(forKey: legacyPhoneDelayKey) as? Int
        d.removeObject(forKey: legacyPhoneDelayKey)
        d.set(delay.map { $0 >= 0 } ?? true, forKey: phoneRingsKey)
        guard let shift = legacyShift(delay: delay, buzzed: buzzed) else { return nil }
        d.set(-shift, forKey: strapOffsetKey)
        return shift
    }
}

enum AlarmRings {
    static let strapFiredKind = "STRAP_DRIVEN_ALARM_EXECUTED"

    static func heard(strapFired: [Int], log: [WakeSchedules.WakeLogEntry], from: Int, to: Int,
                      now: Date = Date()) -> [Int] {
        let phone = log.compactMap { entry -> Int? in
            guard let ring = entry.phone, ring <= now else { return nil }
            if let stopped = entry.stoppedAt, stopped < ring { return nil }
            return Int(ring.timeIntervalSince1970)
        }
        return Array(Set((strapFired + phone).filter { $0 >= from && $0 < to })).sorted()
    }

    static func heard(store: WhoopStore, deviceId: String, from: Int, to: Int) async -> [Int] {
        let events = (try? await store.events(deviceId: deviceId, from: from, to: to, limit: 500)) ?? []
        let fired = events.filter { $0.kind.hasPrefix(strapFiredKind) }.map(\.ts)
        return heard(strapFired: fired, log: WakeSchedules.wakeLog, from: from, to: to)
    }
}
