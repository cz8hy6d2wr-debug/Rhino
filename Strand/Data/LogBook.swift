import Foundation
import WhoopStore

enum LogBook {

    static let deviceId = "noop-log"

    enum Source: String {
        case tap, sheet, voice, text, svea, health, strap, widget, control, nfc, copy, journal, migration, auto
    }

    @TaskLocal static var source: Source = .tap

    @TaskLocal static var day: String?

    static let countedItems: Set<String> = Set(LogCatalog.items.filter { $0.kind == .count }.map(\.id)).subtracting(ownedElsewhere)

    static let ownedElsewhere: Set<String> = ["coffee", "water", "weight"]

    static func item(forQuestion question: String) -> String {
        LogCatalog.item(forQuestion: question)?.id ?? "q:" + question
    }

    static let migratedKey = "noop.logbook.migrated.v1"

    static func weight(_ e: LogEntryRow) -> Double { e.amount ?? 1 }

    static func shrink(_ entries: [LogEntryRow], to target: Double) -> (delete: [String], rewrite: [LogEntryRow]) {
        var excess = entries.reduce(0) { $0 + weight($1) } - max(0, target)
        var delete: [String] = []
        var rewrite: [LogEntryRow] = []
        for e in entries.sorted(by: { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }) where excess > 1e-9 {
            let w = weight(e)
            if w <= excess + 1e-9 {
                delete.append(e.id)
                excess -= w
            } else {
                var kept = e
                kept.amount = w - excess
                rewrite.append(kept)
                excess = 0
            }
        }
        return (delete, rewrite)
    }

    static func entries(fromJournal j: JournalEntry, now: Int) -> [LogEntryRow] {
        let item = item(forQuestion: j.question)
        guard !ownedElsewhere.contains(item) else { return [] }
        let counted = countedItems.contains(item)
        return [LogEntryRow(
            id: "j-\(j.day)-\(item)", deviceId: deviceId, item: item, day: j.day,
            amount: counted ? (j.answeredYes ? max(1, j.numericValue ?? 1) : nil) : j.numericValue,
            answer: counted && j.answeredYes ? nil : j.answeredYes,
            source: Source.journal.rawValue, note: j.notes, createdAt: now)]
    }

    static func entry(fromCaffeine c: CaffeineIntake, source: Source, day: String? = nil) -> LogEntryRow {
        let at = Int(c.at.timeIntervalSince1970)
        return LogEntryRow(id: "caffeine-\(c.id.uuidString)", deviceId: deviceId, item: "coffee",
                           day: day ?? NoopCycleDay.day(for: c.at), start: at, amount: c.mg, unit: c.mg == nil ? nil : "mg",
                           source: c.isImported ? Source.health.rawValue : source.rawValue, createdAt: at)
    }

    static func drinkCredit(item: String, amount: Double?, unit: String?, note: String?) -> (drink: HydrationDrink, ml: Int)? {
        let drink: HydrationDrink
        switch item {
        case "tea": drink = .tea
        case "coffee": drink = .coffee
        case "electrolytes": drink = .electrolyte
        case "alcohol":
            let n = (note ?? "").lowercased()
            if n.contains("beer") { drink = .beer } else if n.contains("wine") { drink = .wine } else { return nil }
        default: return nil
        }
        let cups = unit == nil ? max(1, Int((amount ?? 1).rounded())) : 1
        return (drink, drink.usualSize * cups)
    }

    static func entry(fromWater w: HydrationEntry, day: String, source: Source) -> LogEntryRow {
        let at = Int(w.loggedAt.timeIntervalSince1970)
        return LogEntryRow(id: "water-\(w.id.uuidString)", deviceId: deviceId, item: "water", day: day,
                           start: at, amount: Double(w.amountMl), unit: "ml", source: source.rawValue,
                           note: w.kind == .water ? nil : w.kind.name, createdAt: at)
    }

    static func importedWater(day: String, ml: Double, now: Int) -> LogEntryRow {
        LogEntryRow(id: "health-water-\(day)", deviceId: deviceId, item: "water", day: day, amount: ml,
                    unit: "ml", source: Source.health.rawValue, createdAt: now)
    }

    static func mood(day: String, value: Int, now: Int) -> LogEntryRow {
        LogEntryRow(id: "mood-\(day)", deviceId: deviceId, item: "mood", day: day, amount: Double(value),
                    unit: "score", source: source.rawValue, createdAt: now)
    }
}

extension Repository {

    func startLogBook() {
        CaffeineLogStore.shared.onChange = { [weak self] old, new, source in
            let day = LogBook.day
            Task { await self?.mirrorCaffeine(old: old, new: new, source: source, day: day) }
        }
        Task { await migrateToLogBookIfNeeded() }
    }

    func logEntries(from: String, to: String) async -> [LogEntryRow] {
        guard let store = await storeHandle() else { return [] }
        return (try? await store.logEntries(deviceId: LogBook.deviceId, from: from, to: to)) ?? []
    }

    func logEntries(day: String) async -> [LogEntryRow] { await logEntries(from: day, to: day) }

