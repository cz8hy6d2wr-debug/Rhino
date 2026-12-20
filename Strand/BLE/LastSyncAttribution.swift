import Foundation

enum LastSyncAttribution {

    static func resolve(perDevice: Double?,
                        legacyGlobal: Double?,
                        pairedCount: Int) -> Double? {
        if let perDevice, perDevice > 0 { return perDevice }
        if let legacyGlobal, legacyGlobal > 0, pairedCount == 1 { return legacyGlobal }
        return nil
    }

    static func prefKey(peripheralId: String?) -> String? {
        guard let p = peripheralId?.trimmingCharacters(in: .whitespaces), !p.isEmpty else { return nil }
        return "noop.lastSyncAt.\(p.lowercased())"
    }

    static func writeHealthPrefKey(peripheralId: String?, kind: String) -> String? {
        guard let p = peripheralId?.trimmingCharacters(in: .whitespaces), !p.isEmpty else { return nil }
        return "sync.\(kind).\(p.lowercased())"
    }

    static func resolveStrapClockTs(perDevice: Int?, legacyGlobal: Int?, pairedCount: Int) -> Int? {
        if let perDevice, perDevice > 0 { return perDevice }
        if let legacyGlobal, legacyGlobal > 0, pairedCount == 1 { return legacyGlobal }
        return nil
    }

    static func strapClockPrefKey(peripheralId: String?) -> String? {
        guard let p = peripheralId?.trimmingCharacters(in: .whitespaces), !p.isEmpty else { return nil }
        return "strap.newestRecordTs.\(p.lowercased())"
    }
}
