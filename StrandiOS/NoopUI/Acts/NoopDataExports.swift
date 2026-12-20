#if os(iOS)
import Foundation
import WhoopStore

@MainActor
enum NoopDataExports {
    static let ranges = ["Last night", "Last 24 hours", "Last 7 days", "Last 14 days", "Last 30 days", "Everything (large)"]

    static func raw(range: String, withLog: Bool, repo: Repository, live: LiveState) async -> String? {
        guard let store = await repo.storeHandle() else { return "Export failed: the local store could not be opened." }
        let now = Date().timeIntervalSince1970
        var since = now - 24 * 3600
        switch range {
        case "Last 7 days": since = now - 7 * 86_400
        case "Last 14 days": since = now - 14 * 86_400
        case "Last 30 days": since = now - 30 * 86_400
        case "Everything (large)": since = 0
        case "Last night":
            if let night = await repo.allSleepSessions(days: 3).max(by: { $0.endTs < $1.endTs }) {
                since = TimeInterval(night.effectiveStartTs - 3600)
            }
        default: break
        }
        do {
            let url = try await store.exportRawCSV(deviceId: repo.deviceId, since: since)
            if withLog {
                let extra = await DebugDataDiagnostics.dynamicLines(repo: repo)
                await FileExport.exportPair(file: url, fileSuggestedName: url.lastPathComponent,
                                            text: live.exportableLogText(extraHeaderLines: extra),
                                            textSuggestedName: FileExport.timestampedName("noop-strap-log", ext: "txt"))
            } else {
                let data = (try? Data(contentsOf: url)) ?? Data()
                await FileExport.exportBundle(entries: [.init(name: url.lastPathComponent, data: data)],
                                              suggestedName: FileExport.timestampedName("noop-raw", ext: "zip"))
            }
            return nil
        } catch {
            return "Export failed: \(error.localizedDescription)"
        }
    }

    static func shareLog(repo: Repository, live: LiveState) async {
        let extra = await DebugDataDiagnostics.dynamicLines(repo: repo)
        FileExport.exportText(live.exportableLogText(extraHeaderLines: extra),
                              suggestedName: FileExport.timestampedName("noop-strap-log", ext: "txt"))
    }
}
#endif
