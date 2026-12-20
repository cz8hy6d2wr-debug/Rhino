import Foundation

enum CoachPurpose: String, Codable, CaseIterable, Identifiable {
    case coreBiometrics, longHistory, workouts, planning, stress, logs, sensitiveLogs, memory, patterns

    var id: String { rawValue }
}

extension CoachTool {

    var purpose: CoachPurpose {
        switch self {
        case .biometricSummary, .readiness, .chargeDrivers, .sleepDetail, .plotMetric:
            return .coreBiometrics
        case .dataCatalog, .metricHistory:
            return .longHistory
        case .trainingLog, .recentWorkouts, .zoneMinutes, .sessionOutlook, .simulateDay, .estimateSessionEffort,
             .routines, .draftRoutine, .saveRoutine:
            return .workouts
        case .proposePlan, .proposeGoalSetup, .planAdherence, .rangeReport, .suggestAgesPlan, .startAgesPlan:
            return .planning
        case .stressIndex:
            return .stress
        case .timeline, .myLogs, .logCaffeine, .logFast, .logJournal, .logLabMarker:
            return .logs
        case .sensitiveLogs:
            return .sensitiveLogs
        case .rememberFact, .updateFact, .forgetFact, .searchPastConversations:
            return .memory
        case .personalPatterns, .trainingPreferences:
            return .patterns
        }
    }
}

struct ToolConsent: Codable, Equatable {
    var enabled: Set<CoachPurpose>

    func allows(_ tool: CoachTool) -> Bool { enabled.contains(tool.purpose) }

    private static let key = "ai.toolConsent"

    static func hasBeenExplicitlySaved(defaults: UserDefaults = .standard) -> Bool {
        defaults.data(forKey: key) != nil
    }

    static func load(defaults: UserDefaults = .standard) -> ToolConsent {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(ToolConsent.self, from: data) {
            return decoded
        }
        var enabled: Set<CoachPurpose> = []
        if defaults.bool(forKey: "ai.dataConsent") {
            enabled.formUnion([.coreBiometrics, .workouts, .planning, .memory])
        }
        if defaults.bool(forKey: "ai.includeOnDeviceSignals") {
            enabled.formUnion([.patterns, .logs])
        }
        return ToolConsent(enabled: enabled)
    }

    func save(defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