    private var nowSeconds: Int { Int(Date().timeIntervalSince1970) }

    func mirrorCaffeine(old: [CaffeineIntake], new: [CaffeineIntake], source: LogBook.Source, day: String? = nil) async {
        guard let store = await storeHandle() else { return }
        let oldIds = Set(old.map(\.id)), newIds = Set(new.map(\.id))
        let added = new.filter { !oldIds.contains($0.id) }.map { LogBook.entry(fromCaffeine: $0, source: source, day: day) }
        let removed = old.filter { !newIds.contains($0.id) }.map { "caffeine-\($0.id.uuidString)" }
        _ = try? await store.upsertLogEntries(added)
        _ = try? await store.deleteLogEntries(ids: removed)
        let changed = Set(added.map(\.day) + old.filter { !newIds.contains($0.id) }.map { Repository.localDayKey($0.at) })
        for day in changed { await syncLateCaffeine(day: day) }
    }

    func usualRoutine() async -> (bedtime: Int, wake: Int) {
        let now = Int(Date().timeIntervalSince1970)

        let nights = await allSleepSessions(days: 21).filter { $0.endTs <= now && $0.endTs - $0.startTs >= 3 * 3600 }
        let cal = Calendar.current
        func minute(_ ts: Int) -> Int {
            let parts = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ts)))
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        return (LogTimeline.usualMinute(nights.map { minute($0.startTs) }) ?? 23 * 60,
                LogTimeline.usualMinute(nights.map { minute($0.endTs) }) ?? 7 * 60)
    }

    func syncLateCaffeine(day: String) async {
        guard let item = LogCatalog.item(id: "lateCaffeine") else { return }
        let rows = await logEntries(day: day)
        let routine = await usualRoutine()
        let cal = Calendar.current
        let late = rows.contains { row in
            guard LogCatalog.caffeineItems.contains(row.item), let start = row.start else { return false }
            let parts = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(start)))
            return LogTimeline.isLateCaffeine(minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                                              bedtime: routine.bedtime, wake: routine.wake)
        }
        let current = rows.first { $0.item == item.id }
        if late, current == nil {
            await LogBook.$source.withValue(.auto) {
                await saveJournalAnswer(day: day, question: item.question, answeredYes: true)
            }
        } else if !late, current?.source == LogBook.Source.auto.rawValue {
            for q in item.questions { await clearJournalAnswer(day: day, question: q) }
        }
    }

    func mirrorWater(_ entry: HydrationEntry, day: String) async {

        guard entry.kind.sideItem == nil, let store = await storeHandle() else { return }
        _ = try? await store.upsertLogEntries([LogBook.entry(fromWater: entry, day: day, source: LogBook.source)])
    }

    func mirrorWaterRemoved(id: UUID) async {
        guard let store = await storeHandle() else { return }
        _ = try? await store.deleteLogEntries(ids: ["water-\(id.uuidString)"])
    }

    func mirrorWaterEdited(id: UUID, amountMl: Int) async {
        guard let store = await storeHandle(),
              var row = try? await store.logEntries(deviceId: LogBook.deviceId, ids: ["water-\(id.uuidString)"]).first
        else { return }
        guard amountMl > 0 else { _ = try? await store.deleteLogEntries(ids: [row.id]); return }
        row.amount = Double(amountMl)
        row.editedAt = nowSeconds
        _ = try? await store.upsertLogEntries([row])
    }

    func mirrorImportedWater(_ mlByDay: [String: Double]) async {
        guard let store = await storeHandle() else { return }
        let now = nowSeconds
        let keep = mlByDay.filter { $0.value > 0 }.map { LogBook.importedWater(day: $0.key, ml: $0.value, now: now) }
        let drop = mlByDay.filter { $0.value <= 0 }.map { "health-water-\($0.key)" }
        _ = try? await store.upsertLogEntries(keep)
        _ = try? await store.deleteLogEntries(ids: drop)
    }

    func mirrorMood(day: String, value: Int?) async {
        guard let store = await storeHandle() else { return }
        if let value {
            _ = try? await store.upsertLogEntries([LogBook.mood(day: day, value: value, now: nowSeconds)])
        } else {
            _ = try? await store.deleteLogEntries(ids: ["mood-\(day)"])
        }
    }

    func mirrorJournal(day: String, question: String, answeredYes: Bool, value: Double?, notes: String?) async {
        let item = LogBook.item(forQuestion: question)
        guard !LogBook.ownedElsewhere.contains(item), let store = await storeHandle() else { return }
        let now = nowSeconds
        let dayId = "j-\(day)-\(item)"
        let source = LogBook.source
        guard LogBook.countedItems.contains(item) else {
            let row = LogEntryRow(id: dayId, deviceId: LogBook.deviceId, item: item, day: day, amount: value,
                                  answer: answeredYes, source: source.rawValue, note: notes, createdAt: now,
                                  editedAt: now)
            _ = try? await store.upsertLogEntries([row])
            return
        }
        let all = (try? await store.logEntries(deviceId: LogBook.deviceId, from: day, to: day)) ?? []
        let taps = all.filter { $0.item == item && $0.answer != false }
        let target = answeredYes ? max(1, value ?? 1) : 0
        let total = taps.reduce(0) { $0 + LogBook.weight($1) }
        if target > total + 1e-9 {

            let today = day == NoopCycleDay.day()
            let row = LogEntryRow(id: UUID().uuidString, deviceId: LogBook.deviceId, item: item, day: day,
                                  start: today ? now : nil, amount: target - total == 1 ? nil : target - total,
                                  source: source.rawValue, note: notes, createdAt: now)
            _ = try? await store.upsertLogEntries([row])

            if all.contains(where: { $0.id == dayId && $0.answer == false }) {
                _ = try? await store.deleteLogEntries(ids: [dayId])
            }
        } else {
            let plan = LogBook.shrink(taps, to: target)
            _ = try? await store.deleteLogEntries(ids: plan.delete)
            _ = try? await store.upsertLogEntries(plan.rewrite)
        }
        if !answeredYes {

            let no = LogEntryRow(id: dayId, deviceId: LogBook.deviceId, item: item, day: day, answer: false,
                                 source: source.rawValue, createdAt: now, editedAt: now)
            _ = try? await store.upsertLogEntries([no])
        }
    }

    func mirrorJournalCleared(day: String, question: String) async {
        let item = LogBook.item(forQuestion: question)
        guard !LogBook.ownedElsewhere.contains(item), let store = await storeHandle() else { return }
        let rows = (try? await store.logEntries(deviceId: LogBook.deviceId, from: day, to: day)) ?? []
        _ = try? await store.deleteLogEntries(ids: rows.filter { $0.item == item && $0.source != LogBook.Source.health.rawValue }.map(\.id))
    }

    func migrateToLogBookIfNeeded(defaults: UserDefaults = .standard) async {
        guard !defaults.bool(forKey: LogBook.migratedKey), let store = await storeHandle() else { return }
        let now = nowSeconds
        let today = Repository.localDayKey(Date())
        var rows: [LogEntryRow] = []

        let journal = (try? await store.journalEntries(deviceId: Self.journalDeviceId, from: "1970-01-01", to: today)) ?? []
        rows += journal.flatMap { LogBook.entries(fromJournal: $0, now: now) }

        let caffeine = CaffeineLogStore.shared.intakes
        rows += caffeine.map { LogBook.entry(fromCaffeine: $0, source: .migration) }

        let cupsByDay = Dictionary(grouping: caffeine.filter { !$0.isImported }, by: { Repository.localDayKey($0.at) })
        for j in journal where j.question == "Coffee" && j.answeredYes {
            let missing = Int((j.numericValue ?? 1).rounded()) - (cupsByDay[j.day]?.count ?? 0)
            guard missing > 0 else { continue }
            rows.append(LogEntryRow(id: "m-coffee-\(j.day)", deviceId: LogBook.deviceId, item: "coffee", day: j.day,
                                    amount: missing == 1 ? nil : Double(missing), unit: missing == 1 ? nil : "cups",
                                    source: LogBook.Source.migration.rawValue, createdAt: now))
        }

        for (day, entries) in allHydrationEntryDays() {
            rows += entries.filter { $0.kind.sideItem == nil }.map { LogBook.entry(fromWater: $0, day: day, source: .migration) }

            let banked = await hydrationManualTotal(day: day)
            let listed = HydrationEntries.total(entries)
            if banked - listed > 0.5 {
                rows.append(LogEntryRow(id: "m-water-\(day)", deviceId: LogBook.deviceId, item: "water", day: day,
                                        amount: banked - listed, unit: "ml",
                                        source: LogBook.Source.migration.rawValue, createdAt: now))
            }
        }
        let imported = (try? await store.metricSeries(deviceId: HydrationStore.sourceId, key: HydrationStore.importedKey,
                                                      from: "1970-01-01", to: today)) ?? []
        rows += imported.filter { $0.value > 0 }.map { LogBook.importedWater(day: $0.day, ml: $0.value, now: now) }

        for point in await moodSeries() {
            var row = LogBook.mood(day: point.day, value: Int(point.value.rounded()), now: now)
            row.source = LogBook.Source.migration.rawValue
            rows.append(row)
        }

        guard (try? await store.upsertLogEntries(rows)) != nil else { return }
        defaults.set(true, forKey: LogBook.migratedKey)
        #if DEBUG
        let problems = await logBookParity(days: 4000, defaults: defaults)
        print("[LogBook] copied \(rows.count) entries; parity \(problems.isEmpty ? "ok" : "\(problems.count) mismatches: \(problems.prefix(10))")")
        #endif
    }

    func allHydrationEntryDays() -> [(String, [HydrationEntry])] {
        UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(HydrationStore.entriesKeyPrefix) }
            .map { String($0.dropFirst(HydrationStore.entriesKeyPrefix.count)) }
            .sorted()
            .map { ($0, hydrationEntries(day: $0)) }
            .filter { !$0.1.isEmpty }
    }

    func logBookParity(days: Int = 60, defaults: UserDefaults = .standard) async -> [String] {
        guard let store = await storeHandle() else { return ["no store"] }
        let today = Repository.localDayKey(Date())
        let from = Repository.localDayKey(Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date())
        let log = (try? await store.logEntries(deviceId: LogBook.deviceId, from: from, to: today)) ?? []
        let byDayItem = Dictionary(grouping: log, by: { "\($0.day)|\($0.item)" })
        var problems: [String] = []

        let journal = (try? await store.journalEntries(deviceId: Self.journalDeviceId, from: from, to: today)) ?? []
        for j in journal {
            let item = LogBook.item(forQuestion: j.question)
            guard !LogBook.ownedElsewhere.contains(item) else { continue }
            let rows = byDayItem["\(j.day)|\(item)"] ?? []
            if LogBook.countedItems.contains(item) {
                let total = rows.filter { $0.answer != false }.reduce(0) { $0 + LogBook.weight($1) }
                let want = j.answeredYes ? max(1, j.numericValue ?? 1) : 0
                if abs(total - want) > 1e-6 { problems.append("\(j.day) \(item): journal \(want), log \(total)") }
                if !j.answeredYes, !rows.contains(where: { $0.answer == false }) { problems.append("\(j.day) \(item): no missing") }
            } else if rows.first?.answer != j.answeredYes || rows.first?.amount != j.numericValue {
                problems.append("\(j.day) \(item): journal \(j.answeredYes)/\(j.numericValue.map { "\($0)" } ?? "-"), log \(rows.first.map { "\($0.answer.map { "\($0)" } ?? "-")/\($0.amount.map { "\($0)" } ?? "-")" } ?? "none")")
            }
        }

        let ids = Set(log.map(\.id))
        for c in CaffeineLogStore.shared.intakes where !ids.contains("caffeine-\(c.id.uuidString)") {
            problems.append("caffeine \(c.at) missing")
        }

        for (day, entries) in allHydrationEntryDays() where day >= from {
            let logged = (byDayItem["\(day)|water"] ?? []).filter { $0.source != LogBook.Source.health.rawValue }
                .reduce(0) { $0 + ($1.amount ?? 0) }
            let banked = await hydrationManualTotal(day: day)
            if abs(logged - max(banked, HydrationEntries.total(entries))) > 0.5 {
                problems.append("\(day) water: store \(banked) ml, log \(logged) ml")
            }
        }

        let moods = await moodSeries(days: days + 1)
        for point in moods where point.day >= from {
            if byDayItem["\(point.day)|mood"]?.first?.amount != point.value.rounded() {
                problems.append("\(point.day) mood: store \(point.value), log missing")
            }
        }
        return problems
    }
}

