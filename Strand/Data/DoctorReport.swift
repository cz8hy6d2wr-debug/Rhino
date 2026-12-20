import Foundation
import WhoopStore

struct DoctorReport: Equatable {
    struct Row: Equatable {
        let label: String

        let value: String?

        let range: String?

        let change: String?
        let days: Int

        var points: [Double] = []

        var direction: Int = 0
    }

    let from: String
    let to: String
    let periodDays: Int
    let sleep: [Row]
    let heart: [Row]
    let activity: [Row]

    var nightsCovered: Int = 0

    var allRows: [Row] { sleep + heart + activity }
    var notMeasured: [String] { allRows.filter { $0.value == nil }.map(\.label) }
    var isEmpty: Bool { allRows.allSatisfy { $0.value == nil } }

    static func make(days: [DailyMetric], workouts: [WorkoutRow], periodDays: Int, today: String,
                     calendar: Calendar = .current) -> DoctorReport {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = calendar.timeZone
        fmt.dateFormat = "yyyy-MM-dd"
        let end = fmt.date(from: today) ?? Date()
        let start = calendar.date(byAdding: .day, value: -(periodDays - 1), to: end) ?? end
        let from = fmt.string(from: start)
        let window = days.filter { $0.day >= from && $0.day <= today }.sorted { $0.day < $1.day }
        let mid = fmt.string(from: calendar.date(byAdding: .day, value: periodDays / 2, to: start) ?? end)

        func row(_ label: String, _ unit: String, decimals: Int = 0, plausible: ClosedRange<Double>? = nil,
                 _ value: (DailyMetric) -> Double?) -> Row {
            let points = window.compactMap { d -> (day: String, v: Double)? in
                guard let v = value(d), v.isFinite, plausible.map({ $0.contains(v) }) ?? true else { return nil }
                return (d.day, v)
            }
            func show(_ v: Double) -> String { decimals == 0 ? "\(Int(v.rounded()))" : String(format: "%.\(decimals)f", v) }
            guard !points.isEmpty else { return Row(label: label, value: nil, range: nil, change: nil, days: 0) }
            let values = points.map(\.v)
            let mean = values.reduce(0, +) / Double(values.count)
            let range = values.count >= 2 ? "\(show(values.min()!))–\(show(values.max()!))" : nil
            let first = points.filter { $0.day < mid }.map(\.v), second = points.filter { $0.day >= mid }.map(\.v)
            let a = first.isEmpty ? nil : first.reduce(0, +) / Double(first.count)
            let b = second.isEmpty ? nil : second.reduce(0, +) / Double(second.count)
            let change = a.flatMap { a in b.map { "\(show(a)) → \(show($0))" } }
            var direction = 0
            if let a, let b, a != 0, abs(b - a) / abs(a) >= 0.03 { direction = b > a ? 1 : -1 }
            return Row(label: label, value: "\(show(mean)) \(unit)", range: range, change: change, days: points.count,
                       points: values, direction: direction)
        }

        let sleep = [
            row("Time asleep", "h", decimals: 1, plausible: 0.5...16) { $0.totalSleepMin.map { $0 / 60 } },
            row("Deep sleep", "min", plausible: 0...600) { $0.deepMin },
            row("REM sleep", "min", plausible: 0...600) { $0.remMin },
            row("Times woken", "a night", plausible: 0...60) { $0.disturbances.map(Double.init) },
        ]
        let heart = [
            row("Resting heart rate", "bpm", plausible: 25...140) { $0.restingHr.map(Double.init) },
            row("Heart rate variability (RMSSD)", "ms", plausible: 3...300) { $0.avgHrv },
            row("Breathing rate in sleep", "breaths/min", decimals: 1, plausible: 4...40) { $0.respRateBpm },

            row("Blood oxygen in sleep", "%", decimals: 1, plausible: 70...100) { $0.spo2Pct },
        ]
        let inWindow = workouts.filter {
            let day = fmt.string(from: Date(timeIntervalSince1970: TimeInterval($0.startTs)))
            return day >= from && day <= today
        }
        let minutes = inWindow.reduce(0.0) { $0 + (($1.durationS ?? Double($1.endTs - $1.startTs)) / 60) }
        let activity = [
            row("Steps", "a day", plausible: 1...100_000) { $0.steps.map(Double.init) },
            Row(label: "Workouts recorded", value: inWindow.isEmpty ? nil : "\(inWindow.count) (\(Int(minutes.rounded())) min in all)",
                range: nil, change: nil, days: Set(inWindow.map { fmt.string(from: Date(timeIntervalSince1970: TimeInterval($0.startTs))) }).count),
        ]
        let nights = window.filter { ($0.totalSleepMin ?? 0) > 30 }.count
        return DoctorReport(from: from, to: today, periodDays: periodDays, sleep: sleep, heart: heart, activity: activity,
                            nightsCovered: nights)
    }
}
