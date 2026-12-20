import Foundation
import SwiftUI
import WhoopStore

struct NoopInstrumentOverviewWindow: Equatable {
    let start: Date
    let end: Date
    let metricKey: String
    let weeklySummary: String?
    let deviceId: String
}

enum NoopAct: Int, CaseIterable {
    case night = 1
    case day
    case effort
    case picture
    case plumbing
    case ages
    case svea
    case goals
    case instrument
    case lift
    case fitness

    case nutrition
}

enum NoopTab: String, CaseIterable, Identifiable {
    case today = "Today"
    case trends = "Trends"
    case fitness = "Fitness"

    case nutrition = "Nutrition"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .trends: "chart.bar.xaxis"
        case .fitness: "figure.run"
        case .nutrition: NoopFourthTab.current.symbol
        }
    }

    var root: NoopRoute {
        switch self {
        case .today: .today
        case .trends: .trends
        case .fitness: .fitness
        case .nutrition: NoopFourthTab.current.route
        }
    }

    var title: String { self == .nutrition ? NoopFourthTab.current.title : rawValue }
}

enum NoopFood {
    static let key = "noop.foodTracking"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

enum NoopFourthTab: String, CaseIterable {
    case nutrition, water, sleep

    static let key = "noop.fourthTab"
    static var current: NoopFourthTab { resolved(UserDefaults.standard.string(forKey: key) ?? "") }

    static func resolved(_ raw: String, foodOn: Bool = NoopFood.on) -> NoopFourthTab {
        let picked = NoopFourthTab(rawValue: raw) ?? .nutrition
        return picked == .nutrition && !foodOn ? .water : picked
    }

    static func choices(foodOn: Bool) -> [NoopFourthTab] { foodOn ? allCases : allCases.filter { $0 != .nutrition } }

    var route: NoopRoute {
        switch self {
        case .nutrition: .nutrition
        case .water: .hydration
        case .sleep: .rest
        }
    }

    var title: String {
        switch self {
        case .nutrition: "Nutrition"
        case .water: "Water"
        case .sleep: "Sleep"
        }
    }

    var symbol: String {
        switch self {
        case .nutrition: "fork.knife"
        case .water: "drop"
        case .sleep: "moon"
        }
    }
}

enum NoopMotion {

    static let enter = Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.3)

    static let grow = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.5)
    static let shrink = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.42)

    static let enterShort = Animation.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.2)

    static let coverIn = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.34)
    static let coverOut = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.3)

    static let swap = Animation.easeInOut(duration: 0.22)
    static let arrive = Animation.easeInOut(duration: 0.2)

    static let settle = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.26)

    static let overshoot = Animation.timingCurve(0.34, 1.25, 0.64, 1, duration: 0.24)

    static let finger = Animation.spring(duration: 0.28, bounce: 0.14)

    static let dock = Animation.spring(response: 0.5, dampingFraction: 0.7)

    static let quick = Animation.easeOut(duration: 0.18)

    static let fade = Animation.easeOut(duration: 0.2)

    static let toggle = Animation.easeInOut(duration: 0.18)

    static let reveal = Animation.smooth(duration: 0.3)

    static let drift = Animation.smooth(duration: 0.6)
    static let driftLong = Animation.smooth(duration: 0.7)
    static let driftLonger = Animation.smooth(duration: 0.8)
    static let fadeSlow = Animation.easeOut(duration: 0.6)
    static let fadeOut = Animation.easeOut(duration: 0.3)
    static let fadeShort = Animation.easeOut(duration: 0.15)
    static let fadeMid = Animation.easeOut(duration: 0.25)

    static let glide = Animation.spring(response: 0.5, dampingFraction: 0.85)

    static let pop = Animation.spring(response: 0.32, dampingFraction: 0.82)

    static let float = Animation.spring(response: 0.9, dampingFraction: 0.85)

    static let snap = Animation.spring(response: 0.3, dampingFraction: 0.8)
    static let snappyShort = Animation.snappy(duration: 0.22)

    @inline(__always)
    static func gated(_ animation: Animation, reduced: Bool) -> Animation? {
        reduced ? nil : animation
    }

    enum Arrival {
        case pushed

        case popped
        case arrived
        case coverIn
        case coverOut
    }
}

enum NoopRoute: String, CaseIterable, Identifiable {

    case rest, tonight, alarm

    case today, inbox, journal, energy, vitals, stress, heart, recovery, strain, nutrition
    case breathe, bcatalog, bplayer, bsweep, bfound

    case session, pick, ready, live, intervals

    case trends, rhythm

    case you, zones, history, strap, devices, apple, data, settings, widgets, appIcon, doubleTap, shortcuts, lab, automations, pair
    case googleHealth = "google-health"

    case fitbit
    case sources
    case importHistory = "import", reading, imported, rejected, backup

    case howItWorks = "how-noop-works", limitations = "strap-limitations", siri = "siri-shortcuts"
    case shortcutExport = "shortcut-export", storage, digest = "weekly-digest", report = "trends-report"
    case hydration

    case companion
    case biscuitStyle = "biscuit-style"

    case settingsToday = "settings-today", settingsSleep = "settings-sleep", settingsFitness = "settings-fitness"
    case settingsScores = "settings-scores", settingsYou = "settings-you", settingsStrap = "settings-strap"
    case settingsAlerts = "settings-notifications", settingsSvea = "settings-svea", settingsData = "settings-data"
    case settingsLook = "settings-look", settingsLater = "settings-later", settingsAbout = "settings-about"
    case settingsBattery = "settings-battery", settingsUpdates = "settings-updates"

