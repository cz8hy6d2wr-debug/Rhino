import Foundation
import GRDB

public struct DeviceRegistryStore: Sendable {
    let dbQueue: any DatabaseWriter
    public init(dbQueue: any DatabaseWriter) { self.dbQueue = dbQueue }

    public func all() throws -> [PairedDevice] {
        try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM pairedDevice ORDER BY addedAt ASC").map(Self.decode)
        }
    }

    static let activeDeviceIdSQL = """
        SELECT id FROM pairedDevice WHERE status = 'active'
        ORDER BY (id = 'my-whoop'), (COALESCE(peripheralId, '') = ''), lastSeenAt DESC, addedAt DESC, id
        LIMIT 1
        """

    public func activeDeviceId() throws -> String? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: Self.activeDeviceIdSQL)
        }
    }

    public func add(_ d: PairedDevice) throws {
        try dbQueue.write { db in try Self.upsert(db, d) }
    }

    public func setActive(_ id: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET status = 'paired' WHERE status = 'active'")
            try db.execute(sql: "UPDATE pairedDevice SET status = 'active', lastSeenAt = ? WHERE id = ?",
                           arguments: [Int(Date().timeIntervalSince1970), id])
        }
    }

    public func archive(_ id: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET status = 'archived' WHERE id = ?", arguments: [id])
        }
    }

    public func remove(_ id: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM pairedDevice WHERE id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM device WHERE id = ?", arguments: [id])
        }
    }

    public func rename(_ id: String, nickname: String?) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET nickname = ? WHERE id = ?", arguments: [nickname, id])
        }
    }

    public func setModel(_ id: String, model: String) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET model = ? WHERE id = ?", arguments: [model, id])
        }
    }

    public func touchLastSeen(_ id: String, at ts: Int) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET lastSeenAt = ? WHERE id = ? AND status != 'archived'",
                           arguments: [ts, id])
        }
    }

    public func setPeripheralId(_ id: String, peripheralId: String?) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET peripheralId = ? WHERE id = ?",
                           arguments: [peripheralId, id])
        }
    }

    public func device(forPeripheralId peripheralId: String) throws -> PairedDevice? {
        try dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM pairedDevice WHERE peripheralId = ? LIMIT 1",
                             arguments: [peripheralId]).map(Self.decode)
        }
    }

    public static let computedSuffix = "-noop"

    static let deviceScopedTables = [
        "hrSample", "rrInterval", "spo2Sample", "skinTempSample", "respSample", "gravitySample",
        "stepSample", "ppgHrSample", "event", "battery", "dailyMetric", "sleepSession",
        "journal", "workout", "appleDaily", "metricSeries", "dayOwnership",
        "scoreInputProvenance",

        "rawBatch", "labMarker", "sleepStateSample", "liveSession",

        "ouraRaw",

        "ppgWaveformSample",

        "v18AuxSample",

        "dayScanFingerprint",

        "analysisInputRevision", "analysisDeviceRevision",

        "appleStepHour",

        "liftExercise", "liftProgram", "liftProgramItem", "liftSession", "liftSet",

        "bodyMeasurement", "progressPhoto",

        "workoutFeel",

        "logEntry",

        "foodLog", "foodItem",

        "ecgReading",
    ]

    public func deleteAllData(deviceId: String) throws {
        try dbQueue.write { db in
            var changed = false
            for table in Self.deviceScopedTables {
                try db.execute(sql: "DELETE FROM \(table) WHERE deviceId = ?", arguments: [deviceId])
                changed = changed || db.changesCount > 0
            }

            try db.execute(sql: "DELETE FROM scoreInputProvenance WHERE sourceId = ?",
                           arguments: [deviceId])

            try db.execute(sql: "DELETE FROM cursors WHERE name = ?",
                           arguments: [WhoopStore.rrScoringGenerationCursor(deviceId: deviceId)])
            changed = changed || db.changesCount > 0

            if changed { try WhoopStore.markAnalysisDeviceChanged(db, deviceId: deviceId) }
        }
    }

    @discardableResult
    public func adoptSerialIdentity(from activeId: String, to serialId: String) throws -> Bool {
        guard activeId != serialId else { return false }
        return try dbQueue.write { db in
            guard try Bool.fetchOne(db, sql: "SELECT 1 FROM pairedDevice WHERE id = ?", arguments: [activeId]) ?? false
            else { return false }
            let serialExists = try Bool.fetchOne(db, sql: "SELECT 1 FROM pairedDevice WHERE id = ?", arguments: [serialId]) ?? false
            if serialExists {

                try db.execute(sql: """
                    UPDATE pairedDevice SET
                        peripheralId = (SELECT peripheralId FROM pairedDevice WHERE id = :a),
                        model        = (SELECT model        FROM pairedDevice WHERE id = :a),
                        status = 'active',
                        lastSeenAt   = (SELECT lastSeenAt   FROM pairedDevice WHERE id = :a)
                    WHERE id = :s
                """, arguments: ["a": activeId, "s": serialId])
            } else {

                try db.execute(sql: """
                    INSERT INTO pairedDevice (id, brand, model, nickname, peripheralId, sourceKind, capabilities, status, addedAt, lastSeenAt)
                    SELECT ?, brand, model, nickname, peripheralId, sourceKind, capabilities, status, addedAt, lastSeenAt
                    FROM pairedDevice WHERE id = ?
                """, arguments: [serialId, activeId])
            }

            for (from, to) in [(activeId, serialId), (activeId + Self.computedSuffix, serialId + Self.computedSuffix)] {
                for table in Self.deviceScopedTables {
                    try db.execute(sql: "UPDATE OR IGNORE \(table) SET deviceId = ? WHERE deviceId = ?", arguments: [to, from])
                    try db.execute(sql: "DELETE FROM \(table) WHERE deviceId = ?", arguments: [from])
                }
            }

            let activeGeneration = WhoopStore.rrScoringGenerationCursor(deviceId: activeId)
            let serialGeneration = WhoopStore.rrScoringGenerationCursor(deviceId: serialId)
            try db.execute(sql: """
                INSERT INTO cursors (name, value)
                SELECT ?, value FROM cursors WHERE name = ?
                ON CONFLICT(name) DO UPDATE SET value = value + excluded.value
                """, arguments: [serialGeneration, activeGeneration])
            try db.execute(sql: "DELETE FROM cursors WHERE name = ?", arguments: [activeGeneration])

            try db.execute(sql: "DELETE FROM pairedDevice WHERE id = ?", arguments: [activeId])
            try db.execute(sql: "DELETE FROM device WHERE id = ?", arguments: [activeId])

            try WhoopStore.markAnalysisDeviceChanged(db, deviceId: serialId)
            return true
        }
    }

    public static let legacyWhoopId = "my-whoop"

    public func reclaimLegacyWhoop() throws -> Bool {
        let rows = try all()
        guard let active = rows.first(where: { $0.status == .active }),
              active.id != Self.legacyWhoopId, active.id.hasPrefix("whoop-"), active.sourceKind == .liveBLE,
              let peripheral = active.peripheralId, !peripheral.isEmpty,
              rows.contains(where: { $0.id == Self.legacyWhoopId && $0.status != .active && $0.peripheralId == peripheral })
        else { return false }
        let caps = active.capabilities.map(\.rawValue).sorted().joined(separator: ",")
        guard try adoptSerialIdentity(from: active.id, to: Self.legacyWhoopId) else { return false }
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE pairedDevice SET capabilities = ? WHERE id = ?", arguments: [caps, Self.legacyWhoopId])
        }
        return true
    }

    public struct DayOwner: Equatable { public let deviceId: String; public let locked: Bool }

    public func setDayOwner(day: String, deviceId: String, locked: Bool) throws {
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO dayOwnership (day, deviceId, locked) VALUES (?, ?, ?)
                ON CONFLICT(day) DO UPDATE SET deviceId = excluded.deviceId, locked = excluded.locked
            """, arguments: [day, deviceId, locked ? 1 : 0])
        }
    }

    public func dayOwner(_ day: String) throws -> DayOwner? {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT deviceId, locked FROM dayOwnership WHERE day = ?", arguments: [day])
            else { return nil }
            return DayOwner(deviceId: row["deviceId"], locked: (row["locked"] as Int) == 1)
        }
    }

    private static func upsert(_ db: Database, _ d: PairedDevice) throws {
        try db.execute(sql: """
            INSERT INTO pairedDevice (id, brand, model, nickname, peripheralId, sourceKind, capabilities, status, addedAt, lastSeenAt)
            VALUES (?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET brand=excluded.brand, model=excluded.model, nickname=excluded.nickname,
                peripheralId=excluded.peripheralId, sourceKind=excluded.sourceKind, capabilities=excluded.capabilities,
                status=excluded.status, lastSeenAt=excluded.lastSeenAt
        """, arguments: [d.id, d.brand, d.model, d.nickname, d.peripheralId, d.sourceKind.rawValue,
                         d.capabilities.map(\.rawValue).sorted().joined(separator: ","),
                         d.status.rawValue, d.addedAt, d.lastSeenAt])
    }

    private static func decode(_ row: Row) -> PairedDevice {

        var caps = Set(
            (row["capabilities"] as String)
                .split(separator: ",")
                .compactMap { Metric(rawValue: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        )

        let brand = row["brand"] as String
        let id = row["id"] as String
        if brand.caseInsensitiveCompare("WHOOP") == .orderedSame
            || id == "my-whoop"
            || id.hasPrefix("whoop-") {
            caps = WhoopLiveCapabilities.withoutCalibratedSpo2(caps)
        }
        return PairedDevice(id: id, brand: brand, model: row["model"], nickname: row["nickname"],
                            peripheralId: row["peripheralId"],
                            sourceKind: SourceKind(rawValue: row["sourceKind"]) ?? .liveBLE,
                            capabilities: caps, status: DeviceStatus(rawValue: row["status"]) ?? .paired,
                            addedAt: row["addedAt"], lastSeenAt: row["lastSeenAt"])
    }
}
