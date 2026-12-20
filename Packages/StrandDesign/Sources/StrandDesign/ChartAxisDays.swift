import Foundation

public enum ChartAxisDays {

    public static func spanning(_ dates: [Date],
                                targetLabels: Int = 5,
                                calendar: Calendar = .current) -> [Date] {
        guard targetLabels > 0, let first = dates.min(), let last = dates.max() else { return [] }
        let lo = calendar.startOfDay(for: first)
        let hi = calendar.startOfDay(for: last)
        let span = calendar.dateComponents([.day], from: lo, to: hi).day ?? 0
        guard span > 0 else { return [hi] }

        let stride = max(1, Int((Double(span + 1) / Double(targetLabels)).rounded(.up)))
        var days: [Date] = []
        var day = hi
        while day >= lo {
            days.append(day)
            guard let previous = calendar.date(byAdding: .day, value: -stride, to: day) else { break }

            day = calendar.startOfDay(for: previous)
        }
        return days.reversed()
    }

    public static func needsYear(_ marks: [Date], calendar: Calendar = .current) -> Bool {
        let monthDays = marks.map { mark -> String in
            let parts = calendar.dateComponents([.month, .day], from: mark)
            return "\(parts.month ?? 0)-\(parts.day ?? 0)"
        }
        return Set(monthDays).count != monthDays.count
    }

    public static func labelFormat(for marks: [Date], calendar: Calendar = .current) -> Date.FormatStyle {
        needsYear(marks, calendar: calendar)
            ? .dateTime.month(.abbreviated).day().year(.twoDigits)
            : .dateTime.month(.abbreviated).day()
    }

}
