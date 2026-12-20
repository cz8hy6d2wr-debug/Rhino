import Foundation
import GRDB

public struct LogEntryRow: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var deviceId: String

    public var item: String

    public var day: String

    public var start: Int?

    public var end: Int?
    public var amount: Double?

    public var unit: String?

    public var answer: Bool?

    public var source: String
    public var note: String?

    public var createdAt: Int
    public var editedAt: Int?

    public init(id: String, deviceId: String, item: String, day: String, start: Int? = nil, end: Int? = nil,
                amount: Double? = nil, unit: String? = nil, answer: Bool? = nil, source: String,
                note: String? = nil, createdAt: Int, editedAt: Int? = nil) {
        self.id = id
        self.deviceId = deviceId
        self.item = item
        self.day = day
        self.start = start
        self.end = end
        self.amount = amount
        self.unit = unit
        self.answer = answer
        self.source = source
        self.note = note
        self.createdAt = createdAt
        self.editedAt = editedAt
    }

    static func decode(_ row: Row) -> LogEntryRow {
        LogEntryRow(id: row["id"], deviceId: row["deviceId"], item: row["item"], day: row["day"],
                    start: row["start"], end: row["end"], amount: row["amount"], unit: row["unit"],
                    answer: (row["answer"] as Int?).map { $0 != 0 }, source: row["source"], note: row["note"],
                    createdAt: row["createdAt"], editedAt: row["editedAt"])
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertLogEntries(_ rows: [LogEntryRow]) async throws -> Int {
        guard !rows.isEmpty else { return 0 }
        return try syncWrite { db in
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO logEntry (id, deviceId, item, day, start, end, amount, unit, answer, source,
                                          note, createdAt, editedAt)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET item = excluded.item, day = excluded.day,
                        start = excluded.start, end = excluded.end, amount = excluded.amount,
                        unit = excluded.unit, answer = excluded.answer, source = excluded.source,
                        note = excluded.note, editedAt = excluded.editedAt
                    """, arguments: [r.id, r.deviceId, r.item, r.day, r.start, r.end, r.amount, r.unit,
                                     r.answer.map { $0 ? 1 : 0 }, r.source, r.note, r.createdAt, r.editedAt])
            }
            return rows.count
        }
    }

    public func logEntries(deviceId: String, from: String, to: String) async throws -> [LogEntryRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM logEntry WHERE deviceId = ? AND day >= ? AND day <= ?
                ORDER BY day ASC, start IS NULL, start ASC, createdAt ASC, rowid ASC
                """, arguments: [deviceId, from, to]).map(LogEntryRow.decode)
        }
    }

    public func logEntries(deviceId: String, ids: [String]) async throws -> [LogEntryRow] {
        guard !ids.isEmpty else { return [] }
        return try syncRead { db in
            let marks = Array(repeating: "?", count: ids.count).joined(separator: ",")
            var args: [DatabaseValueConvertible] = [deviceId]
            args += ids
            return try Row.fetchAll(db, sql: "SELECT * FROM logEntry WHERE deviceId = ? AND id IN (\(marks))",
                                    arguments: StatementArguments(args)).map(LogEntryRow.decode)
        }
    }

    public func logEntryCount(deviceId: String) async throws -> Int {
        try syncRead { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM logEntry WHERE deviceId = ?", arguments: [deviceId]) ?? 0
        }
    }

    @discardableResult
    public func deleteLogEntries(ids: [String]) async throws -> Int {
        guard !ids.isEmpty else { return 0 }
        return try syncWrite { db in
            var removed = 0
            for id in ids {
                try db.execute(sql: "DELETE FROM logEntry WHERE id = ?", arguments: [id])
                removed += db.changesCount
            }
            return removed
        }
    }
}
