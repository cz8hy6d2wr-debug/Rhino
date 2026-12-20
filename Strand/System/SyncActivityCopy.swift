import Foundation

enum SyncActivityCopy {
    enum Phase: String {
        case connecting, syncing, done, interrupted
    }

    struct Line: Equatable {
        let phase: Phase
        let chunks: Int
        let status: String
        let detail: String?
    }

    static func connecting() -> Line {
        Line(phase: .connecting, chunks: 0, status: String(localized: "Connecting…"), detail: nil)
    }

    static func syncing(chunks: Int, pagesBehind: Int?) -> Line {
        let behind = pagesBehind.flatMap { $0 > 0 ? $0 : nil }
        return Line(phase: .syncing, chunks: chunks,
                    status: chunks > 0 ? String(localized: "Syncing… \(chunks) chunks") : String(localized: "Syncing…"),
                    detail: behind.map { String(localized: "\($0) pages behind at connect") })
    }

    static func final(lastSyncError: String?, chunks: Int) -> Line {
        if lastSyncError != nil {
            return Line(phase: .interrupted, chunks: chunks,
                        status: String(localized: "Sync interrupted"),
                        detail: chunks > 0 ? String(localized: "\(chunks) chunks pulled") : nil)
        }
        return Line(phase: .done, chunks: chunks,
                    status: chunks > 0 ? String(localized: "Synced · \(chunks) chunks") : String(localized: "Synced"),
                    detail: nil)
    }

    static func notStarted() -> Line {
        Line(phase: .interrupted, chunks: 0, status: String(localized: "Sync didn't start"), detail: nil)
    }
}
