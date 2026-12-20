import Foundation

public enum BackupManifest {

    public static let entryName = "manifest.json"

    public static func json(appVersion: String, appBuild: String, platform: String,
                            schemaVersion: Int, exportedAtMs: Int64) -> String {
        let obj: [String: Any] = [
            "appVersion": appVersion,
            "appBuild": appBuild,
            "platform": platform,
            "schemaVersion": schemaVersion,
            "exportedAt": exportedAtMs,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

public enum AppVersionEvent {

    public static let kind = "APP_VERSION_CHANGED"

    public static func shouldRecord(lastSeen: String?, current: String) -> Bool {
        guard let lastSeen, !lastSeen.isEmpty else { return false }
        return lastSeen != current
    }

    public static func payloadJson(from: String, to: String, schemaVersion: Int) -> String {
        let obj: [String: Any] = ["from": from, "to": to, "schemaVersion": schemaVersion]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
