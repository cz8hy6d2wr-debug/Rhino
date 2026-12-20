import Foundation
import StrandAnalytics
import WhoopStore

enum PersonalInsightsStore {
    static let storageKey = "noop.personal-insights.v1"

    static let windowDays = 365

    struct Stored: Codable {
        let day: String
        let findings: [PersonalInsight]

        var dataDay: String? = nil
    }

    enum Outcome: String, CaseIterable {
        case charge = "Charge", hrv = "HRV", restingPulse = "Resting pulse"
        case deep = "Deep sleep", rem = "REM sleep", total = "Total sleep"
    }

    static func load(defaults: UserDefaults = .standard) -> Stored? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    static func save(_ stored: Stored, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: storageKey) }
    }

    static func allowed(_ findings: [PersonalInsight], grants: Set<String>) -> [PersonalInsight] {
        findings.filter { Set($0.tags).isSubset(of: grants) }
    }

    static func outcomes(days: [DailyMetric]) -> [InsightOutcome] {
        func series(_ value: (DailyMetric) -> Double?) -> [String: Double] {
            var out: [String: Double] = [:]
            for d in days { if let v = value(d), v.isFinite, v > 0 { out[d.day] = v } }
            return out
        }
        return [
            InsightOutcome(name: Outcome.charge.rawValue, unit: "", byDay: series { $0.recovery },
                           higherIsBetter: true, tags: [SveaDataGrant.vitals.rawValue]),
            InsightOutcome(name: Outcome.hrv.rawValue, unit: "ms", byDay: series { $0.avgHrv },
                           higherIsBetter: true, tags: [SveaDataGrant.vitals.rawValue]),
            InsightOutcome(name: Outcome.restingPulse.rawValue, unit: "bpm", byDay: series { $0.restingHr.map(Double.init) },
                           higherIsBetter: false, tags: [SveaDataGrant.vitals.rawValue]),
            InsightOutcome(name: Outcome.deep.rawValue, unit: "min", byDay: series { $0.deepMin },
                           higherIsBetter: true, tags: [SveaDataGrant.sleep.rawValue]),
            InsightOutcome(name: Outcome.rem.rawValue, unit: "min", byDay: series { $0.remMin },
                           higherIsBetter: true, tags: [SveaDataGrant.sleep.rawValue]),
            InsightOutcome(name: Outcome.total.rawValue, unit: "min", byDay: series { $0.totalSleepMin },
                           higherIsBetter: true, tags: [SveaDataGrant.sleep.rawValue]),
        ]
    }

    static func symptomOutcomes(_ entries: [JournalEntry]) -> [InsightOutcome] {
        var byItem: [String: (name: String, sensitive: Bool, days: [String: Double])] = [:]
        for e in entries {
            guard let item = LogCatalog.item(forQuestion: e.question), LogCatalog.symptomItems.contains(item.id) else { continue }
            var row = byItem[item.id] ?? (item.name, CoachSensitiveJournalPolicy.isSensitive(label: item.name), [:])
            row.days[e.day] = e.answeredYes ? 100 : 0
            byItem[item.id] = row
        }
        return byItem.values.filter { $0.days.count >= 2 * PersonalInsights.minPairs }.map {
            InsightOutcome(name: $0.name, unit: "%", byDay: $0.days, higherIsBetter: false,
                           tags: [($0.sensitive ? SveaDataGrant.tender : SveaDataGrant.journal).rawValue])
        }
    }

    static func journalInputs(_ entries: [JournalEntry]) -> [InsightInput] {
        let skip: Set<String> = ["lateCaffeine", "mood", "weight", "water", "food"]
        var answers: [String: (name: String, sensitive: Bool, yes: Set<String>, no: Set<String>)] = [:]
        for e in entries {
            let item = LogCatalog.item(forQuestion: e.question)
            if let id = item?.id, skip.contains(id) { continue }
            let name = item?.name ?? e.question
            var row = answers[name] ?? (name, CoachSensitiveJournalPolicy.isSensitive(label: name)
                                            || CoachSensitiveJournalPolicy.isSensitive(label: e.question), [], [])
            if e.answeredYes { row.yes.insert(e.day) } else { row.no.insert(e.day) }
            answers[name] = row
        }
        return answers.values.map {
            InsightInput(name: $0.name, withDays: $0.yes, controlDays: $0.no,
                         tags: [($0.sensitive ? SveaDataGrant.tender : SveaDataGrant.journal).rawValue])
        }
    }

    static func fastInput(history: [FastLog.Past], goalHours: Int) -> InsightInput? {
        func wakeDay(_ p: FastLog.Past) -> String { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(p.end))) }
        let long = Set(history.filter { $0.hours >= Double(goalHours) }.map(wakeDay))
        let short = Set(history.filter { $0.hours < Double(goalHours) }.map(wakeDay)).subtracting(long)
        guard !long.isEmpty, !short.isEmpty else { return nil }
        return InsightInput(name: "Overnight fast of \(goalHours) h or more", withDays: long, controlDays: short,
                            tags: [SveaDataGrant.journal.rawValue])
    }

    static func derivedInputs(logs: [LogEntryRow], days: [DailyMetric], bedtimes: [String: Int],
                              routine: (bedtime: Int, wake: Int), workouts: [WorkoutRow] = [],
                              calendar: Calendar = .current) -> [InsightInput] {
        func minute(_ ts: Int) -> Int {
            let c = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ts)))
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        let journal = SveaDataGrant.journal.rawValue
        var out: [InsightInput] = []

        var water: [String: Double] = [:]
        for row in logs where row.item == "water" { water[row.day, default: 0] += row.amount ?? 0 }
        if let s = PersonalInsights.belowUsual(water.filter { $0.value > 0 }) {
            out.append(InsightInput(name: "Less water than usual", withDays: s.with, controlDays: s.control, tags: [journal]))
        }

        var late = Set<String>(), early = Set<String>()
        for row in logs where LogCatalog.caffeineItems.contains(row.item) {
            guard let start = row.start else { continue }
            if LogTimeline.isLateCaffeine(minute: minute(start), bedtime: routine.bedtime, wake: routine.wake) {
                late.insert(row.day)
            } else { early.insert(row.day) }
        }
        out.append(InsightInput(name: "Late caffeine", withDays: late, controlDays: early.subtracting(late), tags: [journal]))

        var lastMeal: [String: Int] = [:]
        for row in logs where row.item == "meal" || row.item == "food" {
            guard let start = row.start else { continue }
            lastMeal[row.day] = max(lastMeal[row.day] ?? 0, start)
        }
        if let s = PersonalInsights.lateLastMeal(lastMealTs: lastMeal, bedTs: bedtimes) {
            out.append(InsightInput(name: "Last meal within 3 hours of bed", withDays: s.with, controlDays: s.control,
                                    tags: [journal, SveaDataGrant.sleep.rawValue]))
        }

        if let s = PersonalInsights.lateBedtime(bedtimes.mapValues(minute)) {
            out.append(InsightInput(name: "Late bedtime", withDays: s.with, controlDays: s.control,
                                    tags: [SveaDataGrant.sleep.rawValue]))
        }

        let effort = SveaDataGrant.effort.rawValue
        var strain: [String: Double] = [:], steps: [String: Double] = [:]
        for d in days {
            if let v = d.strain, v > 0 { strain[d.day] = v }
            if let v = d.steps, v > 0 { steps[d.day] = Double(v) }
        }
        if let s = PersonalInsights.topThird(strain) {
            out.append(InsightInput(name: "Hard training day", withDays: s.with, controlDays: s.control, tags: [effort]))
        }
        if let s = PersonalInsights.belowUsual(steps) {
            out.append(InsightInput(name: "Fewer steps than usual", withDays: s.with, controlDays: s.control, tags: [effort]))
        }
        out += workoutInputs(workouts, wornDays: Set(days.map(\.day)), calendar: calendar)
        return out
    }

    static func workoutInputs(_ workouts: [WorkoutRow], wornDays: Set<String>, calendar: Calendar = .current) -> [InsightInput] {
        var daysBySport: [String: Set<String>] = [:]
        for w in workouts {
            let day = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(w.startTs)))
            daysBySport[WorkoutSource.displaySport(w.sport), default: []].insert(day)
        }
        return daysBySport.filter { $0.value.count >= PersonalInsights.minPairs }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(5)
            .map { sport, days in
                InsightInput(name: String(localized: "\(sport) day"), withDays: days,
                             controlDays: wornDays.subtracting(days), tags: [SveaDataGrant.effort.rawValue])
            }
    }

    static func bedtimes(_ nights: [CachedSleepSession]) -> [String: Int] {
        var out: [String: (start: Int, length: Int)] = [:]
        for n in nights where n.endTs - n.startTs >= 3 * 3600 {
            let wake = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(n.endTs)))
            guard let evening = CorrelationEngine.shiftDay(wake, by: -1) else { continue }
            let length = n.endTs - n.startTs
            if (out[evening]?.length ?? 0) < length { out[evening] = (n.startTs, length) }
        }
        return out.mapValues(\.start)
    }
}

