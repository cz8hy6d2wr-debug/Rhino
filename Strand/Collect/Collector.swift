import Foundation
import WhoopProtocol
import WhoopStore
import StrandAnalytics

protocol StoreWriting: AnyObject {
    @discardableResult
    func insert(_ streams: Streams, deviceId: String) async throws
        -> (hr: Int, rr: Int, events: Int, battery: Int,
            spo2: Int, skinTemp: Int, resp: Int, gravity: Int)
    func enqueueRawBatch(_ meta: RawBatchMeta, frames: [[UInt8]]) async throws
}
extension WhoopStore: StoreWriting {}

struct CollectorPolicy {
    var maxFrames: Int
    var maxInterval: TimeInterval

    var maxPreClockFrames: Int
    init(maxFrames: Int, maxInterval: TimeInterval, maxPreClockFrames: Int = 4096) {
        self.maxFrames = maxFrames
        self.maxInterval = maxInterval
        self.maxPreClockFrames = maxPreClockFrames
    }
    static let `default` = CollectorPolicy(maxFrames: 64, maxInterval: 30, maxPreClockFrames: 4096)
}

@MainActor
final class Collector {
    private let store: StoreWriting

    private let concreteStore: WhoopStore?

    var deviceId: String
    private let policy: CollectorPolicy

    private let enableRawCapture: Bool
    private let now: () -> Int

    private var hostReceived = LivePersistTrace.StandardHRHostReceivedTrace()

    var hostReceivedDetail: () -> Bool = { false }
    private let monotonic: () -> TimeInterval

    var clockRef: ClockRef?

    var family: DeviceFamily = .whoop4

    private var rawCapture = RawCaptureWindow()

    private var buffer: [(frame: [UInt8], parsed: ParsedFrame)] = []

    private let log: ((String) -> Void)?

    private let onBanked: ((BankedCounts) -> Void)?

    private var lastStdRrCensusSec: Int = 0
    private var lastRealtimeRrCensusSec: Int = 0

    private var stdInsertFailures = 0
    private var realtimeInsertFailures = 0
    private var lastStdInsertFailureLogMs: Int64 = 0
    private var lastRealtimeInsertFailureLogMs: Int64 = 0

    private var stdHR: [HRSample] = []
    private var stdRR: [RRInterval] = []
    private var stdContact: [WhoopEvent] = []

    private var lastStdContact: StandardHRContact?
    private var batchStartedAt: TimeInterval

    typealias BankedCounts = (hr: Int, rr: Int, events: Int, battery: Int,
                              spo2: Int, skinTemp: Int, resp: Int, gravity: Int)

    init(store: StoreWriting, deviceId: String,
         policy: CollectorPolicy = .default,
         enableRawCapture: Bool = false,
         log: ((String) -> Void)? = nil,
         onBanked: ((BankedCounts) -> Void)? = nil,
         now: @escaping () -> Int = { Int(Date().timeIntervalSince1970) },
         monotonic: @escaping () -> TimeInterval = { Date().timeIntervalSinceReferenceDate }) {
        self.store = store; self.deviceId = deviceId; self.policy = policy
        self.enableRawCapture = enableRawCapture
        self.log = log
        self.onBanked = onBanked
        self.now = now; self.monotonic = monotonic
        self.batchStartedAt = monotonic()
        self.concreteStore = store as? WhoopStore
    }

    func storageStats() async -> (decodedRows: Int, rawBatches: Int, rawBytes: Int)? {
        guard let s = concreteStore else { return nil }
        return try? await s.storageStats()
    }

