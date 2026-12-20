#if os(iOS)
import Foundation
import ActivityKit

public struct WaterActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var drankMl: Int
        public var goalMl: Int

        public var glassMl: Int

        public var behindAt: Date

        public var behindMl: Int

        public init(drankMl: Int, goalMl: Int, glassMl: Int, behindAt: Date, behindMl: Int) {
            self.drankMl = drankMl
            self.goalMl = goalMl
            self.glassMl = glassMl
            self.behindAt = behindAt
            self.behindMl = behindMl
        }

        public var goalMet: Bool { drankMl >= goalMl }
        public var fraction: Double { goalMl > 0 ? min(1, Double(drankMl) / Double(goalMl)) : 0 }
    }

    public init() {}
}
#endif
