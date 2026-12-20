#if os(iOS)
import BackgroundTasks
import Foundation
import UserNotifications
import WidgetKit
import WhoopStore

extension Notification.Name {
    static let noopDeleteAllLocalData = Notification.Name("noop.deleteAllLocalData")
}

@MainActor
enum NoopLocalReset {
    static func perform(model: AppModel) async -> Bool {
        guard let store = await model.repo.storeHandle() else { return false }

        SveaProactiveBackgroundTask.updateSchedule(enabled: false)
        HealthWritebackBackgroundScheduler.cancel()
        NoopSportDetailStore.shared.clear()
        Repository.clearSavedCaches()
        UserDefaults.standard.removeObject(forKey: NoopDayStore.savedTodayKey)
        model.coach.stop()
        model.coach.disconnect()
        model.ble.forgetDevice(nil)

        let registry = model.deviceRegistry
        let paired = registry?.devices ?? []
        let pairedIDs = Set(paired.map(\.id))

        var sourceIDs = pairedIDs
        sourceIDs.formUnion(pairedIDs.map { $0 + "-noop" })
        sourceIDs.formUnion([
            model.deviceId,
            model.deviceId + "-noop",
            model.appleDeviceId,
            XiaomiImporter.deviceId,
            MoodStore.moodDeviceId,
            CycleTrackingStore.sourceId,
            HydrationStore.sourceId,
            Repository.journalDeviceId,
            LogBook.deviceId,
            WhoopStore.labBookSourceId,
            "lifting",
            "activity-file"
        ])

        var databaseWipeSucceeded = true
        for sourceID in sourceIDs.sorted() {
            do {
                try await store.deleteAllData(deviceId: sourceID)
                IntelligenceEngine.forgetAnalyzeWatermark()
            } catch {
                databaseWipeSucceeded = false
            }
        }
        guard databaseWipeSucceeded else {

            await model.repo.refresh()
            return false
        }

        if let registry {
            for device in paired {
                OuraKeyStore.clear(deviceId: device.id)
                await registry.forget(device.id, store: store)
            }
        }

        model.activeWorkout = nil
        model.lastWorkout = nil
        model.moments = []
        model.sleepMarks = []
        await model.repo.refresh()

        CaffeineLogStore.shared.replaceImported([])
        CaffeineLogStore.shared.clearAll()
        CoachMemory.shared.clearAll()
        SveaPageNotes.shared.clear()
        SveaTodayNotes.shared.clear()
        CoachPlanStore.shared.clearAll()
        CoachGoalStore.shared.goals = []
        GoalActionStore.shared.clearAll()
        GoalContributionStore.shared.clearAll()
        UpdateStore.shared.clearAll()
        CoachIdentityStore.shared.applyPreset(.default)

        for conversation in model.coach.conversations {
            model.coach.deleteConversation(conversation.id)
        }
        model.coach.clearKey()
        CoachConversationStore.clear()
        CoachTranscriptStore.clear()

        #if OURA_CLOUD_IMPORT
        OuraTokenStore.clear()
        #endif

        if let photos = NoopProgressPhotoFiles.folder {
            try? FileManager.default.removeItem(at: photos)
        }

        DayResults.clearAll()
        StressLensCache.shared.clear()
        NoopStressDays.forget()

        let notifications = UNUserNotificationCenter.current()
        notifications.removeAllPendingNotificationRequests()
        notifications.removeAllDeliveredNotifications()

        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        if let sharedDefaults = UserDefaults(suiteName: WidgetSnapshot.suiteName) {
            sharedDefaults.removePersistentDomain(forName: WidgetSnapshot.suiteName)
        }
        WidgetCenter.shared.reloadAllTimelines()
        UserDefaults.standard.set(false, forKey: "noop.onboarded")
        UserDefaults.standard.synchronize()
        return true
    }
}
#endif