    func historySensorsCSV(from: Int, to: Int) async -> Data {
        guard let store = concreteStore, from <= to else { return Data("stream,unix_s,v1,v2,v3,v4\n".utf8) }
        let limit = min(max(to - from + 1, 1) * 4, 1_000_000)
        async let hr = try? store.hrSamples(deviceId: deviceId, from: from, to: to, limit: limit)
        async let battery = try? store.batterySamples(deviceId: deviceId, from: from, to: to, limit: limit)
        async let spo2 = try? store.spo2Samples(deviceId: deviceId, from: from, to: to, limit: limit)
        async let temp = try? store.skinTempSamples(deviceId: deviceId, from: from, to: to, limit: limit)
        async let steps = try? store.stepSamples(deviceId: deviceId, from: from, to: to, limit: limit)
        async let resp = try? store.respSamples(deviceId: deviceId, from: from, to: to, limit: limit)
        async let gravity = try? store.gravitySamples(deviceId: deviceId, from: from, to: to, limit: limit)
        var lines = ["stream,unix_s,v1,v2,v3,v4"]
        lines += await (hr ?? []).map { "heart_rate,\($0.ts),\($0.bpm),,," }
        lines += await (battery ?? []).map { "battery,\($0.ts),\($0.soc.map { String($0) } ?? ""),\($0.mv.map { String($0) } ?? ""),," }
        lines += await (spo2 ?? []).map { "spo2_raw,\($0.ts),\($0.red),\($0.ir),," }
        lines += await (temp ?? []).map { "skin_temp_raw,\($0.ts),\($0.raw),\($0.aux1Raw.map { String($0) } ?? ""),\($0.aux2Raw.map { String($0) } ?? "")," }
        lines += await (steps ?? []).map { "steps,\($0.ts),\($0.counter),\($0.activityClass.map { String($0) } ?? ""),," }
        lines += await (resp ?? []).map { "resp_raw,\($0.ts),\($0.raw),,," }
        lines += await (gravity ?? []).map { "gravity,\($0.ts),\($0.x),\($0.y),\($0.z),\($0.dynAccel.map { String($0) } ?? "")" }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    func latestHRSampleTs() async -> Int? {
        guard let s = concreteStore else { return nil }
        return try? await s.latestHRSampleTs(deviceId: deviceId)
    }

    func recentGravity(from: Int, to: Int, limit: Int = 100_000) async -> [GravitySample] {
        guard let s = concreteStore else { return [] }
        return (try? await s.gravitySamples(deviceId: deviceId, from: from, to: to, limit: limit)) ?? []
    }

    @discardableResult
    func prune() async -> Int {
        guard let s = concreteStore else { return 0 }
        return (try? await s.pruneRaw(now: now(),
                                keepWindowSeconds: PrunePolicy.keepWindowSeconds,
                                maxUnsyncedBytes: PrunePolicy.maxUnsyncedBytes)) ?? 0
    }

    func ingest(_ frame: [UInt8]) {
        ingest(frame: frame, parsed: parseFrame(frame, family: family))
    }

    func ingest(frame: [UInt8], parsed: ParsedFrame) {
        #if DEBUG
        assert(parsed == parseFrame(frame, family: family),
               "Collector.ingest: threaded ParsedFrame != fresh parse (#47 parse-once invariant)")
        #endif
        recordGroundTruthImu(frame)
        buffer.append((frame, parsed))

        if clockRef == nil && buffer.count > policy.maxPreClockFrames {
            buffer.removeFirst(buffer.count - policy.maxPreClockFrames)
        }
        guard clockRef != nil else { return }
        if buffer.count >= policy.maxFrames || (monotonic() - batchStartedAt) >= policy.maxInterval {
            Task { @MainActor in await self.flush() }
        }
    }

    func flush() async {
        guard let ref = clockRef, !buffer.isEmpty else { return }

        let batch = buffer
        buffer.removeAll(keepingCapacity: true)

        let frames = batch.map(\.frame)
        let parsed = batch.map(\.parsed)
        let streams = extractStreams(parsed, deviceClockRef: ref.device, wallClockRef: ref.wall,
                                     family: family)

        if !streams.rr.isEmpty {
            let nowSec = now()
            if RrEmissionStats.shouldEmitLiveCensus(lastEmitSec: lastRealtimeRrCensusSec, nowSec: nowSec) {
                lastRealtimeRrCensusSec = nowSec
                let census = RrEmissionStats.compute(streams.rr.map { (ts: $0.ts, rrMs: $0.rrMs) })
                log?(RrEmissionStats.logLine(path: "live-realtime", offered: streams.rr.count,
                                             inserted: nil, census))
            }
        }
        do {
            let inserted = try await store.insert(streams, deviceId: deviceId)
            realtimeInsertFailures = 0
            onBanked?(inserted)
        } catch {

            buffer.insert(contentsOf: batch, at: 0)

            realtimeInsertFailures += 1
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if LivePersistTrace.shouldEmitLiveInsertFailure(lastEmitMs: lastRealtimeInsertFailureLogMs,
                                                            nowMs: nowMs) {
                lastRealtimeInsertFailureLogMs = nowMs
                log?(LivePersistTrace.liveInsertFailedLine(
                    transport: "live-realtime", errorName: String(describing: type(of: error)),
                    message: error.localizedDescription, hrFrames: streams.hr.count,
                    rrFrames: streams.rr.count, consecutiveFailures: realtimeInsertFailures))
            }
            return
        }

        batchStartedAt = monotonic()

        guard enableRawCapture || rawCapture.isActive(at: monotonic()) else { return }
        let wall = now()
        let tsValues = streams.hr.map(\.ts) + streams.rr.map(\.ts)
            + streams.events.map(\.ts) + streams.battery.map(\.ts)
        let meta = RawBatchMeta(
            batchId: UUID().uuidString, deviceId: deviceId, clockRef: ref, capturedAt: wall,
            startTs: tsValues.min() ?? wall, endTs: tsValues.max() ?? wall,
            frameCount: frames.count, byteSize: frames.reduce(0) { $0 + $1.count })
        try? await store.enqueueRawBatch(meta, frames: frames)
    }

    func ingestStandardHR(hr: Int, rr: [Int], contact: StandardHRContact? = nil,
                          family: DeviceFamily? = nil, at ts: Int) {
        let acceptedHR = (30...220).contains(hr) ? 1 : 0
        let acceptedRR = rr.filter { (250...3000).contains($0) }
        if acceptedHR == 1 { stdHR.append(HRSample(ts: ts, bpm: hr)) }
        let source: RRSourceChannel? = family == .whoop5 ? .whoop5Standard
            : (family == .whoop4 ? .whoop4Standard : nil)
        stdRR.append(contentsOf: acceptedRR.map { RRInterval(ts: ts, rrMs: $0, srcChannel: source) })

        if let contact, StandardHRMapping.shouldRecordContact(previous: lastStdContact, current: contact) {
            lastStdContact = contact
            stdContact.append(contentsOf: StandardHRMapping.samples(
                fromHR: hr, rr: [], contact: contact, at: ts
            ).events)
        }

        for line in hostReceived.record(
            .init(hostUnixSeconds: ts,
                  acceptedHRRows: acceptedHR, acceptedRRRows: acceptedRR.count,
                  rejectedHRRows: 1 - acceptedHR, rejectedRRRows: rr.count - acceptedRR.count,
                  pendingHRRows: stdHR.count, pendingRRRows: stdRR.count),
            detailed: hostReceivedDetail()) {
            log?(line)
        }
        if stdHR.count + stdRR.count + stdContact.count >= 30 {
            Task { @MainActor in await self.flushStandardHR(reason: .cadence) }
        }
    }

    func flushStandardHR(reason: LivePersistTrace.StandardHRFlushReason = .explicit) async {

        if reason != .cadence, reason != .explicit {
            for line in hostReceived.close() { log?(line) }
        }
        guard !stdHR.isEmpty || !stdRR.isEmpty || !stdContact.isEmpty else { return }
        let hr = stdHR, rr = stdRR, contact = stdContact
        stdHR.removeAll(keepingCapacity: true)
        stdRR.removeAll(keepingCapacity: true)
        stdContact.removeAll(keepingCapacity: true)
        log?(LivePersistTrace.standardHRFlushAttemptLine(
            reason: reason, offeredHRRows: hr.count, offeredRRRows: rr.count))

        if !rr.isEmpty {
            let nowSec = now()
            if RrEmissionStats.shouldEmitLiveCensus(lastEmitSec: lastStdRrCensusSec, nowSec: nowSec) {
                lastStdRrCensusSec = nowSec
                let census = RrEmissionStats.compute(rr.map { (ts: $0.ts, rrMs: $0.rrMs) })

                log?(RrEmissionStats.logLine(path: "live-standard", offered: rr.count,
                                             inserted: nil, census))
            }
        }
        do {
            let inserted = try await store.insert(Streams(hr: hr, rr: rr, events: contact), deviceId: deviceId)
            stdInsertFailures = 0
            onBanked?(inserted)
            log?(LivePersistTrace.standardHRFlushSucceededLine(
                reason: reason, offeredHRRows: hr.count, offeredRRRows: rr.count,
                insertedHRRows: inserted.hr, insertedRRRows: inserted.rr))
        } catch {
            stdHR.insert(contentsOf: hr, at: 0)
            stdRR.insert(contentsOf: rr, at: 0)
            stdContact.insert(contentsOf: contact, at: 0)
            stdInsertFailures += 1
            log?(LivePersistTrace.standardHRRebufferedForRetryLine(
                reason: reason, attemptedHRRows: hr.count, attemptedRRRows: rr.count,
                pendingHRRows: stdHR.count, pendingRRRows: stdRR.count,
                consecutiveFailures: stdInsertFailures))
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if LivePersistTrace.shouldEmitLiveInsertFailure(lastEmitMs: lastStdInsertFailureLogMs,
                                                            nowMs: nowMs) {
                lastStdInsertFailureLogMs = nowMs
                log?(LivePersistTrace.liveInsertFailedLine(
                    transport: "live-standard", errorName: String(describing: type(of: error)),
                    message: error.localizedDescription, hrFrames: hr.count, rrFrames: rr.count,
                    consecutiveFailures: stdInsertFailures))
            }
        }
    }

    func beginRawCapture(seconds: TimeInterval) {
        rawCapture.open(at: monotonic(), duration: seconds)
    }

    private func recordGroundTruthImu(_ frame: [UInt8]) {
        _ = ImuSessionFileStore.shared.append(deviceId: deviceId, frame: frame,
            receivedAtMs: Int64(Date().timeIntervalSince1970 * 1_000))
    }

    func endRawCapture() async {
        await flush()
        rawCapture.close()
    }
}
