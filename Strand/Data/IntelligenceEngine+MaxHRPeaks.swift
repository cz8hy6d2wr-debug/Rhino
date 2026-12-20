import Foundation
import WhoopProtocol
import WhoopStore
import StrandAnalytics

extension IntelligenceEngine {
    static let workoutPeakKey = "hr_peak_workout_5s"

    static func measuredMaxHRLevels(repo: Repository, store: WhoopStore, strapId: String, computedId: String,
                                    age: Double, maxDays: Int, now: Int, tzOffset: Int) async -> [String: MaxHeartRate.Level] {
        let newest = AnalyticsEngine.dayString(now, offsetSec: tzOffset)
        let start = CorrelationEngine.shiftDay(newest, by: -400) ?? newest
        let banked = (try? await store.metricSeries(deviceId: computedId, key: workoutPeakKey, from: start, to: newest)) ?? []

        let days = banked.isEmpty ? 400 : maxDays + 2
        let from = now - days * 86_400
        var peaks: [String: Double] = [:]
        for row in await repo.workoutRows(days: days) where row.startTs >= from && row.endTs > row.startTs {
            guard let trace = try? await store.hrSamples(deviceId: strapId, from: row.startTs,
                                                         to: row.endTs - 1, limit: 100_000),
                  let peak = StrainScorer.sustainedPeak(trace) else { continue }
            let day = AnalyticsEngine.dayString(row.startTs, offsetSec: tzOffset)
            peaks[day] = max(peaks[day] ?? 0, peak)
        }
        if !peaks.isEmpty {
            _ = try? await store.upsertMetricSeries(peaks.map { MetricPoint(day: $0.key, key: workoutPeakKey, value: $0.value) },
                                                    deviceId: computedId)
        }
        var all = Dictionary(banked.map { ($0.day, $0.value) }, uniquingKeysWith: max)
        all.merge(peaks) { _, fresh in fresh }
        let window = (0..<maxDays + 2).compactMap { CorrelationEngine.shiftDay(newest, by: -$0) }
        let levels = MaxHeartRate.measuredLevels(days: window, peaks: all, age: age)
        if let latest = levels[newest] {
            UserDefaults.standard.setIfChanged(latest.stored, forKey: MaxHeartRate.measuredLevelKey)
        } else {
            UserDefaults.standard.removeIfPresent(forKey: MaxHeartRate.measuredLevelKey)
        }
        return levels
    }
}
