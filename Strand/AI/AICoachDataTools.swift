import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport
import StrandDesign

extension AICoachEngine {

    func handlePlotMetric(metric: String, days: Int) async -> String {
        guard let art = await chartArtifact(metric: metric, days: days) else {
            return "No data available to plot \"\(metric)\"."
        }
        pendingCharts.append(art)
        return "Displayed a chart of \(art.title) over the last \(art.points.count) days for the user."
    }

    func flushPendingCharts() {
        for art in pendingCharts {
            let id = UUID()
            appendMessage(ChatMessage(id: id, role: .assistant, text: ""))
            chartsByMessage[id] = art

            if let cid = activeConversationID,
               let idx = conversations.firstIndex(where: { $0.id == cid }) {
                conversations[idx].charts[id.uuidString] = CoachChartSnapshot(art)
            }
        }
        pendingCharts.removeAll()
    }

    func discardPendingCharts() { pendingCharts.removeAll() }

    var extraWeightReadings: (() async -> [(date: Date, kg: Double)])? {
        get { Self.weightHook }
        set { Self.weightHook = newValue }
    }
    private static var weightHook: (() async -> [(date: Date, kg: Double)])?

    func weightReadings() async -> [(date: Date, kg: Double)] {
        if let extra = extraWeightReadings { return await extra() }
        guard let store = await repo.storeHandle(),
              let rows = try? await store.bodyMeasurements(deviceId: repo.deviceId) else { return [] }
        return rows.filter { $0.kind == .weight }
            .map { (date: Date(timeIntervalSince1970: TimeInterval($0.ts)), kg: $0.value) }
    }

    private func chartArtifact(metric rawMetric: String, days: Int) async -> CoachChartArtifact? {
        let n = max(7, min(days, 3_650))
        let recent = Array(repo.days.suffix(n))

        func series(_ extract: (DailyMetric) -> Double?) -> [TrendPoint] {
            recent.compactMap { d in
                guard let v = extract(d), let date = Self.parseDay(d.day) else { return nil }
                return TrendPoint(date: date, value: v)
            }
        }

        let title: String
        let points: [TrendPoint]
        let range: ClosedRange<Double>
        let kind: CoachChartArtifact.Kind

        switch rawMetric.lowercased() {
        case "weight", "body_weight", "weight_kg":
            let cutoff = Calendar.current.date(byAdding: .day, value: -n, to: Date()) ?? .distantPast
            let rows = await weightReadings().filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
            title = "Weight"; kind = .weight
            points = rows.map { TrendPoint(date: $0.date, value: $0.kg) }
            range = Self.paddedRange(points.map(\.value), pad: 1)
        case "charge", "recovery", "readiness":
            title = "Charge (recovery)"; points = series { $0.recovery }; range = 0...100; kind = .charge
        case "effort", "strain":
            title = "Effort (strain)"; points = series { $0.strain }; range = 0...21; kind = .effort
        case "hrv":
            title = "HRV"; points = series { $0.avgHrv }; kind = .hrv
            range = Self.paddedRange(points.map(\.value), pad: 5)
        case "rhr", "resting", "restinghr":
            title = "Resting HR"; points = series { $0.restingHr.map(Double.init) }; kind = .rhr
            range = Self.paddedRange(points.map(\.value), pad: 5)
        case "sleep", "rest":
            title = "Sleep"; points = series { $0.totalSleepMin.map { $0 / 60 } }; range = 0...12; kind = .sleep
        default:
            guard await repo.availableKeys(source: Repository.whoopSource).contains(rawMetric) else { return nil }
            let rows = await repo.series(key: rawMetric, source: Repository.whoopSource, days: n)
            title = Self.humanizeMetricKey(rawMetric)
            points = rows.compactMap { row in Self.parseDay(row.day).map { TrendPoint(date: $0, value: row.value) } }
            let vals = points.map(\.value)
            let span = (vals.max() ?? 0) - (vals.min() ?? 0)
            range = Self.paddedRange(vals, pad: max(span * 0.1, 0.5))
            kind = .other
        }

        guard points.count >= 2 else { return nil }
        return CoachChartArtifact(title: title, points: points, valueRange: range, kind: kind)
    }

