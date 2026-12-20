import Foundation

public enum PrimarySessionRestingHR {

    public struct Session: Sendable, Equatable {
        public let durationSec: Double
        public let bpm: [Int]
        public init(durationSec: Double, bpm: [Int]) {
            self.durationSec = durationSec
            self.bpm = bpm
        }
    }

    public static let defaultValidBpm: ClosedRange<Int> = 30...220

    public static let defaultMinValidSamples = 30

    public static func meanHR(sessions: [Session],
                              validBpm: ClosedRange<Int> = defaultValidBpm,
                              minValidSamples: Int = defaultMinValidSamples) -> Double? {

        guard let primary = sessions.max(by: { $0.durationSec < $1.durationSec }) else { return nil }
        let valid = primary.bpm.filter { validBpm.contains($0) }
        guard valid.count >= minValidSamples else { return nil }
        return Double(valid.reduce(0, +)) / Double(valid.count)
    }

    public struct Coverage: Sendable, Equatable, Codable {

        public let validSamples: Int

        public let durationSec: Double
        public init(validSamples: Int, durationSec: Double) {
            self.validSamples = validSamples
            self.durationSec = durationSec
        }
    }

    public static func coverage(sessions: [Session],
                                validBpm: ClosedRange<Int> = defaultValidBpm,
                                minValidSamples: Int = defaultMinValidSamples) -> Coverage? {
        guard let primary = sessions.max(by: { $0.durationSec < $1.durationSec }) else { return nil }
        let valid = primary.bpm.filter { validBpm.contains($0) }
        guard valid.count >= minValidSamples else { return nil }
        return Coverage(validSamples: valid.count, durationSec: primary.durationSec)
    }
}