    case ages, driver, method, health

    case coach, setup, consent, memory

    case labs, picker, review

    case instrumentIndex = "index", instrumentMetric = "metric", instrumentCompare = "compare", instrumentEffects = "effects"
    case instrumentRaw = "instrument-raw", instrumentCapture = "instrument-capture"

    case liftLive = "lift-live", liftLibrary = "lift-library"
    case liftDetail = "lift-detail", liftEdit = "lift-edit", liftImport = "lift-import"
    case liftReview = "lift-review", liftMuscles = "lift-muscles"

    case fitness
    case fitnessDetail = "fitness-detail", fitnessMuscles = "fitness-muscles", fitnessEdit = "fitness-edit"
    case fitnessRoutine = "fitness-routine", fitnessCalendar = "fitness-calendar"
    case fitnessRoutineEdit = "fitness-routine-edit"
    case fitnessBody = "fitness-body", fitnessReport = "fitness-report", fitnessProgram = "fitness-program"
    case fitnessHeatmap = "fitness-heatmap"
    case fitnessGoals = "fitness-goals"

    var id: String { rawValue }

    var act: NoopAct {
        switch self {
        case .rest, .tonight, .alarm: .night
        case .nutrition: .nutrition
        case .today, .inbox, .journal, .energy, .vitals, .stress, .heart, .recovery, .strain,
             .breathe, .bcatalog, .bplayer, .bsweep, .bfound: .day
        case .session, .pick, .ready, .live, .intervals: .effort
        case .trends, .rhythm: .picture
        case .you, .zones, .history, .strap, .devices, .apple, .googleHealth, .fitbit, .sources, .data, .settings,
             .widgets, .appIcon, .doubleTap, .shortcuts, .lab, .automations, .pair, .importHistory, .reading,
             .imported, .rejected, .backup,
             .howItWorks, .limitations, .siri, .shortcutExport, .storage, .digest, .report, .hydration, .companion, .biscuitStyle,
             .settingsToday, .settingsSleep, .settingsFitness, .settingsScores, .settingsYou, .settingsStrap, .settingsAlerts, .settingsSvea, .settingsData, .settingsLook, .settingsLater, .settingsAbout, .settingsBattery, .settingsUpdates: .plumbing
        case .ages, .driver, .method, .health: .ages
        case .coach, .setup, .consent, .memory: .svea
        case .labs, .picker, .review: .goals
        case .instrumentIndex, .instrumentMetric, .instrumentCompare, .instrumentEffects,
             .instrumentRaw, .instrumentCapture: .instrument
        case .liftLive, .liftLibrary, .liftDetail, .liftEdit, .liftImport,
             .liftReview, .liftMuscles: .lift
        case .fitness, .fitnessDetail, .fitnessMuscles, .fitnessEdit, .fitnessRoutine, .fitnessCalendar,
             .fitnessRoutineEdit, .fitnessBody, .fitnessReport, .fitnessProgram, .fitnessHeatmap, .fitnessGoals: .fitness
        }
    }

    var tab: NoopTab {

        switch self {
        case .nutrition, .you, .history: return NoopFourthTab.current == .nutrition ? .nutrition : .today
        case .hydration: return NoopFourthTab.current == .water ? .nutrition : .today
        case .rest: return NoopFourthTab.current == .sleep ? .nutrition : .today
        default: break
        }
        return switch self {

        case .rest, .tonight, .alarm,
             .today, .inbox, .journal, .energy, .vitals, .stress, .heart, .recovery, .strain,
             .breathe, .bcatalog, .bplayer, .bsweep, .bfound,
             .coach, .setup, .consent, .memory,

             .zones, .strap, .devices, .apple, .googleHealth, .fitbit, .sources, .data, .settings,
             .widgets, .appIcon, .doubleTap, .shortcuts, .lab, .automations, .pair, .importHistory, .reading,
             .imported, .rejected, .backup,
             .howItWorks, .limitations, .siri, .shortcutExport, .storage, .digest, .report, .hydration, .companion, .biscuitStyle,
             .settingsToday, .settingsSleep, .settingsFitness, .settingsScores, .settingsYou, .settingsStrap, .settingsAlerts, .settingsSvea, .settingsData, .settingsLook, .settingsLater, .settingsAbout, .settingsBattery, .settingsUpdates:
            .today
        case .trends, .rhythm,
             .ages, .driver, .method, .health,
             .instrumentIndex, .instrumentMetric, .instrumentCompare, .instrumentEffects,
             .instrumentRaw, .instrumentCapture,
             .labs, .picker, .review:
            .trends
        case .you, .nutrition, .history:
            .nutrition

        case .session, .pick, .ready, .live, .intervals,
             .liftLive, .liftLibrary, .liftDetail, .liftEdit, .liftImport,
             .liftReview, .liftMuscles, .fitness, .fitnessDetail, .fitnessMuscles, .fitnessEdit,
             .fitnessRoutine, .fitnessCalendar, .fitnessRoutineEdit, .fitnessBody, .fitnessReport, .fitnessProgram,
             .fitnessHeatmap, .fitnessGoals:
            .fitness
        }
    }

    var hidesTabBar: Bool { hidesBottomBar || self == .coach }

    var hidesBottomBar: Bool {
        switch self {
        case .ready, .live, .intervals, .pair, .bplayer, .bsweep,
             .liftLive, .liftEdit, .liftImport, .liftReview, .fitnessRoutineEdit, .fitnessCalendar: true
        default: false
        }
    }
}

