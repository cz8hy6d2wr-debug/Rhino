import Foundation
import StrandAnalytics

public enum TestCentre {

    private static let activePrefix = "testcentre.active."
    private static let startedPrefix = "testcentre.startedAt."
    private static let guidedTargetPrefix = "testcentre.target."
    private static let answersPrefix = "testcentre.answers."
    private static let migratedKey = "testcentre.migrated.v1"

    private static let master = TestDomain.master

    public nonisolated static func active(_ d: TestDomain) -> Bool {
        if d == .universal { return anyActive }
        if UserDefaults.standard.bool(forKey: activePrefix + master.id) { return true }
        return UserDefaults.standard.bool(forKey: activePrefix + d.id)
    }

    public nonisolated static var anyActive: Bool {
        TestDomain.allCases.contains {
            $0 != .universal && UserDefaults.standard.bool(forKey: activePrefix + $0.id)
        }
    }

    @MainActor public static func activate(_ d: TestDomain) {
        UserDefaults.standard.set(true, forKey: activePrefix + d.id)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: startedPrefix + d.id)
    }

    @MainActor public static func deactivate(_ d: TestDomain) {
        UserDefaults.standard.set(false, forKey: activePrefix + d.id)
    }

    public static func startedAt(_ d: TestDomain) -> Date? {
        let t = UserDefaults.standard.double(forKey: startedPrefix + d.id)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    public static func guidedTarget(_ d: TestDomain) -> Int {
        UserDefaults.standard.integer(forKey: guidedTargetPrefix + d.id)
    }

    @MainActor public static func setGuidedTarget(_ count: Int, for d: TestDomain) {
        UserDefaults.standard.set(count, forKey: guidedTargetPrefix + d.id)
    }

    public static func answers(_ d: TestDomain) -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: answersPrefix + d.id),
              let m = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return m
    }

    @MainActor public static func setAnswers(_ m: [String: String], for d: TestDomain) {
        if let data = try? JSONEncoder().encode(m) {
            UserDefaults.standard.set(data, forKey: answersPrefix + d.id)
        }
    }

    private static let cumulativeDrainedKey = "testcentre.cumulativeDrainedRows"

    public nonisolated static func noteDrainedRows(_ rows: Int) {
        guard rows > 0 else { return }
        let d = UserDefaults.standard
        d.set(d.integer(forKey: cumulativeDrainedKey) + rows, forKey: cumulativeDrainedKey)
    }

    public nonisolated static func cumulativeDrainedRows() -> Int {
        UserDefaults.standard.integer(forKey: cumulativeDrainedKey)
    }

    @MainActor public static func migrate() {
        guard !UserDefaults.standard.bool(forKey: migratedKey) else { return }

        UserDefaults.standard.set(true, forKey: migratedKey)
    }
}