    static func humanizeMetricKey(_ key: String) -> String {
        key.split(separator: "_")
            .map { $0.isEmpty ? "" : $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func paddedRange(_ vals: [Double], pad: Double) -> ClosedRange<Double> {
        guard let lo = vals.min(), let hi = vals.max() else { return 0...100 }
        let a = lo - pad
        let b = hi + pad
        return a < b ? a...b : a...(a + 1)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static func parseDay(_ s: String) -> Date? { dayFormatter.date(from: s) }

    private static let localDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func normalizedDay(_ raw: String?, today: String = NoopCycleDay.day(for: Date())) -> String {
        let word = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if word == "yesterday", let day = NoopCycleDay.date(today),
           let before = Calendar.current.date(byAdding: .day, value: -1, to: day) {
            return localDayFormatter.string(from: before)
        }

        if word.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
           NoopCycleDay.date(word) != nil {
            return word
        }
        return today
    }

    func logCaffeineTool(mg: Double?, minutesAgo: Int) -> String {
        let mins = max(0, min(minutesAgo, 24 * 60))
        let at = Date().addingTimeInterval(-Double(mins) * 60)
        LogBook.$source.withValue(.svea) { CaffeineLogStore.shared.log(at: at, mg: mg) }
        let time = DateFormatter.localizedString(from: at, dateStyle: .none, timeStyle: .short)
        let amount = mg.map { "\(Int($0.rounded())) mg" } ?? "an unspecified amount of"
        return "Logged \(amount) caffeine at \(time). It appears in the app's Caffeine card, where the user can correct or remove it."
    }

    func logFastTool(action: String, minutesAgo: Int) async -> String {
        let at = Date().addingTimeInterval(-Double(max(0, min(minutesAgo, 24 * 60))) * 60)
        let rule = NutritionGoals.load().fastRule
        let time = DateFormatter.localizedString(from: at, dateStyle: .none, timeStyle: .short)
        switch action.lowercased() {
        case "start":
            if let running = await repo.currentFast(rule: rule) {
                return "A fast is already running, \(Int(running.hours(now: Int(Date().timeIntervalSince1970)).rounded())) h so far. Nothing was started."
            }
            let started = await LogBook.$source.withValue(.svea) {
                await repo.startFast(day: Repository.localDayKey(at), start: at, source: .svea)
            }
            return started == nil ? "The fast could not be started." : "Started a fast at \(time). It shows on the fasting card, where the user can change or end it."
        case "end":
            guard let running = await repo.currentFast(rule: rule) else { return "No fast is running. Nothing was ended." }
            guard let row = running.row else {
                return "This fast comes from the food log, so it ends with the next food they log; nothing to end by hand."
            }
            await LogBook.$source.withValue(.svea) { await repo.endFast(row, at: at) }
            return "Ended the fast at \(time), after \(Int((Double(Int(at.timeIntervalSince1970) - running.start) / 3600).rounded())) h."
        default:
            return "action must be start or end. Nothing was changed."
        }
    }

    func logJournalTool(behavior: String, answeredYes: Bool?, value: Double?, day rawDay: String?) async -> String {
        let name = behavior.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "No behaviour name given — nothing was logged." }
        let day = Self.normalizedDay(rawDay)
        if let value, value.isFinite {
            JournalCatalogStore().addCustom(name, kind: .numeric(unitLabel: nil))
            await LogBook.$source.withValue(.svea) { await repo.saveJournalNumeric(day: day, question: name, value: value) }
            return "Logged \(name) = \(value) for \(day) in the user's journal."
        }
        let yes = answeredYes ?? true

        if let item = LogCatalog.resolve(name) {
            await LogBook.$source.withValue(.svea) { await repo.saveJournalAnswer(day: day, question: item.question, answeredYes: yes) }
            return "Logged \(item.name): \(yes ? "yes" : "no") for \(day) in the user's journal."
        }
        JournalCatalogStore().addCustom(name, kind: .bool)
        await LogBook.$source.withValue(.svea) { await repo.saveJournalAnswer(day: day, question: name, answeredYes: yes) }
        return "Logged \(name): \(yes ? "yes" : "no") for \(day) in the user's journal."
    }

    func logLabMarkerTool(marker: String, value: Double?, unit: String, day rawDay: String?) async -> String {
        let name = marker.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let value, value.isFinite else {
            return "Need a marker name and a numeric value — nothing was logged."
        }
        guard let store = await repo.storeHandle() else { return "Couldn't open the local store." }
        let day = Self.normalizedDay(rawDay)
        let epoch = LabBookFormat.noonEpoch(day)

        let key = name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let row = LabMarkerRow(
            id: "\(key)-\(epoch)-\(UUID().uuidString.prefix(8))",
            deviceId: repo.deviceId,
            markerKey: key,
            category: LabMarkerCategory.other.rawValue,
            day: day,
            takenAt: epoch,
            value: value,
            valueText: nil,
            unit: unit.trimmingCharacters(in: .whitespacesAndNewlines),
            source: "coach-chat",
            note: nil,
            referenceText: nil
        )
        do {
            _ = try await store.upsertLabMarkers([row])
            await repo.refresh()
            let unitPart = row.unit.isEmpty ? "" : " \(row.unit)"
            return "Logged \(name): \(value)\(unitPart) for \(day) in the user's Lab Book."
        } catch {
            return "Couldn't save the marker: \(error.localizedDescription)"
        }
    }

    func myLogsTool(kind: String, days: Int, onlySensitive: Bool = false) async -> String {
        switch kind.lowercased() {
        case "caffeine":
            let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
            let recent = CaffeineLogStore.shared.intakes.filter { $0.at >= cutoff }
            let estimate = CaffeineLogStore.shared.estimate()
            guard !recent.isEmpty else { return "No caffeine logged in the last \(days) days." }
            var lines = ["CAFFEINE LOG (newest first, last \(days) days):"]
            for i in recent.prefix(30) {
                let when = DateFormatter.localizedString(from: i.at, dateStyle: .short, timeStyle: .short)
                let amount = i.mg.map { "\(Int($0.rounded())) mg" } ?? "unspecified amount"
                lines.append("  • \(when): \(amount)")
            }
            if estimate.hasActive {
                let mg = estimate.totalRemainingMg.map { " (~\(Int($0.rounded())) mg)" } ?? ""
                lines.append("Still active now: \(estimate.activeIntakeCount) intake(s)\(mg).")
            } else {
                lines.append("Nothing estimated still active right now.")
            }
            return lines.joined(separator: "\n")

        case "journal":
            let cutoffDay = Repository.localDayKey(Date().addingTimeInterval(-Double(days) * 86_400))
            let entries = (await repo.journalEntries()).filter {
                $0.day >= cutoffDay
                    && (onlySensitive == CoachSensitiveJournalPolicy.isSensitive(label: $0.question))
            }
                .sorted { $0.day > $1.day }
            guard !entries.isEmpty else {
                return onlySensitive
                    ? "No sensitive journal entries are available in the last \(days) days."
                    : "No non-sensitive journal entries in the last \(days) days."
            }
            var lines = [onlySensitive
                         ? "SENSITIVE JOURNAL LOG (newest first, last \(days) days):"
                         : "JOURNAL LOG (newest first, last \(days) days):"]
            for e in entries.prefix(40) {
                let val = e.numericValue.map { " = \($0)" } ?? (e.answeredYes ? ": yes" : ": no")
                lines.append("  • \(e.day) — \(e.question)\(val)")
            }
            return lines.joined(separator: "\n")

        case "lab":
            guard dataConsent, SveaDataGrants.load().allows(.labs) else {
                return "The user hasn't shared their Lab Book, so this isn't available."
            }
            guard let store = await repo.storeHandle() else { return "Couldn't open the local store." }
            var lines: [String] = []
            for category in LabMarkerCategory.allCases {
                let rows = (try? await store.labMarkers(category: category.rawValue)) ?? []
                for (key, kRows) in Dictionary(grouping: rows, by: { $0.markerKey }) {
                    guard let latest = kRows.sorted(by: { $0.takenAt < $1.takenAt }).last else { continue }
                    let name = MarkerCatalog.definition(for: key)?.displayName ?? key
                    let value = latest.value.map { "\(LabBookFormat.value($0, key: key)) \(latest.unit)" }
                        ?? latest.valueText ?? "—"
                    lines.append("  • \(name): \(value) (\(latest.day))")
                }
            }
            guard !lines.isEmpty else { return "No Lab Book markers logged yet." }
            return "LAB BOOK (latest per marker — the user's own logged health numbers, not medical "
                + "advice):\n" + lines.joined(separator: "\n")

        case "hydration":

            let history = await repo.hydrationHistory(days: days, sex: ProfileStore().sex)
            let logged = history.filter(\.logged)
            guard !logged.isEmpty else { return "No hydration logged in the last \(days) days." }
            var lines = ["HYDRATION LOG (ml per day counted toward water, against that day's goal; goal hit at 80%; last \(days) days):"]
            for d in logged.reversed() {
                lines.append("  • \(Repository.localDayKey(d.date)): \(Int(d.totalMl.rounded())) of \(d.needMl) ml\(d.hit ? " (hit)" : "")")
            }
            return lines.joined(separator: "\n")

        case "mood":
            let cutoffDay = Repository.localDayKey(Date().addingTimeInterval(-Double(days) * 86_400))
            let series = (await repo.moodSeries()).filter { $0.day >= cutoffDay }
            guard !series.isEmpty else { return "No mood check-ins in the last \(days) days." }
            var lines = ["MOOD LOG (daily 1–5 check-in, newest first, last \(days) days):"]
            for (day, value) in series.sorted(by: { $0.day > $1.day }).prefix(40) {
                let v = Int(value.rounded())
                lines.append("  • \(day): \(v)/5 (\(MoodStore.label(for: v)))")
            }
            return lines.joined(separator: "\n")

        default:
            return "Unknown log kind \"\(kind)\". Choose one of: caffeine, journal, lab, hydration, mood."
        }
    }

    func zoneMinutesTool(days: Int) async -> String {
        let now = Int(Date().timeIntervalSince1970)
        let from = now - days * 86_400
        let zoneSet = ProfileStore().hrZoneSet
        guard let minutes = await repo.workoutZoneMinutes(from: from, to: now, zoneSet: zoneSet),
              minutes.count == 5 else {
            return "No workout heart-rate data in the last \(days) days to compute zone minutes."
        }
        var lines = [Self.zoneBandsLine(zoneSet),
                     "TIME IN ZONE (minutes, last \(days) days — from workout HR):"]
        for (i, m) in minutes.enumerated() {
            lines.append(String(format: "  Zone %d: %.0f min", i + 1, m))
        }
        return lines.joined(separator: "\n")
    }

    func estimateSessionEffortTool(zone: Int?, durationMin: Int?) async -> String {
        guard let zone, (1...5).contains(zone) else {
            return "Name the zone as a number from 1 to 5."
        }
        guard let durationMin, durationMin > 0 else {
            return "Name how long the session lasts, in minutes."
        }
        let minutes = Double(min(durationMin, 600))
        let zoneSet = ProfileStore().hrZoneSet
        let resting = await recentRestingHR()
        guard let range = EffortFeasibility.sessionEffortRange(
            zone: zone, minutes: minutes, zoneSet: zoneSet, restingHR: resting) else {
            return "Not enough profile data to estimate that session's Effort yet."
        }
        return [Self.zoneBandsLine(zoneSet),
                String(format: "Resting HR used: %.0f bpm.", resting),
                EffortFeasibility.sentence(zone: zone, minutes: minutes, range: range),
                "Use this figure when you talk about the session — do not round it to a nicer number."]
            .joined(separator: "\n")
    }

    nonisolated static func zoneBandsLine(_ zoneSet: HRZoneSet) -> String {
        let bands = zoneSet.zones.map { z in
            String(format: "Z%d %.0f–%.0f%% (%.0f–%.0f bpm)",
                   z.number, z.lowerPct * 100, z.upperPct * 100, z.lower.rounded(), z.upper.rounded())
        }.joined(separator: ", ")

        let origin = zoneSet.source.hasPrefix("custom")
            ? "the user's OWN custom bands — do not assume the textbook 50/60/70/80/90"
            : "the standard %HRmax bands"
        return String(format: "HR ZONES (%@, HRmax %.0f bpm): ", origin, zoneSet.maxHR) + bands
    }

    func sleepDetailTool(nights: Int, includeVitals: Bool = true) async -> String {
        let n = max(1, min(nights, 14))
        let all = repo.days
        let recent = Array(all.suffix(n))
        guard !recent.isEmpty else { return "No sleep data recorded yet." }

        let now = Int(Date().timeIntervalSince1970)
        let sessions = await repo.allSleepSessions(days: n + 2)
        let habitual = await repo.habitualMidsleepSec()
        var text = Self.formatSleepDetail(recentDays: recent, sessions: sessions,
                                          habitualMidsleepSec: habitual, includeVitals: includeVitals)

        let ledgerSessions = await repo.allSleepSessions(days: 32)
        let napSleepMinByDay = SleepModel.napSleepMinutesByDay(navDays: SleepModel.navDays(navSessions: ledgerSessions),
                                                               habitualMidsleepSec: habitual)
        let ledger = SleepDebt.ledger(series: all.suffix(30).map { ($0.day, $0.totalSleepMin) },
                                      needHours: SleepModel.debtNeedMin(days: all) / 60,
                                      adjustMinByDay: SleepModel.nightAdjustments(days: all, napSleepMinByDay: napSleepMinByDay))
        if !ledger.nights.isEmpty {
            let bal = ledger.balanceMin / 60
            let need = ledger.needMin / 60
            text += "\n\n" + String(format: "Sleep debt (rolling %d nights vs a %.1fh baseline need, plus each day's strain, less naps): %+.1fh %@",
                                    ledger.nights.count, need, bal,
                                    bal < 0 ? "(deficit — behind on sleep)" : "(surplus)")
        }
        return text
    }

    nonisolated static func formatSleepDetail(recentDays: [DailyMetric], sessions: [CachedSleepSession],
                                              habitualMidsleepSec: Int?, includeVitals: Bool = true) -> String {
        guard !recentDays.isEmpty else { return "No sleep data recorded yet." }

        func wakeDay(_ s: CachedSleepSession) -> String {
            let offsetSec = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(s.endTs)))
            return AnalyticsEngine.dayString(s.endTs, offsetSec: offsetSec)
        }
        let sessionByDay = Dictionary(sessions.map { (wakeDay($0), $0) }, uniquingKeysWith: { _, latest in latest })
        let clockFmt = DateFormatter()
        clockFmt.dateFormat = "HH:mm"
        clockFmt.timeZone = .current
        func clock(_ ts: Int) -> String { clockFmt.string(from: Date(timeIntervalSince1970: TimeInterval(ts))) }

        var lines = [includeVitals
                     ? "SLEEP DETAIL (newest first) — bed→wake, asleep(h), efficiency(%), deep/REM/light(min), disturbances, RHR, HRV:"
                     : "SLEEP DETAIL (newest first) — bed→wake, asleep(h), efficiency(%), deep/REM/light(min), disturbances:"]
        for d in recentDays.reversed() {
            var parts = ["  \(d.day):"]
            if let s = sessionByDay[d.day] {
                parts.append("\(clock(s.effectiveStartTs))→\(clock(s.endTs))")
            } else {
                parts.append("bed/wake —")
            }
            parts.append("slept " + (d.totalSleepMin.map { String(format: "%.1fh", $0 / 60) } ?? "—"))
            parts.append("eff " + (d.efficiency.map { "\(Int(Self.efficiencyPercent($0).rounded()))%" } ?? "—"))
            parts.append("deep " + (d.deepMin.map { "\(Int($0.rounded()))m" } ?? "—"))
            parts.append("REM " + (d.remMin.map { "\(Int($0.rounded()))m" } ?? "—"))
            parts.append("light " + (d.lightMin.map { "\(Int($0.rounded()))m" } ?? "—"))
            parts.append("disturbances " + (d.disturbances.map { "\($0)" } ?? "—"))
            if includeVitals {
                parts.append("RHR " + (d.restingHr.map { "\($0)" } ?? "—"))
                parts.append("HRV " + (d.avgHrv.map { "\(Int($0.rounded()))ms" } ?? "—"))
            }
            lines.append(parts.joined(separator: ", "))
        }

        if let habitual = habitualMidsleepSec, let lastNight = sessions.max(by: { $0.endTs < $1.endTs }) {
            let offsetSec = TimeZone.current.secondsFromGMT(
                for: Date(timeIntervalSince1970: TimeInterval(lastNight.endTs)))
            let secondsPerDay = 86_400
            let mid = (lastNight.effectiveStartTs + lastNight.endTs) / 2
            let localMid = (((mid + offsetSec) % secondsPerDay) + secondsPerDay) % secondsPerDay
            var diff = localMid - habitual
            if diff > secondsPerDay / 2 { diff -= secondsPerDay }
            if diff < -secondsPerDay / 2 { diff += secondsPerDay }
            let deltaMin = abs(diff) / 60
            if deltaMin >= 20 {
                lines.append("")
                lines.append("Last night's sleep midpoint was ~\(deltaMin) min \(diff >= 0 ? "later" : "earlier") "
                             + "than the user's usual, learned midsleep.")
            }
        }

        return lines.joined(separator: "\n")
    }

