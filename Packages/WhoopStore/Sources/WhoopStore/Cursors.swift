import Foundation
import GRDB

extension WhoopStore {

    static func rrScoringGenerationCursor(deviceId: String) -> String {
        "analysis:rrGeneration:" + deviceId
    }

    public func setCursor(_ name: String, _ value: Int) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO cursors (name, value) VALUES (?, ?)
                ON CONFLICT(name) DO UPDATE SET value = excluded.value
                """, arguments: [name, value])
        }
    }
    public func cursor(_ name: String) async throws -> Int? {
        try syncRead { db in
            try Int.fetchOne(db, sql: "SELECT value FROM cursors WHERE name = ?", arguments: [name])
        }
    }
    public func setHighwater(_ stream: String, _ ts: Int) async throws { try await setCursor("highwater:" + stream, ts) }
    public func highwater(_ stream: String) async throws -> Int? { try await cursor("highwater:" + stream) }

    public func setReadHighwater(_ stream: String, _ ts: Int) async throws { try await setCursor("read:" + stream, ts) }
    public func readHighwater(_ stream: String) async throws -> Int? { try await cursor("read:" + stream) }

    static let sensorWriteSeqCursor = "seq:sensorwrite"

    @discardableResult
    static func bumpSensorWriteSeq(_ db: Database) throws -> Int {
        try db.execute(sql: """
            INSERT INTO cursors (name, value) VALUES (?, 1)
            ON CONFLICT(name) DO UPDATE SET value = value + 1
            """, arguments: [sensorWriteSeqCursor])
        return try Int.fetchOne(db, sql: "SELECT value FROM cursors WHERE name = ?",
                                arguments: [sensorWriteSeqCursor]) ?? 0
    }

    public nonisolated func sensorWriteSeq() async throws -> Int {
        try await asyncRead { db in
            try Int.fetchOne(db, sql: "SELECT value FROM cursors WHERE name = ?",
                             arguments: [WhoopStore.sensorWriteSeqCursor]) ?? 0
        }
    }
}
