import Foundation
import GRDB

public struct MetricPoint: Equatable, Codable, Sendable {
    public let day: String
    public let key: String
    public let value: Double
    public init(day: String, key: String, value: Double) {
        self.day = day; self.key = key; self.value = value
    }
}

public struct MetricCatalogEntry: Equatable, Codable, Sendable {
    public let source: String
    public let key: String
    public let pointCount: Int
    public let earliestDay: String
    public let latestDay: String

    public init(source: String, key: String, pointCount: Int, earliestDay: String, latestDay: String) {
        self.source = source
        self.key = key
        self.pointCount = pointCount
        self.earliestDay = earliestDay
        self.latestDay = latestDay
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertMetricSeries(_ rows: [MetricPoint], deviceId: String) async throws -> Int {
        try syncWrite { db in
            try Self.upsertMetricSeries(rows, deviceId: deviceId, in: db)
        }
    }

    static func upsertMetricSeries(_ rows: [MetricPoint], deviceId: String, in db: Database) throws -> Int {
        var n = 0
        for r in rows {
            try db.execute(sql: """
                INSERT INTO metricSeries
                    (deviceId, day, key, value)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(deviceId, day, key) DO UPDATE SET
                    value = excluded.value
                """, arguments: [deviceId, r.day, r.key, r.value])
            n += db.changesCount
        }
        return n
    }

    @discardableResult
    public func replaceMetricSeriesPoints(
        _ rows: [MetricPoint],
        deviceId: String,
        day: String,
        replacingKeys keys: [String]
    ) async throws -> Int {
        try syncWrite { db in
            var changed = 0
            for key in Set(keys) {
                try db.execute(sql: """
                    DELETE FROM metricSeries
                    WHERE deviceId = ? AND day = ? AND key = ?
                    """, arguments: [deviceId, day, key])
                changed += db.changesCount
            }
            let allowed = Set(keys)
            let replacement = rows.filter { $0.day == day && allowed.contains($0.key) }
            changed += try Self.upsertMetricSeries(replacement, deviceId: deviceId, in: db)
            return changed
        }
    }

    public func metricSeries(deviceId: String, key: String, from: String, to: String) async throws -> [MetricPoint] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT day, key, value FROM metricSeries
                WHERE deviceId = ? AND key = ? AND day >= ? AND day <= ?
                ORDER BY day ASC
                """, arguments: [deviceId, key, from, to])
                .map { MetricPoint(day: $0["day"], key: $0["key"], value: $0["value"]) }
        }
    }

    public func metricKeys(deviceId: String) async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: """
                SELECT DISTINCT key FROM metricSeries
                WHERE deviceId = ?
                ORDER BY key ASC
                """, arguments: [deviceId])
        }
    }

    public func metricSources(key: String) async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: """
                SELECT DISTINCT deviceId FROM metricSeries
                WHERE key = ?
                ORDER BY deviceId ASC
                """, arguments: [key])
        }
    }

    public func metricCatalog() async throws -> [MetricCatalogEntry] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT deviceId, key, COUNT(*) AS pointCount,
                       MIN(day) AS earliestDay, MAX(day) AS latestDay
                FROM metricSeries
                GROUP BY deviceId, key
                ORDER BY key ASC, deviceId ASC
                """).map {
                    MetricCatalogEntry(source: $0["deviceId"], key: $0["key"],
                                       pointCount: $0["pointCount"], earliestDay: $0["earliestDay"],
                                       latestDay: $0["latestDay"])
                }
        }
    }

    public func metricDays(deviceId: String, key: String) async throws -> (earliest: String, latest: String)? {
        try syncRead { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT MIN(day) AS earliest, MAX(day) AS latest FROM metricSeries
                WHERE deviceId = ? AND key = ?
                """, arguments: [deviceId, key]),
                let earliest: String = row["earliest"],
                let latest: String = row["latest"]
            else { return nil }
            return (earliest, latest)
        }
    }

    @discardableResult
    public func deleteMetricSeriesPoint(deviceId: String, day: String, key: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM metricSeries
                WHERE deviceId = ? AND day = ? AND key = ?
                """, arguments: [deviceId, day, key])
            return db.changesCount
        }
    }

    @discardableResult
    public func deleteMetricSeries(deviceId: String, key: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM metricSeries
                WHERE deviceId = ? AND key = ?
                """, arguments: [deviceId, key])
            return db.changesCount
        }
    }
}
