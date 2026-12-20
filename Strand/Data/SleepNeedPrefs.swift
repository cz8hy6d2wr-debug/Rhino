import Foundation

enum SleepNeedPrefs {

    static let key = "noop.sleepNeed.userMinutes"

    static let choices: [Int] = Array(stride(from: 360, through: 540, by: 30))

    static func userMinutes(_ defaults: UserDefaults = .standard) -> Double? {
        let stored = defaults.integer(forKey: key)
        guard let first = choices.first, let last = choices.last, (first...last).contains(stored) else { return nil }
        return Double(stored)
    }

    static func resolve(estimatedMinutes: Double, _ defaults: UserDefaults = .standard) -> Double {
        userMinutes(defaults) ?? estimatedMinutes
    }
}
