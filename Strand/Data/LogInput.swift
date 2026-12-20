import Foundation
import WhoopStore

struct LogHabits: Codable, Equatable {
    var usage: [String: Int] = [:]
    var words: [String: String] = [:]

    private static let mostWords = 200

    mutating func picked(_ item: LogItem, query: String) {
        usage[item.id, default: 0] += 1
        guard query.count >= 3, query.count <= 40, LogInput.score(query, item) < 100 else { return }
        words[query] = item.id
        if words.count > Self.mostWords, let oldest = words.keys.first(where: { $0 != query }) { words[oldest] = nil }
    }

    mutating func undo(_ item: LogItem, query: String) {
        if let n = usage[item.id] { usage[item.id] = n > 1 ? n - 1 : nil }
        if words[query] == item.id { words[query] = nil }
    }

    func score(_ query: String, _ item: LogItem) -> Int {
        var best = 0
        for (phrase, id) in words where id == item.id {
            if phrase == query { best = max(best, 120) }
            else if query.count >= 2, phrase.hasPrefix(query) { best = max(best, 90) }
            else if " \(query) ".contains(" \(phrase) ") { best = max(best, 90) }
        }
        return best
    }
}

enum LogDestination: String, CaseIterable, Identifiable {
    case bloodwork, measurements, journal, timeline, nutrition

    var id: String { rawValue }

    private var words: [String] {
        switch self {
        case .bloodwork: ["bloodwork", "blood work", "blood test", "blood results", "lab report", "lab results", "labs"]
        case .measurements: ["measurements", "measure", "waist", "height", "body fat"]
        case .journal: ["journal", "diary"]
        case .timeline: ["timeline", "my day"]
        case .nutrition: ["nutrition", "calories", "macros", "my food", "food log"]
        }
    }

    static func found(in text: String) -> [LogDestination] {
        let said = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard said.count >= 3 else { return [] }
        return allCases.filter { place in
            place.words.contains { $0.hasPrefix(said) || " \(said) ".contains(" \($0) ") }
        }
    }

    static func isNamed(in text: String) -> Bool {
        let said = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.contains { $0.words.contains(said) }
    }
}

enum LogInput {
    struct Parsed: Equatable {
        var count = 1
        var amount: Double?
        var unit: String?
        var minutes: Int?

        var atMinute: Int?
        var note: String?

        var moodScore: Int?

        var query = ""
    }

