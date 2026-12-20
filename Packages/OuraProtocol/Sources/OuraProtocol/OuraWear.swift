import Foundation

public enum OuraWearState: String, Sendable, Codable, CaseIterable {
    case worn
    case charging
    case off
    case unknown
}

public enum OuraWear {

    public static func isChargerStart(_ s: OuraState) -> Bool {
        let t = (s.text ?? "").lowercased()
        return (t.contains("chg") || t.contains("charg")) && (t.contains("detect") || t.contains("start"))
    }

    public static func isChargerStop(_ s: OuraState) -> Bool {
        let t = (s.text ?? "").lowercased()
        return (t.contains("chg") || t.contains("charg"))
            && (t.contains("stop") || t.contains("end") || t.contains("done") || t.contains("remov"))
    }
}

public final class OuraWearTracker {
    public private(set) var current: OuraWearState = .unknown

    public init() {}

    public func note(state: OuraState) {
        if OuraWear.isChargerStart(state) { current = .charging }
        else if OuraWear.isChargerStop(state) { current = .off }
    }

    public func notePulse() { current = .worn }

    public func noteLivePulseTimeout() {
        if current == .worn { current = .off }
    }

    public func reset() { current = .unknown }
}