    func rangeReportTool(days: Int) async -> String {
        let n = max(7, min(days, 365))
        let window = Array(repo.days.suffix(n))
        guard window.count >= 3, let first = window.first, let last = window.last else {
            return "Not enough recorded days for a range report yet."
        }
        let stress = await repo.series(key: "stress", source: "my-whoop", days: n)
        let stressByDay = Dictionary(stress.map { ($0.day, $0.value) }, uniquingKeysWith: { a, _ in a })
        let report = RangeReportEngine.build(
            metrics: TrendsReportData.metricMaps(from: window, stressByDay: stressByDay),
            start: first.day, end: last.day)
        guard !report.isEmpty else { return "No data in that range." }

        var lines = ["RANGE REPORT \(report.start) → \(report.end) (\(report.totalDays) days):"]
        if !report.headlines.isEmpty {
            lines.append("Headlines:")
            for h in report.headlines { lines.append("  • \(h)") }
        }
        lines.append("Per metric — mean, first→second half, trend, latest:")
        for s in report.metrics {
            let fmt: (Double) -> String = s.metric.usesOneDecimal
                ? { String(format: "%.1f", $0) } : { "\(Int($0.rounded()))" }
            let unit = s.metric.unit.isEmpty ? "" : " \(s.metric.unit)"
            lines.append("  \(s.metric.label): mean \(fmt(s.mean))\(unit), "
                         + "\(fmt(s.firstHalfMean))→\(fmt(s.secondHalfMean)) (\(s.trend.rawValue)), "
                         + "latest \(fmt(s.latest.value)) on \(s.latest.day) (n=\(s.n))")
        }
        return lines.joined(separator: "\n")
    }