extension Repository {

    private func question(forItem id: String) -> String {
        LogCatalog.item(id: id)?.question ?? String(id.dropFirst(id.hasPrefix("q:") ? 2 : 0))
    }

    private func questions(forItem id: String) -> [String] {
        LogCatalog.item(id: id)?.questions.nilIfEmpty ?? [question(forItem: id)]
    }

    private func dayRows(_ day: String, item: String) async -> [LogEntryRow] {
        await logEntries(day: day).filter { $0.item == item }
    }

    @discardableResult
    func addLogEntry(item: String, day: String, start: Int?, end: Int? = nil, amount: Double? = nil, unit: String? = nil,
                     answer: Bool? = nil, note: String? = nil, source: LogBook.Source = .sheet,
                     creditWater: Bool = true) async -> [LogEntryRow] {
        FastLog.invalidate()

        if item == FastLog.item {
            let at = start.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
            return await startFast(day: day, start: at, source: source).map { [$0] } ?? []
        }
        let rows = await addLogRows(item: item, day: day, start: start, end: end, amount: amount, unit: unit,
                                    answer: answer, note: note, source: source)
        await noteTallyChange(item)
        guard creditWater, !rows.isEmpty, answer != false,
              let credit = LogBook.drinkCredit(item: item, amount: amount, unit: unit, note: note) else { return rows }
        let at = rows.first?.start.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
        await logHydration(amountMl: credit.ml, day: day, at: at, drink: credit.drink)
        return rows
    }

