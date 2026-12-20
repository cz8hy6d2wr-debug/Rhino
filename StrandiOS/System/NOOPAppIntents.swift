#if os(iOS)
import Foundation
import AppIntents

enum PendingIntents {
    enum Action: String { case markMoment, buzz, askCoach, exportHealth, confirmHealthExport, openLog }

    private static let key = "noop.pendingIntents"

    private static let coachQuestionKey = "noop.pendingCoachQuestion"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: WidgetSnapshot.suiteName) }

    static func append(_ action: Action, at date: Date? = nil) {
        guard let d = defaults else { return }
        var list = d.stringArray(forKey: key) ?? []
        if let date { list.append("\(action.rawValue):\(date.timeIntervalSince1970)") }
        else { list.append(action.rawValue) }
        d.setIfChanged(list, forKey: key)
    }

    static func appendAskCoach(question: String, at date: Date? = nil) {
        guard let d = defaults else { return }
        d.set(question, forKey: coachQuestionKey)
        append(.askCoach, at: date)
    }

    static func consumeCoachQuestion() -> String? {
        guard let d = defaults else { return nil }
        let q = d.string(forKey: coachQuestionKey)
        d.removeIfPresent(forKey: coachQuestionKey)
        return q
    }

    static func drain() -> [(action: Action, date: Date?)] {
        guard let d = defaults else { return [] }
        let raw = d.stringArray(forKey: key) ?? []
        d.removeIfPresent(forKey: key)
        return raw.compactMap { entry in

            let parts = entry.split(separator: ":", maxSplits: 1)
            guard let first = parts.first, let action = Action(rawValue: String(first)) else { return nil }
            let date = parts.count == 2 ? Double(parts[1]).map { Date(timeIntervalSince1970: $0) } : nil
            return (action, date)
        }
    }
}

struct MarkMomentIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark a Moment"
    static var description = IntentDescription("Record a timestamped moment in Noop.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        PendingIntents.append(.markMoment, at: Date())
        return .result(dialog: "Moment marked.")
    }
}

enum StrapBuzzPattern: String, AppEnum {
    case once, twice, three, alarm

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Buzz pattern"
    static var caseDisplayRepresentations: [StrapBuzzPattern: DisplayRepresentation] = [
        .once: "Once",
        .twice: "Twice",
        .three: "Three times",
        .alarm: "Alarm",
    ]

    var pulses: Int {
        switch self {
        case .once, .alarm: return 1
        case .twice: return 2
        case .three: return 3
        }
    }
}

struct BuzzStrapIntent: AppIntent {
    static var title: LocalizedStringResource = "Buzz Strap"
    static var description = IntentDescription("Buzz your WHOOP strap. Use it in an automation to feel a message or email arrive.")
    static var openAppWhenRun = false

    @Parameter(title: "Pattern", default: .once)
    var pattern: StrapBuzzPattern

    static var parameterSummary: some ParameterSummary {
        Summary("Buzz strap \(\.$pattern)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch await AppModel.buzzFromShortcut(pulses: pattern.pulses, alarm: pattern == .alarm) {
        case .buzzed:        return .result(dialog: "Buzzed.")
        case .strapNotReady: return .result(dialog: "Your strap isn't connected to Rhino, so it didn't buzz.")
        }
    }
}

struct SyncStrapIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Sync Strap"
    static var description = IntentDescription("Pull your WHOOP strap's stored history into NOOP now.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch await AppModel.startStrapSyncFromShortcut() {
        case .started:               return .result(dialog: "Syncing your strap.")
        case .alreadyRunning:        return .result(dialog: "Your strap is already syncing.")
        case .willSyncWhenConnected: return .result(dialog: "NOOP is connecting to your strap and will sync as soon as it's ready.")
        case .strapNotReady:         return .result(dialog: "Your strap isn't connected to NOOP yet, so the sync didn't start.")
        case .notStarted:            return .result(dialog: "NOOP couldn't start the sync. Open NOOP to see the strap log.")
        }
    }
}

enum LiveHeartRateAction: String, AppEnum {
    case toggle, on, off

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Live heart rate action"
    static var caseDisplayRepresentations: [LiveHeartRateAction: DisplayRepresentation] = [
        .toggle: "Toggle",
        .on: "Turn on",
        .off: "Turn off",
    ]
}

