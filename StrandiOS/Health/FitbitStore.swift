#if os(iOS)
import Foundation
import WhoopStore
import StrandImport

enum FitbitStore {

    struct Day: Equatable {
        var restingHr: Double?
        var spo2: Double?
        var respRate: Double?
        var steps: Double?
        var activeKcal: Double?
        var hrv: Double?
        var skinTempDevC: Double?
        var skinTempC: Double?
    }

    static func store(days: [String: Day], mainNights: [String: WearableSleepSession], nights: [WearableSleepSession],
                      start: Date, end: Date, store: WhoopStore) async throws {
        let source = Repository.fitbitHealthSource

        let rows = Set(days.keys).union(mainNights.keys).sorted().map { day -> DailyMetric in
            let a = days[day] ?? Day()
            let night = mainNights[day]
            return DailyMetric(day: day, totalSleepMin: night?.totalSleepMin, efficiency: night?.efficiencyPct.map { $0 / 100 },
                               deepMin: night?.deepMin, remMin: night?.remMin, lightMin: night?.lightMin,
                               disturbances: nil, restingHr: a.restingHr.map { Int($0.rounded()) }, avgHrv: a.hrv,
                               recovery: nil, strain: nil, exerciseCount: nil, spo2Pct: a.spo2,
                               skinTempDevC: a.skinTempDevC, respRateBpm: a.respRate,
                               steps: a.steps.map { Int($0.rounded()) }, activeKcalEst: a.activeKcal,
                               skinTempC: a.skinTempC)
        }
        let sessions = nights.map { night -> CachedSleepSession in
            let day = Repository.localDayKey(night.end)

            let isMain = mainNights[day]?.start == night.start
            return CachedSleepSession(
                startTs: Int(night.start.timeIntervalSince1970), endTs: Int(night.end.timeIntervalSince1970),
                efficiency: night.efficiencyPct.map { $0 / 100 },
                restingHr: isMain ? days[day]?.restingHr.map { Int($0.rounded()) } : nil,
                avgHrv: nil, stagesJSON: HealthSleepNights.stagesJSON(night.stages))
        }
        let kept = Set(sessions.map(\.startTs))
        let stored = try await store.sleepSessions(deviceId: source, from: Int(start.timeIntervalSince1970),
                                                   to: Int(end.timeIntervalSince1970), limit: 20_000)
        for night in stored where !kept.contains(night.startTs) {
            _ = try await store.deleteSleepSession(deviceId: source, startTs: night.startTs)
        }
        if let first = rows.first?.day, let last = rows.last?.day {
            let existing = Dictionary(
                (try await store.dailyMetrics(deviceId: source, from: first, to: last)).map { ($0.day, $0) },
                uniquingKeysWith: { _, last in last })
            let merged = rows.map { row in existing[row.day].map { row.fillingNilFields(from: $0) } ?? row }
            _ = try await store.upsertDailyMetrics(merged, deviceId: source)
        }
        if !sessions.isEmpty { _ = try await store.upsertSleepSessions(sessions, deviceId: source) }
    }
}
#endif