    private func noteTallyChange(_ item: String) async {
        guard Tally.isTally(item) else { return }
        await MainActor.run { NotificationCenter.default.post(name: .noopTallyChanged, object: nil) }
    }

    private func deletePairedWater(_ row: LogEntryRow) async {
        guard let credit = LogBook.drinkCredit(item: row.item, amount: row.amount, unit: row.unit, note: row.note),
              let start = row.start else { return }
        let match = hydrationEntries(day: row.day).last {
            $0.kind == credit.drink && abs($0.loggedAt.timeIntervalSince1970 - Double(start)) < 2
        }
        if let match { await deleteHydrationEntry(id: match.id, day: row.day) }
    }

    private func addLogRows(item: String, day: String, start: Int?, end: Int?, amount: Double?, unit: String?,
                            answer: Bool?, note: String?, source: LogBook.Source) async -> [LogEntryRow] {
        await LogBook.$source.withValue(source) { () -> [LogEntryRow] in
            guard let store = await storeHandle() else { return [] }
            let before = Set(await dayRows(day, item: item).map(\.id))
            let at = start.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            switch item {
            case "coffee":
                if let at {
                    let old = CaffeineLogStore.shared.intakes
                    LogBook.$day.withValue(day) { CaffeineLogStore.shared.log(at: at, mg: unit == "mg" ? amount : nil) }
                    let now = CaffeineLogStore.shared.intakes
                    await mirrorCaffeine(old: old, new: now, source: source, day: day)
                    await syncOwnedJournal(day: day, item: item)
                    let oldIds = Set(old.map(\.id))
                    return now.filter { !oldIds.contains($0.id) }.map { LogBook.entry(fromCaffeine: $0, source: source, day: day) }
                } else {
                    let row = LogEntryRow(id: "m-coffee-\(UUID().uuidString)", deviceId: LogBook.deviceId, item: item, day: day,
                                          amount: amount, unit: unit, source: source.rawValue, createdAt: Int(Date().timeIntervalSince1970))
                    _ = try? await store.upsertLogEntries([row])
                    return [row]
                }
            case "weight":
                guard let amount, let start else { return [] }

                let body = BodyMeasurementRow(id: "body-weight-\(start)", deviceId: deviceId, ts: start, kind: .weight, value: amount)
                _ = try? await store.upsertBodyMeasurements([body])
                await MainActor.run { NotificationCenter.default.post(name: .noopWeightRecorded, object: nil) }
                let row = LogEntryRow(id: "m-weight-\(start)", deviceId: LogBook.deviceId, item: item, day: day, start: start,
                                      amount: amount, unit: "kg", source: source.rawValue, createdAt: Int(Date().timeIntervalSince1970))
                _ = try? await store.upsertLogEntries([row])
                return [row]
            case "water":
                await logHydration(amountMl: Int((amount ?? 250).rounded()), day: day, at: at ?? Date())
            case "mood":
                await saveMood(day: day, value: Int((amount ?? 3).rounded()))
            case let id where Tally.isTally(id):

                guard let amount, amount > 0 else { return [] }
                let row = LogEntryRow(id: "m-tally-\(UUID().uuidString)", deviceId: LogBook.deviceId, item: item, day: day,
                                      start: start ?? Int(Date().timeIntervalSince1970), end: end, amount: amount, unit: unit,
                                      source: source.rawValue, note: note, createdAt: Int(Date().timeIntervalSince1970))
                _ = try? await store.upsertLogEntries([row])
                return [row]
            default:
                let q = question(forItem: item)
                let kind = LogCatalog.item(id: item)?.kind
                if LogBook.countedItems.contains(item) || kind == .count || (answer == nil && amount != nil) {
                    let total = await dayRows(day, item: item).filter { $0.answer != false }.reduce(0) { $0 + LogBook.weight($1) }
                    await saveJournalNumeric(day: day, question: q, value: total + (amount ?? 1), notes: note)
                } else if let start, await dayRows(day, item: item).contains(where: { $0.answer == true && $0.start != nil }) {

                    let row = LogEntryRow(id: UUID().uuidString, deviceId: LogBook.deviceId, item: item, day: day, start: start,
                                          end: end, answer: true, source: source.rawValue, note: note, createdAt: Int(Date().timeIntervalSince1970))
                    _ = try? await store.upsertLogEntries([row])
                    return [row]
                } else {
                    await saveJournalAnswer(day: day, question: q, answeredYes: answer ?? true, notes: note)
                }
            }

            let fresh = await dayRows(day, item: item).filter {
                !before.contains($0.id) || ($0.id.hasPrefix("j-") && $0.start == nil)
            }
            let stamped = fresh.map { row -> LogEntryRow in
                var r = row
                r.start = start
                r.end = end
                return r
            }
            _ = try? await store.upsertLogEntries(stamped)
            if LogCatalog.caffeineItems.contains(item) { await syncLateCaffeine(day: day) }
            await syncOwnedJournal(day: day, item: item)
            return stamped
        }
    }

