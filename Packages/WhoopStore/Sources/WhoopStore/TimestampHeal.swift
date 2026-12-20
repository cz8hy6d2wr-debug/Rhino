import Foundation
import GRDB
import WhoopProtocol

extension WhoopStore {

    public struct TimestampHealResult: Equatable, Sendable {
        public let rawRowsDeleted: Int
        public let computedRowsDeleted: Int

        public let affectedUTCInterval: Range<Int>?
        public var didChange: Bool { rawRowsDeleted > 0 || computedRowsDeleted > 0 }
        public init(rawRowsDeleted: Int, computedRowsDeleted: Int,
                    affectedUTCInterval: Range<Int>? = nil) {
            self.rawRowsDeleted = rawRowsDeleted
            self.computedRowsDeleted = computedRowsDeleted
            self.affectedUTCInterval = affectedUTCInterval
        }
    }

    @discardableResult
    public func healImplausibleTimestamps(
        now: Int = Int(Date().timeIntervalSince1970),
        todayLocalDayKey: String = WhoopStore.localDayKey(Date())
    ) async throws -> TimestampHealResult {
        let lo = MIN_PLAUSIBLE_UNIX
        let hi = now + FUTURE_MARGIN
        return try syncWrite { db in

            var rawDeleted = 0
            var affectedBuckets: [String: Set<Int>] = [:]
            for (_, table) in WhoopStore.rawTableKeys {

                for row in try Row.fetchAll(db, sql: """
                    SELECT deviceId, CAST(ts / 86400 AS INTEGER) AS utcDay
                    FROM \(table) WHERE ts < ? OR ts > ?
                    GROUP BY deviceId, CAST(ts / 86400 AS INTEGER)
                    """, arguments: [lo, hi]) {
                    affectedBuckets[row["deviceId"], default: []].insert(row["utcDay"])
                }
                try db.execute(sql: "DELETE FROM \(table) WHERE ts < ? OR ts > ?",
                               arguments: [lo, hi])
                rawDeleted += db.changesCount
            }

            let floorDayKey = WhoopStore.utcDayKey(MIN_PLAUSIBLE_UNIX)
            var computedDeleted = 0
            try db.execute(sql: "DELETE FROM dailyMetric WHERE day > ? OR (day < ? AND deviceId LIKE '%-noop')",
                           arguments: [todayLocalDayKey, floorDayKey])
            computedDeleted += db.changesCount
            try db.execute(sql: "DELETE FROM sleepSession WHERE startTs > ? OR (startTs < ? AND deviceId LIKE '%-noop')",
                           arguments: [hi, lo])
            computedDeleted += db.changesCount

            for (deviceId, buckets) in affectedBuckets {
                try WhoopStore.markAnalysisInputsChanged(
                    db, deviceId: deviceId, timestamps: buckets.map { $0 * 86_400 })
            }
            if rawDeleted == 0, computedDeleted > 0 { try WhoopStore.bumpSensorWriteSeq(db) }
            let allBuckets = affectedBuckets.values.flatMap { $0 }
            let affectedInterval: Range<Int>? = allBuckets.min().flatMap { lowerDay in
                allBuckets.max().map { upperDay in
                    (lowerDay * 86_400)..<((upperDay + 1) * 86_400)
                }
            }
            return TimestampHealResult(rawRowsDeleted: rawDeleted,
                                       computedRowsDeleted: computedDeleted,
                                       affectedUTCInterval: affectedInterval)
        }
    }

    public static func localDayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    public static func utcDayKey(_ unix: Int) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }
}
