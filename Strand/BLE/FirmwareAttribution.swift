import Foundation

enum FirmwareAttribution {

    static func resolve(live: String?,
                        perDevice: String?,
                        legacyGlobal: String?,
                        pairedCount: Int) -> String? {
        if let live, !live.isBlank { return live }
        if let perDevice, !perDevice.isBlank { return perDevice }
        if let legacyGlobal, !legacyGlobal.isBlank, pairedCount == 1 { return legacyGlobal }
        return nil
    }

    static func prefKey(peripheralId: String?) -> String? {
        guard let p = peripheralId?.trimmingCharacters(in: .whitespaces), !p.isEmpty else { return nil }
        return "noop.lastFirmware.\(p.lowercased())"
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespaces).isEmpty }
}
