import Foundation

public struct SleepSchedule: Equatable, Sendable {

    public let awakeStartHour: Int

    public let awakeEndHour: Int

    public init(awakeStartHour: Int, awakeEndHour: Int) {
        let valid = (0...23).contains(awakeStartHour)
            && (0...23).contains(awakeEndHour)
            && awakeStartHour != awakeEndHour
        self.awakeStartHour = valid ? awakeStartHour : 11
        self.awakeEndHour = valid ? awakeEndHour : 20
    }

    public static let dayWorker = SleepSchedule(awakeStartHour: 11, awakeEndHour: 20)

    public static var current: SleepSchedule = .dayWorker

    public var sleepWindow: (startHour: Int, endHour: Int) { (awakeEndHour, awakeStartHour) }
}
