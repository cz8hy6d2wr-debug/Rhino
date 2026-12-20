import Foundation

enum HealthWritebackSchedulePolicy {
    static let refreshInterval: TimeInterval = 60 * 60

    static func shouldSchedule(isAuthorized: Bool) -> Bool {
        isAuthorized
    }

    static func earliestBeginDate(after date: Date) -> Date {
        date.addingTimeInterval(refreshInterval)
    }
}
