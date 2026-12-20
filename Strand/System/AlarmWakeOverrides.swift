import Foundation
import UserNotifications

enum AlarmWakeOverrides {
    private static let perDayWakeKey = "windDown.perDayWakeMinutes"

    static var perDay: [Int: Int] {
        get { read() }
        set {
            let raw = Dictionary(uniqueKeysWithValues: newValue.map { (String($0.key), $0.value) })
            UserDefaults.standard.set(try? JSONEncoder().encode(raw), forKey: perDayWakeKey)
        }
    }

    private static func read() -> [Int: Int] {
        guard let data = UserDefaults.standard.data(forKey: perDayWakeKey),
              let raw = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        var out: [Int: Int] = [:]
        for (k, v) in raw {
            guard let day = Int(k), (1...7).contains(day) else { continue }
            out[day] = min(max(v, 0), 24 * 60 - 1)
        }
        return out
    }

    static func cancelRemovedWindDownReminderOnce() {
        let doneKey = "windDown.removedReminderCancelled"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        let ids = ["wind-down-nudge"] + (1...7).map { "wind-down-nudge-wd\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UserDefaults.standard.set(false, forKey: "windDown.enabled")
        UserDefaults.standard.set(true, forKey: doneKey)
    }
}
