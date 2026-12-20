#if os(iOS)
import AlarmKit
import Foundation
import SwiftUI

enum StreakAlarm {
    static let timeKey = "notices.streakAlarm"
    private static let idKey = "notices.streakAlarm.id"
    private static let dateKey = "notices.streakAlarm.date"

    static let times = ["21:00", "22:00", "23:00"]

    static var time: String? {
        let raw = UserDefaults.standard.string(forKey: timeKey) ?? ""
        return times.contains(raw) ? raw : nil
    }

    static func set(_ time: String?) async {
        UserDefaults.standard.set(time ?? "", forKey: timeKey)
        guard time != nil, #available(iOS 26.0, *) else { return }
        if AlarmManager.shared.authorizationState == .notDetermined {
            _ = try? await AlarmManager.shared.requestAuthorization()
        }
    }

    static func plan(days: Int?, atRisk: Bool, now: Date = Date(), calendar: Calendar = .current) async {
        guard #available(iOS 26.0, *) else { return }
        let defaults = UserDefaults.standard
        let wanted: Date? = {
            guard atRisk, let days, days > 0, let time,
                  AlarmManager.shared.authorizationState == .authorized else { return nil }
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2,
                  let at = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: now),
                  at > now else { return nil }
            return at
        }()

        if let raw = defaults.string(forKey: idKey), let id = UUID(uuidString: raw) {
            let planned = defaults.object(forKey: dateKey) as? Date
            if let planned, planned == wanted { return }
            let ringingOrDone = (planned ?? .distantPast) <= now
            if !ringingOrDone || !atRisk { try? AlarmManager.shared.cancel(id: id) }
            defaults.removeObject(forKey: idKey)
            defaults.removeObject(forKey: dateKey)
        }
        guard let wanted, let days else { return }

        let alert = AlarmPresentation.Alert(
            title: "Keep your \(days)-day streak",
            stopButton: AlarmButton(text: "OK", textColor: .white, systemImageName: "flame.fill"))
        let attributes = AlarmAttributes<StreakAlarmMetadata>(presentation: AlarmPresentation(alert: alert),
                                                              metadata: StreakAlarmMetadata(),
                                                              tintColor: .orange)
        let id = UUID()
        do {
            _ = try await AlarmManager.shared.schedule(
                id: id,
                configuration: .alarm(schedule: .fixed(wanted), attributes: attributes))
            defaults.set(id.uuidString, forKey: idKey)
            defaults.set(wanted, forKey: dateKey)
        } catch {

        }
    }
}

@available(iOS 26.0, *)
nonisolated struct StreakAlarmMetadata: AlarmMetadata {}
#endif
