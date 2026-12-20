#if os(iOS)
import Foundation
import ActivityKit

public struct StreakActivityAttributes: ActivityAttributes {
    public enum Phase: String, Codable, Hashable {

        case atRisk

        case kept
    }

    public struct ContentState: Codable, Hashable {
        public var phase: Phase

        public var days: Int

        public var deadline: Date

        public var title: String

        public var detail: String

        public init(phase: Phase, days: Int, deadline: Date, title: String, detail: String) {
            self.phase = phase
            self.days = days
            self.deadline = deadline
            self.title = title
            self.detail = detail
        }
    }

    public init() {}
}
#endif
