import Foundation
import WhoopStore
import StrandAnalytics

struct NoopMaintenance: Equatable {
    struct Point: Equatable {
        let day: Date
        let kcal: Double
        let low: Double
        let high: Double

        let measured: Bool
    }

    let estimate: MaintenanceModel.Estimate?

    let history: [Point]

    var chart: [Point] { history.filter(\.measured) }

    static func target(_ maintenance: Double, kgPerWeek: Double, kcalPerKg: Double) -> Double {
        maintenance + kgPerWeek * kcalPerKg / 7
    }

    @MainActor private static var cache: (day: String, value: NoopMaintenance)?

    @MainActor static func forget() { cache = nil }

    @MainActor static var kept: MaintenanceModel.Estimate? {
        guard let cache, cache.day == Repository.localDayKey(Date()) else { return nil }
        return cache.value.estimate
    }

    @MainActor static func today(repo: Repository, profile: UserProfile) async -> NoopMaintenance {
        let day = Repository.localDayKey(Date())
        if let cache, cache.day == day { return cache.value }
        let value = await read(repo: repo, profile: profile)
        cache = (day, value)
        return value
    }
    private static let weeks = 8

    @MainActor static func read(repo: Repository, profile: UserProfile, now: Date = Date()) async -> NoopMaintenance {
        let cal = Calendar.current
        let span = MaintenanceModel.windowDays + weeks * 7
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: now),
              let start = cal.date(byAdding: .day, value: -span, to: now) else {
            return NoopMaintenance(estimate: nil, history: [])
        }
        let from = Repository.localDayKey(start), to = Repository.localDayKey(yesterday)
        let food = await repo.foodDays(from: from, to: to)
        let marks = (try? await repo.storeHandle()?.foodDayMarks(deviceId: repo.deviceId, from: from, to: to)) ?? [:]

        let eaten = food.filter { key, day in
            marks.values.contains(true) ? marks[key] == true : marks[key] != false && day.foods.count >= 2 && day.kcal >= 800
        }.mapValues(\.kcal)

        var days: [MaintenanceModel.Day] = []
        for back in 1...span {
            guard let d = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            let key = Repository.localDayKey(d)
            let summary = NoopCycleDay.energy(days: repo.days, key: key, profile: profile, now: now, isPast: true,
                                              sources: repo.energySources)
            let worn = repo.activeKcalDays.contains(key) ? 1 : repo.strapWornSecondsByDay[key].map { min(1, $0 / 86_400) }
            days.append(.init(day: key, intakeKcal: eaten[key], burnKcal: summary.totalBurnedSoFar, wornShare: worn))
        }
        var weighIns: [(day: String, kg: Double)] = []
        var bodyFat: Double?
        if let store = await repo.storeHandle() {
            let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
            let rows = await NoopFitnessBodyScreen.mergingHealth(logged, store: store)
            let from = start.timeIntervalSince1970
            for r in rows.sorted(by: { $0.ts < $1.ts }) where TimeInterval(r.ts) >= from {
                let key = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(r.ts)))

                if r.kind == .weight, r.waterReasons.isEmpty { weighIns.append((key, r.value)) }
                if r.kind == .bodyFat { bodyFat = r.value }
            }
        }
        let ends: [Date] = (0...weeks).reversed().compactMap { cal.date(byAdding: .day, value: -7 * $0, to: now) }
        let (fat, weights) = (bodyFat, weighIns)
        return await Task.detached(priority: .utility) {
            func estimate(on end: Date) -> MaintenanceModel.Estimate? {
                MaintenanceModel.estimate(days: days, weighIns: weights, bodyFatPercent: fat, profile: profile,
                                          today: Repository.localDayKey(end))
            }
            let history = ends.compactMap { end in
                estimate(on: end).flatMap { e in
                    cal.date(byAdding: .day, value: -1, to: end).map { Point(day: $0, kcal: e.kcal, low: e.low, high: e.high,
                                                                          measured: e.stage != .starting) }
                }
            }
            return NoopMaintenance(estimate: estimate(on: now), history: history)
        }.value
    }
}

#if os(iOS)
import SwiftUI
import Charts

struct NoopMaintenanceChart: View {
    let points: [NoopMaintenance.Point]
    let tone: Color

    var body: some View {
        let lows = points.map(\.low), highs = points.map(\.high)
        let floor = ((lows.min() ?? 0) / 100).rounded(.down) * 100
        let ceiling = ((highs.max() ?? 0) / 100).rounded(.up) * 100
        Chart(points, id: \.day) { p in
            AreaMark(x: .value("Week", p.day), yStart: .value("Low", p.low), yEnd: .value("High", p.high))
                .foregroundStyle(tone.opacity(0.14))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Week", p.day), y: .value("kcal", p.kcal))
                .foregroundStyle(tone)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .interpolationMethod(.monotone)
        }
        .chartYScale(domain: floor...max(ceiling, floor + 100))
        .chartXAxis {
            AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel().font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .frame(height: 120)
        .accessibilityLabel(String(localized: "Maintenance over the last \(points.count) weeks"))
        .accessibilityValue(String(localized: "From \(Int(points.first?.kcal ?? 0)) to \(Int(points.last?.kcal ?? 0)) kcal a day"))
    }
}
#endif
