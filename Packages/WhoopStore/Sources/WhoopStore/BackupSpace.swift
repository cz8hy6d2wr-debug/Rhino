import Foundation

public enum BackupSpace {

    public static let margin: Int64 = 200 * 1_048_576

    public static func required(backupBytes: Int64, recordBytes: Int64, merging: Bool) -> Int64 {
        backupBytes * (merging ? 2 : 1) + recordBytes + margin
    }

    public static func requiredForBackup(recordBytes: Int64) -> Int64 {
        recordBytes + margin
    }

    public static func shortfall(required: Int64, available: Int64) -> Int64? {
        required > available ? required - available : nil
    }
}
