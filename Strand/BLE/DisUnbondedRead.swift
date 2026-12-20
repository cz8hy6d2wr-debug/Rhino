import Foundation

func shouldReadDisUnbonded(
    isWhoop5: Bool,
    bonded: Bool,
    alreadyReadThisLink: Bool,
    previouslyRefused: Bool
) -> Bool {
    if !isWhoop5 { return false }
    if bonded { return false }
    if alreadyReadThisLink { return false }
    return !previouslyRefused
}

func disRefusedPrefKey(_ peripheralId: String?) -> String? {
    guard let raw = peripheralId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    return "noop.disRefused.\(raw.lowercased())"
}

func disReadFailureLine(uuid: String, status: String) -> String {
    "DIS: read of \(uuid) failed \(status) — the strap declined it on this link. If this is an insufficient-authentication or -encryption status, DIS needs an encrypted bond and the firmware cannot be read without one (#490)"
}

func shouldPublishDisFirmware(disFirmware: String?, alreadyDecoded: String?) -> Bool {
    guard let dis = disFirmware, !dis.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
    guard let decoded = alreadyDecoded else { return true }
    return decoded.trimmingCharacters(in: .whitespaces).isEmpty
}