    private static let words: [String: Int] = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5]

    private static func firstMatch(_ pattern: String, in text: String) -> (range: Range<String.Index>, groups: [String?])? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(m.range, in: text) else { return nil }
        let groups = (1..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } }
        return (range, groups)
    }

    static func kilograms(_ value: Double, pounds: Bool) -> Double? {
        let kg = pounds ? value * 0.45359237 : value
        return (25...300).contains(kg) ? (kg * 10).rounded() / 10 : nil
    }

    static func parse(_ raw: String, nowMinute: Int) -> Parsed {
        var text = " " + raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) + " "
        var out = Parsed()
        func cut(_ range: Range<String.Index>) { text.replaceSubrange(range, with: " ") }

        if let m = firstMatch(#"^\s*(?:(?:my\s+)?(?:weight|weigh|weighed|scale)\s*(?:is|in|at|:)?\s*)?(\d{2,3}(?:[.,]\d+)?)\s*(kg|kgs|kilos|lb|lbs|pounds)?\s*$"#, in: text),
           let v = m.groups[0].flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }),
           m.groups[1] != nil || text.contains("w") || text.contains("scale"),
           let kg = kilograms(v, pounds: m.groups[1].map { $0.hasPrefix("l") || $0.hasPrefix("p") } ?? false) {
            out.amount = kg
            out.unit = "kg"
            out.query = "weight"
            return out
        }
        if let m = firstMatch(#"^\s*mood\s*(?:is|:|=)?\s*([1-5])(?:\s*/\s*5)?\s*$"#, in: text), let v = m.groups[0].flatMap(Int.init) {
            out.moodScore = v
            out.query = "mood"
            return out
        }
        if let m = firstMatch(#"\bat\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b"#, in: text), let h = m.groups[0].flatMap(Int.init), h < 24 {
            let minute = m.groups[1].flatMap(Int.init) ?? 0
            var hour = h
            if m.groups[2] == "pm", hour < 12 { hour += 12 }
            if m.groups[2] == "am", hour == 12 { hour = 0 }
            var at = hour * 60 + minute

            if m.groups[2] == nil, hour < 12, (hour + 12) * 60 + minute <= nowMinute { at = (hour + 12) * 60 + minute }
            out.atMinute = at
            cut(m.range)
        }
        if let m = firstMatch(#"\b(\d+(?:\.\d+)?)\s*(hours|hour|hou|ho|hrs|hr|h)\b"#, in: text), let v = m.groups[0].flatMap(Double.init) {
            out.minutes = Int((v * 60).rounded())
            cut(m.range)
        } else if let m = firstMatch(#"\b(\d+)\s*(minutes|minute|minu\w*|mins|min|mi|m)\b"#, in: text), let v = m.groups[0].flatMap(Int.init) {

            if m.groups[1] == "m", v >= 200 {
                out.amount = Double(v)
                out.unit = "ml"
            } else {
                out.minutes = v
            }
            cut(m.range)
        }
        if let m = firstMatch(#"\b(\d+(?:[.,]\d+)?)\s*(ml|litres|liters|litre|liter|l)\b"#, in: text),
           let v = m.groups[0].flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }) {
            out.amount = m.groups[1] == "ml" ? v : v * 1000
            out.unit = "ml"
            cut(m.range)
        } else if let m = firstMatch(#"\b(\d+)\s*mg\b"#, in: text), let v = m.groups[0].flatMap(Double.init) {
            out.amount = v
            out.unit = "mg"
            cut(m.range)
        }
        if let m = firstMatch(#"^\s*(\d+|a|an|one|two|three|four|five)\s+(?=\S)"#, in: text), let first = m.groups[0] {
            out.count = max(1, Int(first) ?? words[first] ?? 1)
            cut(m.range)
        }
        out.query = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return out
    }

    static func score(_ query: String, _ item: LogItem) -> Int {
        guard !query.isEmpty else { return 0 }
        let singular = query.count > 3 && query.hasSuffix("s") ? String(query.dropLast()) : query
        var best = 0
        for (index, name) in ([item.name.lowercased()] + item.aliases).enumerated() {
            let bonus = index == 0 ? 5 : 0
            if name == query || name == singular { best = max(best, 100 + bonus) }
            else if name.hasPrefix(query) { best = max(best, 80 + bonus) }
            else if name.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { best = max(best, 60 + bonus) }
            else if query.count >= 3, name.contains(query) { best = max(best, 40 + bonus) }
            else if query.count >= 4, distance(query, name) <= 1 { best = max(best, 30 + bonus) }
        }
        return best
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard abs(a.count - b.count) <= 1 else { return 2 }
        var row = Array(0...b.count)
        for i in 1...max(1, a.count) where !a.isEmpty {
            var previous = row[0]
            row[0] = i
            for j in 1...max(1, b.count) where !b.isEmpty {
                let saved = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = saved
            }
        }
        return row[b.count]
    }

    private static let fillers: Set<String> = ["i", "ive", "i've", "just", "had", "have", "having", "took", "take", "drank",
                                               "did", "do", "went", "got", "some", "my", "today"]

    private static func withoutFillers(_ part: String) -> String {
        var words = part.split(whereSeparator: \.isWhitespace).map(String.init)
        while words.count > 1, fillers.contains(words[0]) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    static func lookupWords(_ raw: String) -> String {
        parse(withoutFillers(raw.lowercased()), nowMinute: 0).query
    }

    static func namesNothing(_ raw: String, items: [LogItem]) -> Bool {
        let query = lookupWords(raw)
        return query.contains(" ") && !items.contains { $0.name.lowercased().contains(query) || $0.aliases.contains(query) }
    }

    static func results(_ raw: String, items: [LogItem], nowMinute: Int? = nil, habits: LogHabits = LogHabits()) -> [(item: LogItem, parsed: Parsed)] {
        guard !isQuestion(raw) else { return [] }
        let parts = raw.lowercased()
            .replacingOccurrences(of: " and ", with: ",")
            .replacingOccurrences(of: " then ", with: ",")
            .replacingOccurrences(of: " plus ", with: ",")
            .replacingOccurrences(of: "&", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "+", with: ",")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let cal = Calendar.current
        let parts0 = cal.dateComponents([.hour, .minute], from: Date())
        let now = nowMinute ?? ((parts0.hour ?? 0) * 60 + (parts0.minute ?? 0))
        func ranked(_ parsed: Parsed) -> [LogItem] {
            if parsed.query.isEmpty {

                let implied = parsed.unit == "ml" ? "water" : parsed.unit == "mg" ? "coffee" : nil
                if let implied { return items.filter { $0.id == implied } }

                return items.filter { habits.usage[$0.id] != nil }
                    .sorted { (habits.usage[$0.id] ?? 0, $1.name) > (habits.usage[$1.id] ?? 0, $0.name) }
            }
            func found(_ query: String) -> [LogItem] {
                items.map { ($0, max(score(query, $0), habits.score(query, $0))) }.filter { $0.1 > 0 }
                    .sorted { a, b in

                        let left = (a.1 / 20, habits.usage[a.0.id] ?? 0, a.1), right = (b.1 / 20, habits.usage[b.0.id] ?? 0, b.1)
                        return left != right ? left > right : a.0.name < b.0.name
                    }.map(\.0)
            }
            let whole = found(parsed.query)

            guard whole.isEmpty, let last = parsed.query.split(separator: " ").last, parsed.query.contains(" "), last.count >= 3 else { return whole }
            return found(String(last))
        }
        if parts.count > 1 {
            var out: [(item: LogItem, parsed: Parsed)] = []
            for part in parts {
                let parsed = parse(withoutFillers(part), nowMinute: now)
                if let top = ranked(parsed).first, !out.contains(where: { $0.item.id == top.id }) { out.append((top, parsed)) }
            }
            return out
        }
        let parsed = parse(withoutFillers(raw.lowercased()), nowMinute: now)
        return ranked(parsed).prefix(5).map { ($0, parsed) }
    }

    static func isQuestion(_ raw: String) -> Bool {
        let text = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        if text.hasSuffix("?") { return true }
        let first = text.split(separator: " ").first.map(String.init) ?? ""
        return text.contains(" ") && ["why", "how", "what", "when", "should", "is", "does", "can"].contains(first)
    }

    static func describe(_ p: Parsed, clock: (Int) -> String) -> String? {
        var parts: [String] = []
        if p.count > 1 { parts.append("×\(p.count)") }
        if let a = p.amount, p.unit == "kg" { parts.append("\(a.formatted(.number.precision(.fractionLength(0...1)))) kg") }
        else if let a = p.amount, p.unit == "reps" { parts.append(String(localized: "\(Int(a.rounded())) reps")) }
        else if let a = p.amount, p.unit == "s" { parts.append(Tally.holdText(Int(a.rounded()))) }
        else if let a = p.amount, let u = p.unit { parts.append("\(Int(a.rounded())) \(u)") }
        if let s = p.moodScore { parts.append(MoodStore.label(for: s)) }
        if let m = p.minutes { parts.append("\(m) min") }
        if let at = p.atMinute { parts.append("at \(clock(at))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension LogTimeline {

    private static func features(minute: Int, weekend: Bool, wake: Int, awake: Int? = nil) -> [Double] {
        let angle = Double(minute) / 1440 * 2 * .pi
        let sinceWake = awake.map { Double($0) / 1440 * 4 } ?? Double(((minute - wake) % 1440 + 1440) % 1440) / 1440
        return [sin(angle), cos(angle), weekend ? 0.35 : 0, sinceWake]
    }

    static func minutesAwake(at ts: Int, wakes: [Int]) -> Int? {
        guard let wake = wakes.last(where: { $0 <= ts }), ts - wake < 86_400 else { return nil }
        return (ts - wake) / 60
    }

    static func weighInDue(weighIns: [Int], wakes: [Int], now: Int, calendar: Calendar = .current) -> Bool {
        let recent = weighIns.filter { $0 > now - 30 * 86_400 && $0 <= now }
        let days = Set(recent.map { calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval($0))) })
        guard days.count >= 3 else { return false }
        func minuteOfDay(_ ts: Int) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ts)))
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        func middle(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }
        let awake = recent.compactMap { minutesAwake(at: $0, wakes: wakes) }
        if let current = minutesAwake(at: now, wakes: wakes), !awake.isEmpty {
            if let last = wakes.last(where: { $0 <= now }), recent.contains(where: { $0 >= last }) { return false }
            return current <= middle(awake) + 180
        }
        if days.contains(calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(now)))) { return false }
        let clock = middle(recent.map(minuteOfDay))
        let gap = abs(minuteOfDay(now) - clock)
        return min(gap, 1440 - gap) <= 180
    }

    static func usuals(history: [LogEntryRow], minute: Int, weekday: Int, wake: Int = 7 * 60, now: Int? = nil, wakes: [Int] = [],
                       calendar: Calendar = .current, k: Int = 15, limit: Int = 8) -> [String] {

        let rows = history.filter { $0.answer != false && $0.item != "mood" && !LogCatalog.automatic.contains($0.item) }
            .map { row -> LogEntryRow in
                guard row.item == FoodLog.item else { return row }
                var r = row
                r.item = "meal"
                return r
            }
        var frequency: [String: Double] = [:]
        var known: [(item: String, at: [Double], ts: Int)] = []
        let hour = minute / 60
        let awakeNow = now.flatMap { minutesAwake(at: $0, wakes: wakes) }
        for row in rows {
            var weight = 1.0
            if let start = row.start {
                let date = Date(timeIntervalSince1970: TimeInterval(start))
                let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
                let h = parts.hour ?? 0
                let awake = minutesAwake(at: start, wakes: wakes)
                if let awake, let awakeNow {
                    if abs(awake - awakeNow) <= 120 { weight += 2 }
                } else if min(abs(h - hour), 24 - abs(h - hour)) <= 2 { weight += 2 }
                let m = h * 60 + (parts.minute ?? 0)
                let d = parts.weekday ?? 2
                known.append((row.item, features(minute: m, weekend: d == 1 || d == 7, wake: wake, awake: awakeNow == nil ? nil : awake), start))
            }
            frequency[row.item, default: 0] += weight
        }
        let here = features(minute: minute, weekend: weekday == 1 || weekday == 7, wake: wake, awake: awakeNow)
        let nearest = known.map { entry -> (String, Double) in
            (entry.item, zip(entry.at, here).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot())
        }.sorted { $0.1 < $1.1 }.prefix(k)
        var votes: [String: Double] = [:]
        for (item, d) in nearest { votes[item, default: 0] += 1 / (d + 0.1) }

        let span = Double((known.map(\.ts).max() ?? 0) - (known.map(\.ts).min() ?? 0)) / 86_400
        let trust = min(1, span / 14)
        let topF = max(frequency.values.max() ?? 1, 1), topV = max(votes.values.max() ?? 1, 0.0001)
        var score: [String: Double] = [:]
        for item in Set(frequency.keys).union(votes.keys) {
            score[item] = trust * (votes[item] ?? 0) / topV + (1 - trust) * (frequency[item] ?? 0) / topF
        }
        let ordered = score.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        var out: [String] = []
        for id in ordered + starterUsuals where !out.contains(id) { out.append(id) }
        return Array(out.prefix(limit))
    }
}