    func trainingPreferencesTool(days: Int) -> String {
        CoachTrainingPreferences.report(proposals: CoachPlanStore.shared.proposals, days: days)
    }

    func longitudinalTrainingPreferences() -> String {
        CoachTrainingPreferences.longitudinalReport(proposals: CoachPlanStore.shared.proposals)
    }

    func dataCatalogTool(query: String? = nil) async -> String {
        let grants = SveaDataGrants.load()
        let includesLabBook = grants.allows(.labs)
        let entries = CoachDataCatalog.entriesVisibleToCoach(await repo.metricCatalog(), includesLabBook: includesLabBook)
        var areas: [CoachDataCatalog.Area] = []
        if grants.allows(.effort) {
            let workouts = await repo.workoutRows(days: 4_000)
            if !workouts.isEmpty { areas.append(.init(name: "Workout history", summary: "\(workouts.count) recorded sessions")) }
        }
        if grants.allows(.journal) || grants.allows(.tender) || grants.allows(.labs) {
            let journalCount = (await repo.journalEntries()).filter {
                grants.allows(.tender)
                    || !CoachSensitiveJournalPolicy.isSensitive(label: $0.question)
            }.count
            let caffeineCount = CaffeineLogStore.shared.intakes.count
            let hydrationDays = (await repo.hydrationHistory(days: 4_000)).filter { $0.value > 0 }.count
            let moodDays = (await repo.moodSeries()).count
            var parts: [String] = []
            if journalCount > 0 { parts.append("\(journalCount) journal entries") }
            if caffeineCount > 0 { parts.append("\(caffeineCount) caffeine entries") }
            if hydrationDays > 0 { parts.append("\(hydrationDays) hydration days") }
            if moodDays > 0 { parts.append("\(moodDays) mood check-ins") }
            if grants.allows(.labs), let store = await repo.storeHandle() {
                let markerTypes = (try? await store.markerKeysPresent().count) ?? 0
                if markerTypes > 0 { parts.append("\(markerTypes) Lab Book marker types") }
            }
            if !parts.isEmpty { areas.append(.init(name: "Personal logs", summary: parts.joined(separator: ", "))) }
        }
        return CoachDataCatalog.report(entries: entries, areas: areas, query: query)
    }

