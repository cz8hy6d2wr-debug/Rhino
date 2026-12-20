import Foundation
import StrandAnalytics
import WhoopProtocol
import WhoopStore

enum PhoneUse {

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("NightModel", isDirectory: true)
    }
    static var file: URL { directory.appendingPathComponent("phone-use.jsonl") }

    static let openCapSeconds = 10 * 60

    static func append(_ event: String, at date: Date = Date()) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let line = "{\"t\":\(Int(date.timeIntervalSince1970)),\"e\":\"\(event)\"}\n"
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }

    static func events() -> [(t: Int, unlock: Bool)] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let t = (o["t"] as? NSNumber)?.intValue, let e = o["e"] as? String else { return nil }
            return (t, e == "unlock")
        }
    }

    static func intervals(from: Int, to: Int) -> [(start: Int, end: Int)] {
        let ev = events().sorted { $0.t < $1.t }
        var out: [(start: Int, end: Int)] = []
        var open: Int? = nil
        for e in ev {
            if e.unlock {
                if let o = open { out.append((o, min(e.t, o + openCapSeconds))) }
                open = e.t
            } else if let o = open {
                out.append((o, min(e.t, o + openCapSeconds))); open = nil
            }
        }
        if let o = open { out.append((o, o + openCapSeconds)) }
        return out.filter { $0.end > from && $0.start < to }
    }

    static func prune(now: Date = Date()) {
        let cutoff = Int(now.timeIntervalSince1970) - 120 * 86_400
        let ev = events()
        guard ev.contains(where: { $0.t < cutoff }) else { return }
        let kept = ev.filter { $0.t >= cutoff }.map { "{\"t\":\($0.t),\"e\":\"\($0.unlock ? "unlock" : "lock")\"}\n" }.joined()
        try? Data(kept.utf8).write(to: file, options: .atomic)
    }
}

enum NotSleepMarks {
    struct Mark: Codable, Equatable {
        var start: Int
        var end: Int
        var markedAt: Int

        var source: String
        var build: String
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("NightLabels", isDirectory: true)
    }

    static var url: URL { directory.appendingPathComponent("not-sleep.json") }

    static func all() -> [Mark] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Mark].self, from: $0) } ?? []
    }

    static var windows: [(start: Int, end: Int)] { all().map { (start: $0.start, end: $0.end) } }

    static func add(start: Int, end: Int, source: String, now: Date = Date()) {
        guard end > start else { return }
        var marks = all().filter { !($0.start == start && $0.end == end) }
        marks.append(Mark(start: start, end: end, markedAt: Int(now.timeIntervalSince1970), source: source,
                          build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))
        save(marks)
    }

    static func remove(start: Int, end: Int) {
        save(all().filter { !($0.start == start && $0.end == end) })
    }

    static func covers(start: Int, end: Int, marks: [(start: Int, end: Int)] = windows) -> Bool {
        DismissedSleepSpans.isSuppressed(sessionStart: start, sessionEnd: end, windows: marks)
    }

    private static func save(_ marks: [Mark]) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(marks) { try? data.write(to: url, options: .atomic) }
    }
}

enum MorningCheckIns {
    struct Answer: Codable, Equatable {

        var day: String

        var feel: String
        var answeredAt: Int

        var asleepMin: Int?
        var build: String
    }

    static var url: URL { NotSleepMarks.directory.appendingPathComponent("morning-checkin.json") }

    nonisolated(unsafe) private static var cache: [Answer]?

    static func all() -> [Answer] {
        if let cache { return cache }
        let read = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Answer].self, from: $0) } ?? []
        cache = read
        return read
    }

    static func answer(for day: String) -> Answer? { all().first { $0.day == day } }

    static func set(_ feel: String, day: String, asleepMin: Int?, now: Date = Date()) {
        var answers = all().filter { $0.day != day }
        answers.append(Answer(day: day, feel: feel, answeredAt: Int(now.timeIntervalSince1970), asleepMin: asleepMin,
                              build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))
        try? FileManager.default.createDirectory(at: NotSleepMarks.directory, withIntermediateDirectories: true)
        cache = answers
        if let data = try? JSONEncoder().encode(answers) { try? data.write(to: url, options: .atomic) }
    }
}
