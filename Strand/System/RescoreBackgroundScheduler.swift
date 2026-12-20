import StrandAnalytics
import Foundation
#if os(iOS)
import BackgroundTasks
import UIKit
#endif

@MainActor
enum RescoreBackgroundScheduler {

    nonisolated static let store: UserDefaults = {
        let store = UserDefaults(suiteName: "noop.bookkeeping") ?? .standard
        for key in [owedKey, lastPassSecondsKey, owedTokenKey, owedAfterCompletedPassKey, lastAttemptStartedAtKey, lastCompletedAtKey]
        where store.object(forKey: key) == nil {
            if let value = UserDefaults.standard.object(forKey: key) { store.set(value, forKey: key) }
        }
        return store
    }()

    static let owedKey = "noop.rescoreOwed"

    static let lastPassSecondsKey = "noop.rescoreLastPassSeconds"

    static let owedTokenKey = "noop.rescoreOwedToken"

    static let owedAfterCompletedPassKey = "noop.rescoreOwedAfterCompletedPass"

    static var isRescoreOwed: Bool { store.bool(forKey: owedKey) }

    static var isOwedAfterCompletedPass: Bool {
        store.bool(forKey: owedAfterCompletedPassKey)
    }

    static var currentOwedToken: String? { store.string(forKey: owedTokenKey) }

    static var lastCompletedPassSeconds: Double? {
        guard store.object(forKey: lastPassSecondsKey) != nil else { return nil }
        let value = store.double(forKey: lastPassSecondsKey)
        return value.isFinite && value > 0 ? value : nil
    }

    static let lastAttemptStartedAtKey = "noop.rescoreLastAttemptStartedAt"

    static var secondsSinceLastAttempt: Double? {
        let started = store.double(forKey: lastAttemptStartedAtKey)
        return started > 0 ? Date().timeIntervalSince1970 - started : nil
    }

    @discardableResult
    static func markRescoreOwed(passStarting: Bool = false) -> String {
        let token = UUID().uuidString
        if passStarting {
            store.set(Date().timeIntervalSince1970, forKey: lastAttemptStartedAtKey)
        }
        store.set(true, forKey: owedKey)
        store.set(token, forKey: owedTokenKey)

        store.set(false, forKey: owedAfterCompletedPassKey)
        return token
    }

    static func maySettleDebt(capturedToken: String?, currentToken: String?) -> Bool {
        guard let capturedToken, !capturedToken.isEmpty else { return false }
        return capturedToken == currentToken
    }

    @discardableResult
    static func markRescoreCompleted(seconds: Double, owedToken: String?) -> Bool {
        let settled = maySettleDebt(capturedToken: owedToken, currentToken: currentOwedToken)
        if settled {
            store.set(false, forKey: owedKey)
        } else {

            store.set(true, forKey: owedAfterCompletedPassKey)
        }
        if seconds.isFinite, seconds > 0 {
            store.set(seconds, forKey: lastPassSecondsKey)
        }
        store.set(Date().timeIntervalSince1970, forKey: lastCompletedAtKey)
        return settled
    }

    static let lastCompletedAtKey = "noop.rescoreLastCompletedAt"

    static var completedToday: Bool {
        let finished = store.double(forKey: lastCompletedAtKey)
        return finished > 0 && Calendar.current.isDateInToday(Date(timeIntervalSince1970: finished))
    }

    static var isBackgrounded: Bool {
        #if DEBUG
        if foregroundForTesting { return false }
        #endif
        return UIApplication.shared.applicationState != .active
    }

    #if DEBUG

    static var foregroundForTesting = false
    #endif

