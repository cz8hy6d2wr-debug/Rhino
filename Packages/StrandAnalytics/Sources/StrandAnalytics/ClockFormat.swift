import Foundation

public enum ClockFormatPreference: String, CaseIterable, Sendable {

    case system
    case twelveHour
    case twentyFourHour

    public static let defaultsKey = "clockFormatPreference"

    public static func from(stored: String?) -> ClockFormatPreference {
        guard let stored, let parsed = ClockFormatPreference(rawValue: stored) else { return .system }
        return parsed
    }
}

public enum ClockFormat {

    public static func uses24Hour(preference: ClockFormatPreference, systemUses24Hour: Bool) -> Bool {
        switch preference {
        case .system:         return systemUses24Hour
        case .twelveHour:     return false
        case .twentyFourHour: return true
        }
    }

    public static func hourMinutePattern(uses24Hour: Bool) -> String {
        uses24Hour ? "HH:mm" : "h:mm a"
    }

    public static func hourCycleLocaleIdentifier(base: String, uses24Hour: Bool) -> String {
        "\(base)@hours=\(uses24Hour ? "h23" : "h12")"
    }

    public static func hourMinuteTemplate(uses24Hour: Bool) -> String {
        uses24Hour ? "Hmm" : "hmm"
    }
}
