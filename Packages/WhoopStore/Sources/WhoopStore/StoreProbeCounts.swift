import Foundation

public struct StoreProbeCounts: Sendable, Equatable {

    public struct Probe: Sendable, Equatable {
        public private(set) var calls = 0

        public private(set) var nanos: UInt64 = 0

        public var seconds: Double { Double(nanos) / 1_000_000_000 }

        mutating func record(nanos elapsed: UInt64) {
            calls += 1
            nanos &+= elapsed
        }
    }

    public var dayOwner = Probe()

    public var ownerHr = Probe()

    public var gravityFp = Probe()

    public init() {}
}

public enum StoreProbeRecorder {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var counts = StoreProbeCounts()

    public enum Probe: Sendable { case dayOwner, ownerHr, gravityFp }

    public static func record(_ probe: Probe, nanos elapsed: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        switch probe {
        case .dayOwner: counts.dayOwner.record(nanos: elapsed)
        case .ownerHr: counts.ownerHr.record(nanos: elapsed)
        case .gravityFp: counts.gravityFp.record(nanos: elapsed)
        }
    }

    public static func take() -> StoreProbeCounts {
        lock.lock()
        defer { lock.unlock() }
        let taken = counts
        counts = StoreProbeCounts()
        return taken
    }
}