    func resyncCoffeeJournal(day: String) async { await syncOwnedJournal(day: day, item: "coffee") }

    private func syncOwnedJournal(day: String, item: String) async {
        guard LogBook.ownedElsewhere.contains(item) else { return }
        let n = await dayRows(day, item: item).filter { $0.source != LogBook.Source.health.rawValue }
            .reduce(0) { $0 + (item == "water" ? 1 : LogBook.weight($1)) }
        let question = question(forItem: item)
        if n > 0 {
            await saveJournalNumeric(day: day, question: question, value: n)
        } else {
            await clearJournalAnswer(day: day, question: question)
        }
    }

    @discardableResult
    func deleteLogEntry(_ row: LogEntryRow) async -> Bool {
        FastLog.invalidate()
        defer { Task { await noteTallyChange(row.item) } }
        guard row.source != LogBook.Source.health.rawValue, let store = await storeHandle() else { return false }
        await deletePairedWater(row)
        if row.id.hasPrefix("water-"), let id = UUID(uuidString: String(row.id.dropFirst(6))) {
            await deleteHydrationEntry(id: id, day: row.day)
        } else if row.id.hasPrefix("caffeine-"), let id = UUID(uuidString: String(row.id.dropFirst(9))) {
            CaffeineLogStore.shared.remove(id)
            _ = try? await store.deleteLogEntries(ids: [row.id])
        } else if row.item == "mood" {
            await clearMood(day: row.day)
        } else if row.id.hasPrefix("m-") {
            _ = try? await store.deleteLogEntries(ids: [row.id])
            if row.item == FoodLog.item { await deleteFoodDetails(id: row.id) }
            if row.item == "weight", let start = row.start { _ = try? await store.deleteBodyMeasurement(id: "body-weight-\(start)") }
        } else {
            _ = try? await store.deleteLogEntries(ids: [row.id])
            let others = await dayRows(row.day, item: row.item).filter { $0.answer != false }
            let left = others.reduce(0) { $0 + LogBook.weight($1) }
            if row.answer == true, !others.isEmpty {

                if !others.contains(where: { $0.id == row.id }), row.id.hasPrefix("j-"), var heir = others.first {
                    _ = try? await store.deleteLogEntries(ids: [heir.id])
                    heir = LogEntryRow(id: row.id, deviceId: heir.deviceId, item: heir.item, day: heir.day, start: heir.start,
                                       amount: heir.amount, unit: heir.unit, answer: heir.answer, source: heir.source,
                                       note: heir.note, createdAt: heir.createdAt, editedAt: heir.editedAt)
                    _ = try? await store.upsertLogEntries([heir])
                }
            } else if left > 0, row.answer == nil {
                await saveJournalNumeric(day: row.day, question: question(forItem: row.item), value: left)
            } else {
                for q in questions(forItem: row.item) { await clearJournalAnswer(day: row.day, question: q) }
            }
        }
        if LogCatalog.caffeineItems.contains(row.item) { await syncLateCaffeine(day: row.day) }
        await syncOwnedJournal(day: row.day, item: row.item)
        return true
    }

