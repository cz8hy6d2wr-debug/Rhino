import Foundation

enum AlertInbox {
    enum Kind: String {
        case batteryLow = "battery-low"
        case batteryRuntime = "battery-runtime"
        case batteryFull = "battery-full"
        case batteryCritical = "battery-critical"
        case batteryBedtime = "battery-bedtime"
        case illness = "illness"
        case inactivity = "inactivity"
        case smartAlarm = "smart-alarm"
        case best = "best"

        var lifetime: TimeInterval {
            switch self {
            case .batteryLow, .batteryRuntime, .batteryCritical: return 3 * 24 * 60 * 60
            case .batteryFull, .batteryBedtime:                  return 24 * 60 * 60
            case .illness:                     return 2 * 24 * 60 * 60
            case .inactivity, .smartAlarm, .best: return 24 * 60 * 60
            }
        }

        var keepsAsFinding: Bool {
            switch self {
            case .illness, .batteryLow, .batteryCritical, .batteryBedtime, .best, .smartAlarm: return true
            case .batteryFull, .batteryRuntime, .inactivity: return false
            }
        }

        var deepLink: String? {
            switch self {
            case .batteryLow, .batteryRuntime, .batteryFull, .batteryCritical, .batteryBedtime:
                return NavRouter.Destination.devices.rawValue
            case .illness, .inactivity, .smartAlarm, .best: return nil
            }
        }
    }

    static func post(_ kind: Kind, title: String, message: String, quiet: Bool = false, now: Date = Date()) {
        let key = "\(kind.rawValue):\(dayKey(now))"
        let expiresAt = now.addingTimeInterval(kind.lifetime)
        let keptUntil = kind.keepsAsFinding ? now.addingTimeInterval(UpdateStore.findingKeep) : nil
        Task { @MainActor in
            UpdateStore.shared.postOrRefreshAlert(
                key: key, title: title, message: message,
                deepLink: kind.deepLink, expiresAt: expiresAt, keptUntil: keptUntil, read: quiet, now: now
            )
        }
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = .current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}
