import Foundation
import GRDB

public struct CoachMessageRow: Equatable, Codable, Sendable {
    public var id: String
    public var role: String
    public var text: String
    public var provider: String
    public var createdAt: Int
    public var orderIndex: Int

    public init(id: String, role: String, text: String, provider: String, createdAt: Int, orderIndex: Int) {
        self.id = id
        self.role = role
        self.text = text
        self.provider = provider
        self.createdAt = createdAt
        self.orderIndex = orderIndex
    }

    static func decode(_ row: Row) -> CoachMessageRow {
        CoachMessageRow(
            id: row["id"], role: row["role"], text: row["text"], provider: row["provider"],
            createdAt: row["createdAt"], orderIndex: row["orderIndex"]
        )
    }
}

extension WhoopStore {

    public func coachMessages() async throws -> [CoachMessageRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM coachMessage ORDER BY orderIndex ASC")
                .map(CoachMessageRow.decode)
        }
    }

    public func replaceCoachMessages(_ rows: [CoachMessageRow]) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage")
            for row in rows {
                try db.execute(sql: """
                    INSERT INTO coachMessage (id, role, text, provider, createdAt, orderIndex)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [row.id, row.role, row.text, row.provider, row.createdAt, row.orderIndex])
            }
        }
    }

    public func clearCoachMessages() async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage")
        }
    }
}