    func updateLogEntry(_ row: LogEntryRow, start: Int?, end: Int?, amount: Double?, note: String?) async {
        FastLog.invalidate()
        defer { Task { await noteTallyChange(row.item) } }
        guard row.source != LogBook.Source.health.rawValue, let store = await storeHandle() else { return }
        var next = row
        next.start = start
        next.end = start.flatMap { from in end.flatMap { $0 > from ? $0 : nil } }
        next.amount = amount
        next.note = note
        next.editedAt = Int(Date().timeIntervalSince1970)
        let at = start.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        if row.id.hasPrefix("water-"), let id = UUID(uuidString: String(row.id.dropFirst(6))) {
            if amount != row.amount, let amount { await updateHydrationEntry(id: id, amountMl: Int(amount.rounded()), day: row.day) }
            if let at { retimeHydrationEntry(id: id, at: at, day: row.day) }
        } else if row.id.hasPrefix("caffeine-"), let id = UUID(uuidString: String(row.id.dropFirst(9))), let at {
            CaffeineLogStore.shared.update(id, at: at, mg: amount)
        }
        _ = try? await store.upsertLogEntries([next])
        if amount != row.amount, !row.id.hasPrefix("water-"), !row.id.hasPrefix("caffeine-"), !row.id.hasPrefix("m-"), row.item != "mood" {
            let total = await dayRows(row.day, item: row.item).filter { $0.answer != false }.reduce(0) { $0 + LogBook.weight($1) }
            await saveJournalNumeric(day: row.day, question: question(forItem: row.item), value: total)
        }
        if row.item == "mood", let amount { await saveMood(day: row.day, value: Int(amount.rounded())) }
        if LogCatalog.caffeineItems.contains(row.item) { await syncLateCaffeine(day: row.day) }

        if row.item == FoodLog.item, var food = await food(for: row) {
            if let amount, let old = row.amount, old > 0, abs(amount - old) > 0.5 {
                food.nutrients = food.nutrients.scaled(by: amount / old)
                food.servings *= amount / old
                food.grams = food.grams.map { $0 * amount / old }
            }
            if let note, !note.trimmingCharacters(in: .whitespaces).isEmpty { food.name = note }
            _ = try? await store.upsertFoodLogs([food])
            FoodLog.changed()
        }
    }

    func copyLogEntry(_ row: LogEntryRow, to day: String, start: Int?) async {
        defer { Task { await noteTallyChange(row.item) } }
        if row.item == FoodLog.item {
            guard let food = await food(for: row) else { return }
            await addFood(FoodDraft(name: food.name, brand: food.brand, serving: food.serving, servings: food.servings,
                                    grams: food.grams, nutrients: food.nutrients, source: food.source,
                                    barcode: food.barcode, foodId: food.foodId), day: day, start: start, source: .copy)
            return
        }
        await addLogEntry(item: row.item, day: day, start: start,
                          end: row.end.flatMap { end in row.start.flatMap { from in start.map { $0 + end - from } } },
                          amount: row.amount, unit: row.unit, answer: row.answer, note: row.note, source: .copy)
    }
}

private extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

