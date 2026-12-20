import Foundation
import WhoopStore
import StrandImport

enum XiaomiImporter {

    static let deviceId = "xiaomi-band"

    static let importerVersion = 1

    @discardableResult
    static func importExport(url: URL, into store: WhoopStore, deviceId: String = deviceId,
                             trace: (@Sendable ([String]) -> Void)? = nil) async throws -> ImportSummary {
        let result = try ImportCoordinator().importXiaomiBand(from: url)

        var metrics: [DailyMetric] = []
        for d in result.days {
            metrics.append(DailyMetric(
                day: d.day,
                totalSleepMin: d.totalSleepMin,
                efficiency: WearableImporter.sleepEfficiency(total: d.totalSleepMin, awake: d.awakeMin),
                deepMin: d.deepMin,
                remMin: d.remMin,
                lightMin: d.lightMin,
                disturbances: nil,
                restingHr: d.restingHr,
                avgHrv: nil,
                recovery: nil,
                strain: nil,
                exerciseCount: nil,
                spo2Pct: d.avgSpo2,
                skinTempDevC: nil,
                respRateBpm: nil))
        }

        let metricsWritten = try await store.upsertDailyMetrics(metrics, deviceId: deviceId)

        var sessions: [CachedSleepSession] = []
        for s in result.sleeps {
            let startTs = Int(s.bedtime.timeIntervalSince1970)
            let endTs = Int(s.wakeTime.timeIntervalSince1970)
            let segs: [[String: Any]] = s.stages.map {
                ["start": Int($0.start.timeIntervalSince1970),
                 "end": Int($0.end.timeIntervalSince1970),
                 "stage": stageName($0.stage)]
            }
            let json = segs.isEmpty ? nil : (try? JSONSerialization.data(withJSONObject: segs))
                .flatMap { String(data: $0, encoding: .utf8) }
            sessions.append(CachedSleepSession(
                startTs: startTs,
                endTs: endTs,
                efficiency: WearableImporter.efficiency(segs: segs, start: startTs, end: endTs),
                restingHr: s.minHr,
                avgHrv: nil,
                stagesJSON: json))
        }
        let sessionsWritten = try await store.upsertSleepSessions(sessions, deviceId: deviceId)

        var points: [MetricPoint] = []
        func add(_ day: String, _ key: String, _ v: Double?) {
            if let v { points.append(MetricPoint(day: day, key: key, value: v)) }
        }
        for d in result.days {
            add(d.day, "steps", d.steps.map(Double.init))
            add(d.day, "distance_m", d.distanceM)
            add(d.day, "energy_kcal", d.activeKcal)
            add(d.day, "rhr", d.restingHr.map(Double.init))
            add(d.day, "avg_hr", d.avgHr.map(Double.init))
            add(d.day, "max_hr", d.maxHr.map(Double.init))
            add(d.day, "min_hr", d.minHr.map(Double.init))
            add(d.day, "spo2", d.avgSpo2)
            add(d.day, "stress", d.avgStress.map(Double.init))
            add(d.day, "vitality", d.vitality.map(Double.init))
            add(d.day, "intensity_min", d.intensityMin)
            add(d.day, "stand_count", d.standCount.map(Double.init))
            add(d.day, "sleep_total_min", d.totalSleepMin)
            add(d.day, "sleep_deep_min", d.deepMin)
            add(d.day, "sleep_light_min", d.lightMin)
            add(d.day, "sleep_rem_min", d.remMin)
            add(d.day, "sleep_score", d.sleepScore.map(Double.init))
        }
        try await store.upsertMetricSeries(points, deviceId: deviceId)

        if let trace {
            let daysMapped = Set(metrics.map { $0.day }).count
            let lines: [String] = [
                ImportTrace.parserVersionLine(sourceKind: .xiaomiBand, importerVersion: importerVersion),
                ImportTrace.stageLine(category: "days", rowsIn: metrics.count, rowsOut: metricsWritten),
                ImportTrace.stageLine(category: "sleeps", rowsIn: sessions.count, rowsOut: sessionsWritten),

                ImportTrace.rejectLine(droppedRows: 0, skippedSpans: result.summary.skippedSpans),
                ImportTrace.dayDeltaLine(category: "days", daysMapped: daysMapped, daysPersisted: metricsWritten),
            ]
            trace(lines)
        }

        return result.summary
    }

    private static func stageName(_ s: XiaomiSleepStage) -> String {
        switch s {
        case .deep: return "deep"
        case .rem: return "rem"
        case .light: return "light"
        case .awake, .awakeInBed, .unknown: return "wake"
        }
    }
}
