import Foundation

enum PendingSyncDiagnostic {

    static let siteConnect = "connect"
    static let sitePostOffload = "post-offload"

    static func line(pending: Bool, site: String, newestUnix: Int?, frontierUnix: Int?,
                     futureDated: Bool, persistedRows: Bool?, thresholdSec: Int) -> String {

        guard let newest = newestUnix, let frontier = frontierUnix else {
            return "pending-sync \(pending ? "ON" : "OFF") (\(site)): no range to compare "
                + "[newest=\(newestUnix.map { String($0) } ?? "unknown") "
                + "frontier=\(frontierUnix.map { String($0) } ?? "unknown")]"
        }
        let gap = newest - frontier
        let why: String
        if futureDated {
            why = "strap clock reads ahead of now, so the gap could never close (#928/#1012)"
        } else if persistedRows == false {
            why = "strap advertises newer records but banked no rows — phantom gap (#1144)"
        } else if gap > thresholdSec {
            why = "strap is \(gap)s ahead of our frontier, over the \(thresholdSec)s threshold"
        } else {
            why = "caught up — \(gap)s gap, within the \(thresholdSec)s threshold"
        }
        let rows: String
        switch persistedRows {
        case .none: rows = "n/a at connect"
        case .some(true): rows = "yes"
        case .some(false): rows = "no"
        }
        return "pending-sync \(pending ? "ON" : "OFF") (\(site)): \(why) "
            + "[newest=\(newest) frontier=\(frontier) gap=\(gap)s futureDated=\(futureDated) rowsBanked=\(rows)]"
    }
}
