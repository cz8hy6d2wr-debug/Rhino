#if os(iOS)
import Foundation
import ActivityKit

public struct FastActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var startedAt: Date

        public var goalAt: Date
        public var goalHours: Int

        public var title: String

        public var detail: String

        public var canEnd: Bool

        public init(startedAt: Date, goalAt: Date, goalHours: Int, title: String, detail: String, canEnd: Bool = false) {
            self.startedAt = startedAt
            self.goalAt = goalAt
            self.goalHours = goalHours
            self.title = title
            self.detail = detail
            self.canEnd = canEnd
        }
    }

    public init() {}
}
#endif