struct LiveHeartRateIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Live Heart Rate"
    static var description = IntentDescription("Show or hide your live heart rate on the Lock Screen and in the Dynamic Island.")
    static var openAppWhenRun = false

    @Parameter(title: "Action", default: .toggle)
    var action: LiveHeartRateAction

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$action) live heart rate")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {

        for _ in 0..<8 where LiveActivityController.current == nil {
            try? await Task.sleep(for: .seconds(1))
        }
        guard let controller = LiveActivityController.current else {
            return .result(dialog: "Rhino isn't ready yet. Try again in a moment.")
        }
        switch await controller.applyFromShortcut(action) {
        case .on:                 return .result(dialog: "Live heart rate is on.")
        case .off:                return .result(dialog: "Live heart rate is off.")
        case .disabledInSettings: return .result(dialog: "Live Activities are off for Rhino in iPhone Settings.")
        case .liftShowing:        return .result(dialog: "The Lift Log banner is showing, so the heart rate waits until it ends.")
        case .refused:            return .result(dialog: "iOS didn't allow the banner right now. Open Rhino to start it.")
        }
    }
}

struct AskCoachIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask Coach"
    static var description = IntentDescription("Ask Svea a question about your recovery, sleep, or training.")
    static var openAppWhenRun = true

    @Parameter(title: "Question")
    var question: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        PendingIntents.appendAskCoach(question: question, at: Date())
        return .result(dialog: "Opening Coach with your question: \(question)")
    }
}

struct OpenLogIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Something"
    static var description = IntentDescription("Opens Rhino ready to type what you did or had.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        PendingIntents.append(.openLog, at: Date())
        return .result()
    }
}

struct RefreshHealthExportIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Health Export"
    static var description = IntentDescription(
        "Update Noop's Shortcuts export files with any new heart rate, HRV, steps, sleep and workouts.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        PendingIntents.append(.exportHealth)
        return .result()
    }
}

struct ConfirmHealthExportIntent: AppIntent {
    static var title: LocalizedStringResource = "Confirm Health Export"
    static var description = IntentDescription(
        "Tell Noop the exported rows have been logged, so it can move on to newer data.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        PendingIntents.append(.confirmHealthExport)
        return .result()
    }
}

struct RecoveryStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Recovery Status"
    static var description = IntentDescription("Hear today's Charge (recovery) score.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let snap = WidgetSnapshot.load(), let recovery = snap.recovery else {
            return .result(dialog: "No recovery score yet today.")
        }
        return .result(dialog: "Your Charge is \(recovery) percent.")
    }
}

struct NOOPShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SyncStrapIntent(),
                    phrases: [
                        "Sync my \(.applicationName) strap",
                        "Sync \(.applicationName)",
                    ],
                    shortTitle: "Sync Strap",
                    systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: LiveHeartRateIntent(),
                    phrases: [
                        "\(\.$action) live heart rate in \(.applicationName)",
                        "Live heart rate in \(.applicationName)",
                    ],
                    shortTitle: "Live Heart Rate",
                    systemImageName: "heart.fill")
        AppShortcut(intent: SyncStrapAndHealthIntent(),
                    phrases: ["Sync my \(.applicationName) strap and Apple Health"],
                    shortTitle: "Sync and Health",
                    systemImageName: "heart.text.square")
        AppShortcut(intent: LogItemIntent(),
                    phrases: ["Log \(\.$item) in \(.applicationName)", "Log something in \(.applicationName)"],
                    shortTitle: "Log Something",
                    systemImageName: "plus.circle")
        AppShortcut(intent: MarkMomentIntent(),
                    phrases: ["Mark a moment in \(.applicationName)"],
                    shortTitle: "Mark a Moment",
                    systemImageName: "mappin.and.ellipse")
        AppShortcut(intent: BuzzStrapIntent(),
                    phrases: ["Buzz my \(.applicationName) strap"],
                    shortTitle: "Buzz Strap",
                    systemImageName: "waveform.path")

        AppShortcut(intent: AskCoachIntent(),
                    phrases: [
                        "Ask \(.applicationName) about my recovery",
                        "Ask \(.applicationName) how I'm doing",
                        "Ask \(.applicationName) Coach",
                    ],
                    shortTitle: "Ask Coach",
                    systemImageName: "sparkles")
        AppShortcut(intent: RefreshHealthExportIntent(),
                    phrases: ["Refresh my \(.applicationName) health export"],
                    shortTitle: "Refresh Health Export",
                    systemImageName: "square.and.arrow.up.on.square")
        AppShortcut(intent: LogMealIntent(),
                    phrases: ["Log a meal in \(.applicationName)", "Log food in \(.applicationName)",
                              "Add food to \(.applicationName)"],
                    shortTitle: "Log a Meal",
                    systemImageName: "fork.knife")
        AppShortcut(intent: RecoveryStatusIntent(),
                    phrases: ["How's my recovery in \(.applicationName)", "What's my Charge in \(.applicationName)"],
                    shortTitle: "Recovery Status",
                    systemImageName: "bolt.heart.fill")
    }
}
#endif