    func metricHistoryTool(metric rawMetric: String, days: Int, source requestedSource: String?) async -> String {
        let metric = Self.normalizedHistoryMetric(rawMetric)
        guard !metric.isEmpty else { return "Choose a metric to analyse, for example weight or hrv." }
        let includesLabBook = SveaDataGrants.load().allows(.labs)
        let sourceRequest = requestedSource?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if ["lab-book", "lab book"].contains(sourceRequest), !includesLabBook {
            return "The user hasn't shared their Lab Book, so this history isn't available."
        }
        let window = max(7, min(days, 3_650))
        let candidates: [String]
        switch sourceRequest {
        case "my-whoop": candidates = [Repository.whoopSource]
        case "apple-health": candidates = [Repository.appleHealthSource]
        case "health-connect": candidates = [Repository.healthConnectSource]
        case "lab-book", "lab book": candidates = [WhoopStore.labBookSourceId]
        case "oura", "oura-import": candidates = ["oura-import", "oura-api"]
        case "garmin", "garmin-import": candidates = ["garmin-import"]
        case "fitbit", "fitbit-import": candidates = ["fitbit-import", Repository.fitbitHealthSource]
        default:

            let timeline = await automaticMetricTimeline(metric: metric, days: window,
                                                         includesLabBook: includesLabBook)
            if timeline.points.count >= 2 {
                let source = CoachMetricHistory.sourceSummary(from: timeline.points,
                                                               label: Self.historySourceLabel)
                return CoachMetricHistory.report(metric: Self.humanizeMetricKey(metric),
                                                 source: source.isEmpty ? "local sources" : source,
                                                 unit: Self.historyUnit(for: metric),
                                                 points: timeline.points.map { .init(day: $0.day, value: Self.historyValue(metric, $0.value)) })
            }

            candidates = metric == "weight"
                ? [Repository.appleHealthSource, Repository.healthConnectSource, Repository.whoopSource]
                : [Repository.whoopSource, Repository.appleHealthSource, Repository.healthConnectSource]
        }

        let discovered = await repo.metricSources(key: metric)
        let allCandidates = (candidates + discovered).reduce(into: [String]()) { result, source in
            if !result.contains(source) { result.append(source) }
        }.filter { CoachLocalSourceAccess.permits($0, includesLabBook: includesLabBook) }
        let cutoff = Calendar.current.date(byAdding: .day, value: -(window - 1), to: Date()) ?? Date()
        let cutoffDay = Repository.localDayKey(cutoff)

        var available: [CoachMetricHistory.SourceSeries] = []
        for candidate in allCandidates {
            let rows = candidate == Repository.whoopSource
                ? await repo.exploreSeries(key: metric, source: candidate, days: window)
                : await repo.series(key: metric, source: candidate, days: window)

            let windowed = rows.filter { $0.day >= cutoffDay }
            if windowed.count >= 2 {
                available.append(.init(source: candidate,
                                       points: windowed.map { CoachMetricHistory.Point(day: $0.day, value: Self.historyValue(metric, $0.value)) }))
            }
        }
        if let selected = CoachMetricHistory.bestAvailableSeries(from: available) {
            return CoachMetricHistory.report(metric: Self.humanizeMetricKey(metric),
                                             source: Self.historySourceLabel(selected.source),
                                             unit: Self.historyUnit(for: metric), points: selected.points)
        }
        return "No usable local \(Self.humanizeMetricKey(metric)) history was found in the last \(window) days. "
            + "It may not have been imported or recorded yet."
    }

