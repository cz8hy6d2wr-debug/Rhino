import Foundation

extension Notification.Name {

    static let noopTallyChanged = Notification.Name("noop.tallyChanged")
}

enum Tally {
    struct Exercise: Hashable, Sendable, Identifiable {

        let key: String
        let name: String
        let symbol: String

        let liftName: String

        let primaryMuscle: String
        let secondaryMuscles: [String]

        let seconds: Bool

        let hue: Int

        let patterns: [String]

        var id: String { key }
        var itemID: String { Tally.prefix + key }
        var unit: String { seconds ? "s" : "reps" }

        var defaultAmount: Int { seconds ? 30 : 10 }
    }

    static let prefix = "tally."

    static let exercises: [Exercise] = [
        Exercise(key: "dips", name: "Dips", symbol: "figure.strengthtraining.functional", liftName: "Chest Dip",
                 primaryMuscle: "chest", secondaryMuscles: ["triceps", "side_delts"], seconds: false, hue: 0xFF6F61,
                 patterns: [#"отжиман\w*\s+на\s+брусь\w*"#, #"dips?\b"#, #"брусь\w*"#]),
        Exercise(key: "chinups", name: "Chin-ups", symbol: "figure.play", liftName: "Chin-Up",
                 primaryMuscle: "lats", secondaryMuscles: ["biceps", "forearms"], seconds: false, hue: 0x5BC8FF,
                 patterns: [#"chin[\s-]?ups?\b"#]),
        Exercise(key: "pushups", name: "Push-ups", symbol: "figure.core.training", liftName: "Push-Up",
                 primaryMuscle: "chest", secondaryMuscles: ["triceps", "side_delts", "abdominals"], seconds: false, hue: 0xFF8A5B,
                 patterns: [#"push[\s-]?ups?\b"#, #"press[\s-]?ups?\b"#, #"liegestütz\w*"#, #"отжим\w*"#]),
        Exercise(key: "pullups", name: "Pull-ups", symbol: "figure.play", liftName: "Pull-Up",
                 primaryMuscle: "lats", secondaryMuscles: ["biceps", "forearms"], seconds: false, hue: 0x3FD3E8,
                 patterns: [#"pull[\s-]?ups?\b"#, #"klimmz[uü]g\w*"#, #"подтяг\w*"#]),
        Exercise(key: "squats", name: "Squats", symbol: "figure.cross.training", liftName: "Bodyweight Squat",
                 primaryMuscle: "quadriceps", secondaryMuscles: ["glutes", "hamstrings", "calves"], seconds: false, hue: 0xD7F25C,
                 patterns: [#"squats?\b"#, #"kniebeuge\w*"#, #"присед\w*"#]),
        Exercise(key: "lunges", name: "Lunges", symbol: "figure.step.training", liftName: "Walking Lunge",
                 primaryMuscle: "glutes", secondaryMuscles: ["quadriceps", "hamstrings", "calves"], seconds: false, hue: 0xB8E35A,
                 patterns: [#"lunges?\b"#, #"ausfallschritt\w*"#, #"выпад\w*"#]),
        Exercise(key: "situps", name: "Sit-ups", symbol: "figure.core.training", liftName: "Sit-Up",
                 primaryMuscle: "abdominals", secondaryMuscles: ["hip_flexors"], seconds: false, hue: 0xB78CFF,
                 patterns: [#"sit[\s-]?ups?\b"#, #"crunch(es)?\b"#, #"скручиван\w*"#]),
        Exercise(key: "burpees", name: "Burpees", symbol: "figure.highintensity.intervaltraining", liftName: "Burpee",
                 primaryMuscle: "quadriceps", secondaryMuscles: ["chest", "hamstrings", "calves"], seconds: false, hue: 0xFFB454,
                 patterns: [#"burpees?\b"#, #"б[её]рпи\b"#]),
        Exercise(key: "plank", name: "Plank", symbol: "figure.pilates", liftName: "Plank",
                 primaryMuscle: "abdominals", secondaryMuscles: ["obliques", "lower_back"], seconds: true, hue: 0x9A86FF,
                 patterns: [#"planks?\b"#, #"unterarmstütz\w*"#, #"планк\w*"#]),
    ]

    static let defaultKeys = ["pushups", "pullups", "squats"]

    private static let byItemID: [String: Exercise] = Dictionary(uniqueKeysWithValues: exercises.map { ($0.itemID, $0) })

    static func exercise(itemID: String) -> Exercise? { byItemID[itemID] }
    static func isTally(_ itemID: String) -> Bool { itemID.hasPrefix(prefix) }
    static var itemIDs: Set<String> { Set(byItemID.keys) }

    static var items: [LogItem] {
        exercises.map { e in
            LogItem(id: e.itemID, name: e.name, symbol: e.symbol, group: .tally, when: .day,
                    kind: .amount(unit: e.unit), aliases: [], questions: [])
        }
    }

    static func holdText(_ seconds: Int) -> String {
        seconds < 60 ? String(localized: "\(seconds) s") : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func amountText(_ amount: Int, of e: Exercise) -> String {
        e.seconds ? holdText(amount) : String(localized: "\(amount) reps")
    }

    static func exercise(forLiftName name: String, weightKg: Double?) -> Exercise? {
        let lower = name.lowercased()
        let ns = lower as NSString
        guard let e = exercises.first(where: { e in e.patterns.contains { pattern in
            (try? NSRegularExpression(pattern: #"(?<![\p{L}])"# + pattern))?
                .firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)) != nil
        } }) else { return nil }
        let loadedAlways: Set<String> = ["pullups", "chinups", "pushups", "dips"]
        if !loadedAlways.contains(e.key) {
            if (weightKg ?? 0) > 0 { return nil }
            if ["barbell", "dumbbell", "machine", "cable", "smith", "kettlebell", "hack", "goblet", "weighted", "band"]
                .contains(where: lower.contains) { return nil }
        }
        return e
    }

    struct Entry: Equatable {
        let exercise: Exercise

        let amount: Int
    }

    static func parse(_ text: String) -> [Entry] {
        let lower = text.lowercased()
        let ns = lower as NSString

        var hits: [(range: NSRange, exercise: Exercise)] = []
        for e in exercises {
            for pattern in e.patterns {
                guard let re = try? NSRegularExpression(pattern: #"(?<![\p{L}])"# + pattern) else { continue }
                for m in re.matches(in: lower, range: NSRange(location: 0, length: ns.length))
                where !hits.contains(where: { NSIntersectionRange($0.range, m.range).length > 0 }) {
                    hits.append((m.range, e))
                }
            }
        }
        hits.sort { $0.range.location < $1.range.location }
        guard !hits.isEmpty else { return [] }

        let firstBefore = number(in: ns.substring(to: hits[0].range.location), trailing: true, seconds: hits[0].exercise.seconds)
        var totals: [(Exercise, Int)] = []
        for (i, hit) in hits.enumerated() {
            let amount: Int?
            if firstBefore != nil {
                let from = i == 0 ? 0 : NSMaxRange(hits[i - 1].range)
                let before = number(in: ns.substring(with: NSRange(location: from, length: hit.range.location - from)),
                                    trailing: true, seconds: hit.exercise.seconds)

                let after = i == hits.count - 1
                    ? number(in: ns.substring(from: NSMaxRange(hit.range)), trailing: false, seconds: hit.exercise.seconds) : nil
                amount = before ?? after
            } else {
                let from = NSMaxRange(hit.range)
                let to = i + 1 < hits.count ? hits[i + 1].range.location : ns.length
                amount = number(in: ns.substring(with: NSRange(location: from, length: to - from)),
                                trailing: false, seconds: hit.exercise.seconds)
            }
            guard let amount, amount > 0, amount <= 10_000 else { continue }
            if let at = totals.firstIndex(where: { $0.0 == hit.exercise }) { totals[at].1 += amount }
            else { totals.append((hit.exercise, amount)) }
        }
        return totals.map { Entry(exercise: $0.0, amount: $0.1) }
    }

    private static func number(in text: String, trailing: Bool, seconds: Bool) -> Int? {
        let patterns: [(String, (NSTextCheckingResult, NSString) -> Int?)] = [
            (#"(\d{1,2}):(\d{2})"#, { m, s in
                guard seconds, let a = Int(s.substring(with: m.range(at: 1))), let b = Int(s.substring(with: m.range(at: 2))) else { return nil }
                return a * 60 + b }),
            (#"(\d+)\s*(?:x|×|\*|sets?\s+of)\s*(\d+)"#, { m, s in
                guard let a = Int(s.substring(with: m.range(at: 1))), let b = Int(s.substring(with: m.range(at: 2))) else { return nil }
                return a * b }),
            (#"(\d+)\s*(min|minutes?|mins?|minuten|мин\w*)\b"#, { m, s in
                guard seconds, let a = Int(s.substring(with: m.range(at: 1))) else { return nil }
                return a * 60 }),
            (#"(\d+)"#, { m, s in Int(s.substring(with: m.range(at: 1))) }),
        ]
        let ns = text as NSString
        var found: [(location: Int, value: Int)] = []
        var taken: [NSRange] = []
        for (pattern, read) in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length))
            where !taken.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) {
                guard let v = read(m, ns) else { continue }
                taken.append(m.range)
                found.append((m.range.location, v))
            }
        }
        found.sort { $0.location < $1.location }
        return trailing ? found.last?.value : found.first?.value
    }
}
