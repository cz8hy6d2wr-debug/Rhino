import Foundation

public enum DayOwnerResolver {
    public struct Candidate: Equatable {
        public let deviceId: String
        public let priority: Int
        public let hasData: Bool
        public init(deviceId: String, priority: Int, hasData: Bool) {
            self.deviceId = deviceId; self.priority = priority; self.hasData = hasData
        }
    }

    public static func resolve(day: String, lockedOwner: String?, candidates: [Candidate]) -> String? {
        if let locked = lockedOwner { return locked }
        return candidates.filter { $0.hasData }.sorted { $0.priority < $1.priority }.first?.deviceId
    }

    public static func sameStrapOwner(activeId: String, activeHrRows: Int,
                                      siblings: [(id: String, hrRows: Int)]) -> String {
        var best = (id: activeId, hrRows: activeHrRows)
        for s in siblings where s.hrRows > best.hrRows { best = s }
        return best.id
    }
}