enum NoopWorkout: String, CaseIterable, Identifiable, Codable {
    case steadyRide = "Steady ride"
    case intervals = "Intervals"
    case longWalk = "Long walk"
    case strength = "Strength"
    case easySwim = "Easy swim"

    var id: String { rawValue }

    var minutes: Int {
        switch self {
        case .steadyRide: 42
        case .intervals: 34
        case .longWalk: 55
        case .strength: 38
        case .easySwim: 30
        }
    }

    var zone: String {
        switch self {
        case .steadyRide: "Zone 2 · 112–128"
        case .intervals: "6 × 2 min · Zone 4"
        case .longWalk: "Easy · below 112"
        case .strength: "Controlled sets"
        case .easySwim: "Zone 2 · 108–124"
        }
    }

    var symbol: String {
        switch self {
        case .steadyRide: "bicycle"
        case .intervals: "timer"
        case .longWalk: "figure.walk"
        case .strength: "dumbbell"
        case .easySwim: "figure.pool.swim"
        }
    }
}

struct NoopFinishedSessionRecord: Codable, Equatable {
    let day: String
    let workout: NoopWorkout
    let endedAt: Date
    let durationSeconds: Int
    let distanceKilometres: Double?
    let chargeCost: Int?
    let sleepNeedMinutes: Int?

    var liftSessionID: String? = nil
    var liftTitle: String? = nil

    var minutes: Int {
        max(0, Int((Double(durationSeconds) / 60).rounded()))
    }
}

enum NoopDataState: String {
    case idle, reading, written, rejected
}

enum NoopOverlay: Identifiable, Equatable {
    case addRecord
    case deepInsightsConfirmation
    case destructiveConfirmation(String)
    case importCatalog
    case instrumentSignalPickerA
    case instrumentSignalPickerB

    var id: String {
        switch self {
        case .importCatalog: "import-catalog"
        case .addRecord: "add-record"
        case .deepInsightsConfirmation: "deep-insights"
        case .destructiveConfirmation(let value): "destructive-\(value)"
        case .instrumentSignalPickerA: "instrument-signal-a"
        case .instrumentSignalPickerB: "instrument-signal-b"
        }
    }
}

@MainActor
@Observable
final class NoopNavigation {
    private static let finishedSessionKey = "noop.html.finished-session"

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private let defaults: UserDefaults
    @ObservationIgnored private var pendingSheetTransition: UUID?

    @ObservationIgnored private var sveaReturn: [NoopRoute] = [.today]

    private(set) var path: [NoopRoute] = [.today] {
        didSet {
            forgetScroll(from: oldValue)
            if (oldValue.last ?? .today).act != .svea, route.act == .svea { sveaReturn = oldValue }
            if !path.contains(where: { $0.act == .instrument }) { instrumentOverviewWindow = nil }

            if !path.contains(.recovery) && !path.contains(.strain) { scoreDayOffset = 0 }
        }
    }
    @ObservationIgnored private(set) var scrollMemory = NoopScrollMemory()

    var scrollKey: String { "\(path.count)-\(route.rawValue)" }

    private func forgetScroll(from old: [NoopRoute]) {
        let goingBack = path.count < old.count && Array(old.prefix(path.count)) == path
        let keep = goingBack ? path.count : path.count - 1
        scrollMemory.offsets = scrollMemory.offsets.filter { entry in
            (Int(entry.key.split(separator: "-").first ?? "") ?? 0) <= keep
        }
    }

    var fitnessSheet: NoopRoute?

    var sleepSheet: NoopRoute?
    var addSheetPresented = false

    var opensFoodSheet = false

    @ObservationIgnored var logTextPreview: String?

    var heartSheetPresented = false

    var labPickerPresented = false

    var zonesSheetPresented = false

    var energySheetPresented = false

    var overviewPresented = false

    var stressSheetPresented = false

    var profileSheetPresented = false

    static let openRouteNotification = Notification.Name("noop.navigation.openRoute")

    var settingsQuery = ""

    var settingsFocus: String?
    var settingsFocusGlowed = false

    var metricSheet: NoopMetricSheetRequest?

    var scoreDayOffset = 0

    var todayDayOffset = 0

    @ObservationIgnored private var dayResetObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var backgroundedAt: Date?
    private static let dayResetAway: TimeInterval = 15 * 60
    static let fitnessSheetRoutes: Set<NoopRoute> = [.fitnessDetail, .fitnessMuscles]

    static let sleepSheetRoutes: Set<NoopRoute> = [.rhythm, .alarm, .tonight]

    struct StackedSheet: Identifiable, Equatable {
        let id = UUID()
        let route: NoopRoute
        let parentLevel: Int
    }

    var stackedSheets: [StackedSheet] = []

    @ObservationIgnored private var openSheetLevels: [Int] = []
    static let stackableRoutes: Set<NoopRoute> = sleepSheetRoutes.union([.heart, .energy, .stress, .zones])

    func sheetOpened(level: Int) { openSheetLevels.append(level) }

    func sheetClosed(level: Int) {
        if let i = openSheetLevels.firstIndex(of: level) { openSheetLevels.remove(at: i) }
        if openSheetLevels.isEmpty, !stackedSheets.isEmpty { stackedSheets = [] }
    }

    func closeStackedSheet(_ id: UUID) {
        guard let i = stackedSheets.firstIndex(where: { $0.id == id }) else { return }
        stackedSheets.removeSubrange(i...)
    }

    private func presentSleepSheet(_ route: NoopRoute) {
        pendingSheetTransition = nil
        overlay = nil
        sleepSheet = route == .tonight ? .alarm : route
    }

    var overlay: NoopOverlay?

    var sveaChatsOpen = false

