import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore
import Foundation

enum ReportRange: Int, CaseIterable, Identifiable {
    case days30 = 30, days90 = 90, days180 = 180, days365 = 365, all = 0
    var id: Int { rawValue }

    var label: String {
        switch self {
        case .days30:  return String(localized: "30d")
        case .days90:  return String(localized: "90d")
        case .days180: return String(localized: "6M")
        case .days365: return String(localized: "1Y")
        case .all:     return String(localized: "All")
        }
    }

    var longName: String {
        switch self {
        case .days30:  return String(localized: "Last 30 days")
        case .days90:  return String(localized: "Last 90 days")
        case .days180: return String(localized: "Last 6 months")
        case .days365: return String(localized: "Last year")
        case .all:     return String(localized: "All history")
        }
    }

    var days: Int? { self == .all ? nil : rawValue }
}

enum TrendsReportData {

    static func metricMaps(from days: [DailyMetric],
                           stressByDay: [String: Double] = [:]) -> [ReportMetric: [String: Double]] {
        var workouts: [String: Double] = [:]
        var recovery: [String: Double] = [:]
        var sleepHours: [String: Double] = [:]
        var hrv: [String: Double] = [:]
        var restingHr: [String: Double] = [:]
        var strain: [String: Double] = [:]
        var respRate: [String: Double] = [:]
        var skinTempDev: [String: Double] = [:]
        for d in days {

            if let c = d.exerciseCount { workouts[d.day] = Double(c) }
            if let v = d.recovery { recovery[d.day] = v }

            if let m = d.totalSleepMin, m > 0 { sleepHours[d.day] = m / 60.0 }
            if let v = d.avgHrv { hrv[d.day] = v }
            if let v = d.restingHr { restingHr[d.day] = Double(v) }
            if let v = d.strain { strain[d.day] = v }

            if let v = d.respRateBpm { respRate[d.day] = v }
            if let v = d.skinTempDevC { skinTempDev[d.day] = v }
        }

        let stress = stressByDay.mapValues { Swift.min(Swift.max($0, 0), 3) }
        return [
            .workouts: workouts, .stress: stress,
            .recovery: recovery, .sleepHours: sleepHours, .hrv: hrv,
            .restingHr: restingHr, .strain: strain,
            .respRate: respRate, .skinTempDev: skinTempDev,
        ]
    }

    static func window(for range: ReportRange, days: [DailyMetric],
                       today: String) -> (start: String, end: String) {
        let end = today
        guard let n = range.days else {

            let start = days.map(\.day).min() ?? today
            return (start, end)
        }

        let startDate = Calendar.current.date(byAdding: .day, value: -(n - 1), to: Date()) ?? Date()

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let start = f.string(from: startDate)
        return (start, end)
    }

    static func report(for range: ReportRange, days: [DailyMetric],
                       today: String, stressByDay: [String: Double] = [:],
                       units: ReportDisplayUnits = .stored) -> RangeReport {
        let (start, end) = window(for: range, days: days, today: today)
        return RangeReportEngine.build(metrics: metricMaps(from: days, stressByDay: stressByDay),
                                       start: start, end: end, units: units)
    }

}

private extension ReportMetric {

}

#if DEBUG

#endif
