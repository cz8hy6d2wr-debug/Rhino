import Foundation
import GRDB

extension WhoopStore {

    @discardableResult
    public func upsertAppleStepHours(_ rows: [(ts: Int, steps: Int)], deviceId: String) async throws -> Int {
        try syncWrite { db in
            var n = 0
            for r in rows {
                try db.execute(sql: """
                    INSERT INTO appleStepHour (deviceId, ts, steps)
                    VALUES (?, ?, ?)
                    ON CONFLICT(deviceId, ts) DO UPDATE SET
                        steps = excluded.steps
                    """, arguments: [deviceId, r.ts, r.steps])
                n += db.changesCount
            }
            return n
        }
    }

    public func appleStepHours(deviceId: String, fromTs: Int, toTs: Int) async throws -> [(ts: Int, steps: Int)] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT ts, steps FROM appleStepHour
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                ORDER BY ts ASC
                """, arguments: [deviceId, fromTs, toTs])
                .map { (ts: $0["ts"], steps: $0["steps"]) }
        }
    }
}