    var sveaSheetOpen = false
    var selectedWorkout: NoopWorkout = .steadyRide
    var workoutChosenByUser = false

    var arrival: NoopMotion.Arrival = .arrived

    @ObservationIgnored var pushOriginFrame: CGRect?

    @ObservationIgnored private(set) var pushOrigin: CGRect?

    @ObservationIgnored private(set) var origins: [NoopRoute: CGRect] = [:]

    private(set) var closingToOrigin = false

    var sessionStartedAt: Date?
    var sessionPaused = false
    var sessionPausedElapsed = 0
    private(set) var finishedSession: NoopFinishedSessionRecord?

    var openSessionStart: Int?

    func openSession(startTs: Int) { openSessionStart = startTs }

    var cardioFinish: WorkoutRow?

    @ObservationIgnored var justFinishedLiftID: String?

    var dataState: NoopDataState = .idle

    var sessionRunning: Bool { sessionStartedAt != nil }

    func beginSession(at date: Date) {

        noopWithAnimation(NoopMotion.settle) {
            sessionStartedAt = date
            sessionPausedElapsed = 0
            sessionPaused = false
            finishedSession = nil
            defaults.removeObject(forKey: Self.finishedSessionKey)
        }
    }

    func sessionElapsed(at date: Date) -> Int {
        guard let started = sessionStartedAt else { return 0 }
        return sessionPaused ? sessionPausedElapsed : max(0, Int(date.timeIntervalSince(started)))
    }

    private var sessionDisplayOffset: Int {
        return 0
    }

    func sessionElapsedDisplay(at date: Date) -> Int {
        sessionElapsed(at: date) + sessionDisplayOffset
    }

    func toggleSessionPause(at date: Date) {
        guard let started = sessionStartedAt else { return }

        noopWithAnimation(NoopMotion.swap) {
            if sessionPaused {
                sessionStartedAt = date.addingTimeInterval(TimeInterval(-sessionPausedElapsed))
                sessionPaused = false
            } else {
                sessionPausedElapsed = max(0, Int(date.timeIntervalSince(started)))
                sessionPaused = true
            }
        }
    }

    func endRecordedSession(workout: NoopWorkout?, row: WorkoutRow?, at endedAt: Date = Date()) {
        if let workout, let row {
            let record = NoopFinishedSessionRecord(
                day: Self.dayFormatter.string(from: endedAt), workout: workout, endedAt: endedAt,
                durationSeconds: max(0, Int((row.durationS ?? Double(row.endTs - row.startTs)).rounded())),
                distanceKilometres: row.distanceM.map { $0 / 1000 },
                chargeCost: nil, sleepNeedMinutes: nil
            )
            finishedSession = record
            if let data = try? JSONEncoder().encode(record) {
                defaults.set(data, forKey: Self.finishedSessionKey)
            }
        } else {
            finishedSession = nil
            defaults.removeObject(forKey: Self.finishedSessionKey)
        }

        sessionStartedAt = nil
        sessionPaused = false
        sessionPausedElapsed = 0
        reset(to: .fitness)
        cardioFinish = row
    }

