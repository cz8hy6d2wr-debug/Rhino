import Foundation

public enum BackupProgressPhotos {
    public static let optInKey = "backup.includeProgressPhotos"
    public static let entryFolder = "progress-photos"
    public static let maxPhotoBytes: Int64 = 32 * 1_048_576

    public static func photoName(forEntry path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == entryFolder else { return nil }
        let name = String(parts[1])
        guard name.hasSuffix(".jpg"), UUID(uuidString: String(name.dropLast(4))) != nil else { return nil }
        return name
    }
}
