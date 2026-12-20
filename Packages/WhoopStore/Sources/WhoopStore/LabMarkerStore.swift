import Foundation
import GRDB

public struct LabMarkerRow: Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String
    public var markerKey: String
    public var category: String

    public var day: String

    public var takenAt: Int

    public var value: Double?
    public var valueText: String?
    public var unit: String
    public var source: String
    public var note: String?

    public var referenceText: String?

    public init(
        id: String,
        deviceId: String,
        markerKey: String,
        category: String,
        day: String,
        takenAt: Int,
        value: Double?,
        valueText: String?,
        unit: String,
        source: String,
        note: String?,
        referenceText: String?
    ) {
        self.id = id
        self.deviceId = deviceId
        self.markerKey = markerKey
        self.category = category
        self.day = day
        self.takenAt = takenAt
        self.value = value
        self.valueText = valueText
        self.unit = unit
        self.source = source
        self.note = note
        self.referenceText = referenceText
    }

    static func decode(_ row: Row) -> LabMarkerRow {
        LabMarkerRow(
            id: row["id"],
            deviceId: row["deviceId"],
            markerKey: row["markerKey"],
            category: row["category"],
            day: row["day"],
            takenAt: row["takenAt"],
            value: row["value"],
            valueText: row["valueText"],
            unit: row["unit"],
            source: row["source"],
            note: row["note"],
            referenceText: row["referenceText"]
        )
    }
}

extension WhoopStore {

    public static let labBookSourceId = "lab-book"

    @discardableResult
    public func upsertLabMarkers(_ rows: [LabMarkerRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            var written = 0

            var touched: Set<DayCell> = []
            for r in rows {

                try db.execute(sql: """
                    INSERT INTO labMarker
                        (id, deviceId, markerKey, category, day, takenAt,
                         value, valueText, unit, source, note, referenceText)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, markerKey, takenAt, source) DO UPDATE SET
                        category = excluded.category,
                        day = excluded.day,
                        value = excluded.value,
                        valueText = excluded.valueText,
                        unit = excluded.unit,
                        note = excluded.note,
                        referenceText = excluded.referenceText
                    """, arguments: [
                        r.id, r.deviceId, r.markerKey, r.category, r.day, r.takenAt,
                        r.value, r.valueText, r.unit, r.source, r.note, r.referenceText,
                    ])
                written += db.changesCount
                touched.insert(DayCell(deviceId: r.deviceId, markerKey: r.markerKey, day: r.day))
            }
            try reprojectCells(db, cells: touched)
            return written
        }
    }

    public func labMarkers(deviceId: String, category: String) async throws -> [LabMarkerRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM labMarker
                WHERE deviceId = ? AND category = ?
                ORDER BY takenAt ASC
                """, arguments: [deviceId, category]).map(LabMarkerRow.decode)
        }
    }

    public func labMarkers(category: String) async throws -> [LabMarkerRow] {
        let rows = try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM labMarker
                WHERE category = ?
                ORDER BY takenAt ASC
                """, arguments: [category]).map(LabMarkerRow.decode)
        }
        var seen = Set<String>()
        return rows.filter { seen.insert("\($0.markerKey)|\($0.takenAt)|\($0.source)|\($0.value.map { "\($0)" } ?? "")").inserted }
    }

    public func markerKeysPresent() async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: "SELECT DISTINCT markerKey FROM labMarker ORDER BY markerKey ASC")
        }
    }

    public func labMarkers(deviceId: String, markerKey: String) async throws -> [LabMarkerRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM labMarker
                WHERE deviceId = ? AND markerKey = ?
                ORDER BY takenAt ASC
                """, arguments: [deviceId, markerKey]).map(LabMarkerRow.decode)
        }
    }

    public func markerKeysPresent(deviceId: String) async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: """
                SELECT DISTINCT markerKey FROM labMarker
                WHERE deviceId = ?
                ORDER BY markerKey ASC
                """, arguments: [deviceId])
        }
    }

    @discardableResult
    public func deleteLabMarker(id: String) async throws -> Bool {
        try syncWrite { db in

            guard let row = try Row.fetchOne(db, sql:
                "SELECT * FROM labMarker WHERE id = ?", arguments: [id]).map(LabMarkerRow.decode) else {
                return false
            }
            try db.execute(sql: "DELETE FROM labMarker WHERE id = ?", arguments: [id])
            try reprojectCells(db, cells: [DayCell(deviceId: row.deviceId, markerKey: row.markerKey, day: row.day)])
            return true
        }
    }

    private struct DayCell: Hashable {
        let deviceId: String
        let markerKey: String
        let day: String
    }

    private func reprojectCells(_ db: Database, cells: Set<DayCell>) throws {
        for cell in cells {

            let latest = try Double.fetchOne(db, sql: """
                SELECT value FROM labMarker
                WHERE deviceId = ? AND markerKey = ? AND day = ? AND value IS NOT NULL
                ORDER BY takenAt DESC
                LIMIT 1
                """, arguments: [cell.deviceId, cell.markerKey, cell.day])

            if let v = latest {
                try db.execute(sql: """
                    INSERT INTO metricSeries (deviceId, day, key, value)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(deviceId, day, key) DO UPDATE SET value = excluded.value
                    """, arguments: [WhoopStore.labBookSourceId, cell.day, cell.markerKey, v])
            } else {

                try db.execute(sql: """
                    DELETE FROM metricSeries
                    WHERE deviceId = ? AND day = ? AND key = ?
                    """, arguments: [WhoopStore.labBookSourceId, cell.day, cell.markerKey])
            }
        }
    }
}
