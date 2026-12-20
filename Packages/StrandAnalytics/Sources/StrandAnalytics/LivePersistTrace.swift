import Foundation

public enum StandardHRLifecycleFlush {
    public enum Event {
        case background
        case termination
    }

    public static func run(
        event: Event,
        flush: (LivePersistTrace.StandardHRFlushReason) async -> Void
    ) async {
        switch event {
        case .background:
            await flush(.background)
        case .termination:
            await flush(.termination)
        }
    }
}

public enum LivePersistTrace {

    public enum StandardHRFlushReason: String {
        case cadence
        case disconnect
        case background
        case termination
        case explicit
    }

    public static func standardHRHostReceivedLine(
        hostUnixSeconds: Int,
        acceptedHRRows: Int, acceptedRRRows: Int,
        rejectedHRRows: Int, rejectedRRRows: Int,
        pendingHRRows: Int, pendingRRRows: Int
    ) -> String {
        "standard-hr transport host-received hostUnixSec=\(hostUnixSeconds)"
            + " acceptedHRRows=\(acceptedHRRows) acceptedRRRows=\(acceptedRRRows)"
            + " rejectedHRRows=\(rejectedHRRows) rejectedRRRows=\(rejectedRRRows)"
            + " pendingHRRows=\(pendingHRRows) pendingRRRows=\(pendingRRRows)"
    }

    public struct StandardHRHostReceivedTrace: Sendable {

        public struct Sample: Sendable, Equatable {
            public var hostUnixSeconds: Int
            public var acceptedHRRows: Int
            public var acceptedRRRows: Int
            public var rejectedHRRows: Int
            public var rejectedRRRows: Int
            public var pendingHRRows: Int
            public var pendingRRRows: Int

            public init(hostUnixSeconds: Int, acceptedHRRows: Int, acceptedRRRows: Int,
                        rejectedHRRows: Int, rejectedRRRows: Int,
                        pendingHRRows: Int, pendingRRRows: Int) {
                self.hostUnixSeconds = hostUnixSeconds
                self.acceptedHRRows = acceptedHRRows
                self.acceptedRRRows = acceptedRRRows
                self.rejectedHRRows = rejectedHRRows
                self.rejectedRRRows = rejectedRRRows
                self.pendingHRRows = pendingHRRows
                self.pendingRRRows = pendingRRRows
            }
        }

        private var firstSecond: Int?
        private var lastSecond = 0
        private var samples = 0
        private var acceptedHR = 0
        private var acceptedRR = 0
        private var rejectedHR = 0
        private var rejectedRR = 0
        private var pendingHR = 0
        private var pendingRR = 0
        private var widestGap = 0

        public init() {}

        public mutating func record(_ sample: Sample, detailed: Bool) -> [String] {
            var lines: [String] = []
            if let first = firstSecond,

               sample.hostUnixSeconds - first >= 60 || sample.hostUnixSeconds < first {

                if let summary = summaryLine() { lines.append(summary) }
                let previousLast = lastSecond
                let forwards = sample.hostUnixSeconds >= previousLast
                reset()

                if forwards { widestGap = sample.hostUnixSeconds - previousLast }
            }
            if firstSecond == nil {
                firstSecond = sample.hostUnixSeconds
            } else {
                widestGap = max(widestGap, sample.hostUnixSeconds - lastSecond)
            }
            lastSecond = sample.hostUnixSeconds
            samples += 1
            acceptedHR += sample.acceptedHRRows
            acceptedRR += sample.acceptedRRRows
            rejectedHR += sample.rejectedHRRows
            rejectedRR += sample.rejectedRRRows
            pendingHR = sample.pendingHRRows
            pendingRR = sample.pendingRRRows
            if detailed || sample.rejectedHRRows > 0 || sample.rejectedRRRows > 0 {
                lines.append(standardHRHostReceivedLine(
                    hostUnixSeconds: sample.hostUnixSeconds,
                    acceptedHRRows: sample.acceptedHRRows, acceptedRRRows: sample.acceptedRRRows,
                    rejectedHRRows: sample.rejectedHRRows, rejectedRRRows: sample.rejectedRRRows,
                    pendingHRRows: sample.pendingHRRows, pendingRRRows: sample.pendingRRRows))
            }
            return lines
        }

