#if os(iOS)
import BackgroundTasks
import Foundation

enum UpdateCheckBackgroundTask {
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".updatecheck" }

    static var allowed: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: "noop.onboarded") && d.string(forKey: "noop.acceptedTermsVersion") == Terms.currentVersion
            && UpdateWatch.isEnabled
    }

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            let work = Task { @MainActor in
                if allowed { await UpdateWatch.checkAura(now: Date()) }
                schedule()
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    @MainActor static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        guard allowed else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date().addingTimeInterval(UpdateAvailability.auraCheckInterval)
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor static func lookIfDue() {
        guard allowed else { return }
        Task { await UpdateWatch.checkAura(now: Date()) }
    }
}
#endif
