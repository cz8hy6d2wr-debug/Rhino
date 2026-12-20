import Foundation

public enum StrapHistoryHold {

    static let firstLockingFirmware = [50, 43]

    public static func isHeld(historyEmpty: Bool, firmware: String?, lockStatus: String?) -> Bool {
        guard historyEmpty else { return false }
        switch lockStatus {
        case "UNLOCKED"?: return false
        case "LOCKED"?: return true
        default: return firmwareCanLock(firmware)
        }
    }

    public static func firmwareCanLock(_ firmware: String?) -> Bool {
        guard let firmware else { return false }
        let parts = firmware.split(separator: ".").map { Int($0) }
        guard parts.count >= 2, let major = parts[0], let minor = parts[1] else { return false }
        return (major, minor) >= (firstLockingFirmware[0], firstLockingFirmware[1])
    }
}
