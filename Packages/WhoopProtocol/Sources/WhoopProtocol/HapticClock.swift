import Foundation

public enum HapticClock {

    public struct Pulse: Equatable {
        public let durationMs: Int
        public let gapMs: Int
        public init(durationMs: Int, gapMs: Int) {
            self.durationMs = durationMs
            self.gapMs = gapMs
        }

        public var isLong: Bool { durationMs >= HapticClock.longMs }
    }

    static let longMs = 550
    static let shortMs = 200
    static let intraGapMs = 450
    static let groupGapMs = 900
    static let blockGapMs = 1500

    public static func pulses(hour: Int, minute: Int, is24h: Bool) -> [Pulse] {

        let h24 = min(max(hour, 0), 23)
        let m = min(max(minute, 0), 59)
        let displayHour = is24h ? h24 : twelveHour(h24)

        let hourTens = displayHour / 10
        let hourUnits = displayHour % 10
        let minTens = m / 10
        let minUnits = m % 10

        var out: [Pulse] = []

        appendGroup(&out, count: hourTens, durationMs: longMs)
        closeGroup(&out, with: groupGapMs)
        appendGroup(&out, count: hourUnits, durationMs: shortMs)

        closeGroup(&out, with: blockGapMs)

        appendGroup(&out, count: minTens, durationMs: longMs)
        closeGroup(&out, with: groupGapMs)
        appendGroup(&out, count: minUnits, durationMs: shortMs)

        if let last = out.last {
            out[out.count - 1] = Pulse(durationMs: last.durationMs, gapMs: 0)
        }
        return out
    }

    static func twelveHour(_ h24: Int) -> Int {
        let h = h24 % 12
        return h == 0 ? 12 : h
    }

    private static func appendGroup(_ out: inout [Pulse], count: Int, durationMs: Int) {
        guard count > 0 else { return }
        for _ in 0..<count {
            out.append(Pulse(durationMs: durationMs, gapMs: intraGapMs))
        }
    }

    private static func closeGroup(_ out: inout [Pulse], with gapMs: Int) {
        guard let last = out.last else { return }
        out[out.count - 1] = Pulse(durationMs: last.durationMs, gapMs: max(last.gapMs, gapMs))
    }
}
