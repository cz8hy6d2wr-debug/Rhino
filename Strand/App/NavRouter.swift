import SwiftUI
import Combine

@MainActor
final class NavRouter: ObservableObject {

    enum Destination: String, Equatable, Identifiable {
        case devices
        case insightsHub
        case labBook
        case fusedRecord
        case rhythm
        case trends
        case activeWorkout
        case liveSession
        case breathe
        case journal
        case dataSources
        case sleep

        case coach
        case alarms

        var id: String { rawValue }

        init?(deepLinkKey: String) {
            self.init(rawValue: deepLinkKey)
        }
    }

    @Published var requestedDestination: Destination?

    @Published var quickActionsRequested = false

    @Published var presentActiveWorkout = false

    @Published var presentLiveSession = false

    func requestQuickActions() { quickActionsRequested = true }

    func openDevices() { requestedDestination = .devices }

    func openCoach() { requestedDestination = .coach }

    @Published var logRequested = false

    func openAlarms() { requestedDestination = .alarms }

    func openInsightsHub() { requestedDestination = .insightsHub }

    func openLabBook() { requestedDestination = .labBook }

    func openFusedRecord() { requestedDestination = .fusedRecord }

    func openRhythm() { requestedDestination = .rhythm }

    func openTrends() { requestedDestination = .trends }

    func openActiveWorkout() { presentActiveWorkout = true; requestedDestination = .activeWorkout }

    func openLiveSession() { presentLiveSession = true; requestedDestination = .liveSession }
    func openBreathe() { requestedDestination = .breathe }

    @Published var pendingJournalDayOffset: Int?

    func openJournal(day offset: Int? = nil) {
        pendingJournalDayOffset = offset
        requestedDestination = .journal
    }

    func openDataSources() { requestedDestination = .dataSources }
    func openSleep() { requestedDestination = .sleep }
}