    func recordFinishedLift(sessionID: String, title: String?, durationSeconds: Int, at endedAt: Date = Date()) {
        var record = NoopFinishedSessionRecord(
            day: Self.dayFormatter.string(from: endedAt), workout: .strength, endedAt: endedAt,
            durationSeconds: max(0, durationSeconds), distanceKilometres: nil,
            chargeCost: nil, sleepNeedMinutes: nil)
        record.liftSessionID = sessionID
        record.liftTitle = title
        finishedSession = record
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: Self.finishedSessionKey)
        }
    }

    var liveRoute: NoopRoute { selectedWorkout.act3.isIntervals ? .intervals : .live }
    var selectedRestDay = 0

    var inboxDecisionValues: [String: String] = [:]
    var inboxRestored = false

    var journalRevision = 0

    var journalCompleted = 0

    var journalAnsweredToday = 0

    @ObservationIgnored var journalDay: String?

    @ObservationIgnored var journalOpensOnAnswers = false

    @ObservationIgnored var bodyOpensMeasuring = false

    var logRevision = 0

    var workoutRevision = 0
    var askFocusRequest = 0
    var instrumentOverviewWindow: NoopInstrumentOverviewWindow?
    var instrumentRawSessionID: String?
    var instrumentCompareAKey = "hrv"
    var instrumentCompareBKey = "reg"
    var instrumentCompareShift = 0
    private(set) var labPhotoRequestID = 0

    var selectedLiftSessionID: String?

    var fitnessMetric: NoopFitnessMetric = .cardioLoad
    var fitnessRoutineID: String?

    var fitnessExercise: String?

    var fitnessReportStart: Date?

    @ObservationIgnored var fitnessCalendarDay: Date?

    @ObservationIgnored var fitnessReportWeek = false

    var liftDetailStartTs: Int?
    var liftDetailReturnRoute: NoopRoute = .today

    init(defaults: UserDefaults = .standard, resetsDay: Bool = true) {
        self.defaults = defaults

        let today = Self.dayFormatter.string(from: Date())

        if defaults.object(forKey: "noop.html.day-log") != nil { defaults.removeObject(forKey: "noop.html.day-log") }

        if let data = defaults.data(forKey: Self.finishedSessionKey),
           let stored = try? JSONDecoder().decode(NoopFinishedSessionRecord.self, from: data),
           stored.day == today {
            finishedSession = stored
        } else {
            finishedSession = nil
            if defaults.object(forKey: Self.finishedSessionKey) != nil { defaults.removeObject(forKey: Self.finishedSessionKey) }
        }

        #if DEBUG
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--noop-route"),
           arguments.indices.contains(flag + 1),
           let requestedRoute = NoopRoute(rawValue: arguments[flag + 1]) {
            if requestedRoute == .heart { heartSheetPresented = true }
            else if requestedRoute == .energy { energySheetPresented = true }
            else if requestedRoute == .inbox { overviewPresented = true }
            else if requestedRoute == .stress { stressSheetPresented = true }
            else if requestedRoute == .zones { path = [.settingsFitness]; zonesSheetPresented = true }
            else { path = [requestedRoute] }
        }

        if let i = arguments.firstIndex(of: "--noop-log-text"), arguments.indices.contains(i + 1) {
            addSheetPresented = true
            logTextPreview = arguments[i + 1]
        }
        if arguments.contains("--noop-food-sheet") {
            addSheetPresented = true
            opensFoodSheet = true
        }

        if let flag = arguments.firstIndex(of: "--noop-journal-day"), arguments.indices.contains(flag + 1) {
            journalDay = arguments[flag + 1]
        }
        if let flag = arguments.firstIndex(of: "--noop-metric"), arguments.indices.contains(flag + 1) {
            let id = arguments[flag + 1]
            metricSheet = NoopMetricSheetRequest(metricID: id,
                                                 group: id.contains(":") ? "marker"
                                                     : NoopMetric.sleep.contains { $0.id == id } && id != "resp" ? "sleep" : "vitals")
        }
        if let flag = arguments.firstIndex(of: "--noop-workout"),
           arguments.indices.contains(flag + 1) {
            workoutChosenByUser = true
            switch arguments[flag + 1] {
            case "intervals": selectedWorkout = .intervals
            case "walk": selectedWorkout = .longWalk
            case "strength": selectedWorkout = .strength
            case "swim": selectedWorkout = .easySwim
            default: selectedWorkout = .steadyRide
            }
        }
        if let flag = arguments.firstIndex(of: "--noop-fitness-metric"), arguments.indices.contains(flag + 1) {
            let all: [NoopFitnessMetric] = [.cardioLoad, .muscularLoad, .activeTime, .activeEnergy, .vo2,
                                            .recovery, .focus, .zones, .sets, .volume]
            if let m = all.first(where: { "\($0)" == arguments[flag + 1] }) { fitnessMetric = m }
        }
        if let flag = arguments.firstIndex(of: "--noop-data"),
           arguments.indices.contains(flag + 1),
           let requested = NoopDataState(rawValue: arguments[flag + 1]) {
            dataState = requested
        }

        #endif

        guard resetsDay else { return }
        let center = NotificationCenter.default
        dayResetObservers = [
            center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resetDayOffsets() }
            },
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.backgroundedAt = Date() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let left = self.backgroundedAt else { return }
                    self.backgroundedAt = nil
                    if !Calendar.current.isDateInToday(left) || Date().timeIntervalSince(left) > Self.dayResetAway {
                        self.resetDayOffsets()
                    }
                }
            },
        ]
    }

    private func resetDayOffsets() {
        if todayDayOffset != 0 { todayDayOffset = 0 }
        if scoreDayOffset != 0 { scoreDayOffset = 0 }
    }

    var route: NoopRoute { path.last ?? .today }

    var selectedTab: NoopTab {
        switch route {
        case .digest, .report, .rhythm: path.first?.tab ?? route.tab
        case .labs, .picker, .review, .instrumentIndex, .instrumentMetric, .instrumentCompare, .instrumentEffects:
            path.first?.tab ?? route.tab
        default:

            if NoopTab.allCases.contains(where: { $0.root == route }) { route.tab }
            else { path.first?.tab ?? route.tab }
        }
    }

    var canGoBack: Bool { path.count > 1 }

    var isTabRoot: Bool { path.count == 1 && NoopTab.allCases.contains { $0.root == route } }

    var hasSwipeBack: Bool {
        if overlay != nil { return true }
        switch route {
        case .you, .reading, .imported, .rejected, .liftLive:
            return false
        case .rest, .today, .session, .trends, .ages, .coach, .fitness, .nutrition:
            return canGoBack
        default:

            return !isTabRoot
        }
    }

    static func retired(_ route: NoopRoute) -> Bool {
        [.session, .pick, .ready, .liftLibrary, .instrumentIndex, .instrumentMetric].contains(route)
    }

    static func landing(_ route: NoopRoute) -> NoopRoute {
        if route == .you { return .nutrition }
        if route == .instrumentIndex || route == .instrumentMetric { return .trends }
        return retired(route) ? .fitness : route
    }

    func reset(to route: NoopRoute) {

        let origin = pushOriginFrame
        pushOriginFrame = nil
        let route = Self.landing(route)
        if route == .heart { reset(to: .today); heartSheetPresented = true; return }
        if route == .picker { reset(to: .labs); labPickerPresented = true; return }
        if route == .energy { reset(to: .today); energySheetPresented = true; return }
        if route == .inbox { reset(to: .today); overviewPresented = true; return }
        if route == .stress { reset(to: .today); stressSheetPresented = true; return }
        if route == .zones { reset(to: .settingsFitness); zonesSheetPresented = true; return }
        if Self.sleepSheetRoutes.contains(route) { reset(to: route == .rhythm ? .trends : .rest); presentSleepSheet(route); return }
        fitnessSheet = nil
        sleepSheet = nil
        stackedSheets = []
        pendingSheetTransition = nil
        overlay = nil
        overviewPresented = false
        arrival = .arrived
        pushOrigin = nil
        origins[route] = nil
        if let origin, !origin.isEmpty {
            arrival = .pushed
            pushOrigin = origin
            origins[route] = origin
        }
        noopWithAnimation(pushOrigin == nil ? NoopMotion.arrive : NoopMotion.grow) {
            path = [route]
        }
    }

    func dismissSheetThenPush(_ route: NoopRoute) {
        dismissSheet(then: route, pushed: true)
    }

    private func dismissSheet(then route: NoopRoute, pushed: Bool) {
        let transition = UUID()
        pendingSheetTransition = transition
        noopWithAnimation(NoopMotion.coverOut) { overlay = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { [weak self] in
            guard let self, self.pendingSheetTransition == transition else { return }
            self.pendingSheetTransition = nil

            if route == .picker { self.enterLabPicker() }
            else if pushed { self.push(route) }
            else { self.reset(to: route) }
        }
    }

    func closeSvea() {
        pendingSheetTransition = nil
        overlay = nil
        arrival = .arrived
        noopWithAnimation(NoopMotion.arrive) { path = sveaReturn }
    }

    func select(tab: NoopTab) {
        NoopPerf.event("tab.select")
        if tab == .today { todayDayOffset = 0 }
        reset(to: tab.root)
    }

    func standIn() -> NoopNavigation {
        let copy = NoopNavigation(defaults: defaults, resetsDay: false)
        copy.scrollMemory = scrollMemory
        copy.sveaReturn = sveaReturn
        copy.path = path
        copy.fitnessSheet = fitnessSheet
        copy.scoreDayOffset = scoreDayOffset
        copy.todayDayOffset = todayDayOffset
        copy.selectedRestDay = selectedRestDay

        copy.journalAnsweredToday = journalAnsweredToday
        return copy
    }

    func standIn(path: [NoopRoute]) -> NoopNavigation {
        let copy = standIn()
        copy.path = path
        return copy
    }

    func followStack(_ new: [NoopRoute]) {
        guard new != path, !new.isEmpty else { return }
        var new = new
        if new.count < path.count, Array(path.prefix(new.count)) == new {
            arrival = .popped
            for gone in path.dropFirst(new.count) { origins[gone] = nil }

            if let last = new.last, Self.fitnessSheetRoutes.contains(last), new.count > 1 {
                fitnessSheet = last
                new.removeLast()
            }
        }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { path = new }
    }

    func push(_ route: NoopRoute) {
        let origin = pushOriginFrame
        pushOriginFrame = nil
        pushOrigin = nil
        if Self.retired(route) || route == .you { reset(to: Self.landing(route)); return }
        if let top = openSheetLevels.max(), Self.stackableRoutes.contains(route) {
            stackedSheets.append(StackedSheet(route: route == .tonight ? .alarm : route, parentLevel: top))
            return
        }
        pendingSheetTransition = nil
        overlay = nil
        if Self.fitnessSheetRoutes.contains(route) { fitnessSheet = route; return }
        if route == .heart { heartSheetPresented = true; return }
        if route == .picker { labPickerPresented = true; return }
        if route == .energy { energySheetPresented = true; return }
        if route == .inbox {
            if self.route == .today { noopWithAnimation(NoopMotion.grow) { overviewPresented = true } } else { reset(to: .inbox) }
            return
        }
        if route == .stress { stressSheetPresented = true; return }
        if route == .zones { zonesSheetPresented = true; return }
        if Self.sleepSheetRoutes.contains(route) { presentSleepSheet(route); return }
        guard self.route != route else { return }
        overviewPresented = false
        let fitnessReturn = fitnessSheet
        fitnessSheet = nil
        sleepSheet = nil
        stackedSheets = []
        arrival = .pushed
        if let origin, !origin.isEmpty { pushOrigin = origin }
        origins[route] = pushOrigin
        noopWithAnimation(pushOrigin == nil ? NoopMotion.enter : NoopMotion.grow) {

            path += (fitnessReturn.map { [$0] } ?? []) + [route]
        }
    }

    func enter(_ route: NoopRoute, from parent: NoopRoute) {
        if route == .heart || route == .energy || route == .stress || route == .zones || Self.sleepSheetRoutes.contains(route) { push(route); return }
        fitnessSheet = nil
        sleepSheet = nil
        stackedSheets = []
        pendingSheetTransition = nil
        overlay = nil
        guard self.route != route else { return }
        arrival = .pushed
        origins[route] = nil

        noopWithAnimation(NoopMotion.enter) {
            if path.isEmpty { path = [parent, route] } else { path.append(route) }
        }
    }

    func land(on route: NoopRoute, over parent: NoopRoute) {
        fitnessSheet = nil
        sleepSheet = nil
        stackedSheets = []
        pendingSheetTransition = nil
        overlay = nil
        arrival = .pushed
        origins[route] = nil
        noopWithAnimation(NoopMotion.enter) { path = [parent, route] }
    }

    func replace(with route: NoopRoute) {
        if Self.retired(route) { reset(to: Self.landing(route)); return }
        fitnessSheet = nil
        sleepSheet = nil
        stackedSheets = []
        pendingSheetTransition = nil
        overlay = nil
        arrival = .pushed
        origins[route] = nil
        noopWithAnimation(NoopMotion.enter) {
            if path.isEmpty { path = [route] } else { path[path.count - 1] = route }
        }
    }

    @ObservationIgnored var animatedBack: ((_ pop: @escaping () -> Void) -> Bool)?

    func back() {
        if !stackedSheets.isEmpty { stackedSheets.removeLast(); return }
        if fitnessSheet != nil { fitnessSheet = nil; return }
        if sleepSheet != nil { sleepSheet = nil; return }
        pendingSheetTransition = nil
        if overlay != nil {
            noopWithAnimation(.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.32)) { overlay = nil }
            return
        }
        guard path.count > 1, !closingToOrigin else { return }

        if origins[route] != nil, !popsQuietly, !UIAccessibility.isReduceMotionEnabled {
            closingToOrigin = true
            DispatchQueue.main.async { [weak self] in self?.pop() }
            return
        }
        if let animatedBack, animatedBack({ [weak self] in self?.pop() }) { return }
        pop()
    }

    @ObservationIgnored var popsQuietly = false

    private func pop() {
        guard path.count > 1 else { closingToOrigin = false; return }
        arrival = .popped
        origins[route] = nil
        let shrinking = closingToOrigin
        closingToOrigin = false
        noopWithAnimation(popsQuietly ? nil : shrinking ? NoopMotion.shrink : .timingCurve(0.22, 0.61, 0.36, 1, duration: 0.3)) {
            var returning = Array(path.dropLast())
            if let last = returning.last, Self.fitnessSheetRoutes.contains(last), returning.count > 1 {
                fitnessSheet = last
                returning.removeLast()
            }
            path = returning
        }
    }

    func unwind(to route: NoopRoute) {
        fitnessSheet = nil
        sleepSheet = nil
        stackedSheets = []
        pendingSheetTransition = nil
        overlay = nil
        guard let index = path.lastIndex(of: route) else { replace(with: route); return }
        guard index < path.count - 1 else { return }
        arrival = .popped
        noopWithAnimation(.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.3)) {
            path.removeSubrange((index + 1)..<path.count)
        }
    }

    func back(or fallback: NoopRoute) {
        if canGoBack || overlay != nil { back() }
        else { reset(to: fallback) }
    }

    func show(_ overlay: NoopOverlay) {
        pendingSheetTransition = nil
        noopWithAnimation(.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.3)) { self.overlay = overlay }
    }

    func dismissOverlay() {
        pendingSheetTransition = nil
        noopWithAnimation(.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.3)) { overlay = nil }
    }

    func enterLabPicker() {
        pendingSheetTransition = nil
        overlay = nil
        labPickerPresented = true
    }

    func plus() {
        NoopPerf.event("plus.tap")
        pendingSheetTransition = nil
        noopWithAnimation(NoopMotion.swap) { overlay = nil }
        addSheetPresented = true
    }

    func openProfile() {
        overlay = nil
        addSheetPresented = false
        settingsQuery = ""
        reset(to: .settings)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.profileSheetPresented = true }
    }

    func openSvea(configured: Bool) {
        guard NoopAISwitches.companionOn, configured else {
            reset(to: .coach)
            return
        }

        let covered = metricSheet != nil || stressSheetPresented || addSheetPresented
        metricSheet = nil
        stressSheetPresented = false
        addSheetPresented = false
        if covered {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.sveaSheetOpen = true }
        } else {
            sveaSheetOpen = true
        }
    }

    func pushAfterSveaSheet(_ route: NoopRoute) {
        sveaChatsOpen = false
        sveaSheetOpen = false
        metricSheet = nil
        heartSheetPresented = false
        energySheetPresented = false
        stressSheetPresented = false
        sleepSheet = nil
        fitnessSheet = nil
        stackedSheets = []
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.push(route) }
    }

    func afterAddSheet(_ action: @escaping () -> Void) {
        addSheetPresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
    }

    func handleBackSwipe(startX: CGFloat, translation: CGSize) {

        guard startX <= 32,
              translation.width > 78,
              abs(translation.height) < 58 else { return }

        if overlay != nil {
            back()
            return
        }

        switch route {
        case .you, .reading, .imported, .rejected:
            return
        case .history:
            back(or: .nutrition)
        case .strap, .data:
            back(or: .settings)
        case .settings, .zones:
            back(or: .today)
        case .devices, .apple:
            back(or: .strap)
        case .googleHealth, .sources:
            back(or: .settingsData)
        case .fitbit:
            back(or: .settings)
        case .pair:
            back(or: .devices)
        case .howItWorks, .limitations, .siri, .shortcutExport, .storage, .digest, .report, .hydration:
            back(or: .settings)
        case .companion:
            back(or: .lab)
        case .biscuitStyle:
            back(or: .settingsSvea)
        case .appIcon:
            back(or: .settingsLook)
        case .doubleTap:
            back(or: .automations)
        case .widgets, .shortcuts, .lab, .automations,
             .settingsToday, .settingsSleep, .settingsFitness, .settingsScores, .settingsYou, .settingsStrap, .settingsAlerts, .settingsSvea, .settingsData, .settingsLook, .settingsLater, .settingsAbout:
            back(or: .settings)
        case .importHistory, .backup:
            back(or: .data)
        case .energy:
            back(or: .today)
        case .nutrition:

            if canGoBack { back() } else if !isTabRoot { reset(to: .today) }
        case .instrumentIndex, .instrumentMetric, .instrumentCompare, .instrumentEffects, .instrumentRaw:
            back(or: .trends)
        case .instrumentCapture:
            back(or: .instrumentRaw)
        case .liftLive:
            return
        case .liftLibrary:
            back(or: .fitness)
        case .liftDetail:
            back(or: liftDetailReturnRoute)
        case .liftEdit:
            back(or: .liftDetail)
        case .liftImport:
            back(or: .liftLibrary)
        case .liftReview:
            back(or: .liftImport)
        case .liftMuscles:
            back(or: .liftDetail)
        default:
            back()
        }
    }
}