        public mutating func close() -> [String] {
            guard let summary = summaryLine() else { return [] }
            reset()
            return [summary]
        }

        private func summaryLine() -> String? {
            guard let first = firstSecond, samples > 0 else { return nil }
            return "standard-hr transport host-received summary"
                + " windowSec=\(lastSecond - first) samples=\(samples) gapMaxSec=\(widestGap)"
                + " acceptedHRRows=\(acceptedHR) acceptedRRRows=\(acceptedRR)"
                + " rejectedHRRows=\(rejectedHR) rejectedRRRows=\(rejectedRR)"
                + " pendingHRRows=\(pendingHR) pendingRRRows=\(pendingRR)"
        }

        private mutating func reset() {
            firstSecond = nil
            lastSecond = 0
            samples = 0
            acceptedHR = 0; acceptedRR = 0
            rejectedHR = 0; rejectedRR = 0
            pendingHR = 0; pendingRR = 0
            widestGap = 0
        }
    }

    public static func standardHRFlushAttemptLine(
        reason: StandardHRFlushReason, offeredHRRows: Int, offeredRRRows: Int
    ) -> String {
        "standard-hr transport flush-attempt reason=\(reason.rawValue)"
            + " offeredHRRows=\(offeredHRRows) offeredRRRows=\(offeredRRRows)"
    }

    public static func standardHRFlushSucceededLine(
        reason: StandardHRFlushReason, offeredHRRows: Int, offeredRRRows: Int,
        insertedHRRows: Int, insertedRRRows: Int
    ) -> String {
        "standard-hr transport flush-succeeded reason=\(reason.rawValue)"
            + " offeredHRRows=\(offeredHRRows) offeredRRRows=\(offeredRRRows)"
            + " insertedHRRows=\(insertedHRRows) insertedRRRows=\(insertedRRRows)"
    }

    public static func standardHRRebufferedForRetryLine(
        reason: StandardHRFlushReason, attemptedHRRows: Int, attemptedRRRows: Int,
        pendingHRRows: Int, pendingRRRows: Int, consecutiveFailures: Int
    ) -> String {
        "standard-hr transport rebuffered-for-retry reason=\(reason.rawValue)"
            + " attemptedHRRows=\(attemptedHRRows) attemptedRRRows=\(attemptedRRRows)"
            + " pendingHRRows=\(pendingHRRows) pendingRRRows=\(pendingRRRows)"
            + " consecutiveFailures=\(consecutiveFailures)"
    }

    public static func liveInsertFailedLine(
        transport: String,
        errorName: String,
        message: String?,
        hrFrames: Int,
        rrFrames: Int,
        consecutiveFailures: Int
    ) -> String {

        let detail = message.flatMap { m -> String? in
            let trimmed = m.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : ": " + String(m.prefix(200))
        } ?? ""
        let run = consecutiveFailures >= 2
            ? " \(consecutiveFailures) consecutive failures — these rows are not landing and the re-buffer is"
                + " not recovering them."
            : " Re-buffered for the next cadence."
        return "Live persist FAILED on \(transport) — \(errorName)\(detail) (hr=\(hrFrames) rr=\(rrFrames))."
            + run
    }

    public static func shouldEmitLiveInsertFailure(
        lastEmitMs: Int64,
        nowMs: Int64,
        minGapMs: Int64 = 60_000
    ) -> Bool {
        lastEmitMs <= 0 || nowMs < lastEmitMs || nowMs - lastEmitMs >= minGapMs
    }
}