    static func run(isBackground: Bool? = nil,
                    owesOnDefer: Bool = true,
                    passInProgress: Bool = false,
                    log: @escaping (String) -> Void,
                    work: () async -> Void) async {
        let inBackground = isBackground ?? isBackgrounded
        let decision: RescoreBackgroundPolicy.Decision
        if owesOnDefer, !passInProgress,
           BackgroundWorkPolicy.holdScoringWhilePhoneInUse(isBackground: inBackground, phoneLocked: PhoneActivity.locked,
                                                           charging: PhoneActivity.charging,
                                                           openLikelySoon: PhoneActivity.openLikelySoon || PhoneActivity.nightWanted,
                                                           hot: PhoneActivity.hot) {
            decision = .deferToBackgroundTask(reason: PhoneActivity.hot ? "the phone is hot; it runs once it cools or when Noop next opens"
                                                                        : "the phone is in use; it runs when idle or when Noop next opens")
        } else {
            decision = RescoreBackgroundPolicy.decide(
            isBackground: inBackground,
            isRealUpdate: owesOnDefer,
            rescoreAlreadyOwed: isRescoreOwed,
            passInProgress: passInProgress,
            secondsSinceLastAttempt: secondsSinceLastAttempt)
        }

        switch decision {
        case .deferToBackgroundTask(let reason):
            guard owesOnDefer else {

                log("re-score: backstop tick skipped while backgrounded — \(reason)")
                return
            }

            markRescoreOwed()
            log("re-score: deferred to a background task — \(reason)")
            schedule()
        case .run:
            await withAssertion(log: log, work: work)
        }
    }

    private(set) static var assertionExpiries = 0

    nonisolated static func processCPUSeconds() -> Double? {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
        func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    nonisolated static func passCostLogLine(cpuSeconds: Double?, elapsedSeconds: Double,
                                            assertionExpiries: Int, backgroundedAtEnd: Bool) -> String {
        let cpu = cpuSeconds.map { String(format: "%.1fs", max(0, $0)) } ?? "n/a"
        let share = cpuSeconds.flatMap { elapsedSeconds > 0 ? Int((max(0, $0) / elapsedSeconds * 100).rounded()) : nil }
        return "re-score: cost cpu=\(cpu) elapsed=\(String(format: "%.1f", elapsedSeconds))s"
            + " cpuShare=\(share.map { "\($0)%" } ?? "n/a") assertionExpired=\(assertionExpiries)"
            + " backgrounded=\(backgroundedAtEnd)"
    }

    nonisolated static func paceIfBackgrounded(since mark: inout UInt64) async {
        let workSeconds = Double(DispatchTime.now().uptimeNanoseconds &- mark) / 1_000_000_000
        let background = await MainActor.run { isBackgrounded }
        let rest = RescoreBackgroundPolicy.restSeconds(afterWorkSeconds: workSeconds, isBackground: background)
        if rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
        if rest > 0 || !background { mark = DispatchTime.now().uptimeNanoseconds }
    }

    private static func withAssertion(log: @escaping (String) -> Void, work: () async -> Void) async {
        let assertion = BackgroundAssertion()
        let taskID = UIApplication.shared.beginBackgroundTask(withName: "noop.rescore") {

            MainActor.assumeIsolated {
                assertionExpiries += 1
                log("re-score: background time expired mid-pass — it resumes on the next wake (#1538)")
                schedule()
                assertion.end()
            }
        }
        assertion.store(taskID)
        await work()

        assertion.end()
    }

    static let taskIdentifier = (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".rescore"

    static func register(perform operation: @escaping @MainActor () async -> Void,
                         onExpire: @escaping @MainActor () -> Void = {}) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            let completion = TaskCompletionGuard(task: task)
            let worker = Task { @MainActor in
                await operation()
                guard !Task.isCancelled else { return }

                if isRescoreOwed { schedule() }
                completion.finish(success: !isRescoreOwed)
            }
            task.expirationHandler = {
                worker.cancel()
                Task { @MainActor in onExpire() }

                schedule()
                completion.finish(success: false)
            }
        }
    }

    static func schedule(notBefore: Date? = nil) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        let request = BGProcessingTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = notBefore

        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        try? BGTaskScheduler.shared.submit(request)
    }

    private final class BackgroundAssertion: @unchecked Sendable {
        private let lock = NSLock()
        private var id: UIBackgroundTaskIdentifier = .invalid

        func store(_ newID: UIBackgroundTaskIdentifier) {
            lock.lock()
            defer { lock.unlock() }
            id = newID
        }

        @MainActor func end() {
            lock.lock()
            let current = id
            id = .invalid
            lock.unlock()
            guard current != .invalid else { return }
            UIApplication.shared.endBackgroundTask(current)
        }
    }

    private final class TaskCompletionGuard: @unchecked Sendable {
        private let task: BGTask
        private let lock = NSLock()
        private var finished = false

        init(task: BGTask) { self.task = task }

        func finish(success: Bool) {
            lock.lock()
            defer { lock.unlock() }
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: success)
        }
    }
}
