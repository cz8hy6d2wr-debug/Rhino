import Foundation
import GRDB
import WhoopProtocol

public enum WhoopStoreInfo {

    public static let schemaVersion = 18
}

private actor StoreOpenGate {
    static let shared = StoreOpenGate()

    func openAndMigrate(path: String, configuration config: Configuration) throws -> DatabasePool {

        WhoopStore.quarantineIncompatibleDatabase(at: path)
        let pool = try DatabasePool(path: path, configuration: config)
        do {
            try WhoopStore.makeMigrator().migrate(pool)
            return pool
        } catch let error as DatabaseError where error.resultCode == .SQLITE_ERROR {

            try? pool.close()
            try StoreRecovery.rebuild(at: path, after: error)
            let fresh = try DatabasePool(path: path, configuration: config)
            try WhoopStore.makeMigrator().migrate(fresh)
            return fresh
        }
    }
}

public actor WhoopStore {

    var ppgWaveformRowsSincePrune: [String: Int] = [:]

    var v18AuxRowsSincePrune: [String: Int] = [:]
    var stepDataRevision = StepDataRevisionIndex()
    let revisionInstanceToken = UUID().uuidString
    let dbWriter: any DatabaseWriter

    nonisolated let rawLog: RawChangeLog
    private let rawObserver: RawRewriteObserver

    public nonisolated var registryWriter: any DatabaseWriter { dbWriter }

    private init(dbWriter: any DatabaseWriter) throws {
        self.dbWriter = dbWriter
        (rawLog, rawObserver) = WhoopStore.rawWatch(dbWriter, token: revisionInstanceToken)
        try WhoopStore.makeMigrator().migrate(dbWriter)
    }

    private static func rawWatch(_ dbWriter: any DatabaseWriter, token: String) -> (RawChangeLog, RawRewriteObserver) {
        let path = dbWriter.path
        let log = RawChangeLog.shared(for: path.isEmpty || path == ":memory:" ? token : path)
        log.reopened()
        let observer = RawRewriteObserver(log: log)
        dbWriter.add(transactionObserver: observer, extent: .observerLifetime)
        return (log, observer)
    }

    private init(preMigrated dbWriter: any DatabaseWriter) {
        self.dbWriter = dbWriter
        (rawLog, rawObserver) = WhoopStore.rawWatch(dbWriter, token: revisionInstanceToken)
    }

    public init(path: String) async throws {
        var config = Configuration()
        config.prepareDatabase { db in

            try db.execute(sql: "PRAGMA synchronous = NORMAL")
            try db.execute(sql: "PRAGMA cache_size = -16000")
            try db.execute(sql: "PRAGMA mmap_size = 268435456")
            try db.execute(sql: "PRAGMA temp_store = MEMORY")
        }
        config.busyMode = .timeout(5)
        let pool = try await StoreOpenGate.shared.openAndMigrate(path: path, configuration: config)

        let mb = { (p: String) -> String in
            let n = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? nil
            return n.map { String(format: "%.1f MB", Double($0) / 1_048_576) } ?? "—"
        }
        NSLog("[FREEZE-DIAG] store open: db=\(mb(path)) wal=\(mb(path + "-wal")) shm=\(mb(path + "-shm"))")
        self.init(preMigrated: pool)
    }

    static func quarantineIncompatibleDatabase(at path: String) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return }
        let names: Set<String>
        do {

            let probe = try DatabaseQueue(path: path)
            names = try probe.read { db in
                try Set(String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'"))
            }
        } catch {
            return
        }
        let isForeign = !names.contains("grdb_migrations")
            && (names.contains("device") || names.contains("hrSample"))
        guard isForeign else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let quarantine = "\(path).incompatible-\(stamp)"
        try? fm.removeItem(atPath: quarantine)
        do { try fm.moveItem(atPath: path, toPath: quarantine) } catch { return }

        for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: path + suffix) }
    }

    public static func inMemory() async throws -> WhoopStore {
        try WhoopStore(dbWriter: try DatabaseQueue())
    }

    @inline(__always)
    func syncRead<T>(_ block: (Database) throws -> T) throws -> T {
        try dbWriter.read(block)
    }

    @inline(__always)
    func syncWrite<T>(_ block: (Database) throws -> T) throws -> T {
        try dbWriter.write(block)
    }

    @inline(__always)
    nonisolated func asyncRead<T: Sendable>(_ block: @escaping @Sendable (Database) throws -> T) async throws -> T {

        let t0 = Date()
        return try await dbWriter.read { db in
            let tAcquired = Date()
            let result = try block(db)
            let waited = tAcquired.timeIntervalSince(t0)
            let ran = Date().timeIntervalSince(tAcquired)
            if waited + ran > 0.25 {
                NSLog("[FREEZE-DIAG] asyncRead wait=\(String(format: "%.3f", waited))s run=\(String(format: "%.3f", ran))s")
            }
            return result
        }
    }

    public func checkpointWAL() async throws {
        try checkpointWALImpl()
    }

    public func recordEvent(deviceId: String, ts: Int, kind: String, payloadJSON: String) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO event (deviceId, ts, kind, payloadJSON) VALUES (?, ?, ?, ?)
                ON CONFLICT(deviceId, ts, kind) DO NOTHING
                """, arguments: [deviceId, ts, kind, payloadJSON])
        }
    }

    private func checkpointWALImpl() throws {
        try dbWriter.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }

    public func deleteAllData(deviceId: String) async throws {
        try deleteAllDataImpl(deviceId: deviceId)
    }

    private func deleteAllDataImpl(deviceId: String) throws {
        try DeviceRegistryStore(dbQueue: dbWriter).deleteAllData(deviceId: deviceId)
    }

    public func databaseFileSizeBytes() async -> Int64? {
        let base = dbWriter.path
        guard base != ":memory:", !base.isEmpty else { return nil }
        let fm = FileManager.default
        var total: Int64 = 0
        var found = false
        for suffix in ["", "-wal", "-shm"] {
            let path = base + suffix
            if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? NSNumber {
                total += size.int64Value
                found = true
            }
        }
        return found ? total : nil
    }

    public func tableNames() async throws -> Set<String> {
        try syncRead { db in
            try Set(String.fetchAll(db,
                sql: "SELECT name FROM sqlite_master WHERE type = 'table'"))
        }
    }

    public func primaryKeyColumns(_ table: String) async throws -> [String] {
        try syncRead { db in
            try db.primaryKey(table).columns
        }
    }

    public func columnNamesForTest(table: String) async throws -> [String] {
        try syncRead { db in
            try db.columns(in: table).map(\.name)
        }
    }

    public func columnIsNullableWithoutDefaultForTest(table: String, column: String) async throws -> Bool? {
        try syncRead { db in
            guard let c = try db.columns(in: table).first(where: { $0.name == column }) else { return nil }
            return !c.isNotNull && c.defaultValueSQL == nil
        }
    }

    public func indexNamesForTest(table: String) async throws -> Set<String> {
        try syncRead { db in
            try Set(db.indexes(on: table).map(\.name))
        }
    }
}

struct StepDataRevisionIndex {
    private static let utcDaySeconds = 86_400
    private var nextRevision = 0
    private var byOwnerDay: [OwnerDay: Int] = [:]

    private struct OwnerDay: Hashable {
        let owner: String
        let day: Int
    }

    mutating func record(deviceId: String, insertedTimestamps: [Int]) {
        guard !insertedTimestamps.isEmpty else { return }
        nextRevision += 1
        for timestamp in insertedTimestamps {
            byOwnerDay[OwnerDay(owner: deviceId, day: timestamp.floorDividing(by: Self.utcDaySeconds))]
                = nextRevision
        }
    }

    func signature(deviceId: String, from: Int, to: Int) -> String {
        guard to > from else { return "" }
        let first = from.floorDividing(by: Self.utcDaySeconds)
        let last = (to - 1).floorDividing(by: Self.utcDaySeconds)
        return (first...last).map { day in
            "\(day):\(byOwnerDay[OwnerDay(owner: deviceId, day: day), default: 0])"
        }.joined(separator: ",")
    }
}

private extension Int {
    func floorDividing(by divisor: Int) -> Int {
        let quotient = self / divisor
        let remainder = self % divisor
        return remainder < 0 ? quotient - 1 : quotient
    }
}
