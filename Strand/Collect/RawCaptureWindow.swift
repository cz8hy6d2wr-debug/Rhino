import Foundation

struct RawCaptureWindow {
    static let minSeconds: TimeInterval = 1

    static let maxSeconds: TimeInterval = 24 * 60 * 60
    static func clamp(_ s: TimeInterval) -> TimeInterval { min(max(s, minSeconds), maxSeconds) }

    private var deadline: TimeInterval?

    func isActive(at t: TimeInterval) -> Bool { if let d = deadline { return t <= d } else { return false } }
    mutating func open(at t: TimeInterval, duration: TimeInterval) { deadline = t + Self.clamp(duration) }
    mutating func close() { deadline = nil }
}