enum LogTimeline {
    struct Span: Identifiable, Equatable {
        enum Kind { case sleep, workout }
        let id: String
        let kind: Kind
        let title: String
        let symbol: String
        let start: Int
        let end: Int

        var began: Int?

        var detail: String?
        var stages: [Stage] = []

        var sport: String?

        var strength = false

        struct Stage: Equatable, Decodable {
            let start: Int
            let end: Int
            let stage: String
        }

        var duration: Int { end - (began ?? start) }
    }

    struct Total: Equatable {
        let item: String
        let value: String?
    }

    enum Node: Identifiable, Equatable {
        case entry(LogEntryRow)
        case cluster([LogEntryRow])

        case meal([LogEntryRow])
        case span(Span)

        case plan(String, Int, Int)

        case hour(Int)
        case now(Int)

        case ahead(String, Int)

        var id: String {
            switch self {
            case .entry(let r): r.id
            case .cluster(let rows): "cluster-" + (rows.first?.id ?? "")
            case .meal(let rows): "meal-" + (rows.first?.id ?? "")
            case .span(let s): s.id
            case .plan(let id, _, _): "plan-\(id)"
            case .hour(let ts): "hour-\(ts)"
            case .now: "now"
            case .ahead(let kind, _): "ahead-\(kind)"
            }
        }

        var time: Int {
            switch self {
            case .entry(let r): r.start ?? 0
            case .cluster(let rows): rows.first?.start ?? 0
            case .meal(let rows): rows.first?.start ?? 0
            case .span(let s): s.start
            case .plan(_, let start, _): start
            case .hour(let ts): ts
            case .now(let t): t
            case .ahead(_, let t): t
            }
        }
    }

    static let clusterWindow = 30 * 60

    static let mealWindow = 45 * 60

    static func shelf(_ rows: [LogEntryRow]) -> [LogEntryRow] {
        rows.filter { $0.start == nil && $0.answer != false && !LogCatalog.automatic.contains($0.item) }
    }

    static func nodes(rows: [LogEntryRow], spans: [Span], now: Int?, dayStart: Int? = nil,
                      plans: [(id: String, start: Int, end: Int)] = [], ahead: [(kind: String, at: Int)] = []) -> [Node] {
        let all = rows.filter { $0.start != nil && $0.answer != false }.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
        let foods = all.filter { $0.item == FoodLog.item }
        let timed = all.filter { $0.item != FoodLog.item }
        var events: [(time: Int, end: Int, node: Node)] = []

        var meal: [LogEntryRow] = []
        for food in foods {
            if let last = meal.last?.start, (food.start ?? 0) - last > mealWindow {
                events.append((meal[0].start ?? 0, last, .meal(meal)))
                meal = []
            }
            meal.append(food)
        }
        if let first = meal.first?.start, let last = meal.last?.start { events.append((first, last, .meal(meal))) }
        var run: [LogEntryRow] = []
        func flush() {
            guard let first = run.first?.start, let last = run.last?.start else { return }
            events.append((first, last, run.count == 1 ? .entry(run[0]) : .cluster(run)))
            run = []
        }
        for row in timed {

            if let start = row.start, let end = row.end, end > start {
                flush()
                events.append((start, end, .entry(row)))
                continue
            }
            if let last = run.last?.start, (row.start ?? 0) - last > clusterWindow { flush() }
            run.append(row)
        }
        flush()
        events += spans.map { ($0.start, $0.end, .span($0)) }
        events += plans.map { ($0.start, $0.end, .plan($0.id, $0.start, $0.end)) }
        if let now { events.append((now, now, .now(now))) }
        events += ahead.map { ($0.at, $0.at, .ahead($0.kind, $0.at)) }
        if let dayStart {
            let first = events.map(\.time).min().map { ($0 - dayStart) / 3600 } ?? 6
            let taken = events
            for hour in max(0, min(first, 6))...23 {
                let from = dayStart + hour * 3600, to = from + 3600
                if !taken.contains(where: { $0.time < to && $0.end >= from }) {
                    events.append((from, from, .hour(from)))
                }
            }
        }
        return events.sorted { $0.time < $1.time }.map(\.node)
    }

    static let kitchenLead = 3 * 3600

    static func ahead(bedtime: Int, dayStart: Int, now: Int, eats: Bool, windowEnd: Int? = nil, windowMinutes: Int = 8 * 60) -> [(kind: String, at: Int)] {
        let bed = dayStart + (bedtime < 12 * 60 ? bedtime + 1440 : bedtime) * 60
        var out: [(kind: String, at: Int)] = []
        let closes = windowEnd.map { dayStart + $0 * 60 } ?? bed - kitchenLead
        if eats, let windowEnd {
            let opens = dayStart + (windowEnd - windowMinutes) * 60
            if opens > now { out.append(("window", opens)) }
        }
        if eats, closes > now { out.append(("kitchen", closes)) }
        if bed > now { out.append(("bedtime", bed)) }
        return out
    }

    static func nodeID(at ts: Int, in nodes: [Node]) -> String? {
        (nodes.last { $0.time <= ts } ?? nodes.first)?.id
    }

