import Foundation

public enum CaptureUnit: String, Sendable, Codable { case nights, days }

public enum CaptureKind: Sendable, Codable, Equatable {
    case toggle
    case guided(unit: CaptureUnit, defaultCount: Int)
}

public enum TestPriority: String, Sendable, Codable { case high, med, low }

public struct Question: Sendable, Codable, Equatable {
    public let id: String
    public let prompt: String
    public enum Kind: String, Sendable, Codable { case yesNo, text, time, choice }
    public let kind: Kind
    public let choices: [String]
    public init(id: String, prompt: String, kind: Kind, choices: [String] = []) {
        self.id = id; self.prompt = prompt; self.kind = kind; self.choices = choices
    }
}

public struct TestMode: Sendable, Identifiable {
    public let domain: TestDomain
    public let title: String
    public let blurb: String
    public let icon: String
    public let priority: TestPriority
    public let captures: [String]
    public let questionnaire: [Question]
    public let liveReadout: [String]
    public let capture: CaptureKind
    public let includesScreenshot: Bool
    public let requires5MG: Bool
    public var id: String { domain.id }

    public init(domain: TestDomain, title: String, blurb: String, icon: String, priority: TestPriority,
                captures: [String], questionnaire: [Question], liveReadout: [String],
                capture: CaptureKind, includesScreenshot: Bool, requires5MG: Bool) {
        self.domain = domain; self.title = title; self.blurb = blurb; self.icon = icon
        self.priority = priority; self.captures = captures; self.questionnaire = questionnaire
        self.liveReadout = liveReadout; self.capture = capture
        self.includesScreenshot = includesScreenshot; self.requires5MG = requires5MG
    }
}

public enum TestModeRegistry {

    public static let all: [TestMode] = [
        sleep, connection, workouts, display, dataImport, steps, battery, recovery, hrv, circadian,
    ]

    public static func mode(_ d: TestDomain) -> TestMode? { all.first { $0.domain == d } }

    static let sleep = TestMode(
        domain: .sleep, title: "Sleep & Rest",
        blurb: "Wear it a few nights so we can see which gate kept or dropped each sleep run.",
        icon: "bed.double.fill", priority: .high,

        captures: ["gateTrace", "wristOff", "restSubScores"],
        questionnaire: [
            Question(id: "sleepTimes", prompt: "Your actual sleep, wake and out-of-bed times?", kind: .text),
            Question(id: "awakeStill", prompt: "Any awake-but-still windows in bed?", kind: .text),
            Question(id: "naps", prompt: "Any naps?", kind: .text),
            Question(id: "shiftWork", prompt: "Shift work or an unusual schedule?", kind: .yesNo),
            Question(id: "chargeTiming", prompt: "When did you charge the strap?", kind: .text),
            Question(id: "healthSleep", prompt: "Is Apple Health / Health Connect also feeding sleep?", kind: .yesNo),
        ],
        liveReadout: ["hrDensityNow", "gravityCoverageNow", "lastNightGateFired"],
        capture: .guided(unit: .nights, defaultCount: 3),
        includesScreenshot: false, requires5MG: false)

    static let connection = TestMode(
        domain: .connection, title: "Connection & Sync",
        blurb: "Turn this on if the strap keeps dropping or won't finish a sync.",
        icon: "antenna.radiowaves.left.and.right", priority: .high,
        captures: ["connectTiming", "bondState", "frameTiming", "reconnectChurn", "offloadProgress",
                   "offloadStalls", "firmwareDecode", "clockDrift", "otherCentral"],
        questionnaire: [
            Question(id: "otherDevicePaired", prompt: "Is another phone or the WHOOP app paired to the strap right now?", kind: .yesNo),
        ],
        liveReadout: ["connectionUptime", "reconnectCount", "lastOffloadResult"],
        capture: .toggle,
        includesScreenshot: false, requires5MG: false)

    static let workouts = TestMode(
        domain: .workouts, title: "Workouts & GPS",
        blurb: "Turn this on if a workout went missing or auto-detect didn't fire.",
        icon: "figure.run", priority: .high,
        captures: ["sessionLifecycle", "hrSamples", "gpsFixes", "autoDetectThresholds",
                   "autoDetectWhy", "crossSourceDedup"],
        questionnaire: [
            Question(id: "startMethod", prompt: "Did you start it manually or expect auto-detect?", kind: .text),
        ],
        liveReadout: ["lastSessionSummary"],
        capture: .toggle,
        includesScreenshot: false, requires5MG: false)

