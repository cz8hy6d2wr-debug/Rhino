#if os(iOS)
import StrandAnalytics
import SwiftUI
import UIKit
import HealthKitUI

enum HomeScreenQuickAction: String, CaseIterable {
    case liveHeartRate = "com.noop.quick-action.live-heart-rate"
    case startWorkout = "com.noop.quick-action.start-workout"
    case logJournal = "com.noop.quick-action.log-journal"
    case breathe = "com.noop.quick-action.breathe"

    init?(shortcutItem: UIApplicationShortcutItem) {
        self.init(rawValue: shortcutItem.type)
    }

    private var localizedTitle: String {
        switch self {
        case .liveHeartRate: String(localized: "Live HR")
        case .startWorkout: String(localized: "Start workout")
        case .logJournal: String(localized: "Log journal")
        case .breathe: String(localized: "Breathe")
        }
    }

    private var symbolName: String {
        switch self {
        case .liveHeartRate: "waveform.path.ecg"
        case .startWorkout: "figure.run"
        case .logJournal: "square.and.pencil"
        case .breathe: "wind"
        }
    }

    private var shortcutItem: UIApplicationShortcutItem {
        UIApplicationShortcutItem(
            type: rawValue,
            localizedTitle: localizedTitle,
            localizedSubtitle: nil,
            icon: UIApplicationShortcutIcon(systemImageName: symbolName),
            userInfo: nil
        )
    }

    @MainActor
    static func install(in application: UIApplication) {
        application.shortcutItems = allCases.map(\.shortcutItem)
    }
}

final class HomeScreenQuickActionAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        LockedLaunch.start(application)
        HomeScreenQuickAction.install(in: application)
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        NoopUpdateDownloads.shared.backgroundCompletion = completionHandler
        NoopUpdateDownloads.shared.attach()
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {

        if #available(iOS 26.0, *), options.shouldHandleActiveWorkoutRecovery {
            WorkoutFocusSession.shared.recover(reason: "relaunch")
        }
        let configuration = UISceneConfiguration(
            name: nil,
            sessionRole: connectingSceneSession.role
        )
        if connectingSceneSession.role == .windowApplication {
            configuration.delegateClass = HomeScreenQuickActionSceneDelegate.self
        }
        return configuration
    }
}

@MainActor
final class HomeScreenQuickActionSceneDelegate: NSObject, UIWindowSceneDelegate, ObservableObject {

    func sceneDidEnterBackground(_ scene: UIScene) {

        let application = UIApplication.shared
        var taskID: UIBackgroundTaskIdentifier = .invalid
        taskID = application.beginBackgroundTask(withName: "standard-hr-lifecycle-flush") {
            application.endBackgroundTask(taskID)
            taskID = .invalid
        }

        Task { @MainActor in
            await Self.flushStandardHR(.background)
            if taskID != .invalid {
                application.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        Task { @MainActor in await Self.flushStandardHR(.termination) }
    }

    @MainActor
    private static func flushStandardHR(_ event: StandardHRLifecycleFlush.Event) async {
        guard let ble = AppModel.shared?.ble else { return }
        await StandardHRLifecycleFlush.run(event: event) { reason in
            await ble.flushStandardHRForLifecycle(reason: reason)
        }
    }

    @Published private(set) var pendingAction: HomeScreenQuickAction?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let shortcutItem = connectionOptions.shortcutItem {
            pendingAction = HomeScreenQuickAction(shortcutItem: shortcutItem)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem
    ) async -> Bool {
        guard let action = HomeScreenQuickAction(shortcutItem: shortcutItem) else { return false }
        pendingAction = action
        return true
    }

    func consume(_ action: HomeScreenQuickAction) {
        guard pendingAction == action else { return }
        pendingAction = nil
    }
}
#endif
