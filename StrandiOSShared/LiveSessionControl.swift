#if os(iOS)
import Foundation
import AppIntents

public enum LiveSessionControl {

    @MainActor static var syncStrap: (() async -> Void)?
    @MainActor static var toggleLiveHeartRate: (() async -> Void)?
    @MainActor public static var togglePause: (() -> Void)?

    @MainActor public static var adjustLiftRest: ((Int) -> Void)?
    @MainActor public static var skipLiftRest: (() -> Void)?

    @MainActor public static var advanceLift: (() -> Void)?

    @MainActor public static var toggleLiftPause: (() -> Void)?

    @MainActor public static var pushLiftBanner: (() -> Void)?

    @MainActor static var addTimer: ((Int) -> Void)?
    @MainActor static var stopTimer: (() -> Void)?

    @MainActor static var startFast: (() async -> Bool)?
    @MainActor static var endFast: (() async -> Bool)?
    @MainActor static var toggleFast: (() async -> Bool)?
}

struct FastIntentError: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource
}

struct StartFastIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start a fast"
    static let description = IntentDescription("Starts a fast in Aura now.")

    func perform() async throws -> some IntentResult {
        guard await LiveSessionControl.startFast?() == true else {
            throw FastIntentError(localizedStringResource: "Open Aura once to start your first fast, or a fast is already running.")
        }
        return .result()
    }
}

struct EndFastIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End your fast"
    static let description = IntentDescription("Ends the fast you started in Aura.")

    func perform() async throws -> some IntentResult {
        guard await LiveSessionControl.endFast?() == true else {
            throw FastIntentError(localizedStringResource: "No fast you started is running.")
        }
        return .result()
    }
}

struct ToggleFastIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or end a fast"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        _ = await LiveSessionControl.toggleFast?()
        return .result()
    }
}

struct AddTimerMinuteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add a minute to the timer"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { LiveSessionControl.addTimer?(60) }
        return .result()
    }
}

struct StopTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop the timer"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { LiveSessionControl.stopTimer?() }
        return .result()
    }
}

struct AddLiftRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Add 30 seconds to the rest"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            LiveSessionControl.adjustLiftRest?(30)
            LiveSessionControl.pushLiftBanner?()
        }
        return .result()
    }
}

struct SkipLiftRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End the rest now"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            LiveSessionControl.skipLiftRest?()
            LiveSessionControl.pushLiftBanner?()
        }
        return .result()
    }
}

struct AdvanceLiftIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log the set"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            LiveSessionControl.advanceLift?()
            LiveSessionControl.pushLiftBanner?()
        }
        return .result()
    }
}

struct ToggleLiftPauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or resume the workout"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            LiveSessionControl.toggleLiftPause?()
            LiveSessionControl.pushLiftBanner?()
        }
        return .result()
    }
}

struct OpenLiftSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Finish the workout"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let url = URL(string: "noop://lift-live") {
                NotificationCenter.default.post(name: .noopOpenWidgetLink, object: url)
            }
        }
        return .result()
    }
}

struct OpenLiveSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Open the running session"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: .noopOpenWidgetLink, object: WidgetLink.liveSession.url)
        }
        return .result()
    }
}

struct OpenAddFoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Food"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: .noopOpenWidgetLink, object: WidgetLink.addFood.url)
        }
        return .result()
    }
}

struct ToggleLiveSessionPauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or resume the session"
    static let description = IntentDescription("Pauses the running session, or resumes a paused one.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { LiveSessionControl.togglePause?() }
        return .result()
    }
}
#endif

#if os(iOS)

struct SyncStrapControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Sync Strap"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveSessionControl.syncStrap?()
        return .result()
    }
}

struct LiveHeartRateControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Live Heart Rate"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveSessionControl.toggleLiveHeartRate?()
        return .result()
    }
}
#endif