extension Repository {

    func logUsage() async -> [String: Int] {
        let now = Date()
        let rows = await logEntries(from: Repository.localDayKey(now.addingTimeInterval(-60 * 86_400)), to: Repository.localDayKey(now))
        return rows.filter { $0.answer != false }.reduce(into: [:]) { $0[$1.item, default: 0] += 1 }
    }

    func logWakes() async -> [Int] {
        let now = Int(Date().timeIntervalSince1970)
        return await allSleepSessions(days: 60)
            .filter { $0.endTs <= now && $0.endTs - $0.startTs >= 3 * 3600 }.map(\.endTs).sorted()
    }

    func weighInDue() async -> Bool {
        guard let store = await storeHandle() else { return false }
        let weighIns = ((try? await store.bodyMeasurements(deviceId: deviceId)) ?? []).filter { $0.kind == .weight }.map(\.ts)
        return LogTimeline.weighInDue(weighIns: weighIns, wakes: await logWakes(), now: Int(Date().timeIntervalSince1970))
    }

    func logUsuals() async -> [String] {
        let now = Date()
        let cal = Calendar.current
        let history = await logEntries(from: Repository.localDayKey(now.addingTimeInterval(-60 * 86_400)),
                                       to: Repository.localDayKey(now))
        let parts = cal.dateComponents([.hour, .minute, .weekday], from: now)
        let routine = await usualRoutine()
        return LogTimeline.usuals(history: history, minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                                  weekday: parts.weekday ?? 2, wake: routine.wake,
                                  now: Int(now.timeIntervalSince1970), wakes: await logWakes())
    }
}