    static let display = TestMode(
        domain: .display, title: "Display & Performance",
        blurb: "Turn this on if a screen looks wrong or feels laggy, then grab a shot.",
        icon: "paintbrush.fill", priority: .high,
        captures: ["screenshot", "deviceMetrics", "frameTimeTrace", "memoryHighWater"],
        questionnaire: [
            Question(id: "screenAndIssue", prompt: "What screen, and what looked or felt wrong (laggy/clipped)?", kind: .text),
        ],
        liveReadout: ["deviceMetricsNow"],
        capture: .toggle,
        includesScreenshot: true, requires5MG: false)

    static let dataImport = TestMode(
        domain: .dataImport, title: "Import & Data Ingest",
        blurb: "Turn this on if a file import dropped rows or came in wrong.",
        icon: "square.and.arrow.down", priority: .high,

        captures: ["parserVersion", "perStageRows", "rejectCounts", "dayDeltas"],
        questionnaire: [
            Question(id: "appFormatExpected", prompt: "Which app/format, and what did you expect to import?", kind: .text),
        ],
        liveReadout: ["lastImportSummary"],
        capture: .toggle,
        includesScreenshot: false, requires5MG: false)

    static let steps = TestMode(
        domain: .steps, title: "Steps",
        blurb: "Turn this on if your step count looks off versus your phone.",
        icon: "shoeprints.fill", priority: .high,
        captures: ["motionVolume", "stepCalibration", "phoneReferenceCount", "rawStepCounter",
                   "wrapAwareDeltas", "droppedDeltas"],
        questionnaire: [
            Question(id: "otherTrackerSteps", prompt: "What did your phone or another tracker report for the same day?", kind: .text),
        ],
        liveReadout: ["stepsToday", "calibrationState"],
        capture: .toggle,
        includesScreenshot: false, requires5MG: false)

    static let battery = TestMode(
        domain: .battery, title: "Battery & Charging",
        blurb: "Wear it a few days so we can fit your real discharge slope.",
        icon: "battery.50", priority: .med,

        captures: ["socSeries", "chargeSteps", "dischargeRun", "fittedSlope",
                   "sourceMeasuredVsRated", "batteryGates"],
        questionnaire: [
            Question(id: "whoopAppInstalled", prompt: "Is the official WHOOP app installed?", kind: .yesNo),
            Question(id: "otherPhonePaired", prompt: "Is another phone paired to the strap?", kind: .yesNo),
            Question(id: "chargedInWindow", prompt: "Did you charge during the capture?", kind: .yesNo),
            Question(id: "batterySaverApps", prompt: "Any battery-saver apps running?", kind: .text),
        ],
        liveReadout: ["currentSoc", "estimateDaysLeft", "slopeSource"],
        capture: .guided(unit: .days, defaultCount: 3),
        includesScreenshot: false, requires5MG: false)

    static let recovery = TestMode(
        domain: .recovery, title: "Recovery (Charge)",
        blurb: "Turn this on if Charge looks wrong, to see which term moved it.",
        icon: "heart.text.square.fill", priority: .med,

        captures: ["chargeTermBreakdown", "baselinesPerNight", "termZScores", "nilTerm"],
        questionnaire: [
            Question(id: "recalHealthHrv", prompt: "Recent recalibration? Is Apple Health / Health Connect feeding HRV?", kind: .text),
        ],
        liveReadout: ["lastChargeBreakdown"],
        capture: .toggle,
        includesScreenshot: false, requires5MG: false)

    static let hrv = TestMode(
        domain: .hrv, title: "HRV & Autonomic",
        blurb: "Turn this on if HRV reads nil or looks off, to see the clean beats.",
        icon: "waveform.path.ecg", priority: .med,

        captures: ["nInputCleanRejected", "rmssdSdnn", "minBeatsCleared"],
        questionnaire: [
            Question(id: "otherAppHrv", prompt: "Is another app feeding HRV to Apple Health / Health Connect?", kind: .yesNo),
        ],
        liveReadout: ["lastHrvComputation"],
        capture: .toggle,
        includesScreenshot: false, requires5MG: false)

    static let circadian = TestMode(
        domain: .circadian, title: "Circadian & Body Clock",
        blurb: "Wear it a week so we can see the activity profile, the cosinor fit and which gate kept or dropped it.",
        icon: "clock.arrow.circlepath", priority: .med,

        captures: ["circadianInput", "activityBins", "cosinorFit", "phaseEstimate", "fitRejected"],
        questionnaire: [
            Question(id: "usualSchedule", prompt: "Your usual sleep and wake times during the capture?", kind: .text),
            Question(id: "shiftOrTravel", prompt: "Any shift work, night shifts or time-zone travel in this window?", kind: .yesNo),
            Question(id: "wornContinuously", prompt: "Did you wear it through the day as well as at night?", kind: .yesNo),
        ],
        liveReadout: ["lastCircadianFit"],

        capture: .guided(unit: .days, defaultCount: CircadianEngine.minDaysForFit),
        includesScreenshot: false, requires5MG: false)
}
