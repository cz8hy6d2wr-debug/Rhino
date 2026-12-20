import Foundation
import GRDB

public struct SourcedMetricPoint: Sendable {
    public let deviceId: String
    public let point: MetricPoint
    public init(deviceId: String, point: MetricPoint) { self.deviceId = deviceId; self.point = point }
}

public struct ScoreInputProvenanceRow: Equatable, Codable, Sendable {
    public let day: String
    public let key: String
    public let sourceId: String

    public init(day: String, key: String, sourceId: String) {
        self.day = day
        self.key = key
        self.sourceId = sourceId
    }
}

public enum Vo2MaxEstimator: String, Codable, Sendable {
    case nes
    case uth

    public static func forWaistCm(_ waistCm: Double) -> Self { waistCm > 0 ? .nes : .uth }
}

extension WhoopStore {

    public func persistComputedScores(
        dailyMetrics: [DailyMetric],
        metricPoints: [MetricPoint],
        provenance: [ScoreInputProvenanceRow],
        deviceId: String,
        from: String,
        to: String,
        replaceMetricKeys: [String] = [],
        additionalMetricPoints: [SourcedMetricPoint] = [],
        replaceMetricSourceIds: [String] = []
    ) async throws {

        guard !dailyMetrics.isEmpty else { return }
        try syncWrite { db in
            _ = try Self.upsertDailyMetrics(dailyMetrics, deviceId: deviceId, in: db)
            for source in Set(replaceMetricSourceIds + [deviceId]) {
                for key in replaceMetricKeys {
                    try db.execute(sql: "DELETE FROM metricSeries WHERE deviceId = ? AND key = ? AND day >= ? AND day <= ?",
                                   arguments: [source, key, from, to])
                }
            }
            _ = try Self.upsertMetricSeries(metricPoints, deviceId: deviceId, in: db)
            for group in Dictionary(grouping: additionalMetricPoints, by: \.deviceId) {
                _ = try Self.upsertMetricSeries(group.value.map(\.point), deviceId: group.key, in: db)
            }

            try db.execute(sql: """
                DELETE FROM scoreInputProvenance
                WHERE deviceId = ? AND day >= ? AND day <= ? AND key != 'vo2max_est'
                """, arguments: [deviceId, from, to])
            for row in provenance {
                try db.execute(sql: """
                    INSERT INTO scoreInputProvenance (deviceId, day, key, sourceId)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(deviceId, day,key) DO UPDATE SET sourceId = excluded.sourceId
                    """, arguments: [deviceId, row.day, row.key, row.sourceId])
            }
        }
    }

    public func persistMetricSeriesWithProvenance(
        points: [MetricPoint],
        provenance: [ScoreInputProvenanceRow],
        deviceId: String
    ) async throws {
        try syncWrite { db in
            _ = try Self.upsertMetricSeries(points, deviceId: deviceId, in: db)
            for row in provenance {
                try db.execute(sql: """
                    INSERT INTO scoreInputProvenance (deviceId, day, key, sourceId)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(deviceId, day,key) DO UPDATE SET sourceId = excluded.sourceId
                    """, arguments: [deviceId, row.day, row.key, row.sourceId])
            }
        }
    }

    public func scoreInputSource(deviceId: String, day: String, key: String) async throws -> String? {
        try syncRead { db in
            try String.fetchOne(db, sql: """
                SELECT sourceId FROM scoreInputProvenance
                WHERE deviceId = ? AND day = ? AND key = ?
                """, arguments: [deviceId, day, key])
        }
    }
}