    private func automaticMetricTimeline(metric: String, days: Int,
                                         includesLabBook: Bool) async -> MetricSeriesResolution {
        let healthPrimary: Set<String> = [
            "weight", "body_fat", "lean_mass", "bmi", "steps", "active_kcal", "basal_kcal", "vo2max"
        ]
        let primary = healthPrimary.contains(metric) ? Repository.appleHealthSource : Repository.whoopSource
        let secondary = primary == Repository.appleHealthSource ? Repository.whoopSource : Repository.appleHealthSource
        let first = await repo.resolvedSeries(key: metric, source: primary, days: days)

        var byDay = Dictionary(first.points.map { ($0.day, $0) }, uniquingKeysWith: { existing, _ in existing })
        let second = await repo.resolvedSeries(key: metric, source: secondary, days: days)
        for point in second.points where byDay[point.day] == nil {
            guard CoachLocalSourceAccess.permits(point.source, includesLabBook: includesLabBook) else { continue }
            byDay[point.day] = point
        }
        let points = byDay.values.sorted { $0.day < $1.day }
        return MetricSeriesResolution(requestedSource: primary,
                                      candidates: first.candidates + second.candidates,
                                      points: points)
    }

    private func nonToolLocalEvidence(for question: String) async -> String {
        guard !toolCallingActive, toolConsent.allows(.metricHistory),
              let days = CoachLocalQueryRouter.explicitHistoryDays(for: question) else { return "" }

        let metric: String?
        if let knownMetric = CoachLocalQueryRouter.metricHistoryRequest(for: question)?.metric {
            metric = knownMetric
        } else {
            let entries = CoachDataCatalog.entriesVisibleToCoach(await repo.metricCatalog(),
                                                                  includesLabBook: toolConsent.allows(.myLogs))
            metric = CoachDataCatalog.bestMatchingKey(entries: entries, query: question)
        }
        guard let metric else { return "" }
        let evidence = await metricHistoryTool(metric: metric, days: days, source: nil)
        guard evidence.hasPrefix("LOCAL METRIC HISTORY") else { return "" }
        return "LOCAL RETRIEVED LONG-HISTORY EVIDENCE (selected because the user's question explicitly asks for it):\n" + evidence
    }

