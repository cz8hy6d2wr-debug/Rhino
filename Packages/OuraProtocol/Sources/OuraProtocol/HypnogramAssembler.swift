import Foundation

public struct OuraHypnogramBurst: Equatable, Sendable {

    public let records: [OuraHypnogramRecord]

    public init(records: [OuraHypnogramRecord]) {
        self.records = records
    }

    public var totalCodes: Int { records.reduce(0) { $0 + $1.phases.count } }

    public var lastRingTimestamp: UInt32 { records.last?.ringTimestamp ?? 0 }

    public var hasNonMonotonicRingTimes: Bool {
        zip(records, records.dropFirst()).contains { $1.ringTimestamp < $0.ringTimestamp }
    }

    public func codesWithTimes(endUnixSeconds: Int, sleepStartUnixSeconds: Int? = nil, secondsPerCode: Int = 30)
        -> [(phase: OuraSleepPhase, ts: Int)] {
        let phases = records.flatMap(\.phases)
        let n = (phases.lastIndex { !$0.unwritten } ?? -1) + 1
        var out: [(phase: OuraSleepPhase, ts: Int)] = []
        out.reserveCapacity(n)
        for (j, phase) in phases.prefix(n).enumerated() {
            out.append((phase, endUnixSeconds - (n - j) * secondsPerCode))
        }

        let written = out.filter { !$0.phase.unwritten }
        guard let start = sleepStartUnixSeconds else { return written }
        let clipped = written.filter { $0.ts >= start }
        return clipped.isEmpty ? written : clipped
    }
}

public struct OuraHypnogramRecord: Equatable, Sendable {
    public let ringTimestamp: UInt32
    public let phases: [OuraSleepPhase]
    public init(ringTimestamp: UInt32, phases: [OuraSleepPhase]) {
        self.ringTimestamp = ringTimestamp
        self.phases = phases
    }
}

public final class OuraHypnogramAssembler {

    public let burstGapTicks: UInt32
    private var current: [OuraHypnogramRecord] = []

    public init(burstGapTicks: UInt32 = 600) {
        self.burstGapTicks = burstGapTicks
    }

    public func feed(ringTimestamp: UInt32, phases: [OuraSleepPhase]) -> OuraHypnogramBurst? {
        guard !phases.isEmpty else { return nil }
        let record = OuraHypnogramRecord(ringTimestamp: ringTimestamp, phases: phases)
        if let last = current.last {
            let gap = ringTimestamp >= last.ringTimestamp
                ? ringTimestamp - last.ringTimestamp
                : last.ringTimestamp - ringTimestamp
            if gap > burstGapTicks {
                let done = OuraHypnogramBurst(records: current)
                current = [record]
                return done
            }
        }
        current.append(record)
        return nil
    }

    public func flush() -> OuraHypnogramBurst? {
        guard !current.isEmpty else { return nil }
        let done = OuraHypnogramBurst(records: current)
        current = []
        return done
    }

    public func reset() {
        current = []
    }

    public var pendingRecordCount: Int { current.count }
}