extension NoopRoute {

    var isSettingsPage: Bool {
        switch self {
        case .settings, .settingsToday, .settingsSleep, .settingsFitness, .settingsScores, .settingsYou, .settingsStrap,
             .settingsAlerts, .settingsSvea, .settingsData, .settingsLook, .settingsLater, .settingsAbout, .settingsBattery, .settingsUpdates,
             .settingsBattery, .appIcon, .doubleTap, .shortcuts, .automations, .lab: true
        default: false
        }
    }

    var screenTitle: String {
        switch self {
        case .rest: "Last night"
        case .tonight: "Tonight"
        case .alarm: "Smart alarm"
        case .today: "Today"
        case .inbox: "Overview"
        case .journal: "Your day"
        case .energy: "What today has cost"
        case .nutrition: "Nutrition"
        case .vitals: "Vitals"
        case .stress: "Stress"
        case .heart: "Heart"
        case .recovery: "Recovery"
        case .strain: "Strain"
        case .breathe: "Breathe"
        case .bcatalog: "Ways to breathe"
        case .bplayer: "Breathing"
        case .bsweep: "Finding your pace"
        case .bfound: "Your pace"
        case .session: "Session"
        case .pick: "Choose a session"
        case .ready: "Ready"
        case .live: "Live session"
        case .intervals: "Intervals"
        case .trends: "Trends"
        case .rhythm: "Rhythm"
        case .you: "You"
        case .zones: "Your zones"
        case .history: "History"
        case .strap: "Your strap"
        case .devices: "Manage straps"
        case .apple: "Apple Health"
        case .googleHealth: "Google Health"
        case .fitbit: "Your Fitbit"
        case .sources: "Sources"
        case .data: "What Aura records"
        case .importHistory: "Bring your history in"
        case .reading: "Reading a file"
        case .imported: "What was written"
        case .rejected: "The wrong file"
        case .backup: "Backups"
        case .settings: "Settings"
        case .settingsToday: "Today"
        case .settingsSleep: "Sleep"
        case .settingsFitness: "Fitness"
        case .settingsScores: "Trends and scores"
        case .settingsYou: "You"
        case .settingsStrap: "Strap"
        case .settingsAlerts: "Notifications"
        case .settingsSvea: "AI"
        case .settingsData: "Your data"
        case .settingsLook: "Look and feel"
        case .settingsLater: "Roadmap"
        case .settingsBattery: "Phone battery and heat"
        case .settingsUpdates: "Updates"
        case .settingsAbout: "About"
        case .widgets: "Widgets"
        case .appIcon: "App icon"
        case .doubleTap: "Double tap"
        case .shortcuts: "Siri and Shortcuts"
        case .howItWorks: "How Aura works"
        case .limitations: "Strap limitations"
        case .siri: "Siri and Shortcuts"
        case .shortcutExport: "Shortcuts export"
        case .storage: "Storage"
        case .digest, .report: "Your week"
        case .hydration: "Hydration"
        case .companion: "Biscuit"
        case .biscuitStyle: "Make it yours"
        case .lab: "The Lab"
        case .automations: "Automations"
        case .pair: "Pair a strap"
        case .ages: "Your ages"
        case .driver: "Driver"
        case .method: "How it is figured"
        case .health: "Health"
        case .coach: "Svea"
        case .setup: "Svea"
        case .consent: "Data access"
        case .memory: "Memory"
        case .labs: "Biomarkers"
        case .picker: "Photograph the report"
        case .review: "Review lab results"
        case .instrumentIndex: "All signals"
        case .instrumentMetric: "One signal"
        case .instrumentCompare: "Compare signals"
        case .instrumentEffects: "Relationships"
        case .instrumentRaw: "Raw capture"
        case .instrumentCapture: "Capture"

        case .liftLive: "Lift session"
        case .liftLibrary: "Lift Log"
        case .liftDetail: "Lift detail"
        case .liftEdit: "Edit session"
        case .liftImport: "Import a program"
        case .liftReview: "Review the import"
        case .liftMuscles: "Muscles"
        case .fitness: "Fitness"
        case .fitnessDetail: "Fitness"
        case .fitnessMuscles: "Muscle groups"
        case .fitnessEdit: "Edit Fitness"
        case .fitnessRoutine: "Routine"
        case .fitnessCalendar: "Calendar"
        case .fitnessRoutineEdit: "Edit routine"
        case .fitnessBody: "Body"
        case .fitnessReport: "Review"
        case .fitnessProgram: "Build a program"
        case .fitnessHeatmap: "Your map"
        case .fitnessGoals: "Goals"
        }
    }
}

extension NoopNavigation {

    var currentScreenTitle: String {
        return route.screenTitle
    }

    var previousScreenTitle: String? {
        guard path.count > 1 else { return nil }
        let parent = path[path.count - 2]
        return parent.screenTitle
    }
}

private struct NoopBackLabelKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private struct NoopSettingsSurfaceKey: EnvironmentKey {
    static let defaultValue = false
}

private struct NoopPageTitleKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {

    var noopBackLabel: String? {
        get { self[NoopBackLabelKey.self] }
        set { self[NoopBackLabelKey.self] = newValue }
    }

    var noopSettingsSurface: Bool {
        get { self[NoopSettingsSurfaceKey.self] }
        set { self[NoopSettingsSurfaceKey.self] = newValue }
    }

    var noopPageTitle: String? {
        get { self[NoopPageTitleKey.self] }
        set { self[NoopPageTitleKey.self] = newValue }
    }
}
