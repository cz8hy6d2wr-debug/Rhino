import Foundation
import StrandAnalytics

enum SleepSchedulePrefs {

    static let awakeStartKey = "noop.sleepSchedule.awakeStartHour"
    static let awakeEndKey = "noop.sleepSchedule.awakeEndHour"

    static let fallback = SleepSchedule(awakeStartHour: 22, awakeEndHour: 10)

    static func apply(_ defaults: UserDefaults = .standard) {
        SleepSchedule.current = resolve(defaults)
    }

    static func resolve(_ defaults: UserDefaults) -> SleepSchedule {

        guard let start = defaults.object(forKey: awakeStartKey) as? Int,
              let end = defaults.object(forKey: awakeEndKey) as? Int else {
            return fallback
        }
        return SleepSchedule(awakeStartHour: start, awakeEndHour: end)
    }

    static func store(_ schedule: SleepSchedule, in defaults: UserDefaults = .standard) {
        defaults.set(schedule.awakeStartHour, forKey: awakeStartKey)
        defaults.set(schedule.awakeEndHour, forKey: awakeEndKey)
        SleepSchedule.current = schedule
    }
}
