import Foundation
import GRDB

public struct WorkoutFeelRow: Equatable, Codable, Sendable {
    public var deviceId: String

    public var startTs: Int

    public var rating: Double

    public var ts: Int

    public init(deviceId: String, startTs: Int, rating: Double, ts: Int) {
        self.deviceId = deviceId
        self.startTs = startTs
        self.rating = rating
        self.ts = ts
    }
}

extension WhoopStore {

    public func upsertWorkoutFeel(_ r: WorkoutFeelRow) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO workoutFeel (deviceId, startTs, rating, ts) VALUES (?, ?, ?, ?)
                ON CONFLICT(deviceId, startTs) DO UPDATE SET rating = excluded.rating, ts = excluded.ts
                """, arguments: [r.deviceId, r.startTs, min(10, max(1, r.rating)), r.ts])
        }
    }

    public func workoutFeel(deviceId: String, startTs: Int) async throws -> WorkoutFeelRow? {
        try syncRead { db in
            try Row.fetchOne(db, sql: "SELECT * FROM workoutFeel WHERE deviceId = ? AND startTs = ?",
                             arguments: [deviceId, startTs])
                .map { WorkoutFeelRow(deviceId: $0["deviceId"], startTs: $0["startTs"], rating: $0["rating"], ts: $0["ts"]) }
        }
    }
}
