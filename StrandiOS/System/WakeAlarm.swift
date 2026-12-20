#if os(iOS)
import AlarmKit
import AppIntents
import Foundation
import SwiftUI

enum WakeAlarm {
    private static let plannedKey = "alarm.phone.planned"

    static var authorized: Bool {
        guard #available(iOS 26.0, *) else { return false }
        return AlarmManager.shared.authorizationState == .authorized
    }

    static func requestAccess() async {
        guard #available(iOS 26.0, *) else { return }
        if AlarmManager.shared.authorizationState == .notDetermined {
            _ = try? await AlarmManager.shared.requestAuthorization()
        }
    }

    @MainActor private static var chain: Task<Void, Never>?
    @MainActor static func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = chain
        chain = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    static func plan(key: Date?, ring: Date?, snooze: Int?, now: Date = Date()) async {
        guard #available(iOS 26.0, *) else { return }
        var planned = plannedMap
        let wanted = ring == nil ? nil : key.map { Int($0.timeIntervalSince1970) }
        for (key, id) in planned {
            guard let epoch = Int(key) else { planned[key] = nil; continue }
            let passed = TimeInterval(epoch) <= now.timeIntervalSince1970
            if passed {

                if now.timeIntervalSince1970 - TimeInterval(epoch) > 7200 { planned[key] = nil }
            } else if epoch != wanted {
                try? AlarmManager.shared.cancel(id: id)
                planned[key] = nil
            }
        }
        if let wanted, planned[String(wanted)] == nil, authorized, let ring, ring > now {
            let id = UUID()
            do {
                _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration(ring: ring, snooze: snooze))
                planned[String(wanted)] = id
            } catch {

            }
        }
        plannedMap = planned
    }

    static func standDown(now: Date = Date()) {
        guard #available(iOS 26.0, *) else { return }
        var planned = plannedMap
        for (key, id) in planned {
            guard let epoch = Int(key), TimeInterval(epoch) <= now.timeIntervalSince1970 + 60 else { continue }
            try? AlarmManager.shared.stop(id: id)
            try? AlarmManager.shared.cancel(id: id)
            planned[key] = nil
        }
        plannedMap = planned
    }

    static func adoptSnooze(wake: Date, now: Date = Date()) {
        var planned = plannedMap
        guard let current = planned.keys.compactMap(Int.init).filter({ TimeInterval($0) <= now.timeIntervalSince1970 }).max(),
              let id = planned[String(current)] else { return }
        planned[String(current)] = nil
        planned[String(Int(wake.timeIntervalSince1970))] = id
        plannedMap = planned
    }

    @available(iOS 26.0, *)
    private static func configuration(ring: Date, snooze: Int?) -> AlarmManager.AlarmConfiguration<WakeAlarmMetadata> {
        let alert: AlarmPresentation.Alert
        if let snooze {
            alert = AlarmPresentation.Alert(
                title: "Good morning",
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "sun.max.fill"),
                secondaryButton: AlarmButton(text: "Snooze", textColor: .white, systemImageName: "moon.zzz.fill"),
                secondaryButtonBehavior: .countdown)
        } else {
            alert = AlarmPresentation.Alert(
                title: "Good morning",
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "sun.max.fill"))
        }
        let attributes = AlarmAttributes<WakeAlarmMetadata>(presentation: AlarmPresentation(alert: alert),
                                                            metadata: WakeAlarmMetadata(),
                                                            tintColor: Color(hex: 0x8B99D6))
        return AlarmManager.AlarmConfiguration(
            countdownDuration: snooze.map { Alarm.CountdownDuration(preAlert: nil, postAlert: TimeInterval($0 * 60)) },
            schedule: .fixed(ring),
            attributes: attributes,
            stopIntent: WakeAlarmStopIntent(),
            secondaryIntent: snooze == nil ? nil : WakeAlarmSnoozeIntent())
    }

    private static var plannedMap: [String: UUID] {
        get {
            let raw = UserDefaults.standard.dictionary(forKey: plannedKey) as? [String: String] ?? [:]
            return raw.compactMapValues(UUID.init(uuidString:))
        }
        set { UserDefaults.standard.setIfChanged(newValue.mapValues(\.uuidString), forKey: plannedKey) }
    }
}

@available(iOS 26.0, *)
nonisolated struct WakeAlarmMetadata: AlarmMetadata {}

struct WakeAlarmStopIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop alarm"
    static var isDiscoverable = false
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared?.wakeAlarmStopped(from: "phone")
        return .result()
    }
}

struct WakeAlarmSnoozeIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Snooze alarm"
    static var isDiscoverable = false
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared?.wakeAlarmSnoozed()
        return .result()
    }
}
#endif
