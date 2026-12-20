import Foundation
import WhoopStore

enum SleepMarkType: Int, Equatable, Sendable {
    case bedtime = 0
    case wake = 1

    var seriesValue: Double { Double(rawValue) }

    static func from(seriesValue: Double) -> SleepMarkType {
        Int(seriesValue.rounded()) == SleepMarkType.wake.rawValue ? .wake : .bedtime
    }

    var word: String { self == .bedtime ? "bedtime" : "wake" }
}

struct SleepMark: Equatable, Sendable {
    let type: SleepMarkType
    let tsMs: Int64

    init(type: SleepMarkType, tsMs: Int64) {
        self.type = type
        self.tsMs = tsMs
    }

    init(type: SleepMarkType, at now: Date = Date()) {
        self.type = type
        self.tsMs = Int64((now.timeIntervalSince1970 * 1000).rounded())
    }

    var dayKey: String { SleepMark.dayFormatter.string(from: date) }

    var date: Date { Date(timeIntervalSince1970: TimeInterval(tsMs) / 1000.0) }

    var metricPoint: MetricPoint {
        MetricPoint(day: dayKey, key: SleepMark.seriesKey, value: type.seriesValue)
    }

    static func from(point: MetricPoint) -> SleepMark? {
        guard point.key == seriesKey,
              let day = dayFormatter.date(from: point.day) else { return nil }
        return SleepMark(type: .from(seriesValue: point.value),
                         tsMs: Int64((day.timeIntervalSince1970 * 1000).rounded()))
    }

    var logLine: String {
        let clock = SleepMark.clockFormatter.string(from: date)
        let phrase = type == .bedtime ? "going to sleep" : "awake"
        return "Sleep mark · \(type.word) (\(phrase)) @ \(clock)"
    }

    var confirmation: String {
        let clock = SleepMark.clockFormatter.string(from: date)

        return type == .bedtime
            ? String(localized: "Logged bedtime at \(clock).")
            : String(localized: "Logged wake-up at \(clock).")
    }

    static let seriesKey = "sleep_mark"

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static var clockFormatter: DateFormatter { AppClock.hourMinuteFormatter() }
}
