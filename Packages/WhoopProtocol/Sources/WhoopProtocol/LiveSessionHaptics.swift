import Foundation

public enum LiveSessionHaptics {

    public enum Signal: Equatable, Sendable {
        case push
        case easeOff
    }

    public static func pulses(for signal: Signal) -> [HapticClock.Pulse] {
        switch signal {
        case .push:
            return trimmed([
                HapticClock.Pulse(durationMs: HapticClock.shortMs, gapMs: HapticClock.intraGapMs),
                HapticClock.Pulse(durationMs: HapticClock.shortMs, gapMs: HapticClock.intraGapMs),
            ])
        case .easeOff:
            return trimmed([
                HapticClock.Pulse(durationMs: HapticClock.longMs, gapMs: HapticClock.intraGapMs),
                HapticClock.Pulse(durationMs: HapticClock.longMs, gapMs: HapticClock.intraGapMs),
                HapticClock.Pulse(durationMs: HapticClock.longMs, gapMs: HapticClock.intraGapMs),
            ])
        }
    }

    private static func trimmed(_ pulses: [HapticClock.Pulse]) -> [HapticClock.Pulse] {
        guard let last = pulses.last else { return pulses }
        var out = pulses
        out[out.count - 1] = HapticClock.Pulse(durationMs: last.durationMs, gapMs: 0)
        return out
    }
}
