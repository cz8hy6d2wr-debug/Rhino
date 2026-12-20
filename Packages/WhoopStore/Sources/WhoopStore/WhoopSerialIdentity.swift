import Foundation

public enum WhoopSerialIdentity {

    public static let idPrefix = "whoop"

    public static let minSerialLength = 6

    public static func adoptedId(serial: String?) -> String? {
        guard let raw = serial?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let up = raw.uppercased()
        guard up.count >= minSerialLength else { return nil }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard up.allSatisfy({ allowed.contains($0) }) else { return nil }
        return "\(idPrefix)-\(up)"
    }

    public static func mayAdopt(currentId: String) -> Bool {
        currentId.hasPrefix("\(idPrefix)-")
    }

    public static func isAlreadyAdopted(id: String, serial: String?) -> Bool {
        guard let target = adoptedId(serial: serial) else { return false }
        return id == target
    }

    public static func logSafe(serial: String?) -> String {
        guard let raw = serial?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return "?" }
        return String(raw.uppercased().prefix(3)) + "…"
    }
}
