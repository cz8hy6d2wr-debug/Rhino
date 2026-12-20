import Foundation

public enum WhoopDayKeying {

    public static func wakeDayKey(wake: Date?, end: Date?, start: Date?, tzOffsetMin: Int) -> String? {
        guard let d = wake ?? end ?? start else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: tzOffsetMin * 60) ?? TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
