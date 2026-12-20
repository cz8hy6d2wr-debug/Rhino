import Foundation

public enum BadClockDiagnostics {

    public static func isoDay(_ unix: Int) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }

    public static func hoursOffset(_ unix: Int, now: Int) -> String {
        let h = (unix - now) / 3600
        if h > 0 { return "\(h)h ahead" }
        if h < 0 { return "\(-h)h behind" }
        return "~now"
    }

    public static func droppedSpanClause(oldest: Int?, newest: Int?, now: Int) -> String {
        guard let o = oldest, let n = newest else { return "" }
        let offset = hoursOffset(n, now: now)
        if o == n { return " (dated \(isoDay(n)), \(offset))" }
        return " (dated \(isoDay(o)) -> \(isoDay(n)), \(offset))"
    }
}
