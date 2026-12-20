import Foundation
import GRDB

public enum StoreRecovery {

    public struct Report: Codable, Equatable, Sendable {
        public let date: Date

        public let reason: String

        public let rowsKept: Int?

        public let setAsidePath: String
    }

    static let reportName = "store-recovery.json"

    static func rebuild(at path: String, after error: Error) throws {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let aside = "\(path).unopenable-\(stamp)"
        for suffix in ["", "-wal", "-shm"] where fm.fileExists(atPath: path + suffix) {
            try fm.moveItem(atPath: path + suffix, toPath: aside + suffix)
        }
        var rowsKept: Int?
        do {
            rowsKept = try BackupMerge.importIntoFreshStore(from: aside, to: path, source: "Your record before the rebuild").rowsAdded
        } catch {
            for suffix in ["", "-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: path + suffix) }
        }
        let report = Report(date: Date(), reason: "\(error)", rowsKept: rowsKept, setAsidePath: aside)
        let dir = (path as NSString).deletingLastPathComponent
        try? JSONEncoder().encode(report).write(to: URL(fileURLWithPath: dir).appendingPathComponent(reportName))
    }

    public static func pending(beside storePath: String) -> Report? {
        let url = reportURL(beside: storePath)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Report.self, from: data)
    }

    public static func dismiss(beside storePath: String) {
        try? FileManager.default.removeItem(at: reportURL(beside: storePath))
    }

    private static func reportURL(beside storePath: String) -> URL {
        URL(fileURLWithPath: (storePath as NSString).deletingLastPathComponent).appendingPathComponent(reportName)
    }
}
