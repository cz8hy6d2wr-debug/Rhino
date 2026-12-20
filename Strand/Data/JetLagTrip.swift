import Foundation
import StrandAnalytics
import WhoopStore

struct JetLagTripRecord: Codable, Equatable {
    var trip: JetLagCoach.Trip
    var baseline: JetLagCoach.Baseline

    var done: Set<String> = []
    var created: Date
}

enum JetLagTrips {
    static let storageKey = "noop.jetlag.trip.v1"
    static let changed = Notification.Name("noop.jetlag.changed")

    static func load(defaults: UserDefaults = .standard) -> JetLagTripRecord? {
        defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(JetLagTripRecord.self, from: $0) }
    }

    static func save(_ record: JetLagTripRecord?, defaults: UserDefaults = .standard) {
        if let record, let data = try? JSONEncoder().encode(record) { defaults.set(data, forKey: storageKey) }
        else { defaults.removeObject(forKey: storageKey) }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func isCurrent(_ plan: JetLagCoach.Plan, now: Date = Date()) -> Bool {
        now < plan.deadline.addingTimeInterval(2 * 86_400)
    }

    static func doneKey(day: Int, kind: JetLagCoach.CueKind) -> String { "\(day).\(kind.rawValue)" }
}

extension Repository {

    func jetLagNights() -> [JetLagCoach.Night] {
        sleeps.filter { $0.endTs - $0.effectiveStartTs >= 3 * 3600 }.map {
            JetLagCoach.Night(start: Date(timeIntervalSince1970: TimeInterval($0.effectiveStartTs)),
                              end: Date(timeIntervalSince1970: TimeInterval($0.endTs)), efficiency: $0.efficiency)
        }
    }

    func jetLagBaseline(before: Date, home: TimeZone = .current) -> JetLagCoach.Baseline? {
        JetLagCoach.baseline(nights: jetLagNights().filter { $0.end < before }, home: home)
    }

    func jetLagPlan(_ record: JetLagTripRecord, now: Date = Date(), illnessNow: Bool = false) async -> JetLagCoach.Plan {
        let nights = jetLagNights()
        var reports: [JetLagCoach.NightReport] = []
        var plan = JetLagCoach.plan(trip: record.trip, baseline: record.baseline, reports: reports, now: now)
        let firstKey = plan.days.first.map { Repository.localDayKey($0.start.addingTimeInterval(-86_400)) } ?? ""
        let logs = await logEntries(from: firstKey, to: Repository.localDayKey(now))
        for day in plan.days {
            guard let sleep = plan.days[day.index].cues.first(where: { $0.kind == .sleep }) else { break }

            guard sleep.end.addingTimeInterval(6 * 3600) < now else { break }
            let mid = sleep.start.addingTimeInterval(sleep.end.timeIntervalSince(sleep.start) / 2)
            let night = nights.filter { abs($0.start.addingTimeInterval($0.end.timeIntervalSince($0.start) / 2).timeIntervalSince(mid)) < 9 * 3600 }
                .min { abs($0.start.addingTimeInterval($0.minutes * 30).timeIntervalSince(mid)) < abs($1.start.addingTimeInterval($1.minutes * 30).timeIntervalSince(mid)) }
            let evening = Repository.localDayKey(sleep.start.addingTimeInterval(-3 * 3600))
            let drankOrSick = logs.contains { ($0.item == "alcohol" || $0.item == "sick") && $0.day == evening && $0.answer != false }
            let wakeKey = Repository.localDayKey(night?.end ?? sleep.end)
            let recovery = days.first { $0.day == wakeKey }?.recovery
            let latest = sleep.end.addingTimeInterval(36 * 3600) > now
            let tasks = [JetLagCoach.CueKind.seekLight, .avoidLight]
                .filter { record.done.contains(JetLagTrips.doneKey(day: day.index, kind: $0)) }.count
            reports.append(.init(night: night, confounded: drankOrSick || (latest && illnessNow),
                                 recoveryLow: (recovery ?? 100) < 34, tasksDone: tasks))
            plan = JetLagCoach.plan(trip: record.trip, baseline: record.baseline, reports: reports, now: now)
        }
        return plan
    }
}
