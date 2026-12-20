import Foundation
import GRDB

public enum DatabaseIntegrity {

    public static func quickCheckFailure(atPath path: String) -> String? {
        guard FileManager.default.fileExists(atPath: path) else {
            return "no database file at that path"
        }
        func quickCheckRows(readonly: Bool) throws -> [String] {
            var config = Configuration()
            config.readonly = readonly
            let dbQueue = try DatabaseQueue(path: path, configuration: config)
            return try dbQueue.read { db in try String.fetchAll(db, sql: "PRAGMA quick_check(1)") }
        }
        do {

            return verdict(fromRows: try quickCheckRows(readonly: true))
        } catch {

            do { return verdict(fromRows: try quickCheckRows(readonly: false)) }
            catch { return error.localizedDescription }
        }
    }

    public static func verdict(fromRows rows: [String]) -> String? {
        if rows.count == 1, rows[0].lowercased() == "ok" { return nil }
        return rows.first { $0.lowercased() != "ok" } ?? "quick_check returned no verdict"
    }

    private static func isBanner(_ line: String) -> Bool {
        line.hasPrefix("*** in database") && line.hasSuffix("***")
    }

    public static func readableComplaint(_ verdict: String, limit: Int = 140) -> String {
        let kept = verdict.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !isBanner($0) }
        let joined = kept.isEmpty
            ? verdict.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            : kept.joined(separator: "; ")
        let cap = max(1, limit)
        guard joined.count > cap else { return joined }
        return String(joined.prefix(cap - 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}
