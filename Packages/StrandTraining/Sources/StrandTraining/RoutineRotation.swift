import Foundation

public enum RoutineRotation {

    public static func next(order: [String], existing: Set<String>, lastDone: [String: Int]) -> String? {
        let live = order.filter(existing.contains)
        guard live.count >= 2 else { return nil }
        guard let latest = live.max(by: { (lastDone[$0] ?? .min) < (lastDone[$1] ?? .min) }),
              lastDone[latest] != nil, let index = live.firstIndex(of: latest) else { return live[0] }
        return live[(index + 1) % live.count]
    }

    public static func letter(_ index: Int) -> String {
        guard index >= 0 else { return "" }
        let scalars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return index < scalars.count ? String(scalars[index]) : "\(index + 1)"
    }
}
