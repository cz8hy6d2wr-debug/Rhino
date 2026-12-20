import Foundation

public enum TestDomain: String, CaseIterable, Sendable, Codable {
    case universal
    case sleep
    case connection
    case workouts
    case display
    case dataImport
    case steps
    case notifications
    case battery
    case recovery
    case hrv
    case sources
    case stress
    case longevity
    case circadian
    case master

    public var id: String { self == .dataImport ? "import" : rawValue }

    public var githubLabel: String { self == .master ? "test:all" : "test:\(id)" }
}
