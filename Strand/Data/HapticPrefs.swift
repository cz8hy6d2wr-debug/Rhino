import Foundation

enum HapticPrefs {

    static let breathing = "haptics.breathing"
    static let intervals = "haptics.intervals"

    static let liftRest = "haptics.liftRest"
    static let liveSession = "haptics.liveSession"
    static let workout = "haptics.workout"

    static func enabled(_ key: String, _ d: UserDefaults = .standard) -> Bool {
        (d.object(forKey: key) as? Bool) ?? true
    }

    static func setEnabled(_ key: String, _ value: Bool, _ d: UserDefaults = .standard) {
        d.set(value, forKey: key)
    }
}
