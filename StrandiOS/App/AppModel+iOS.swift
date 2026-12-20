#if os(iOS)
import Foundation
import UIKit

enum StrapSyncShortcutOutcome {

    case started

    case alreadyRunning

    case willSyncWhenConnected

    case strapNotReady

    case notStarted
}

enum StrapBuzzShortcutOutcome {
    case buzzed
    case strapNotReady
}

extension AppModel {

    func drainPendingIntents(router: NavRouter? = nil) {
        for item in PendingIntents.drain() {
            switch item.action {
            case .markMoment: markMoment(at: item.date ?? Date())

            case .buzz:       buzzStrapOnce()
            case .openLog:    router?.logRequested = true

            case .askCoach:
                if let question = PendingIntents.consumeCoachQuestion() {
                    router?.openCoach()
                    Task { @MainActor in
                        await coach.send(question)
                    }
                }

            case .exportHealth:
                Task { [repo] in
                    ShortcutHealthExport.confirm()
                    ShortcutSessionExport.confirm()
                    await ShortcutHealthExport.writeIfEnabled(repo: repo)
                    await ShortcutSessionExport.writeIfEnabled(repo: repo)
                }

            case .confirmHealthExport:
                Task { [repo] in
                    ShortcutHealthExport.confirm()
                    ShortcutSessionExport.confirm()
                    await ShortcutHealthExport.writeIfEnabled(repo: repo)
                    await ShortcutSessionExport.writeIfEnabled(repo: repo)
                }
            }
        }
    }

    static func startStrapSyncFromShortcut(waitSeconds: Int = 8) async -> StrapSyncShortcutOutcome {

        var islandStarted = false
        if let model = shared {
            SyncLiveActivityController.shared.startFromShortcut(live: model.live)
            islandStarted = true
        }
        for _ in 0..<waitSeconds {

            if !islandStarted, let model = shared {
                SyncLiveActivityController.shared.startFromShortcut(live: model.live)
                islandStarted = true
            }
            if let model = shared, model.live.historyReady { break }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        guard let model = shared else {
            SyncLiveActivityController.shared.shortcutDidNotStart()
            return .strapNotReady
        }
        guard model.live.historyReady else {
            model.ble.armPendingManualSync()
            holdProcessAliveForPendingSync()
            return .willSyncWhenConnected
        }
        if model.live.backfilling { return .alreadyRunning }
        model.ble.syncNow()
        if model.live.backfilling { return .started }
        SyncLiveActivityController.shared.shortcutDidNotStart()
        return .notStarted
    }

    static func buzzFromShortcut(pulses: Int, alarm: Bool, gapMs: Int = 900, waitSeconds: Int = 6) async -> StrapBuzzShortcutOutcome {
        for _ in 0..<waitSeconds {
            if let model = shared, model.live.historyReady || model.live.backfilling { break }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        guard let model = shared, model.live.historyReady || model.live.backfilling else { return .strapNotReady }
        if alarm {
            model.buzzStrapOnce()
            return .buzzed
        }
        for i in 0..<max(1, pulses) {
            if i > 0 { try? await Task.sleep(nanoseconds: UInt64(gapMs) * 1_000_000) }
            model.ble.send(.runHapticsPattern, payload: [2, 1, 0, 0, 0], writeType: .withResponse)
        }
        return .buzzed
    }

    private static func holdProcessAliveForPendingSync(maxSeconds: Int = 25) {
        let application = UIApplication.shared
        var taskID: UIBackgroundTaskIdentifier = .invalid
        taskID = application.beginBackgroundTask(withName: "sync-strap-shortcut-connect") {
            application.endBackgroundTask(taskID)
            taskID = .invalid
        }
        Task { @MainActor in
            for _ in 0..<maxSeconds {
                if taskID == .invalid { return }
                if let model = shared, model.live.historyReady || model.live.backfilling { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            if taskID != .invalid {
                application.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
    }
}
#endif
