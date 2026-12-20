import Foundation

public enum BreathPhase: String, Equatable, Sendable {

    case inhale

    case hold

    case exhale

    case textOnly
}

public struct BreathCue: Equatable, Sendable {

    public let offsetMs: Int

    public let phase: BreathPhase

    public let loops: Int

    public let label: String?

    public init(offsetMs: Int, phase: BreathPhase, loops: Int, label: String? = nil) {
        self.offsetMs = offsetMs
        self.phase = phase
        self.loops = loops
        self.label = label
    }
}

public enum BreathPacer {

    public static let inhaleLoops: Int = 1

    public static let exhaleLoops: Int = 2

    public static let defaultInhaleFraction: Double = 0.4

    public static let minBpm: Double = 3.0
    public static let maxBpm: Double = 12.0

    public static func schedule(bpm: Double,
                                inhaleFraction: Double = defaultInhaleFraction,
                                cycles: Int) -> [BreathCue] {
        guard cycles >= 1 else { return [] }
        let safeBpm = min(max(bpm, minBpm), maxBpm)
        let frac = min(max(inhaleFraction, 0.1), 0.9)

        let cycleMs = Int((60_000.0 / safeBpm).rounded())
        let inhaleMs = Int((Double(cycleMs) * frac).rounded())

        var out: [BreathCue] = []
        out.reserveCapacity(cycles * 2)
        for c in 0..<cycles {
            let base = c * cycleMs
            out.append(BreathCue(offsetMs: base, phase: .inhale, loops: inhaleLoops))
            out.append(BreathCue(offsetMs: base + inhaleMs, phase: .exhale, loops: exhaleLoops))
        }
        return out
    }

    public static func sessionDurationMs(bpm: Double, cycles: Int) -> Int {
        guard cycles >= 1 else { return 0 }
        let safeBpm = min(max(bpm, minBpm), maxBpm)
        let cycleMs = Int((60_000.0 / safeBpm).rounded())
        return cycleMs * cycles
    }
}
