import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

struct NoopAct5Screens: View {
    @Bindable var navigation: NoopNavigation

    let you: NoopYouRecord
    var battery: Int? = nil

    let history: NoopHistoryRecord
    @Environment(AppModel.self) var model
    @EnvironmentObject var live: LiveState
    @EnvironmentObject var coach: AICoachEngine
    @Environment(ProfileStore.self) var profile
    @AppStorage(UnitPrefs.systemKey) var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(ClockFormatPreference.defaultsKey) var clockRaw = ClockFormatPreference.system.rawValue
    @AppStorage(DayCycleMode.storageKey) var dayCycleModeRaw = DayCycleMode.sleepOnset.rawValue
    @AppStorage(AppLanguage.storageKey) var appLanguageRaw = AppLanguage.system.rawValue
    @AppStorage(SveaTodayNotes.notifyKey) var sveaMomentNotifications = false
    @AppStorage(CoachGhostLifetime.storageKey) var ghostLifetimeRaw = CoachGhostLifetime.untilClose.rawValue

    @AppStorage("noop.energy.profileConfirmed") var profileConfirmed = false
    @EnvironmentObject var behavior: BehaviorStore

    @AppStorage(UnitPrefs.temperatureKey) var temperatureRaw = ""
    @AppStorage(UnitPrefs.effortScaleKey) var effortScaleRaw = ""
    @AppStorage(QuietMotionPrefs.enabledKey) var quietMotionOn = false
    @AppStorage(UnitPrefs.liveActivityKey) var liveActivityOn = true
    @AppStorage(UnitPrefs.syncLiveActivityKey) var syncActivityOn = true
    @AppStorage(PuffinExperiment.lowRefreshKey) var hourlySyncOn = false
    @AppStorage(PuffinExperiment.powerSavingKey) var powerSavingOn = false
    @AppStorage(PuffinExperiment.powerSavingBatteryPctKey) var powerSavingPct = 20
    @AppStorage(PuffinExperiment.pauseHrvDisabledKey) var pauseHrvDisabled = false
    @AppStorage(Repository.autoLogActivitiesKey) var autoLogOn = true
    @AppStorage(SessionWeather.enabledKey) var weatherOn = false
    @AppStorage(WorkoutAutoPause.runKey) var autoPauseRunOn = false
    @AppStorage(WorkoutAutoPause.rideKey) var autoPauseRideOn = false
    @AppStorage(WorkoutVoiceCues.enabledKey) var voiceCuesOn = false
    @AppStorage(WorkoutVoiceCues.heartRateKey) var voiceCuesHeartRate = true
    @AppStorage(WorkoutVoiceCues.intervalKey) var voiceCuesIntervalRaw = VoiceCues.Interval.km.rawValue
    static let voiceIntervalChoices: [(VoiceCues.Interval, String)] = [(.halfKm, "½ km"), (.km, "1 km"), (.halfMile, "½ mi"), (.mile, "1 mi")]
    @AppStorage(PuffinExperiment.journalReminderKey) var journalReminderOn = true
    @AppStorage(DaySky.enabledKey) var weatherSkyOn = true

    @AppStorage(ActivityNotifier.enabledKey) var activityNoticesOn = true
    @AppStorage("workoutKeepScreenOn") var keepScreenOn = false
    @AppStorage(UnitPrefs.liftLiveActivityKey) var liftActivityOn = true
    @AppStorage("notif.quietHoursEnabled") var quietHoursOn = false
    @AppStorage("inactivity.enabled") var inactivityOn = false
    @AppStorage(PuffinExperiment.keepRealtimeForDataKey) var continuousHrvOn = false
    @AppStorage(PuffinExperiment.continuousHrvOvernightOnlyKey) var hrvOvernightOnly = true
    @AppStorage(PuffinExperiment.spo2CandidateDisplayKey) var spo2EstimateOn = false
    @AppStorage(PuffinExperiment.banisterEffortKey) var exponentialEffortOn = false
    @AppStorage(NoopAgesRecord.bodyShapeKey) var bodyShapeOn = false
    @AppStorage(PuffinExperiment.effortStrengthBonusKey) var strengthEffortOn = false
    @AppStorage(WorkoutFocusSession.enabledKey) var fitnessFocusOn = true
    @AppStorage(NoopTabBarScroll.enabledKey) var tabBarHidesOn = false
    @AppStorage(NoopFourthTab.key) var fourthTabRaw = NoopFourthTab.nutrition.rawValue
    @AppStorage(NoopFood.key) var foodTrackingOn = true
    @AppStorage(NoopEcgResult.timingsKey) var ecgTimingsOn = false
    @AppStorage(NoopScaleSettings.enabledKey) var smartScaleOn = false
    @AppStorage(PuffinFrameRecorder.enabledKey) var frameRecorderOn = false

    @AppStorage(PuffinExperiment.deepDataKey) var deepDataEnabled = false
    @AppStorage(PuffinExperiment.broadcastHrKey) var broadcastHrEnabled = false
    @AppStorage(PuffinExperiment.ecgRawDataKey) var ecgRawDataEnabled = false
    @AppStorage(SleepNeedPrefs.key) var sleepNeedUserMinutes = 0

