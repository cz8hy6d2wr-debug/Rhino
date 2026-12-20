import Foundation

struct CoachPendingWrite: Identifiable, Equatable {
    let id = UUID()
    let tool: String
    let summary: String
    let input: [String: AnyHashable]

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    static let directKey = "noop.ai.logDirectly"

    static var logsDirectly: Bool { UserDefaults.standard.bool(forKey: directKey) }

    static let tools: Set<String> = [CoachTool.logCaffeine.rawValue, CoachTool.logJournal.rawValue, CoachTool.logFast.rawValue,
                                     CoachTool.logLabMarker.rawValue]

    static func summary(tool: String, input: [String: Any]) -> String {
        func number(_ key: String) -> String? {
            guard let value = (input[key] as? NSNumber)?.doubleValue else { return nil }
            return value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
        }
        switch tool {
        case CoachTool.logCaffeine.rawValue:
            return number("mg").map { "Caffeine, \($0) mg" } ?? "Caffeine"
        case CoachTool.logFast.rawValue:
            let ago = number("minutes_ago").map { $0 == "0" ? "" : ", \($0) min ago" } ?? ""
            return ((input["action"] as? String) == "end" ? "End fast" : "Start fast") + ago
        case CoachTool.logJournal.rawValue:
            let name = (input["behavior"] as? String) ?? "Journal entry"
            if let value = number("value") { return "\(name): \(value)" }
            if let yes = input["answered_yes"] as? Bool { return "\(name): \(yes ? "yes" : "no")" }
            return name
        default:
            let parts = [(input["marker"] as? String) ?? (input["name"] as? String), number("value"), input["unit"] as? String]
            return parts.compactMap { $0 }.joined(separator: " ")
        }
    }
}