    private static func normalizedHistoryMetric(_ raw: String) -> String {
        switch raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "weight", "body_weight", "body mass", "body_mass", "weight_kg": return "weight"
        case "resting hr", "resting-heart-rate", "resting_heart_rate", "rhr": return "resting_hr"
        case "sleep", "sleep_minutes", "asleep_min": return "sleep_total_min"
        default: return raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func historySourceLabel(_ source: String) -> String {
        CoachLocalSourceLabel.label(source)
    }

    private static func historyUnit(for metric: String) -> String? {
        switch metric {
        case "weight": return "kg"
        case "hrv": return "ms"
        case "resting_hr", "rhr", "avg_hr", "max_hr": return "bpm"
        case "sleep_total_min", "asleep_min", "sleep_deep_min", "sleep_rem_min", "sleep_light_min": return "min"
        case "steps": return "steps"
        case "active_kcal", "energy_kcal": return "kcal"
        case "spo2", "sleep_efficiency": return "%"
        default: return nil
        }
    }

    nonisolated static func efficiencyPercent(_ value: Double) -> Double { value <= 1 ? value * 100 : value }

    nonisolated static func historyValue(_ metric: String, _ value: Double) -> Double {
        metric == "sleep_efficiency" ? efficiencyPercent(value) : value
    }

    @discardableResult
    func startBriefIfNeeded() async -> Bool {
        guard CoachFeaturePrefs.isEnabled else { return false }
        let today = Repository.logicalDayKey(Date())
        guard CoachBriefStamp.lastBriefDay() != today else { return false }

        let stale = CoachBriefStamp.isStale(today: today)
        if !stale, let last = messages.last, Repository.logicalDayKey(last.date) == today { return false }
        CoachBriefStamp.clearStale()

        if await unconfirmedWakeNeedingReview() != nil { return false }

        startBriefThread()
        let spoke = await runBriefCancellable()
        archiveStaleAutoThreads()
        return spoke
    }

    private func startBriefThread() {
        if let cur = activeConversation, cur.messages.isEmpty { return }
        if let leaving = activeConversationID { maybeSummarize(leaving) }
        let fresh = CoachConversation(title: String(localized: "Today's brief"))
        conversations.insert(fresh, at: 0)
        activeConversationID = fresh.id
        chartsByMessage = [:]
        clearError()
    }

    func archiveStaleAutoThreads() {
        let today = Repository.logicalDayKey(Date())
        for idx in conversations.indices {
            let c = conversations[idx]
            guard !c.archived, c.id != activeConversationID, c.isAutoOnly,
                  let last = c.messages.last,
                  Repository.logicalDayKey(last.date) != today else { continue }
            conversations[idx].archived = true
        }
    }

    @discardableResult
    func runBriefCancellable() async -> Bool {
        guard !sending else { return false }

        lastAutoTurnSpoke = false
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            self.lastAutoTurnSpoke = await self.generateBrief()
        }
        sendTask = task
        await task.value
        if sendTask == task { sendTask = nil }
        return lastAutoTurnSpoke
    }

    static func briefInstruction(toolsActive: Bool) -> String {
        guard toolsActive else {
            return """
            Based on the data above, give me TODAY'S coaching brief — kept tight, no preamble, three \
            short parts: \
            (1) my readiness in one line, citing charge, HRV and rest; \
            (2) how hard today should be, in one line — an easy day (a walk is plenty), a steady one, or a \
            good day to push — and what to avoid. Name the kind of day, not a specific session; \
            (3) one specific thing to improve my charge. Be punchy and motivating — not long.
            """
        }
        return """
        You have not been given any of my numbers yet. Before you write anything, call get_readiness and \
        get_biometric_summary; call get_charge_drivers too if my Charge is notably high or low, and \
        get_sleep_detail if sleep is the story. Once you have real numbers, give me TODAY'S coaching brief \
        — kept tight, no preamble, three short parts: \
        (1) my readiness in one line, citing the charge, HRV and rest you just fetched; \
        (2) how hard today should be, in one line — an easy day (a walk is plenty), a steady one, or a \
        good day to push — and what to avoid. Name the kind of day, not a specific session, and never \
        say you've recorded or scheduled anything; \
        (3) one specific thing to improve my charge, grounded in what get_charge_drivers showed. Be punchy \
        and motivating — not long.
        """
    }

