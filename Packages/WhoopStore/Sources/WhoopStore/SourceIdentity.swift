import Foundation

public enum SourceIdentity {

    public static func resolve(address: String?, rows: [PairedDevice], currentId: String) -> String? {

        guard let address, !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        guard let row = rows.first(where: {
            guard $0.status != .archived, let pid = $0.peripheralId else { return false }
            return pid.caseInsensitiveCompare(address) == .orderedSame
        }) else { return nil }
        guard isWhoop(row), row.id != currentId else { return nil }
        return row.id
    }

    public static func isWhoop(_ device: PairedDevice) -> Bool {
        device.id == "my-whoop" || device.brand.caseInsensitiveCompare("WHOOP") == .orderedSame
    }
}
