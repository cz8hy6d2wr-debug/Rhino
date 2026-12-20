import Foundation
#if os(iOS)
import CoreMotion
#endif
import StrandAnalytics

@MainActor
final class WorkoutAutoPause: ObservableObject {
    static let runKey = "noop.autoPause.run"
    static let rideKey = "noop.autoPause.ride"

    @Published private(set) var autoPaused = false

    private var detector: AutoPause?
    private var onEvent: ((AutoPause.Event) -> Void)?
    private var ticker: Timer?
    #if os(iOS)
    private var pedometer: CMPedometer?
    #endif

    static func mode(for sport: String, defaults: UserDefaults = .standard) -> AutoPause.Mode? {
        switch BestEfforts.Family.of(sport: sport) {
        case .run: defaults.bool(forKey: runKey) ? .foot : nil
        case .ride: defaults.bool(forKey: rideKey) ? .ride : nil
        case nil: nil
        }
    }

    func arm(sport: String, onEvent: @escaping (AutoPause.Event) -> Void) {
        disarm()
        guard let mode = Self.mode(for: sport) else { return }
        detector = AutoPause(mode: mode)
        self.onEvent = onEvent
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.feed { $0.tick(at: Date().timeIntervalSince1970) } }
        }
        #if os(iOS)
        if mode == .foot, CMPedometer.isPedometerEventTrackingAvailable() {
            let p = CMPedometer()
            p.startEventUpdates { [weak self] event, _ in
                guard let event else { return }
                let moving = event.type == .resume
                let t = event.date.timeIntervalSince1970
                Task { @MainActor in self?.feed { $0.pedometer(moving: moving, at: t) } }
            }
            pedometer = p
        }
        #endif
    }

    func disarm() {
        ticker?.invalidate()
        ticker = nil
        #if os(iOS)
        pedometer?.stopEventUpdates()
        pedometer = nil
        #endif
        detector = nil
        onEvent = nil
        autoPaused = false
    }

    func speed(_ v: Double, at t: Double) {
        feed { $0.speed(v, at: t) }
    }

    func resetAfterManual() {
        guard let mode = detector?.mode else { return }
        detector = AutoPause(mode: mode)
        autoPaused = false
    }

    private func feed(_ step: (inout AutoPause) -> AutoPause.Event?) {
        guard var d = detector else { return }
        let event = step(&d)
        detector = d
        guard let event else { return }
        autoPaused = event == .pause
        onEvent?(event)
    }
}