    static func usualMinute(_ minutes: [Int]) -> Int? {
        guard !minutes.isEmpty else { return nil }
        let angles = minutes.map { Double($0) / 1440 * 2 * .pi }
        let mean = atan2(angles.map { sin($0) }.reduce(0, +), angles.map { cos($0) }.reduce(0, +))
        let minute = Int((mean / (2 * .pi) * 1440).rounded())
        return ((minute % 1440) + 1440) % 1440
    }

    static let lateCaffeineLead = 8 * 60

    static func isLateCaffeine(minute: Int, bedtime: Int, wake: Int) -> Bool {
        let from = ((bedtime - lateCaffeineLead) % 1440 + 1440) % 1440
        let span = ((wake - from) % 1440 + 1440) % 1440
        let at = ((minute - from) % 1440 + 1440) % 1440
        return at < span
    }

    static func stacks(_ rows: [LogEntryRow]) -> [[LogEntryRow]] {
        var out: [[LogEntryRow]] = []
        for row in rows {
            if let at = out.firstIndex(where: {
                let f = $0[0]
                return f.item == row.item && f.amount == row.amount && f.unit == row.unit && f.note == row.note
                    && f.end == nil && row.end == nil
            }) {
                out[at].append(row)
            } else {
                out.append([row])
            }
        }
        return out
    }

    static func totals(_ rows: [LogEntryRow]) -> [Total] {
        var order: [String] = []
        var groups: [String: [LogEntryRow]] = [:]
        for r in rows {
            if groups[r.item] == nil { order.append(r.item) }
            groups[r.item, default: []].append(r)
        }
        return order.map { item in
            let group = groups[item] ?? []
            if let unit = group.first?.unit, unit == "ml" || unit == "mg" {
                return Total(item: item, value: "\(Int(group.reduce(0) { $0 + ($1.amount ?? 0) }.rounded())) \(unit)")
            }

            if group.first?.unit == "kcal" {
                return Total(item: item, value: "\(Int(group.reduce(0) { $0 + ($1.amount ?? 0) }.rounded()).formatted()) kcal")
            }
            let n = Int(group.reduce(0) { $0 + LogBook.weight($1) }.rounded())
            return Total(item: item, value: n > 1 ? "\(n)" : nil)
        }
    }

    static func summary(_ rows: [LogEntryRow], name: (String) -> String) -> String {
        totals(rows).map { t in t.value.map { "\(name(t.item)) \($0)" } ?? name(t.item) }.joined(separator: " · ")
    }

    static func hoursMinutes(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        return minutes >= 60 ? String(localized: "\(minutes / 60)h \(minutes % 60)m") : String(localized: "\(minutes)m")
    }

    static func headline(rows: [LogEntryRow], spans: [Span]) -> String {
        var parts: [String] = []
        let asleep = spans.filter { $0.kind == .sleep }.reduce(0) { $0 + $1.duration }
        if asleep > 0 { parts.append("\(hoursMinutes(asleep)) asleep") }
        let trained = spans.filter { $0.kind == .workout }.reduce(0) { $0 + $1.duration }
        if trained > 0 { parts.append(String(localized: "\(hoursMinutes(trained)) trained")) }
        let done = rows.filter { $0.answer != false }
        let water = done.filter { $0.item == "water" }.reduce(0) { $0 + ($1.amount ?? 0) }
        if water > 0 { parts.append(String(localized: "\(Int(water.rounded())) ml water")) }
        let cups = done.filter { $0.item == "coffee" }.count
        if cups > 0 { parts.append(cups == 1 ? "1 coffee" : String(localized: "\(cups) coffees")) }
        let others = done.filter { $0.item != "water" && $0.item != "coffee" && !LogCatalog.automatic.contains($0.item) }.count
        if others > 0 { parts.append(parts.isEmpty ? String(localized: "\(others) logged") : String(localized: "\(others) more")) }
        return parts.joined(separator: " · ")
    }

    static let starterUsuals = ["water", "coffee", "meal", "tea", "magnesium", "sauna", "stretching", "nap"]

    static func dock(pinned: [String], learned: [String], limit: Int = 8) -> [String] {
        var out: [String] = []

        for id in pinned + ["water"] + learned where !out.contains(id) && id != "weight" && fitsTile(id) { out.append(id) }
        return Array(out.prefix(limit))
    }

    static func fitsTile(_ id: String) -> Bool {
        guard id.hasPrefix("q:") else { return true }
        let name = id.dropFirst(2)
        return name.split(separator: " ").count < 4 && !name.contains(where: \.isNumber)
    }

    static func moment(at ts: Int, rows: [LogEntryRow], spans: [Span], name: (String) -> String) -> String {
        let near = rows.filter { row in
            guard let start = row.start, row.answer != false else { return false }
            return abs(start - ts) <= 15 * 60
        }
        if !near.isEmpty { return summary(near, name: name) }
        return spans.first { $0.start <= ts && ts <= $0.end }?.title ?? ""
    }

    static func stages(json: String?) -> [Span.Stage] {
        guard let data = json?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([Span.Stage].self, from: data)) ?? []
    }
}
