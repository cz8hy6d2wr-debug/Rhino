import Foundation

public enum NightStandDown {

    public struct Band: Equatable, Sendable {
        public let startSec: Int
        public let endSec: Int
        public init(startSec: Int, endSec: Int) { self.startSec = startSec; self.endSec = endSec }
    }

    public static let leadSeconds = 3_600

    public static let tailSeconds = 3_600

    static let secondsPerDay = 86_400

    public static func band(habitualMidsleepSec: Int?, typicalSleepHours: Double?,
                            leadSeconds: Int = leadSeconds, tailSeconds: Int = tailSeconds) -> Band? {
        guard let midsleep = habitualMidsleepSec, let hours = typicalSleepHours, hours > 0,
              (0..<secondsPerDay).contains(midsleep) else { return nil }
        let half = BatteryEstimator.halfNightSec(sleepHours: hours)

        guard 2 * half + leadSeconds + tailSeconds < secondsPerDay else { return nil }
        let bedtime = BatteryEstimator.bedtimeSec(midsleepSec: midsleep, sleepHours: hours)
        return Band(startSec: floorMod(bedtime - leadSeconds, secondsPerDay),
                    endSec: floorMod(midsleep + half + tailSeconds, secondsPerDay))
    }

    public static func contains(_ band: Band, secOfDay: Int) -> Bool {
        let s = floorMod(secOfDay, secondsPerDay)
        if band.startSec <= band.endSec {
            return s >= band.startSec && s < band.endSec
        }
        return s >= band.startSec || s < band.endSec
    }

    public static func describe(_ band: Band) -> String {
        "\(describeSecOfDay(band.startSec))–\(describeSecOfDay(band.endSec))"
    }

    public static func describeSecOfDay(_ secOfDay: Int) -> String {
        let s = floorMod(secOfDay, secondsPerDay)
        return String(format: "%02d:%02d", s / 3_600, (s % 3_600) / 60)
    }

    static func floorMod(_ a: Int, _ n: Int) -> Int {
        let r = a % n
        return r < 0 ? r + n : r
    }
}