    static func checkInInstruction(toolsActive: Bool) -> String {
        guard toolsActive else {
            return """
            This is a check-in, not a fresh brief. Using the plan-adherence and logs above, reply in two \
            or three short sentences: \
            (1) reflect back the ONE thing that stands out in what I actually did — a session hit, or one \
            skipped (the skip reason is right there; read it as information, NEVER as laziness), or a log \
            worth noting; \
            (2) ask ONE genuine question about it, grounded in that reason; \
            (3) offer AT MOST ONE small adjustment, and only if it clearly helps. No full plan, no \
            lecture — a conversation, not a briefing.
            """
        }
        return """
        This is a check-in, not a fresh brief. Call get_plan_adherence and get_my_logs to see what I \
        actually did and logged since we last spoke. Then reply in two or three short sentences: \
        (1) reflect back the ONE thing that stands out — a session hit, or one skipped (the skip reason \
        is in the data; read it as information, NEVER as laziness), or a log worth noting; \
        (2) ask ONE genuine question about it, grounded in that reason; \
        (3) offer AT MOST ONE small adjustment, and only if it clearly helps. No full plan, no lecture — \
        a conversation, not a briefing.
        """
    }

    private static let briefInstruction = """
    Based on the data above, give me TODAY'S coaching brief in three short parts: \
    (1) my readiness in one line, citing charge, HRV and rest; \
    (2) exactly what training to do today and what to avoid; \
    (3) one specific thing to improve my charge. Be punchy and motivating.
    """

    func generateBriefText() async -> String? {

        guard CoachBriefScheduler.coachMasterEnabled else { return nil }
        guard isConfigured, dataConsent, let key = resolvedKey else { return nil }
        let context = await buildFullContext()
        let wire: [(role: ChatMessage.Role, content: String)] =
            [(.user, context + "\n\n---\n\n" + Self.briefInstruction)]
        guard let reply = try? await callProvider(key: key, messages: wire, tools: []) else { return nil }
        let clean = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    @discardableResult
    private func generateBrief() async -> Bool {
        var spoke = false
        guard isConfigured, dataConsent, !SveaDataGrants.load().allowed.isEmpty, !sending else { return spoke }
        guard let key = resolvedKey else { return spoke }
        clearError()
        memoryWrites = []
        sending = true
        defer { sending = false }

        await ensureOpenRouterCapabilities()

        let context = toolCallingActive ? toolModeContext : await buildFullContext()

        let instruction = Self.briefInstruction(toolsActive: toolCallingActive)
        let briefContent = context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? instruction
            : context + "\n\n---\n\n" + instruction
        let wire: [(role: ChatMessage.Role, content: String)] = [(.user, briefContent)]
        do {
            let reply = try await callProvider(key: key, messages: wire)
            let clean = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                appendMessage(ChatMessage(role: .assistant, text: "Today's brief\n\n" + clean,
                                          toolsUsed: reply.toolsUsed, origin: .brief,
                                          memoryWrites: takeMemoryWrites()))

                CoachBriefStamp.stamp(day: Repository.logicalDayKey(Date()))
                spoke = true
            }
        } catch let e as AICoachError {
            setError(e)
        } catch {

            if !Self.isCancellation(error) {
                setError(error)
            }
        }
        return spoke
    }

    func checkInIfNeeded() async {
        guard CoachFeaturePrefs.isEnabled else { return }
        let today = Repository.logicalDayKey(Date())
        guard UserDefaults.standard.string(forKey: Self.lastCheckInDayKey) != today else { return }
        await runCheckInCancellable()
    }

    func runCheckInCancellable() async {
        while let inFlight = sendTask {
            await inFlight.value

            if sendTask == inFlight { sendTask = nil }
        }
        guard !sending else { return }
        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            await self.generateCheckIn()
        }
        sendTask = task
        await task.value
        if sendTask == task { sendTask = nil }
    }

    func generateCheckIn() async {
        guard isConfigured, dataConsent, !SveaDataGrants.load().allowed.isEmpty, !sending else { return }
        guard let key = resolvedKey else { return }
        clearError()
        memoryWrites = []
        sending = true
        defer { sending = false }

        await ensureOpenRouterCapabilities()

        let context = toolCallingActive ? toolModeContext : await buildFullContext()
        let instruction = Self.checkInInstruction(toolsActive: toolCallingActive)

        let relevant = memoryContextAllowed ? CoachMemory.shared.relevantBlock(for: instruction, limit: 8) : ""
        let preamble = [context, relevant]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
        let trailer = preamble.isEmpty ? instruction : preamble + "\n\n---\n\n" + instruction

        let history = Self.wirePairs(from: windowedMessages(), context: "")
        let wire = Self.appendTrailingUserTurn(history, content: trailer)
        do {
            let reply = try await callProvider(key: key, messages: wire)
            let clean = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                appendMessage(ChatMessage(role: .assistant, text: "Check-in\n\n" + clean,
                                          toolsUsed: reply.toolsUsed, origin: .checkIn,
                                          memoryWrites: takeMemoryWrites()))
                UserDefaults.standard.set(Repository.logicalDayKey(Date()), forKey: Self.lastCheckInDayKey)
            }
        } catch let e as AICoachError {
            setError(e)
        } catch {
            if !Self.isCancellation(error) {
                setError(error)
            }
        }
    }
}