struct LogGuess: Equatable, Sendable {
    var thing: String
    var count: Int?
    var millilitres: Int?
    var milligrams: Int?
    var minutes: Int?
    var hour24: Int?
    var kilograms: Double?
    var pounds: Double?
    var moodScore: Int?
}

protocol LogModel: Sendable {
    var isAvailable: Bool { get }
    func prewarm() async

    func read(_ text: String, knownItems: [String]) async -> [LogGuess]
}

extension LogInput {

    static func isSentence(_ raw: String) -> Bool { raw.split(whereSeparator: \.isWhitespace).count >= 4 }

    static func worthAsking(_ raw: String, ruleResults: Int) -> Bool {
        let words = raw.split(whereSeparator: \.isWhitespace).count
        guard !isQuestion(raw), words >= 2 else { return false }
        return ruleResults == 0 || words >= 4
    }

    private static let spoken: [String: Int] = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                                                "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
                                                "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45,
                                                "fifty": 50, "sixty": 60, "ninety": 90, "couple": 2, "double": 2, "half": 1]

    private static func saidNumbers(_ raw: String) -> Set<Int> {
        var out = Set<Int>()
        let text = raw.lowercased()
        for token in text.split(whereSeparator: { !$0.isNumber && !$0.isLetter }) {
            let t = String(token)
            if let n = Int(t) { out.insert(n) }
            if let n = spoken[t] { out.insert(n) }

            let digits = t.prefix(while: \.isNumber)
            if let n = Int(digits) { out.insert(n) }
        }
        return out
    }

    private static func saidDecimals(_ raw: String) -> Set<Double> {
        var out = Set<Double>()
        for match in raw.matches(of: /\d+(?:[.,]\d+)?/) {
            if let v = Double(match.output.replacingOccurrences(of: ",", with: ".")) { out.insert(v) }
        }
        return out
    }

    private static func saidMinutes(_ raw: String) -> Set<Int> {
        let text = raw.lowercased()
        var out = Set<Int>()
        if text.contains("half an hour") || text.contains("half hour") { out.insert(30) }
        if text.contains("quarter of an hour") || text.contains("quarter hour") { out.insert(15) }
        if text.contains("three quarters of an hour") { out.insert(45) }
        if text.contains("an hour") || text.contains("one hour") { out.insert(60) }
        if text.contains("hour and a half") { out.insert(90) }
        for match in text.matches(of: /(\d+)\s*(?:h|hr|hrs|hour|hours)\s*(?:and\s*)?(\d{1,2})?\b/) {
            guard let hours = Int(match.1) else { continue }
            out.insert(hours * 60)
            if let more = match.2.flatMap({ Int($0) }) { out.insert(hours * 60 + more) }
        }
        for match in text.matches(of: /(\d+(?:\.\d+)?)\s*(?:h|hr|hrs|hour|hours)\b/) {
            if let hours = Double(match.1) { out.insert(Int(hours * 60)) }
        }
        for match in text.matches(of: /([a-z]+)\s+hours?\b/) {
            if let hours = spoken[String(match.1)] { out.insert(hours * 60) }
        }
        return out
    }

    private static func saidMillilitres(_ raw: String) -> Set<Int> {
        let text = raw.lowercased()
        var out = Set<Int>()
        if text.contains("half a litre") || text.contains("half a liter") { out.insert(500) }
        for match in text.matches(of: /(\d+(?:\.\d+)?)\s*(pints?|l|litres?|liters?)\b/) {
            guard let amount = Double(match.1) else { continue }
            out.insert(Int(amount * (match.2.hasPrefix("p") ? 568 : 1000)))
        }
        for match in text.matches(of: /([a-z]+)\s+(pints?|litres?|liters?)\b/) {
            guard let amount = spoken[String(match.1)] else { continue }
            out.insert(amount * (match.2.hasPrefix("p") ? 568 : 1000))
        }
        return out
    }

    static func checked(_ guesses: [LogGuess], text: String, items: [LogItem]) -> [(item: LogItem, parsed: Parsed)] {
        let said = saidNumbers(text)
        let minutes = saidMinutes(text)
        let millilitres = saidMillilitres(text)
        func kept(_ n: Int?) -> Int? { n.flatMap { said.contains($0) ? $0 : nil } }
        var out: [(item: LogItem, parsed: Parsed)] = []
        for guess in guesses {
            let query = guess.thing.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let ranked = items.map { ($0, score(query, $0)) }.filter { $0.1 >= 60 }.sorted { $0.1 > $1.1 }
            guard let item = ranked.first?.0, !out.contains(where: { $0.item.id == item.id }) else { continue }
            var parsed = Parsed()
            parsed.query = query

            if item.id == "weight" {
                let said = saidDecimals(text)
                let kg = guess.kilograms.flatMap { said.contains($0) ? LogInput.kilograms($0, pounds: false) : nil }
                let lb = guess.pounds.flatMap { said.contains($0) ? LogInput.kilograms($0, pounds: true) : nil }
                guard let weight = kg ?? lb else { continue }
                parsed.amount = weight
                parsed.unit = "kg"
                out.append((item, parsed))
                continue
            }
            if item.id == "mood" {
                guard let score = guess.moodScore, MoodStore.scale.contains(score) else { continue }
                parsed.moodScore = score
                out.append((item, parsed))
                continue
            }

            parsed.count = item.kind == .count ? max(1, min(20, kept(guess.count) ?? 1)) : 1
            parsed.minutes = guess.minutes.flatMap { said.contains($0) || minutes.contains($0) ? $0 : nil }
            if let ml = guess.millilitres.flatMap({ said.contains($0) || millilitres.contains($0) ? $0 : nil }) { parsed.amount = Double(ml); parsed.unit = "ml" }
            else if let mg = kept(guess.milligrams) { parsed.amount = Double(mg); parsed.unit = "mg" }
            if let hour = guess.hour24, (0...23).contains(hour), said.contains(hour) || said.contains(hour - 12) {
                parsed.atMinute = hour * 60
            }
            out.append((item, parsed))
        }
        return out
    }
}

