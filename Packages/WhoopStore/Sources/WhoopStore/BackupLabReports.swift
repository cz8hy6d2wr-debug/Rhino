import Foundation

public enum BackupLabReports {
    public static let optInKey = "backup.includeLabReports"
    public static let includedByDefault = true

    public static func isIncluded(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: optInKey) as? Bool ?? includedByDefault
    }
    public static let entryFolder = "lab-reports"
    public static let maxPageBytes: Int64 = 32 * 1_048_576

    public static func page(forEntry path: String) -> (day: String, name: String)? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == entryFolder else { return nil }
        let day = parts[1], name = parts[2]
        guard day.range(of: "^(19|20)[0-9]{2}-[01][0-9]-[0-3][0-9]$", options: .regularExpression) != nil else { return nil }

        if name == "info.json" { return (day, name) }
        guard name.hasSuffix(".jpg"),
              !name.dropLast(4).isEmpty, name.dropLast(4).allSatisfy(\.isASCII), name.dropLast(4).allSatisfy(\.isNumber)
        else { return nil }
        return (day, name)
    }
}
