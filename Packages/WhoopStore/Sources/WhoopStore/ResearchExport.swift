import Foundation
import GRDB

extension WhoopStore {

    static let researchStreamTables = ["hrSample", "rrInterval", "gravitySample", "sleepStateSample", "stepSample",
                                       "skinTempSample", "respSample", "spo2Sample", "v18AuxSample", "ppgHrSample",
                                       "event", "battery"]

    static let researchWholeTables = ["sleepSession", "dailyMetric", "device", "pairedDevice", "grdb_migrations"]

    public func exportResearchCopy(to url: URL, since: Int) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: url)
        try dbWriter.vacuum(into: url.path)
        let copy = try DatabaseQueue(path: url.path)
        try copy.write { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
            for table in tables {
                if Self.researchWholeTables.contains(table) { continue }
                if Self.researchStreamTables.contains(table) {
                    try db.execute(sql: "DELETE FROM \"\(table)\" WHERE ts < ?", arguments: [since])
                } else {
                    try db.execute(sql: "DELETE FROM \"\(table)\"")
                }
            }
        }
        try copy.vacuum()
        try copy.close()
    }
}
