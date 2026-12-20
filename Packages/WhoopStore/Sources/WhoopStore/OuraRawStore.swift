import Foundation
import GRDB

public struct OuraRawRow: Equatable, Codable, Sendable {
    public let endpoint: String
    public let documentId: String
    public let day: String?
    public let payloadJSON: String
    public let fetchedAt: Int
    public init(endpoint: String, documentId: String, day: String?, payloadJSON: String, fetchedAt: Int) {
        self.endpoint = endpoint; self.documentId = documentId
        self.day = day; self.payloadJSON = payloadJSON; self.fetchedAt = fetchedAt
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertOuraRaw(_ rows: [OuraRawRow], deviceId: String) async throws -> Int {
        try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO ouraRaw (deviceId, endpoint, documentId, day, payloadJSON, fetchedAt)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(deviceId, endpoint, documentId) DO UPDATE SET
                        day = excluded.day,
                        payloadJSON = excluded.payloadJSON,
                        fetchedAt = excluded.fetchedAt
                    """, arguments: [deviceId, r.endpoint, r.documentId, r.day, r.payloadJSON, r.fetchedAt])
                n += db.changesCount
            }
            return n
        }
    }

    public func ouraRaw(deviceId: String, endpoint: String) async throws -> [OuraRawRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT endpoint, documentId, day, payloadJSON, fetchedAt FROM ouraRaw
                WHERE deviceId = ? AND endpoint = ?
                ORDER BY fetchedAt ASC, rowid ASC
                """, arguments: [deviceId, endpoint])
                .map { OuraRawRow(endpoint: $0["endpoint"], documentId: $0["documentId"],
                                  day: $0["day"], payloadJSON: $0["payloadJSON"], fetchedAt: $0["fetchedAt"]) }
        }
    }

    public func ouraRawCount(deviceId: String, endpoint: String) async throws -> Int {
        try syncRead { db in
            try Int.fetchOne(db, sql:
                "SELECT COUNT(*) FROM ouraRaw WHERE deviceId = ? AND endpoint = ?",
                arguments: [deviceId, endpoint]) ?? 0
        }
    }

    @discardableResult
    public func deleteOuraRaw(deviceId: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM ouraRaw WHERE deviceId = ?", arguments: [deviceId])
            return db.changesCount
        }
    }
}
