#if os(iOS)
import Foundation
import Combine
import HealthKit
import StrandImport

@MainActor
final class WorkoutFocusSession: NSObject {
    static let shared = WorkoutFocusSession()

    static let enabledKey = "noop.fitnessFocusDuringSessions"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private var session: HKWorkoutSession?
    private var current: String?
    private var watchers: Set<AnyCancellable> = []
    private var store: HKHealthStore?

    private var leftover: HKWorkoutSession?

    private var log: ((String) -> Void)?
    private var pending: [String] = []
    private var recoveryAsked = false

    private var wanted: String?

    func attach(model: AppModel, lift: LiftSessionController, store: HKHealthStore) {
        guard watchers.isEmpty else { return }
        self.store = store
        log = { [weak model] line in model?.live.append(log: AppModel.stamped(line)) }
        pending.forEach { log?($0) }
        pending.removeAll()

        if !recoveryAsked { recover(reason: "launch") }

        let cardio = model.activeWorkoutPublisher
            .map { w in w.map { (key: "cardio|\($0.start.timeIntervalSince1970)", sport: $0.sport) } }
        let lifting = lift.$engine
            .map { e in e.map { (key: "lift|\($0.startTs)", sport: LiftingImporter.sport) } }
        cardio.combineLatest(lifting)
            .map { cardio, lifting in cardio ?? lifting }
            .removeDuplicates { $0?.key == $1?.key }
            .sink { [weak self] active in
                self?.wanted = active?.key
                if let active { self?.begin(key: active.key, sport: active.sport) } else { self?.finish(); self?.endLeftover() }
            }
            .store(in: &watchers)
        lift.$isPaused
            .removeDuplicates()
            .sink { [weak self] paused in

                guard let session = self?.session else { return }
                if paused, session.state == .running { session.pause() }
                if !paused, session.state == .paused { session.resume() }
            }
            .store(in: &watchers)
    }

    func recover(reason: String) {
        guard #available(iOS 26.0, *), HKHealthStore.isHealthDataAvailable() else { return }
        recoveryAsked = true
        let store = self.store ?? HKHealthStore()
        store.recoverActiveWorkoutSession { found, error in
            let detail = error.map { " error=\($0.localizedDescription)" } ?? ""
            Task { @MainActor in self.take(found, reason: reason, detail: detail) }
        }
    }

    private func take(_ found: HKWorkoutSession?, reason: String, detail: String) {
        guard let found else {
            note("none\(detail)", reason: reason)
            return
        }
        guard found !== session, found !== leftover else { return }
        found.delegate = self
        note("found state=\(found.state.rawValue) type=\(found.workoutConfiguration.activityType.rawValue)",
             reason: reason)
        if let wanted {

            let duplicate = session
            session = found
            current = wanted
            duplicate?.end()
            note("kept for the live session", reason: reason)
        } else if watchers.isEmpty {
            leftover = found
        } else {
            found.end()
            note("ended, no live session", reason: reason)
        }
    }

    private func begin(key: String, sport: String) {
        guard key != current else { return }
        finish()
        guard Self.isEnabled, #available(iOS 26.0, *), let store, HKHealthStore.isHealthDataAvailable() else {
            endLeftover()
            return
        }
        let config = HKWorkoutConfiguration()
        config.activityType = HealthKitBridge.activityType(forSport: sport)
        config.locationType = (WorkoutCatalog.sport(named: sport)?.isDistanceSport ?? false) ? .outdoor : .indoor
        if let leftover {
            self.leftover = nil
            if leftover.workoutConfiguration.activityType == config.activityType {
                session = leftover
                current = key
                note("recovered session kept for the restored session", reason: "begin")
                return
            }
            leftover.end()
        }
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: config)
            session.delegate = self
            session.startActivity(with: Date())
            self.session = session
            current = key
        } catch {

            current = nil
        }
    }

    private func finish() {
        current = nil
        guard let session else { return }
        self.session = nil
        session.end()
    }

    private func endLeftover() {
        guard let leftover else { return }
        self.leftover = nil
        leftover.end()
        note("recovered session ended, no live session", reason: "follow")
    }

    private func note(_ text: String, reason: String) {
        let line = "Workout session (\(reason)): \(text)"
        if let log { log(line) } else { pending.append(line) }
    }
}

extension WorkoutFocusSession: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.note("failed: \(message)", reason: "delegate")

            guard workoutSession.state == .ended || workoutSession.state == .notStarted else { return }
            if self.session === workoutSession { self.session = nil; self.current = nil }
            if self.leftover === workoutSession { self.leftover = nil }
        }
    }
}
#endif