enum LogModelAnswer {
    static let names: [String] = [
        "ADHD medicine", "Acupuncture", "Added sugar", "Alcohol", "American football", "Anti-anxiety", "Archery",
        "Ashwagandha", "Australian football", "Badminton", "Ballet", "Baseball", "Basketball", "Billiards",
        "Birth control", "Blue-light glasses", "Bodybuilding", "Boot camp", "Bouldering", "Bowling", "Boxing",
        "Breakdancing", "Breathing", "CBD", "CPAP", "Calcium", "Calisthenics", "Cannabis", "Cheerleading",
        "Climbing", "Coffee", "Cold shower", "Collagen", "Compression", "Cooling mattress", "Cramps", "Creatine",
        "Cricket", "CrossFit", "Cupping", "Curling", "Cycling", "Dairy", "Dairy-free", "Dancing", "Darts",
        "Daylight 20+ min", "Disc golf", "Ear plugs", "Electrolytes", "Elliptical", "Energy drink", "Eye mask",
        "Fencing", "Fever", "Field hockey", "Fish oil", "Fishing", "Foot bath", "Frisbee", "Gaelic football",
        "Gaming", "Gluten-free", "Golf", "Gymnastics", "HIIT", "Handball", "Hiking", "Horseback riding", "Hot tub",
        "Humidifier", "Hunting", "Hurling/Camogie", "Ice Hockey", "Ice bath", "Ice skating", "Indoor cycle",
        "Injury", "Inline skating", "Intimacy", "Iron", "Jiu jitsu", "Judo", "Jump rope", "Kayaking", "Keto",
        "Kickboxing", "Kiteboarding", "Lacrosse", "Late meal", "Low carb", "Magnesium", "Martial arts", "Massage",
        "Massage gun", "Meal", "Meditation", "Melatonin", "Mindfulness", "Mood", "Morning sunlight", "Motocross",
        "Motor racing", "Mountain biking", "Mouth tape", "Multivitamin", "Nap", "Nasal strip", "Netball",
        "Nordic walking", "Open-water swim", "Outdoor climbing", "PMS", "Padel", "Pain medicine", "Pet in bedroom",
        "Physical therapy", "Pickleball", "Pilates", "Pool swim", "Powerlifting", "Pregnant", "Probiotics",
        "Protein", "Racquetball", "Reading in bed", "Red light", "Row machine", "Rowing", "Rucking", "Rugby",
        "Running", "Sailing", "Sand volleyball", "Sauna", "Screen in bed", "Scuba diving", "Seasonal allergies",
        "Shared bed", "Sick", "Skateboarding", "Skiing", "Sleep medicine", "Snowboarding", "Snowshoeing", "Soccer",
        "Softball", "Spikeball", "Spinning", "Squash", "Stair climber", "Stand-up paddleboard", "Stressful day",
        "Stretching", "Surfing", "Table tennis", "Talk therapy", "Tea", "Tennis", "Tobacco", "Travelling",
        "Treadmill run", "Treadmill walk", "Turmeric", "Vegan", "Vegetarian", "Vitamin A", "Vitamin B12",
        "Vitamin B6", "Vitamin C", "Vitamin D", "Vitamin E", "Vitamin K", "Volleyball", "Walking", "Water",
        "Water polo", "Weight", "Weight-loss medicine", "Weighted blanket", "Weightlifting", "Wheelchair",
        "White noise", "Woke with artificial light", "Woke with daylight", "Woken in the night", "Yoga", "Zinc",
    ]

    static var grammar: String {
        #"""
        root ::= "{\"entries\":[" (entry ("," entry){0,7})? "]}"
        entry ::= "{\"thing\":" name ("," "\"minutes\":" int)? ("," "\"count\":" int)? ("," "\"millilitres\":" int)? ("," "\"score\":" int)? ("," "\"kg\":" number)? ("," "\"lb\":" number)? "}"
        int ::= [0-9]{1,5}
        number ::= [0-9]{1,3} ("." [0-9]{1,2})?

        """# + "name ::= " + names.map { #""\"\#($0)\"""# }.joined(separator: " | ") + "\n"
    }
}
