import Foundation
#if os(iOS)
import BackgroundTasks
#endif

@MainActor
enum ScheduledDebugExport {

    private enum K {
        static let enabled = "debugExport.enabled"
        static let time = "debugExport.timeMinutes"
        static let lastRun = "debugExport.lastRunDayKey"
        static let keepCount = "debugExport.keepCount"
    }

    static let defaultTimeMinutes = 7 * 60
    private static let minutesPerDay = 24 * 60

    static let keepOptions = [3, 7, 14, 30, 60]

    private static let defaultKeepCount = 14

    static var keepCount: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: K.keepCount)
            return v == 0 ? defaultKeepCount : min(max(v, 1), 100)
        }
        set { UserDefaults.standard.set(min(max(newValue, 1), 100), forKey: K.keepCount) }
    }

    private static let logPrefix = "noop-strap-log-"
    private static let rawPrefix = "noop-raw-capture-"

    static func exportStamp(fromFilename name: String) -> String? {
        if name.hasPrefix(logPrefix), name.hasSuffix(".txt") {
            return String(name.dropFirst(logPrefix.count).dropLast(4))
        }
        if name.hasPrefix(rawPrefix), name.hasSuffix(".json") {
            return String(name.dropFirst(rawPrefix.count).dropLast(5))
        }
        return nil
    }

    static func exportStampsToPrune(_ names: [String], keep: Int) -> Set<String> {
        let stamps = Array(Set(names.compactMap { exportStamp(fromFilename: $0) })).sorted(by: >)
        guard stamps.count > keep else { return [] }
        return Set(stamps.dropFirst(keep))
    }

    private static func pruneScheduledExports(in docs: URL, keep: Int) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: docs.path) else { return }
        let toPrune = exportStampsToPrune(names, keep: keep)
        guard !toPrune.isEmpty else { return }
        for name in names {
            guard let stamp = exportStamp(fromFilename: name), toPrune.contains(stamp) else { continue }
            try? fm.removeItem(at: docs.appendingPathComponent(name))
        }
    }

    @discardableResult
    static func clearScheduledExports() -> Int {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return 0 }
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: docs.path) else { return 0 }
        var removed = 0
        for name in names where exportStamp(fromFilename: name) != nil {
            if (try? fm.removeItem(at: docs.appendingPathComponent(name))) != nil {
                removed += 1
            }
        }
        return removed
    }

    static let bgTaskIdentifier = (Bundle.main.bundleIdentifier ?? "com.noopapp.noop") + ".debugexport"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: K.enabled) }

    static func backgroundTaskShouldResubmit(enabled: Bool) -> Bool { enabled }

    static var timeMinutes: Int {
        let v = UserDefaults.standard.object(forKey: K.time) as? Int ?? defaultTimeMinutes
        return min(max(v, 0), minutesPerDay - 1)
    }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: K.enabled)
        if on {
            scheduleNext()
            catchUpIfDue()
        } else {
            cancel()
        }
    }

    static func setTimeMinutes(_ minutes: Int) {
        UserDefaults.standard.set(min(max(minutes, 0), minutesPerDay - 1), forKey: K.time)
        if isEnabled { scheduleNext() }
    }

    static func activateIfEnabled() {
        guard isEnabled else { return }
        scheduleNext()
        catchUpIfDue()
    }

    @discardableResult
    static func runNow(captureURL: URL? = nil) -> URL? {
        performExport(markDay: false, captureURL: captureURL)
    }

    private static var macTimer: DispatchSourceTimer?

    private static func scheduleNext() {
        submitBackgroundRequest()
    }

    private static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: bgTaskIdentifier)
    }

    @discardableResult
    private static func catchUpIfDue() -> Bool {
        guard isEnabled else { return true }
        let now = Date()
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        guard nowMinutes >= timeMinutes else { return true }
        guard UserDefaults.standard.string(forKey: K.lastRun) != dayKey(now) else { return true }
        return performExport(markDay: true) != nil
    }

    private static func secondsToNextOccurrence(_ minuteOfDay: Int, now: Date = Date()) -> TimeInterval {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = minuteOfDay / 60
        comps.minute = minuteOfDay % 60
        comps.second = 0
        var target = cal.date(from: comps) ?? now
        if target <= now { target = cal.date(byAdding: .day, value: 1, to: target) ?? target }
        return max(1, target.timeIntervalSince(now))
    }

    @discardableResult
    private static func performExport(markDay: Bool, captureURL: URL? = nil) -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let stamp = FileExport.timestamp()
        let logURL = docs.appendingPathComponent("noop-strap-log-\(stamp).txt")
        do {
            try LiveState.scheduledExportText(extraHeaderLines: DebugDataDiagnostics.strapStateLines())
                .write(to: logURL, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }

        if let capture = captureURL, FileManager.default.fileExists(atPath: capture.path) {
            let dest = docs.appendingPathComponent("noop-raw-capture-\(stamp).json")
            try? FileManager.default.copyItem(at: capture, to: dest)
        }
        if markDay {
            UserDefaults.standard.set(dayKey(Date()), forKey: K.lastRun)
        }

        pruneScheduledExports(in: docs, keep: keepCount)
        return logURL
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    #if os(iOS)

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgTaskIdentifier, using: nil) { task in
            let completion = TaskCompletionGuard(task: task)

            task.expirationHandler = { completion.finish(success: false) }

            guard backgroundTaskShouldResubmit(enabled: isEnabled) else {
                completion.finish(success: true)
                return
            }

            let succeeded = catchUpIfDue()
            submitBackgroundRequest()
            completion.finish(success: succeeded)
        }
    }

    private final class TaskCompletionGuard {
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

            task.expirationHandler = nil
        }
    }

    private static func submitBackgroundRequest() {
        let request = BGAppRefreshTaskRequest(identifier: bgTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: secondsToNextOccurrence(timeMinutes))
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif
}
