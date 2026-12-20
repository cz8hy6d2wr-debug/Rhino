import Foundation

public enum HRDownPacer {

    public struct Config: Equatable, Sendable {

        public var startDeltaBpm: Double

        public var maxDeltaBpm: Double

        public var deltaRampSeconds: Double

        public var hrFloorBpm: Double

        public var recomputeSeconds: Double

        public var calmTargetBpm: Double

        public var maxDurationSeconds: Double

        public init(startDeltaBpm: Double = 3.0,
                    maxDeltaBpm: Double = 8.0,
                    deltaRampSeconds: Double = 120.0,
                    hrFloorBpm: Double = 50.0,
                    recomputeSeconds: Double = 15.0,
                    calmTargetBpm: Double = 60.0,
                    maxDurationSeconds: Double = 180.0) {
            self.startDeltaBpm = startDeltaBpm
            self.maxDeltaBpm = maxDeltaBpm
            self.deltaRampSeconds = deltaRampSeconds
            self.hrFloorBpm = hrFloorBpm
            self.recomputeSeconds = recomputeSeconds
            self.calmTargetBpm = calmTargetBpm
            self.maxDurationSeconds = maxDurationSeconds
        }

        public static let `default` = Config()
    }

    public struct Step: Equatable, Sendable {

        public let intervalMs: Int?

        public let stop: Bool

        public let targetBpm: Double?

        public let stopReason: StopReason?

        public init(intervalMs: Int?, stop: Bool, targetBpm: Double?, stopReason: StopReason?) {
            self.intervalMs = intervalMs; self.stop = stop
            self.targetBpm = targetBpm; self.stopReason = stopReason
        }
    }

    public enum StopReason: String, Equatable, Sendable {

        case settled

        case timeout

        case invalidHR
    }

    public static func next(currentHR: Double, elapsed: Double, config: Config = .default) -> Step {

        guard currentHR.isFinite, currentHR > 0 else {
            return Step(intervalMs: nil, stop: true, targetBpm: nil, stopReason: .invalidHR)
        }
        if elapsed >= config.maxDurationSeconds {
            return Step(intervalMs: nil, stop: true, targetBpm: nil, stopReason: .timeout)
        }
        if currentHR <= config.calmTargetBpm {
            return Step(intervalMs: nil, stop: true, targetBpm: nil, stopReason: .settled)
        }

        let delta = rampedDelta(elapsed: elapsed, config: config)

        var target = currentHR - delta
        if target < config.hrFloorBpm { target = config.hrFloorBpm }
        if target > currentHR { target = currentHR }

        if target > currentHR - 1.0 { target = max(config.hrFloorBpm, currentHR - 1.0) }

        let intervalMs = Int((60_000.0 / target).rounded())
        return Step(intervalMs: intervalMs, stop: false, targetBpm: target, stopReason: nil)
    }

    public static func rampedDelta(elapsed: Double, config: Config = .default) -> Double {
        guard config.deltaRampSeconds > 0 else { return config.maxDeltaBpm }
        let t = min(max(elapsed, 0), config.deltaRampSeconds) / config.deltaRampSeconds
        return config.startDeltaBpm + (config.maxDeltaBpm - config.startDeltaBpm) * t
    }
}
