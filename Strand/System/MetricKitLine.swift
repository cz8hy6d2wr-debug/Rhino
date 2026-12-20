import Foundation

enum MetricKitLine {

    struct Exit: Equatable {
        let reason: String
        let count: Int
    }

    struct Day: Equatable {
        var begin: Date
        var end: Date
        var appVersion: String
        var foreground: TimeInterval?
        var background: TimeInterval?
        var cpu: TimeInterval?
        var peakMemoryBytes: Double?
        var diskWriteBytes: Double?
        var hangs: Int?

        var scrollHitchMsPerS: Double?
        var exits: [Exit] = []
    }

    static func day(_ d: Day, timeZone: TimeZone = .current) -> String {
        var parts: [String] = []
        if let v = d.foreground { parts.append("foreground \(duration(v))") }
        if let v = d.background { parts.append("background \(duration(v))") }
        if let v = d.cpu { parts.append("CPU \(duration(v))") }
        if let v = d.peakMemoryBytes { parts.append("peak memory \(bytes(v))") }
        if let v = d.diskWriteBytes { parts.append("disk writes \(bytes(v))") }
        if let v = d.hangs { parts.append("hangs \(v)") }
        if let v = d.scrollHitchMsPerS, v.isFinite { parts.append(String(format: "scroll hitches %.1f ms/s", v)) }
        let exits = d.exits.filter { $0.count > 0 }
        parts.append("exits: " + (exits.isEmpty ? "none" : exits.map { "\($0.reason) \($0.count)" }
            .joined(separator: ", ")))
        return "MetricKit day \(stamp(d.begin, timeZone)) → \(stamp(d.end, timeZone)) (NOOP \(d.appVersion)): "
            + parts.joined(separator: ", ")
    }

    static func diagnostic(_ kind: String, appVersion: String, at: Date, detail: String,
                           timeZone: TimeZone = .current) -> String {
        "MetricKit \(kind) (NOOP \(appVersion), reported \(stamp(at, timeZone))): \(detail)"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "?" }
        if seconds < 10 {
            let tenths = (seconds * 10).rounded() / 10
            return tenths == tenths.rounded() ? "\(Int(tenths))s" : String(format: "%.1fs", tenths)
        }
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    static func bytes(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else { return "?" }
        let mb = value / 1_048_576
        if mb >= 1000 { return String(format: "%.1f GB", mb / 1024) }
        return "\(Int(mb.rounded())) MB"
    }

    private static func stamp(_ date: Date, _ timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}
