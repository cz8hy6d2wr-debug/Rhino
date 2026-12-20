import Foundation
import UIKit
import UniformTypeIdentifiers
import WhoopStore
import StrandImport

enum CsvExport {
    enum ExportResult {
        case exported(URL)
        case cancelled
        case failure(String)
    }

    @MainActor
    static func run(repo: Repository) async -> ExportResult {
        guard let store = await repo.storeHandle() else {
            return .failure("Couldn't open the local store.")
        }

        let importedIds = repo.importedReadIds
        let computedIds = repo.computedReadIds
        let fromDay = "0000-01-01", toDay = "9999-12-31"
        let hi = Int(Date().timeIntervalSince1970) + 86_400

        do {

            var importedByDay: [String: DailyMetric] = [:]
            for id in importedIds {
                for d in try await store.dailyMetrics(deviceId: id, from: fromDay, to: toDay)
                where importedByDay[d.day] == nil { importedByDay[d.day] = d }
            }
            var computedByDay: [String: DailyMetric] = [:]
            for id in computedIds {
                for d in try await store.dailyMetrics(deviceId: id, from: fromDay, to: toDay)
                where computedByDay[d.day] == nil { computedByDay[d.day] = d }
            }
            let imported = importedByDay.values.sorted { $0.day < $1.day }
            let computed = computedByDay.values.sorted { $0.day < $1.day }

            var seriesRaw: [String: [MetricPoint]] = [:]
            for key in ["sleep_performance", "sleep_consistency", "sleep_need_min", "sleep_debt_min",
                        "in_bed_min", "awake_min", "energy_kcal", "avg_hr", "max_hr"] {
                var byDay: [String: MetricPoint] = [:]
                for id in importedIds {
                    for p in try await store.metricSeries(deviceId: id, key: key, from: fromDay, to: toDay)
                    where byDay[p.day] == nil { byDay[p.day] = p }
                }
                seriesRaw[key] = byDay.values.sorted { $0.day < $1.day }
            }

            var seenSleep = Set<String>(), seenComp = Set<String>()
            var impSleep: [CachedSleepSession] = [], compSleep: [CachedSleepSession] = []
            for id in importedIds {
                for s in try await store.sleepSessions(deviceId: id, from: 0, to: hi, limit: 100_000)
                where seenSleep.insert("\(s.startTs)|\(s.endTs)").inserted { impSleep.append(s) }
            }
            for id in computedIds {
                for s in try await store.sleepSessions(deviceId: id, from: 0, to: hi, limit: 100_000)
                where seenComp.insert("\(s.startTs)|\(s.endTs)").inserted { compSleep.append(s) }
            }
            var seenImpW = Set<String>(), seenCompW = Set<String>()
            var impWorkouts: [WorkoutRow] = [], compWorkouts: [WorkoutRow] = []
            for id in importedIds {
                for w in try await store.workouts(deviceId: id, from: 0, to: hi, limit: 100_000)
                where seenImpW.insert("\(w.startTs)|\(w.sport)").inserted { impWorkouts.append(w) }
            }
            for id in computedIds {
                for w in try await store.workouts(deviceId: id, from: 0, to: hi, limit: 100_000)
                where seenCompW.insert("\(w.startTs)|\(w.sport)").inserted { compWorkouts.append(w) }
            }

            var seenJournal = Set<String>()
            var journal: [JournalEntry] = []
            for id in importedIds {
                for j in try await store.journalEntries(deviceId: id, from: fromDay, to: toDay)
                where seenJournal.insert("\(j.day)|\(j.question)").inserted { journal.append(j) }
            }

            var sidecar: [String: [MetricPoint]] = [:]
            for id in importedIds + computedIds {
                var points: [MetricPoint] = []
                for key in (try await store.metricKeys(deviceId: id)) {
                    points += try await store.metricSeries(deviceId: id, key: key, from: fromDay, to: toDay)
                }
                if !points.isEmpty { sidecar[id] = points }
            }

            var endDayByStartTs: [Int: String] = [:]
            for s in impSleep + compSleep {
                endDayByStartTs[s.startTs] = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(s.endTs)))
            }
            let name = defaultName()

            let tmp = try await Task.detached(priority: .utility) {

                var byDay: [String: DailyMetric] = [:]
                var sourceByDay: [String: String] = [:]
                for d in computed { byDay[d.day] = d; sourceByDay[d.day] = "noop (APPROXIMATE)" }
                for d in imported { byDay[d.day] = d; sourceByDay[d.day] = "import" }
                let days = byDay.values.sorted { $0.day < $1.day }

                var series: [String: [String: Double]] = [:]
                for (key, points) in seriesRaw {
                    for p in points { series[p.day, default: [:]][key] = p.value }
                }

                let endDay: (CachedSleepSession) -> String = { endDayByStartTs[$0.startTs] ?? "" }
                var sleepSource: [Int: String] = [:]

                for s in compSleep { sleepSource[s.startTs] = "noop (APPROXIMATE)" }
                for s in impSleep { sleepSource[s.startTs] = "import" }
                let sleeps = SleepMerge.merge(imported: impSleep, computed: compSleep, endDay: endDay)

                var seenWorkouts = Set<String>()
                let workouts = (impWorkouts + compWorkouts)
                    .filter { seenWorkouts.insert("\($0.startTs)|\($0.sport)").inserted }

                let entries: [(name: String, data: Data)] = [
                    ("physiological_cycles.csv",
                     Data(WhoopCsvExporter.cyclesCSV(days: days, series: series, sourceByDay: sourceByDay).utf8)),
                    ("sleeps.csv",
                     Data(WhoopCsvExporter.sleepsCSV(
                        sleeps,

                        cycleStart: { endDay($0) + " 00:00:00" },
                        sourceBySession: { sleepSource[$0.startTs] ?? "" }).utf8)),
                    ("workouts.csv",
                     Data(WhoopCsvExporter.workoutsCSV(workouts, sourceLabel: { workoutSource($0, computedIds: computedIds) }).utf8)),
                    ("journal_entries.csv", Data(WhoopCsvExporter.journalCSV(journal).utf8)),
                    ("noop_metric_series.json", WhoopCsvExporter.metricSeriesJSON(sidecar)),
                ]

                let out = NoopScratch.file(UUID().uuidString + ".zip")
                try WhoopCsvExporter.writeArchive(entries: entries, to: out)
                return out
            }.value

            let staged = NoopScratch.file(name)
            if FileManager.default.fileExists(atPath: staged.path) {
                try FileManager.default.removeItem(at: staged)
            }
            try FileManager.default.moveItem(at: tmp, to: staged)
            guard let dest = await DocumentPicker.export(staged) else { return .cancelled }
            return .exported(dest)
        } catch {
            return .failure("CSV export failed: \(error.localizedDescription)")
        }
    }

    private static func workoutSource(_ w: WorkoutRow, computedIds: [String]) -> String {
        if w.source == "manual" { return "manual" }
        if computedIds.contains(w.source) || w.sport == "detected" { return "noop (APPROXIMATE)" }
        return "import"
    }

    @MainActor
    private static func defaultName() -> String {
        "noop-export-\(Repository.localDayKey(Date())).zip"
    }
}