extension Repository {

    func personalInsights(now: Date = Date(), defaults: UserDefaults = .standard) async -> [PersonalInsight] {
        let today = Repository.localDayKey(now)
        let dataDay = days.last?.day
        if let stored = PersonalInsightsStore.load(defaults: defaults), stored.day == today, stored.dataDay == dataDay {
            return stored.findings
        }
        let from = Repository.localDayKey(now.addingTimeInterval(-Double(PersonalInsightsStore.windowDays) * 86_400))
        let journal = await journalEntries(days: PersonalInsightsStore.windowDays)
        let logs = await logEntries(from: from, to: today)
        let nights = await allSleepSessions(days: PersonalInsightsStore.windowDays)
        let routine = await usualRoutine()
        let workouts = await workoutRows(days: PersonalInsightsStore.windowDays)
        let window = days.filter { $0.day >= from }
        let goals = NutritionGoals.load()
        let fasts = await fastHistory(days: PersonalInsightsStore.windowDays, rule: goals.fastRule, now: now)
        let inputs = PersonalInsightsStore.journalInputs(journal)
            + [PersonalInsightsStore.fastInput(history: fasts, goalHours: goals.fastGoalHours)].compactMap { $0 }
            + PersonalInsightsStore.derivedInputs(logs: logs, days: window,
                                                  bedtimes: PersonalInsightsStore.bedtimes(nights), routine: routine,
                                                  workouts: workouts)
        let outcomes = PersonalInsightsStore.outcomes(days: window) + PersonalInsightsStore.symptomOutcomes(journal)
        let findings = PersonalInsights.find(inputs: inputs, outcomes: outcomes)
        PersonalInsightsStore.save(.init(day: today, findings: findings, dataDay: dataDay), defaults: defaults)
        return findings
    }
}
