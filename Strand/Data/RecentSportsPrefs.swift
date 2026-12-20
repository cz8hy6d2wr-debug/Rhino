import Foundation

enum RecentSportsPrefs {

    static let key = "workout.recentSports"

    static let maxCount = 5

    static func encode(_ names: [String]) -> String { names.joined(separator: ",") }

    static func decode(_ raw: String) -> [String] {
        raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func recording(_ name: String, into current: [String]) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.contains(",") else { return current }
        var list = current.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        return Array(list.prefix(maxCount))
    }

    static func recent(_ defaults: UserDefaults = .standard) -> [String] {
        decode(defaults.string(forKey: key) ?? "")
    }

    static func recordSelection(_ name: String, in defaults: UserDefaults = .standard) {
        defaults.set(encode(recording(name, into: recent(defaults))), forKey: key)
    }
}
