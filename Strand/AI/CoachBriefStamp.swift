import Foundation

@MainActor
enum CoachBriefStamp {

    static let lastBriefDayKey = "ai.lastBriefDay"

    static let staleAfterSleepEditKey = "ai.briefStaleAfterSleepEdit"

    static let wakeConfirmedDayKey = "ai.wakeConfirmedDay"

    static func lastBriefDay(defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: lastBriefDayKey)
    }

    static func isStale(today: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: staleAfterSleepEditKey) == today
    }

    static func stamp(day: String, defaults: UserDefaults = .standard) {
        defaults.set(day, forKey: lastBriefDayKey)
    }

    static func confirmWake(day: String, defaults: UserDefaults = .standard) {
        defaults.set(day, forKey: wakeConfirmedDayKey)
    }

    static func wakeConfirmed(today: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: wakeConfirmedDayKey) == today
    }

    static func clearStale(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: staleAfterSleepEditKey)
    }

    @discardableResult
    static func invalidateAfterSleepCorrection(wakeTs: Int,
                                               now: Date = Date(),
                                               defaults: UserDefaults = .standard) -> Bool {
        let today = Repository.logicalDayKey(now)
        let nightDay = Repository.logicalDayKey(Date(timeIntervalSince1970: TimeInterval(wakeTs)))
        guard nightDay == today else { return false }
        defaults.removeObject(forKey: lastBriefDayKey)
        defaults.set(today, forKey: staleAfterSleepEditKey)
        return true
    }
}