    enum Sheet: String, Identifiable {
        case deletedSleep, logItem, hevy, strava, intervals, routePrivacy, voicePicker, gymKit
        case releaseNotes, coffee, terms, tips, thanks, aiAgreement, testCentre, sveaTalk, sleepReport, doctorReport
        var id: String { rawValue }
    }
    @State var sheet: Sheet?
    @State var choosingSleepNeed = false

    @State var healthNote: String?

    @State var connectingHealth = false

    @State var healthNoteWarns = false

    @SceneStorage("noop.act5.history-filter") var historyFilter = "All"
    @State var photoItem: PhotosPickerItem?
    @State var confirmingProfile = false
    @State var dailyLogOn = ScheduledDebugExport.isEnabled
    @EnvironmentObject var health: HealthKitBridge
    @State var sex = "Male"
    @State var birthDay = 12
    @State var birthMonth = 1
    @State var birthYear = 1997
    @State var height = 178
    @State var weight = 74.0
    @State var waist = 0
    @State var stepScale = 1.0

    @State var connected = true
    @State var buzz = "Normal"
    @State var enabled: Set<String> = [
        "Apple Health", "Bedtime nudge", "Session offer", "Battery alerts", "Off-wrist reminder", "Sync reminder", "Journal reminder",
        "Day-cycle sky", "Sky behind cards", "Pause the HRV stream when low",
        "Overnight only", "Messages", "Phone calls", "Calendar", "WhatsApp", "Reminders",
        "Only when the phone is locked", "Follow iPhone Focus", "Hold them during quiet hours",
        "Quiet hours", "Live heart rate in the Dynamic Island", "Illness early warning",
        "Buzz if I go over"
    ]
    @State var pinged = false
    @State var pingCount = 0

    @State var wear: WearStreak.Reading?
    @State var healthAccessFixed = false
    @State var ceilingBPM = 162

    @State var renameDraft = ""
    @State var deviceNotice: String?

    @State var preferences: [String: String] = [
        "Units": "Metric", "Temperature": "°C", "Clock": "iPhone", "Strain": "0–100", "Appearance": "Dark",
        "Chart colours": "Titanium", "Sleep chart": "Hypnogram", "Card surface": "Frosted",
        "App icon": "Aura", "Power saving at": "20%"
    ]
    @State var baselinesRestarting = false
    #if DEBUG
    @State var stravaSample: StravaSampleItem?
    struct StravaSampleItem: Identifiable { let row: WorkoutRow; var id: Int { row.startTs } }
    #endif
    @State var settingsGlowID: String?

    @State var settingsEntered = false
    @State var confirmingSettingsReset = false

    @State var settingsResetting = false

    @Namespace var settingsSearchSpace
    @Environment(\.accessibilityReduceMotion) var systemReduceMotion
    @Environment(\.noopSettingsSurface) var settingsSurface

    @State var notificationAuth: UNAuthorizationStatus?
    @State var actionNotice: String?
    @State var labExportBusy = false

    @State var exportRangeFor: String?
    @State var showPhasePicker = false

    @StateObject var updates = UpdateChecker()
    @State var showStats = false
    @ObservedObject var biscuitPokes = NoopBiscuitPokes.shared

    @ObservedObject var stacks = NoopStacksStore.shared
    @AppStorage(NoopAISwitches.companionKey) var companionOn = false
    @AppStorage(NoopAISwitches.biscuitKey) var biscuitOn = false
    @ObservedObject var goalsStore = NoopGoalsStore.shared

    @State var turningOff: GoalsSwitch?
    enum GoalsSwitch { case goals, streaks }
    @State var selectedAppIcon = NoopAppIconChoice.current

    @State var paired = false
    @State var labFlagToClear: String?

