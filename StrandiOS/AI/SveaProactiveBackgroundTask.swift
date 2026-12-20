#if os(iOS)
import BackgroundTasks
import Foundation

enum SveaProactiveBackgroundTask {
    static let enabledKey = "noop.svea.backgroundProactiveEnabled"
    private static let proactiveKey = "noop.html.svea-proactive"
    private static let voiceKey = "noop.html.svea-voice"

    static func permitsBackground(enabled: Bool, proactive: String?, voice: String?) -> Bool {
        enabled && (proactive == "When something changed" || proactive == "Freely") && voice != "Off"
    }

    private static var userAllowsBackground: Bool {
        let defaults = UserDefaults.standard
        return permitsBackground(enabled: defaults.bool(forKey: enabledKey),
                                 proactive: defaults.string(forKey: proactiveKey),
                                 voice: defaults.string(forKey: voiceKey))
    }

    static var identifier: String {
        (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".sveaproactive"
    }

    @MainActor private static weak var coach: AICoachEngine?

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(processingTask)
        }
    }

    @MainActor
    static func attach(coach: AICoachEngine) {
        self.coach = coach
        updateSchedule(enabled: UserDefaults.standard.bool(forKey: enabledKey))
    }

    static func updateSchedule(enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard userAllowsBackground,
              UserDefaults.standard.bool(forKey: "ai.dataConsent"),
              CoachFeaturePrefs.isEnabled,
              !SveaDataGrants.load().allowed.isEmpty else { return }

        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date().addingTimeInterval(4 * 3_600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGProcessingTask) {
        let work = Task { @MainActor in
            guard userAllowsBackground,
                  let coach,
                  CoachFeaturePrefs.isEnabled,
                  coach.dataConsent,
                  !SveaDataGrants.load().allowed.isEmpty,
                  coach.proactiveLevel != .off else {
                task.setTaskCompleted(success: true)
                updateSchedule(enabled: UserDefaults.standard.bool(forKey: enabledKey))
                return
            }

            var spoke = await coach.startBriefIfNeeded()
            if !spoke { spoke = await coach.runProactiveNudgeIfNeeded() }
            if !spoke { spoke = await coach.runGoalReviewIfNeeded() }
            if !spoke { spoke = await coach.runWeeklyReviewIfNeeded() }
            task.setTaskCompleted(success: spoke || !Task.isCancelled)
            updateSchedule(enabled: true)
        }
        task.expirationHandler = { work.cancel() }
    }
}
#endif
