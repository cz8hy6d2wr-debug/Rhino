#if os(iOS)
import Foundation
import WhoopStore

struct NoopEffortRecord {

    var workouts: [WorkoutRow] = []

    var week: [(label: String, value: Double?)] = []

    var firstDay: Date?
    var loaded = false

    static func build(days: [DailyMetric], workouts: [WorkoutRow], now: Date = Date(),
                      calendar: Calendar = .current) -> NoopEffortRecord {
        var record = NoopEffortRecord()
        record.workouts = workouts.sorted { $0.startTs > $1.startTs }
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })

        let today = NoopCycleDay.dayStart(for: now)
        let weekday = DateFormatter()
        weekday.setLocalizedDateFormatFromTemplate("EEE")
        record.week = (0..<7).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset - 6, to: today) else { return nil }
            return (weekday.string(from: date), byDay[Repository.localDayKey(date)]?.strain)
        }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        let firstMetric = days.compactMap { parser.date(from: $0.day) }.min()
        let firstWorkout = workouts.map { Date(timeIntervalSince1970: TimeInterval($0.startTs)) }.min()
        record.firstDay = [firstMetric, firstWorkout].compactMap { $0 }.min()
        record.loaded = true
        return record
    }

    func historyDays(now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let firstDay else { return 0 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: firstDay),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return max(1, days + 1)
    }

    func sessions(inLast days: Int, now: Date = Date(), calendar: Calendar = .current) -> [WorkoutRow] {
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) else {
            return workouts
        }
        let from = Int(start.timeIntervalSince1970)
        return workouts.filter { $0.startTs >= from }
    }
}

extension WorkoutRow {

    var noopMinutes: Int {
        let seconds = durationS ?? Double(endTs - startTs)
        return max(0, Int((seconds / 60).rounded()))
    }

    var noopMinutesLabel: String {
        noopMinutes == 0 ? String(localized: "Under 1 min") : String(localized: "\(noopMinutes) min")
    }

}

@MainActor
final class NoopEffortStore: ObservableObject {
    @Published private(set) var record = NoopEffortRecord()

    func load(from repo: Repository) async {
        guard repo.loaded else { return }
        let rows = await repo.workoutRows(days: 4000)
        record = NoopEffortRecord.build(days: repo.days, workouts: rows)
    }
}
#endif