    var body: some View {
        Group {
            switch navigation.route {
            case .history: historyScreen
            case .strap: strapScreen
            case .devices: devicesScreen
            case .apple: appleHealthScreen
            case .googleHealth: googleHealthScreen
            case .fitbit: fitbitScreen
            case .sources: sourcesScreen
            case .data, .importHistory, .reading, .imported, .rejected, .backup:
                NoopDataScreen(navigation: navigation)
            case .settings: settingsScreen
            case .settingsBattery: NoopBatteryHeatScreen(navigation: navigation)
            case .settingsLater: NoopRoadmapScreen(navigation: navigation)
            case .settingsUpdates:
                NoopUpdatesSheet(close: { navigation.back(or: .settings) }, back: { navigation.back(or: .settings) })
            case .settingsToday, .settingsSleep, .settingsFitness, .settingsScores, .settingsYou, .settingsStrap,
                 .settingsAlerts, .settingsSvea, .settingsData, .settingsLook, .settingsAbout:
                if let page = NoopSettingsPage(route: navigation.route) { settingsPageScreen(page) }
            case .widgets: widgetsScreen
            case .appIcon: appIconScreen
            case .doubleTap: doubleTapScreen
            case .shortcuts: NoopShortcutsGuide(navigation: navigation)
            case .lab: settingsPageScreen(.lab)
            case .companion: NoopCompanionLab(navigation: navigation)
            case .biscuitStyle: NoopBiscuitStylePage(navigation: navigation)
            case .automations: automationsScreen
            case .pair: NoopLivePairScreen(navigation: navigation)
            case .howItWorks, .limitations, .siri, .shortcutExport, .storage, .digest, .report, .hydration:
                NoopUtilityScreens(navigation: navigation)

            default: settingsScreen
            }
        }
        .sheet(isPresented: $navigation.profileSheetPresented) { profileSheet.noopSheet([.large]) }
        .confirmationDialog("Your sleep need", isPresented: $choosingSleepNeed, titleVisibility: .visible) {
            ForEach(SleepNeedPrefs.choices, id: \.self) { minutes in
                Button(NoopRestRecord.duration(Double(minutes))) { setSleepNeed(minutes) }
            }
            Button("Use the estimate") { setSleepNeed(0) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sleep debt and Rest measure against this.")
        }
        #if DEBUG

        .onAppear { if CommandLine.arguments.contains("--noop-open-deleted-sleep") { sheet = .deletedSleep } }
        #endif
        .sheet(item: $sheet) { sheetContent($0) }
        #if DEBUG

        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--noop-strava") { sheet = .strava }
            if args.contains("--noop-intervals") { sheet = .intervals }
            if args.contains("--noop-route-privacy") { sheet = .routePrivacy }
            if args.contains("--noop-voice-picker") { sheet = .voicePicker }
            if args.contains("--noop-doctor-report") { sheet = .doctorReport }
            if args.contains("--noop-strava-sample"), var row = await StravaSync.shared.storeSample(repo: model.repo) {

                if args.contains("--noop-as-detected"),
                   var json = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(row))) as? [String: Any] {
                    json["source"] = "sample-noop"
                    if let data = try? JSONSerialization.data(withJSONObject: json),
                       let detected = try? JSONDecoder().decode(WorkoutRow.self, from: data) { row = detected }
                }
                stravaSample = StravaSampleItem(row: row)
            }
        }
        .sheet(item: $stravaSample) { NoopActivityConfirmSheet(row: $0.row) }
        #endif
        .alert(turningOff == .goals ? "Turn off Goals?" : "Turn off Streaks?", isPresented: Binding(
            get: { turningOff != nil }, set: { if !$0 { turningOff = nil } }
        )) {
            Button("Turn off", role: .destructive) {
                if turningOff == .goals { goalsStore.setGoals(false) } else { goalsStore.setStreaks(false) }
                turningOff = nil
                goalsChanged()
            }
            Button("Keep", role: .cancel) { turningOff = nil }
        } message: {
            Text(goalsOffWarning.noopLocalized)
        }
        .alert("Your Aura so far", isPresented: $showStats) {
            Button("Nice", role: .cancel) {}
        } message: {
            Text(auraStatsLine.noopLocalized)
        }
        .alert("Clear the stored strap flag?", isPresented: Binding(
            get: { labFlagToClear != nil },
            set: { if !$0 { labFlagToClear = nil } }
        )) {
            Button("Clear on strap", role: .destructive) {
                if let flag = labFlagToClear { clearStoredLabFlag(flag) }
                labFlagToClear = nil
            }
            Button("Leave it stored", role: .cancel) { labFlagToClear = nil }
        } message: {
            Text("Turning the switch off only stops Aura sending it. Clear the value already stored on the strap as well?")
        }

        .modifier(NoopImportAlerts(active: navigation.route == .settingsData))
        .confirmationDialog("How much to export?", isPresented: Binding(get: { exportRangeFor != nil },
                                                                       set: { if !$0 { exportRangeFor = nil } }),
                            titleVisibility: .visible) {
            ForEach(NoopDataExports.ranges, id: \.self) { range in
                Button(range.noopLocalized) {
                    if let title = exportRangeFor { runRawExport(title, range: range) }
                    exportRangeFor = nil
                }
            }
            Button("Cancel", role: .cancel) { exportRangeFor = nil }
        } message: { Text("Last night is usually enough, and the smallest to send.") }
        .confirmationDialog("Mark an experiment phase", isPresented: $showPhasePicker, titleVisibility: .visible) {
            ForEach(PuffinOpticalExperimentPhase.allCases, id: \.self) { phase in
                Button(phase.displayName) {
                    actionNotice = model.ble.markWhoop5OpticalPhase(phase)
                        ? String(localized: "\(phase.displayName.noopLocalized) marked in the local capture file.")
                        : String(localized: "Nothing was marked: turn on Record protocol frames first, so there is a capture file to mark.")
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Aura", isPresented: Binding(
            get: { actionNotice != nil },
            set: { if !$0 { actionNotice = nil } }
        )) {
            Button("Done") { actionNotice = nil }
        } message: {
            Text(actionNotice ?? "")
        }
    }
}
