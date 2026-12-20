#if os(iOS)
import Foundation
import ActivityKit

public struct SyncActivityAttributes: ActivityAttributes {
    public enum Phase: String, Codable, Hashable {

        case connecting
        case syncing

        case done

        case interrupted
    }

    public struct ContentState: Codable, Hashable {
        public var phase: Phase

        public var chunks: Int

        public var startedAt: Date

        public var status: String

        public var detail: String?

        public init(phase: Phase, chunks: Int, startedAt: Date, status: String, detail: String?) {
            self.phase = phase
            self.chunks = chunks
            self.startedAt = startedAt
            self.status = status
            self.detail = detail
        }
    }

    public var title: String

    public init(title: String) {
        self.title = title
    }
}
#endif
