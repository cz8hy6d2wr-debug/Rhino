#if os(iOS)
import Foundation
import Combine
import UserNotifications

@MainActor
final class AuraTimer: ObservableObject {
    static let shared = AuraTimer()

    struct State: Codable, Equatable {
        var label: String

        var total: Int
        var endsAt: Date

        var pausedRemaining: Int?

        var doneAt: Date?

        var intervals: Intervals?

        var isPaused: Bool { pausedRemaining != nil }
        var isDone: Bool { doneAt != nil }

        func remaining(at now: Date) -> Int {
            if doneAt != nil { return 0 }
            if let pausedRemaining { return pausedRemaining }
            return max(0, Int(endsAt.timeIntervalSince(now).rounded(.up)))
        }
    }

    struct Intervals: Codable, Equatable {
        var work: Int
        var rest: Int
        var rounds: Int
        var total: Int { rounds * work + max(0, rounds - 1) * rest }

        func phase(elapsed: Int) -> (round: Int, working: Bool, left: Int) {
            var t = max(0, min(elapsed, total))
            for round in 1...max(1, rounds) {
                if t < work { return (round, true, work - t) }
                t -= work
                if round == rounds { break }
                if t < rest { return (round, false, rest - t) }
                t -= rest
            }
            return (rounds, true, 0)
        }

        var changes: [Int] {
            var out: [Int] = [], t = 0
            for round in 1...max(1, rounds) {
                t += work
                if round == rounds { break }
                if rest > 0 { out.append(t) }
                t += rest
                out.append(t)
            }
            return out
        }

        var countdown: [Int] {
            changes.filter { phase(elapsed: $0).working }.flatMap { c in
                (1...3).map { c - $0 }.filter { $0 >= c - rest }.reversed()
            }
        }

        static let tabata = Intervals(work: 20, rest: 10, rounds: 8)
        static let minuteOnOff = Intervals(work: 60, rest: 60, rounds: 10)
    }

    @Published private(set) var state: State?
    private var phaseTask: Task<Void, Never>?

    private weak var model: AppModel?
    private var endTask: Task<Void, Never>?

    private static let key = "timer.state"
    private static let notificationID = "aura.timer.end"

    static let doneShownFor: TimeInterval = 60

    static let doneKeptFor: TimeInterval = 10 * 60

    private static let lateBuzzWithin: TimeInterval = 30

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            state = try? JSONDecoder().decode(State.self, from: data)
        }
    }

    func attach(_ model: AppModel) {
        self.model = model
        reconcile()
        #if DEBUG

        if CommandLine.arguments.contains("--noop-timer-preview"), state == nil { start(seconds: 20 * 60, label: "Nap") }
        #endif
    }

    func reconcile(now: Date = Date()) {
        guard var s = state else { return }
        if let doneAt = s.doneAt, now.timeIntervalSince(doneAt) > Self.doneKeptFor {
            clear()
            return
        }
        if !s.isDone, !s.isPaused, s.endsAt <= now {
            if now.timeIntervalSince(s.endsAt) <= Self.lateBuzzWithin {
                finish(at: now)
            } else {
                s.doneAt = s.endsAt
                set(s)
            }
            return
        }
        set(s)
    }

    func start(seconds: Int, label: String, now: Date = Date()) {
        guard seconds > 0 else { return }
        set(State(label: label, total: seconds, endsAt: now.addingTimeInterval(TimeInterval(seconds))))
    }

    func start(intervals: Intervals, label: String, now: Date = Date()) {
        guard intervals.total > 0 else { return }
        set(State(label: label, total: intervals.total, endsAt: now.addingTimeInterval(TimeInterval(intervals.total)),
                  intervals: intervals))
    }

    func pause(now: Date = Date()) {
        guard var s = state, !s.isPaused, !s.isDone else { return }
        s.pausedRemaining = s.remaining(at: now)
        set(s)
    }

    func resume(now: Date = Date()) {
        guard var s = state, let left = s.pausedRemaining else { return }
        s.pausedRemaining = nil
        s.endsAt = now.addingTimeInterval(TimeInterval(left))
        set(s)
    }

    func add(seconds: Int, now: Date = Date()) {
        guard var s = state, !s.isDone, s.intervals == nil else { return }
        s.total += seconds
        if let left = s.pausedRemaining { s.pausedRemaining = left + seconds } else { s.endsAt += TimeInterval(seconds) }
        set(s)
    }

    func clear() {
        state = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
        apply()
    }

    private func finish(at now: Date) {
        guard var s = state, !s.isDone else { return }
        s.doneAt = now
        set(s)

        guard let model else { return }
        for i in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(2 * i)) { [weak model] in model?.buzz(loops: 3) }
        }
    }

    private func set(_ s: State) {
        state = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: Self.key) }
        apply()
    }

    private func apply(now: Date = Date()) {
        endTask?.cancel()
        endTask = nil
        phaseTask?.cancel()
        phaseTask = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        let hub = AuraBannerFocus.shared
        guard let s = state else {
            hub.setTimer(nil)
            return
        }
        if let doneAt = s.doneAt {
            hub.setTimer(.init(label: s.label, endsAt: doneAt, done: true), until: doneAt.addingTimeInterval(Self.doneShownFor))
            return
        }
        if let left = s.pausedRemaining {
            hub.setTimer(.init(label: s.label, endsAt: now.addingTimeInterval(TimeInterval(left)), pausedRemaining: left))
            return
        }
        hub.setTimer(.init(label: s.label, endsAt: s.endsAt))

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Time's up")
        content.body = s.label
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let wait = max(1, s.endsAt.timeIntervalSince(now))
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
        let endsAt = s.endsAt
        if let plan = s.intervals {

            let start = endsAt.addingTimeInterval(-TimeInterval(plan.total))
            let events = (plan.changes.map { ($0, false) } + plan.countdown.map { ($0, true) })
                .map { (at: start.addingTimeInterval(TimeInterval($0.0)), tick: $0.1) }
                .filter { $0.at > now }.sorted { $0.at < $1.at }
            phaseTask = Task { [weak self] in
                for e in events {
                    try? await Task.sleep(for: .seconds(max(0, e.at.timeIntervalSinceNow)))
                    guard !Task.isCancelled, let self, self.state?.endsAt == endsAt else { return }
                    if e.tick { NoopHaptics.play(.tick); continue }
                    let working = plan.phase(elapsed: Int(e.at.timeIntervalSince(start).rounded())).working
                    self.model?.buzz(loops: working ? 3 : 1)
                }
            }
        }
        endTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.state?.endsAt == endsAt else { return }
            self.finish(at: Date())
        }
    }
}
#endif
