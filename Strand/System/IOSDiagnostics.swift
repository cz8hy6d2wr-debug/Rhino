import Foundation
#if os(iOS)
import UIKit
#endif

struct IOSDiagnostics {

    static func capture() -> IOSDiagnostics {
        let (protectedData, backgroundRefresh): (Bool, String) = MainActor.assumeIsolated {
            (UIApplication.shared.isProtectedDataAvailable,
             Self.backgroundRefreshText(UIApplication.shared.backgroundRefreshStatus))
        }
        return IOSDiagnostics(
            deviceModel: Self.machineIdentifier(),
            osVersionString: ProcessInfo.processInfo.operatingSystemVersionString,
            isProtectedDataAvailable: protectedData,
            backgroundRefresh: backgroundRefresh,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            isSideloaded: Self.isSideloadedBuild(),
            sideloadExpiry: Self.provisioningExpiryDate()
        )
    }

    var deviceModel: String? = nil

    var osVersionString: String? = nil

    var isProtectedDataAvailable: Bool? = nil

    var backgroundRefresh: String? = nil

    var isLowPowerMode: Bool? = nil

    var isSideloaded: Bool? = nil

    var sideloadExpiry: Date? = nil

    var macOnAC: Bool? = nil

    var macSigned: Bool? = nil

    var macSandboxed: Bool? = nil

    func expiryDaysRemaining() -> Int? {
        guard let expiry = sideloadExpiry else { return nil }
        let cal = Calendar.current
        let from = cal.startOfDay(for: Date())
        let to = cal.startOfDay(for: expiry)
        return cal.dateComponents([.day], from: from, to: to).day
    }

    static func backgroundTaskIdentityFault() -> String? {
        guard let runtimeID = Bundle.main.bundleIdentifier else { return nil }
        let permitted = Bundle.main.infoDictionary?["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
        return backgroundTaskIdentityFault(runtimeID: runtimeID, permitted: permitted)
    }

    static func backgroundTaskIdentityFault(runtimeID: String, permitted: [String]) -> String? {
        guard !permitted.isEmpty else { return nil }

        guard !permitted.contains(where: { $0.hasPrefix(runtimeID + ".") }) else { return nil }
        let baked = permitted.first.map { String($0.dropLast(($0.split(separator: ".").last?.count ?? 0) + 1)) }

        return "Background tasks: WILL NOT REGISTER - this build runs as \(runtimeID), Info.plist permits "
            + "identifiers under \(baked ?? "a different prefix") - the derived identifiers are not in the "
            + "permitted list, so scheduled re-score, Health write-back, Coach brief and scheduled export "
            + "cannot start"
    }

    func summaryLines() -> [String] {
        var lines: [String] = []
        lines.append("Device: \(deviceModel ?? "unknown")")
        if let os = osVersionString { lines.append("iOS: \(os)") }
        if let p = isProtectedDataAvailable {
            lines.append("Data Protection: \(p ? "unlocked (files readable)" : "LOCKED — unlock once after reboot so history can sync")")
        }
        if let bg = backgroundRefresh { lines.append("Background refresh: \(bg)") }
        if let lpm = isLowPowerMode { lines.append("Low Power Mode: \(lpm ? "ON (throttles background BLE)" : "off")") }
        if let side = isSideloaded { lines.append("Sideloaded build: \(side ? "yes" : "no (App Store / TestFlight)")") }

        if let broken = Self.backgroundTaskIdentityFault() { lines.append(broken) }
        if let days = expiryDaysRemaining() {
            if days < 0 {
                lines.append("Sideload expiry: EXPIRED \(-days) day\(abs(days) == 1 ? "" : "s") ago - re-sign to relaunch")
            } else {
                lines.append("Sideload expiry: \(days) day\(days == 1 ? "" : "s") remaining")
            }
        }
        return lines
    }

    #if os(iOS)

    private static func machineIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafeBytes(of: &systemInfo.machine) { raw -> String in
            let bytes = raw.bindMemory(to: CChar.self)
            return String(cString: bytes.baseAddress!)
        }
        return machine.isEmpty ? "unknown" : machine
    }

    private static func backgroundRefreshText(_ status: UIBackgroundRefreshStatus) -> String {
        switch status {
        case .available:  return "Available"
        case .denied:     return "Denied (off in Settings)"
        case .restricted: return "Restricted (parental/MDM)"
        @unknown default: return "Unknown"
        }
    }

    private static func isSideloadedBuild() -> Bool {
        let hasProfile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") != nil
        let receiptExists: Bool = {
            guard let url = Bundle.main.appStoreReceiptURL else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        }()
        return hasProfile && !receiptExists
    }

    private static func provisioningExpiryDate() -> Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }

        guard let xmlStart = data.range(of: Data("<?xml".utf8)),
              let xmlEnd = data.range(of: Data("</plist>".utf8)) else { return nil }
        let plistData = data.subdata(in: xmlStart.lowerBound..<xmlEnd.upperBound)

        guard let plist = try? PropertyListSerialization.propertyList(
                from: plistData, options: [], format: nil) as? [String: Any]
        else { return nil }

        return plist["ExpirationDate"] as? Date
    }

    #endif

}
