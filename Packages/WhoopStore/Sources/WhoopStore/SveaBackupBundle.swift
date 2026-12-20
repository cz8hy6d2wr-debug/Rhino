import Foundation

public enum SveaBackupBundle {
    public static let entryName = "svea.plist"

    public static let optInKey = "backup.includeSvea"

    static let fileNames = ["coach-conversations.json", "coach-conversations-older.json", "coach-plans.json"]
    static let defaultsKeys = ["ai.memory.facts", "ai.goals", "coach.identity"]

    public static func encode(directory: URL, defaults: UserDefaults) -> Data? {
        var files: [String: Data] = [:]
        for name in fileNames {
            if let data = try? Data(contentsOf: directory.appendingPathComponent(name)) { files[name] = data }
        }
        var values: [String: Any] = [:]
        for key in defaultsKeys {
            if let value = defaults.object(forKey: key) { values[key] = value }
        }
        guard !files.isEmpty || !values.isEmpty else { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: ["files": files, "defaults": values],
                                                   format: .binary, options: 0)
    }

    public static func apply(_ data: Data, directory: URL, defaults: UserDefaults) {
        guard let root = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { return }
        let files = root["files"] as? [String: Data] ?? [:]
        if !files.isEmpty { try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        for name in fileNames {
            if let file = files[name] { try? file.write(to: directory.appendingPathComponent(name), options: .atomic) }
        }
        let values = root["defaults"] as? [String: Any] ?? [:]
        for key in defaultsKeys {
            if let value = values[key] { defaults.set(value, forKey: key) }
        }
    }
}
