import Foundation
import GRDB

public enum BackupMerge {
    public struct Summary: Equatable, Sendable {
        public var rowsAdded = 0
        public var tablesMerged = 0

        public var alreadyHere = 0

        public var skipped: [String] = []

        public var batch: ImportLog.Batch?
    }

    static let skippedTables: Set<String> = [
        "grdb_migrations", "sqlite_sequence", "cursors",
        "dayScanFingerprint", "analysisInputRevision", "analysisDeviceRevision",
        "coachMessage", "importBatch", "importBatchRange",
    ]

    static let skippedLabels: [(prefix: String, label: String)] = [
        ("foodLog", "Food log"), ("foodCustom", "Your own foods"), ("bodyWeight", "Weight entries"),
        ("hevy", "Hevy workouts"), ("trainingWorkout", "Workouts"), ("trainingRoutine", "Training plans"),
        ("trainingProgram", "Training plans"), ("trainingSchedule", "Training plans"), ("trainingBlock", "Training plans"),
        ("ecgReading", "ECG readings"),
        ("whoopEnergy", "Energy estimates"), ("healthEnergy", "Energy estimates"), ("muscleRecovery", "Muscle recovery notes"),
        ("workoutElevation", "Workout elevation"), ("workoutRecording", "Recorded workouts"),
    ]

    static let parentFilters: [String: String] = [
        "liftSet": "sessionId IN (SELECT id FROM main.liftSession)",
        "liftProgramItem": "programId IN (SELECT id FROM main.liftProgram)",
    ]

    public static func foreignMigrations(at path: String) throws -> [String] {
        let known = Set(WhoopStore.makeMigrator().migrations)

        let queue = try DatabaseQueue(path: path)
        let applied = try queue.read { db -> [String] in
            guard try db.tableExists("grdb_migrations") else { return [] }
            return try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
        }
        return applied.filter { !known.contains($0) }
    }

    public static func importIntoFreshStore(from backupPath: String, to newPath: String,
                                            source: String = "Noop backup", fileName: String? = nil) throws -> Summary {
        do {
            let queue = try DatabaseQueue(path: newPath)
            try WhoopStore.makeMigrator().migrate(queue)
            try queue.close()
        }
        return try merge(into: newPath, from: backupPath, backupDevicesWin: true,
                         log: (.fork, source, fileName))
    }

    public static func merge(into storePath: String, from backupPath: String,
                             source: String = "Noop backup", fileName: String? = nil) throws -> Summary {
        try merge(into: storePath, from: backupPath, backupDevicesWin: false, log: (.backup, source, fileName))
    }

    private static func merge(into storePath: String, from backupPath: String, backupDevicesWin: Bool,
                              log: (kind: ImportLog.Kind, source: String, fileName: String?)) throws -> Summary {
        let queue = try DatabaseQueue(path: storePath)
        return try queue.writeWithoutTransaction { db in

            try db.execute(sql: "ATTACH DATABASE ? AS bak", arguments: [backupPath])
            var summary = Summary()
            do {
                try db.inTransaction {

                    let before = try ImportLog.watermarks(db)
                    summary = try mergeTables(db, backupDevicesWin: backupDevicesWin)
                    summary.batch = try ImportLog.record(db, kind: log.kind, source: log.source, fileName: log.fileName,
                                                         before: before, skipped: summary.skipped,
                                                         alreadyHere: summary.alreadyHere)
                    return .commit
                }
            } catch {
                try? db.execute(sql: "DETACH DATABASE bak")
                throw error
            }
            try db.execute(sql: "DETACH DATABASE bak")

            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
            return summary
        }
    }

    private static func mergeTables(_ db: Database, backupDevicesWin: Bool) throws -> Summary {
        let mainTables = Set(try String.fetchAll(db, sql: "SELECT name FROM main.sqlite_master WHERE type = 'table'"))
        let bakTables = Set(try String.fetchAll(db, sql: "SELECT name FROM bak.sqlite_master WHERE type = 'table'"))

        let tables = mainTables.intersection(bakTables).subtracting(skippedTables)
            .sorted { (parentFilters[$0] == nil ? 0 : 1, $0) < (parentFilters[$1] == nil ? 0 : 1, $1) }

        let storeHasActive = try Bool.fetchOne(db, sql: "SELECT 1 FROM main.pairedDevice WHERE status = 'active'") ?? false

        var summary = Summary()
        for table in tables {
            guard let columns = try sharedColumns(table, db) else { continue }
            let quoted = columns.map { "\"\($0)\"" }
            var select = quoted
            let devicesWin = backupDevicesWin && table == "pairedDevice"
            if table == "pairedDevice", storeHasActive, !devicesWin, let i = columns.firstIndex(of: "status") {
                select[i] = "CASE status WHEN 'active' THEN 'paired' ELSE status END"
            }
            let filter = parentFilters[table].map { " WHERE \($0)" } ?? ""
            let offered = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bak.\"\(table)\"\(filter)") ?? 0
            try db.execute(sql: """
                INSERT OR \(devicesWin ? "REPLACE" : "IGNORE") INTO main."\(table)" (\(quoted.joined(separator: ", ")))
                SELECT \(select.joined(separator: ", ")) FROM bak."\(table)"\(filter)
                """)
            summary.rowsAdded += db.changesCount

            if !devicesWin, table != "device", table != "pairedDevice" {
                summary.alreadyHere += max(0, offered - db.changesCount)
            }
            summary.tablesMerged += 1
        }

        let carried = try ForkData.translate(db)
        var skipped: [String] = []
        for table in bakTables.subtracting(mainTables).sorted() {
            guard let label = skippedLabels.first(where: { table.hasPrefix($0.prefix) })?.label,
                  !skipped.contains(label), !carried.contains(label),
                  (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM bak.\"\(table)\"") ?? 0) > 0 else { continue }
            skipped.append(label)
        }
        summary.skipped = skipped

        if backupDevicesWin, tables.contains("pairedDevice") {
            try db.execute(sql: """
                UPDATE main.pairedDevice SET status = 'paired'
                WHERE status = 'active'
                  AND id NOT IN (SELECT id FROM bak.pairedDevice WHERE status = 'active')
                  AND EXISTS (SELECT 1 FROM bak.pairedDevice WHERE status = 'active')
                """)
        }
        return summary
    }

    private static func sharedColumns(_ table: String, _ db: Database) throws -> [String]? {
        let mainRows = try Row.fetchAll(db, sql: "SELECT name, \"notnull\", dflt_value FROM pragma_table_info(?, 'main')",
                                        arguments: [table])
        let bakNames = Set(try String.fetchAll(db, sql: "SELECT name FROM pragma_table_info(?, 'bak')", arguments: [table]))
        var shared: [String] = []
        for row in mainRows {
            let name: String = row["name"]
            if bakNames.contains(name) {
                shared.append(name)
            } else if (row["notnull"] as Int) == 1, (row["dflt_value"] as String?) == nil {
                return nil
            }
        }
        return shared.isEmpty ? nil : shared
    }
}
