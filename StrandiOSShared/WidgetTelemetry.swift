import Foundation

public enum WidgetTelemetry {

    private static let warmup: TimeInterval = 60

    private static let lock = NSLock()
    private static var startedAt: Date?
    private static var steadyStartedAt: Date?
    private static var offered = 0
    private static var gated = 0
    private static var admitted = 0
    private static var reloaded = 0
    private static var declined = 0
    private static var steadyReloads = 0
    private static var noWidget = 0
    private static var steadyNoWidget = 0
    private static var installedKnown: Bool?

    public static func noteAdmitted(now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        if startedAt == nil { startedAt = now }
        offered += 1
        admitted += 1
        if let started = startedAt, now.timeIntervalSince(started) >= warmup, steadyStartedAt == nil {
            steadyStartedAt = now
        }
    }

    public static func noteGated(now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        if startedAt == nil { startedAt = now }
        offered += 1
        gated += 1
    }

    public static func noteReloaded(now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        reloaded += 1
        if steadyStartedAt != nil { steadyReloads += 1 }
    }

    public static func noteDeclined() {
        lock.lock(); defer { lock.unlock() }
        declined += 1
    }

    public static func noteNoWidget() {
        lock.lock(); defer { lock.unlock() }
        noWidget += 1
        if steadyStartedAt != nil { steadyNoWidget += 1 }
    }

    public static func noteWidgetsInstalled(_ installed: Bool) {
        lock.lock(); defer { lock.unlock() }
        installedKnown = installed
    }

    public static var widgetsInstalled: Bool {
        lock.lock(); defer { lock.unlock() }
        return installedKnown ?? true
    }

    public static func snapshot(now: Date = Date()) -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(
            uptime: startedAt.map { now.timeIntervalSince($0) } ?? 0,
            steady: steadyStartedAt.map { now.timeIntervalSince($0) } ?? 0,
            offered: offered,
            gated: gated,
            admitted: admitted,
            reloaded: reloaded,
            declined: declined,
            noWidget: noWidget,
            steadyReloads: steadyReloads,
            steadyNoWidget: steadyNoWidget
        )
    }

    public static func resetForTest() {
        lock.lock(); defer { lock.unlock() }
        startedAt = nil; steadyStartedAt = nil
        offered = 0; gated = 0; admitted = 0; reloaded = 0; declined = 0; steadyReloads = 0
        noWidget = 0; steadyNoWidget = 0; installedKnown = nil
    }

    public struct Snapshot: Sendable, Equatable {
        public let uptime: TimeInterval
        public let steady: TimeInterval
        public let offered: Int
        public let gated: Int
        public let admitted: Int
        public let reloaded: Int
        public let declined: Int
        public let noWidget: Int
        public let steadyReloads: Int
        public let steadyNoWidget: Int

        private var steadyEnough: Bool { steady >= 5 * 60 }

        public var reloadsPerHour: Double? {
            guard steadyEnough, steady > 0 else { return nil }
            return Double(steadyReloads) * 3600 / steady
        }

        public func render() -> String {
            guard offered > 0 else { return "Widgets:     no publishes this app session" }
            var parts: [String] = ["\(reloaded) reloaded / \(admitted) admitted / \(offered) offered"]
            if let rate = reloadsPerHour {
                parts.append(String(format: "%.1f/h", rate))
            }
            if declined > 0 { parts.append("\(declined) unchanged") }
            if noWidget > 0 { parts.append("\(noWidget) with no widget installed") }
            let mins = Int(uptime / 60)
            let span = steadyEnough
                ? "over \(mins)m"
                : "over \(mins)m, steady \(Int(steady / 60))m of 5m"
            return "Widgets:     " + parts.joined(separator: " · ") + " (\(span))"
        }
    }
}
