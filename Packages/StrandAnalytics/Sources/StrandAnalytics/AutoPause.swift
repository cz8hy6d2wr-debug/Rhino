import Foundation

public struct AutoPause: Sendable {
    public enum Mode: Sendable {
        case foot, ride

        var stopSpeed: Double { self == .ride ? 1.0 : 0.5 }
        var moveSpeed: Double { self == .ride ? 1.6 : 1.0 }
        var stopSeconds: Double { self == .ride ? 4 : 6 }
        var moveSeconds: Double { 2 }
    }

    public enum Event: Sendable, Equatable { case pause, resume }

    public let mode: Mode
    public private(set) var paused = false
    private var slowSince: Double?
    private var fastSince: Double?
    private var pedometerStopped = false
    private var lastFix: Double?

    public init(mode: Mode) { self.mode = mode }

    public mutating func speed(_ v: Double, at t: Double) -> Event? {
        guard v >= 0, v.isFinite else { return nil }
        lastFix = t
        if paused {
            slowSince = nil
            if v > mode.moveSpeed {
                if fastSince == nil { fastSince = t }
                if t - fastSince! >= mode.moveSeconds { return set(false) }
            } else {
                fastSince = nil
            }
        } else {
            fastSince = nil
            if v < mode.stopSpeed {
                if slowSince == nil { slowSince = t }
                let need = pedometerStopped ? mode.stopSeconds / 2 : mode.stopSeconds
                if t - slowSince! >= need { return set(true) }
            } else {
                slowSince = nil
            }
        }
        return nil
    }

    public mutating func tick(at t: Double) -> Event? {
        guard !paused, let last = lastFix else { return nil }
        let need = pedometerStopped ? mode.stopSeconds / 2 : mode.stopSeconds
        return t - last >= need ? set(true) : nil
    }

    public mutating func pedometer(moving: Bool, at t: Double) -> Event? {
        pedometerStopped = !moving
        if moving && paused { return set(false) }
        return nil
    }

    private mutating func set(_ p: Bool) -> Event {
        paused = p
        slowSince = nil
        fastSince = nil
        return p ? .pause : .resume
    }
}
