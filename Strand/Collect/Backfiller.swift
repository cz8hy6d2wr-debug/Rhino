import Foundation
import WhoopProtocol
import WhoopStore
import StrandAnalytics

protocol BackfillStoreWriting: AnyObject {
    @discardableResult
    func insert(_ streams: Streams, deviceId: String) async throws
        -> (hr: Int, rr: Int, events: Int, battery: Int,
            spo2: Int, skinTemp: Int, resp: Int, gravity: Int)
    func enqueueRawBatch(_ meta: RawBatchMeta, frames: [[UInt8]]) async throws
    func setCursor(_ name: String, _ value: Int) async throws
    func cursor(_ name: String) async throws -> Int?
}

extension WhoopStore: BackfillStoreWriting {}

@MainActor
final class Backfiller {

    typealias Extractor = ([ParsedFrame], Int, Int, DeviceFamily, Int?, Int?) -> Streams

    private let store: BackfillStoreWriting

    var deviceId: String

    private let ackTrim: (_ trim: UInt32, _ endData: [UInt8]) -> Void

    private let onBankedOffload: (_ counts: (hr: Int, rr: Int, events: Int, battery: Int,
                                             spo2: Int, skinTemp: Int, resp: Int, gravity: Int)) -> Void
    private let extract: Extractor

    private let enableRawCapture: Bool

    var clockRef: ClockRef?

    var sessionOldestUnix: Int?
    var sessionNewestUnix: Int?

    private(set) var isBackfilling = false

    private var chunk: [[UInt8]] = []

    private var chunkOpen = false

    private var session = 0

    public var storeReplaced: () -> Bool = { false }

    private(set) var family: DeviceFamily = .whoop4

    private let log: ((String) -> Void)?

    private var loggedUnmappedVersions: Set<Int> = []

    private(set) var rejectHexBudget = Backfiller.rejectHexDumpBudget

    private var rejectFramesSeen = 0
    private var rejectHexSuppressedNoted = false

    private(set) var sessionRrOffered = 0
    private(set) var sessionRrInserted = 0
    private(set) var sessionRrSumMs = 0
    private(set) var sessionRrMinTs: Int?
    private(set) var sessionRrMaxTs: Int?
    private(set) var sessionRrHist = [0, 0, 0, 0]
    private(set) var sessionRrGapHist = [0, 0, 0, 0, 0, 0, 0, 0]
    private(set) var sessionRrFill = [0, 0, 0, 0]

    private(set) var sessionRowsPersisted = 0

    private(set) var continuedAfterRows = false

    private(set) var strapOffWrist = false

    private(set) var persistStalled = false
    private(set) var sessionMotionRows = 0

    private(set) var sessionSkinTempRows = 0
    private(set) var sessionNightKeys: Set<Int> = []
    var sessionNights: Int { sessionNightKeys.count }

    private(set) var sessionClockDevice: Int?
    private(set) var sessionClockWall: Int?
    private(set) var sessionUsedIdentityRef = false

    private var chunkIndex = 0

    private var loggedNoCursor = false

    var sawNoFlashCursor: Bool { loggedNoCursor }

    private var loggedFutureRtc = false

    private(set) var sessionDroppedImplausible = 0

    private(set) var sessionUnhandledPacketTypes: [String: Int] = [:]

    private(set) var sessionDynAccel = Streams.DynAccelDiag()

    private(set) var lastAckedTrim: UInt32?

    static let rejectHexDumpBudget = 24

    static func unmappedTypeDumpLine(typeName: String, frames: [[UInt8]],
                                     typeNames: [String]) -> String? {
        guard let raw = zip(frames, typeNames).first(where: { $0.1 == typeName })?.0 else { return nil }
        let hex = raw.map { String(format: "%02x", $0) }.joined()
        return "Backfill: unmapped type \(typeName) first frame \(raw.count)B: \(hex)"
    }

    static func hexDumpAllowance(_ rejectedCount: Int, _ budgetRemaining: Int,
                                 perChunkCap: Int = 8) -> Int {
        max(0, min(rejectedCount, perChunkCap, budgetRemaining))
    }

    private var loggedLayoutVersions: Set<Int> = []

    private var spo2Dumped = 0

    private var spo2DumpedByVersion: [Int: Int] = [:]

    private var spo2Examined = 0

    private let rejectedSink: ((_ frames: [[UInt8]], _ trim: UInt32, _ family: DeviceFamily) async -> Bool)?

    private let onChunk: ((_ decoded: Bool, _ console: Bool) -> Void)?

    private let connectionActive: () -> Bool
    private let connectionLog: ((String) -> Void)?

    private let firmwareLayout: ((Int) -> Void)?

    init(store: BackfillStoreWriting,
         deviceId: String,
         ackTrim: @escaping (_ trim: UInt32, _ endData: [UInt8]) -> Void,
         onBankedOffload: @escaping (_ counts: (hr: Int, rr: Int, events: Int, battery: Int,
                                                spo2: Int, skinTemp: Int, resp: Int,
                                                gravity: Int)) -> Void = { _ in },
         enableRawCapture: Bool = false,
         log: ((String) -> Void)? = nil,
         rejectedSink: ((_ frames: [[UInt8]], _ trim: UInt32, _ family: DeviceFamily) async -> Bool)? = nil,
         onChunk: ((_ decoded: Bool, _ console: Bool) -> Void)? = nil,
         connectionActive: @escaping () -> Bool = { false },
         connectionLog: ((String) -> Void)? = nil,
         firmwareLayout: ((Int) -> Void)? = nil,

        extract: @escaping Extractor = { extractHistoricalStreams($0, deviceClockRef: $1, wallClockRef: $2,
                                                                    family: $3,
                                                                    sessionOldestUnix: $4, sessionNewestUnix: $5,
                                                                    subLagInterp: PuffinExperiment.ppgHrSubLagInterpEnabled) }) {
        self.store = store
        self.deviceId = deviceId
        self.ackTrim = ackTrim
        self.onBankedOffload = onBankedOffload
        self.enableRawCapture = enableRawCapture
        self.log = log
        self.rejectedSink = rejectedSink
        self.onChunk = onChunk
        self.connectionActive = connectionActive
        self.connectionLog = connectionLog
        self.firmwareLayout = firmwareLayout
        self.extract = extract
    }

    private func emitConnection(_ build: @autoclosure () -> String) {
        guard connectionActive(), let connectionLog else { return }
        connectionLog(build())
    }

    func begin(family: DeviceFamily, continuedAfterRows: Bool = false, strapOffWrist: Bool = false) {
        self.family = family
        self.continuedAfterRows = continuedAfterRows
        self.strapOffWrist = strapOffWrist
        isBackfilling = true
        session &+= 1
        persistStalled = false
        chunk.removeAll(keepingCapacity: true)
        chunkOpen = true
        sessionRowsPersisted = 0
        sessionRrOffered = 0
        sessionRrInserted = 0
        sessionRrSumMs = 0
        sessionRrMinTs = nil
        sessionRrMaxTs = nil
        sessionRrHist = [0, 0, 0, 0]
        sessionRrGapHist = [0, 0, 0, 0, 0, 0, 0, 0]
        sessionRrFill = [0, 0, 0, 0]
        sessionMotionRows = 0
        sessionSkinTempRows = 0
        sessionNightKeys.removeAll(keepingCapacity: true)
        sessionClockDevice = nil
        sessionClockWall = nil
        sessionUsedIdentityRef = false
        chunkIndex = 0
        loggedNoCursor = false
        loggedFutureRtc = false
        sessionDroppedImplausible = 0
        sessionUnhandledPacketTypes = [:]
        sessionDynAccel = Streams.DynAccelDiag()
        loggedLayoutVersions.removeAll(keepingCapacity: true)
        spo2Dumped = 0
        spo2DumpedByVersion = [:]
        spo2Examined = 0

        sessionOldestUnix = nil
        sessionNewestUnix = nil
    }

    func ingest(_ frame: [UInt8]) async {
        switch classifyHistoricalMeta(parseFrame(frame, family: family)) {
        case .start:
            isBackfilling = true
            chunk.removeAll(keepingCapacity: true)
            chunkOpen = true
        case .end(let unix, let trim):
            await finishChunk(unix: unix, trim: trim, endFrame: frame)
        case .complete:
            isBackfilling = false
            chunk.removeAll(keepingCapacity: true)
            chunkOpen = false
        case .other:
            if chunkOpen { chunk.append(frame) }
        }
    }

    static func endData(from frame: [UInt8], family: DeviceFamily) -> [UInt8]? {

        let start = family == .whoop5 ? 21 : 17
        guard frame.count >= start + 8 else { return nil }
        return Array(frame[start..<(start + 8)])
    }

    nonisolated static func chunkTally(
        counts: (hr: Int, rr: Int, events: Int, battery: Int, spo2: Int, skinTemp: Int, resp: Int, gravity: Int),
        timestamps: [Int]
    ) -> (rows: Int, motion: Int, nights: Set<Int>) {
        let rows = counts.hr + counts.rr + counts.spo2 + counts.skinTemp + counts.resp + counts.gravity
        return (rows, counts.gravity, Set(timestamps.map { $0 / 86400 }))
    }

    nonisolated static func sessionSummaryLine(rows: Int, motion: Int, skinTemp: Int, nights: Int) -> String? {
        guard rows > 0 else { return nil }
        return "Backfill: session persisted \(rows) rows (\(motion) with motion, \(skinTemp) skin-temp) across \(nights) night(s)."
    }

    func sessionRrEmissionLine() -> String? {
        guard sessionRrOffered > 0, let lo = sessionRrMinTs, let hi = sessionRrMaxTs else { return nil }
        let span = max(hi - lo + 1, 1)
        let ratio = Double(sessionRrSumMs) / 1000.0 / Double(span)
        let r = RrEmissionStats.Result(secondsWithRr: sessionRrHist.reduce(0, +),
                                       intervals: sessionRrOffered, sumRrMs: sessionRrSumMs,
                                       spanSec: span, ratio: ratio, perSecond: sessionRrHist,
                                       gapHist: sessionRrGapHist, fill: sessionRrFill)
        return RrEmissionStats.logLine(path: "historical", offered: sessionRrOffered,
                                       inserted: sessionRrInserted, r)
    }

    nonisolated static func sessionClockDiagLine(nightKeys: Set<Int>,
                                                 device: Int?, wall: Int?, usedIdentityRef: Bool,
                                                 family: DeviceFamily) -> String? {
        guard let lo = nightKeys.min(), let hi = nightKeys.max() else { return nil }
        let day: (Int) -> String = { key in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            f.timeZone = TimeZone(identifier: "UTC")
            return f.string(from: Date(timeIntervalSince1970: Double(key) * 86_400))
        }
        let range = lo == hi ? day(lo) : "\(day(lo))…\(day(hi))"
        var line = "Backfill: rows landed on \(range)"
        if let device, let wall {
            let offset = wall - device
            let days = offset / 86_400
            if usedIdentityRef && family == .whoop5 {

                line += " · clock ref: identity - correct for 5/MG (records carry real-unix timestamps, no correlation needed)"
            } else if usedIdentityRef {
                line += " · clock ref: IDENTITY fallback (no clock correlation at decode) - stale-record correction OFF"
            } else if abs(offset) > 86_400 {
                line += " · strap clock \(days >= 0 ? "\(days)d behind" : "\(-days)d ahead") wall - correction engaged"
            } else {
                line += " · clock ref in sync"
            }
        }
        return line
    }

    nonisolated static func noCursorLine(rowsPersisted: Int, continuedAfterRows: Bool = false,
                                                strapOffWrist: Bool = false) -> String {
        if rowsPersisted > 0 {
            return "Backfill: reached the end of available history (trim=0xFFFFFFFF) - caught up after persisting \(rowsPersisted) row(s) this run. Nothing more to offload."
        }

        if continuedAfterRows {
            return "Backfill: reached the end of available history (trim=0xFFFFFFFF) - caught up; the strap handed over its banked history earlier this sync. Nothing more to offload."
        }
        if strapOffWrist {
            return "Backfill: no history to offload (trim=0xFFFFFFFF) and the strap's last wrist event was WRIST_OFF - an off-wrist strap may have nothing new to bank, so this is not read as a clock or charge state."
        }
        return "Backfill: strap reported no flash cursor (trim=0xFFFFFFFF) - it has no banked history to offload. This is a clock/charge state on the strap, not a decode problem; fully charge it and reconnect so it starts banking."
    }

    nonisolated static let futureRtcToleranceSeconds = 86_400

    nonisolated static func isCorruptFutureRtc(endUnix: Int, wallNowUnix: Int) -> Bool {
        endUnix > wallNowUnix + futureRtcToleranceSeconds
    }

    nonisolated static func futureRtcLine(endUnix: Int, wallNowUnix: Int) -> String {
        let aheadDays = max(0, (endUnix - wallNowUnix)) / 86_400
        return "Backfill: the strap reported a record dated about \(aheadDays) day(s) in the FUTURE - its clock (RTC) is corrupt, not a NOOP problem. Those records can't be filed onto the right day. Fully charge the strap to 100% and reconnect so it re-syncs its clock; if it persists, forget and re-pair the strap."
    }

    nonisolated static let staleRecordToleranceSeconds = 2 * 86_400

    nonisolated static func isStaleNewestRecord(newestUnix: Int?, wallNowUnix: Int) -> Bool {
        guard let newestUnix, newestUnix > 0 else { return false }
        return newestUnix <= wallNowUnix - staleRecordToleranceSeconds
    }

    nonisolated static func staleRecordLine(newestUnix: Int, wallNowUnix: Int) -> String {
        let ageDays = max(0, wallNowUnix - newestUnix) / 86_400
        return "Backfill: this sync banked nothing and the strap's newest stored record is about \(ageDays) day(s) old. If you have worn it since then, it has stopped saving history to its flash. NOOP already re-sends the clock on every connect, so charging alone may not be enough: charge to 100% and reconnect, then use Restart strap in Devices, and if that does not help forget and re-pair. If the official WHOOP app is also missing these days, the strap is the cause and not NOOP."
    }

    nonisolated static func staleRecordBanner(newestUnix: Int, wallNowUnix: Int) -> String {
        let ageDays = max(0, wallNowUnix - newestUnix) / 86_400
        return "Synced, but your strap handed over no stored history, and its newest saved record is about \(ageDays) day(s) old. If you have been wearing it since then, it has stopped saving to flash. Charge it to 100% and reconnect; NOOP already re-sets its clock every connect, so if that does not help, try Restart strap in Devices, then forget and re-pair. If the official WHOOP app is missing these days too, the strap is the cause and not NOOP."
    }

    nonisolated static let noSensorRecordsBanner =
        "Synced, but your strap handed over no sensor records - only its diagnostic output. The strap's flash cursor is valid and advancing, so this is not a clock problem; it points at the sensor front-end or power state. If this persists across reconnects, please share a strap log so the cause can be identified."

    nonisolated static let noFlashCursorBanner =
        "Synced, but your strap had no stored history to hand over - only its diagnostic output. This usually means its clock has lost sync, so it isn't saving data to flash. Fully charge it to 100%, then reconnect, and it should start banking again."

    private struct DecodedChunk {
        let parsed: [ParsedFrame]
        let decoded: Streams
        let rejected: [[UInt8]]
    }

    private func finishChunk(unix: UInt32, trim: UInt32, endFrame: [UInt8]) async {
        guard let endData = Backfiller.endData(from: endFrame, family: family) else { return }
        let token = session

        if storeReplaced() {
            if !persistStalled {
                log?("Backfill: the database was replaced by a restore — NOT acking trim=\(trim); quit and reopen NOOP so the strap re-sends this history.")
            }
            persistStalled = true
            chunk.removeAll(keepingCapacity: true)
            return
        }

        if trim != 0xFFFFFFFF, !loggedFutureRtc {
            let wallNow = Int(Date().timeIntervalSince1970)
            if Backfiller.isCorruptFutureRtc(endUnix: Int(unix), wallNowUnix: wallNow) {
                loggedFutureRtc = true
                log?(Backfiller.futureRtcLine(endUnix: Int(unix), wallNowUnix: wallNow))
            }
        }

        let frames = chunk
        chunk.removeAll(keepingCapacity: true)

        if !frames.isEmpty {

            let ref = clockRef ?? { let now = Int(Date().timeIntervalSince1970); return ClockRef(device: now, wall: now) }()

            if sessionClockDevice == nil {
                sessionClockDevice = ref.device
                sessionClockWall = ref.wall
                sessionUsedIdentityRef = (clockRef == nil)
            }

            let fam = family
            let dev = ref.device, wall = ref.wall
            let oldest = sessionOldestUnix, newest = sessionNewestUnix
            let extractFn = extract
            let d = await Task.detached(priority: .utility) { () -> DecodedChunk in
                let parsed = frames.map { parseFrame($0, family: fam) }
                let decoded = extractFn(parsed, dev, wall, fam, oldest, newest)
                let rejected = rejectedHistoricalRecords(frames, family: fam)
                return DecodedChunk(parsed: parsed, decoded: decoded, rejected: rejected)
            }.value
            if outlived(token, trim: trim, stored: false) { return }
            let parsed = d.parsed

            chunkIndex += 1
            if let l = ChunkClockDiag.line(chunk: chunkIndex,
                                           deviceClockRef: ref.device,
                                           wallClockRef: ref.wall,
                                           rrTimestamps: d.decoded.rr.map(\.ts)) {
                log?(l)
            }

            if let v = parsed.lazy.compactMap({ $0.parsed["hist_version"]?.intValue }).first,
               loggedLayoutVersions.insert(v).inserted {
                log?("Backfill: historical records use layout v\(v)")

                firmwareLayout?(v)

                emitConnection({
                    let decodable = parsed.contains {
                        $0.parsed["heart_rate"] != nil || $0.parsed["gravity_x"] != nil
                            || $0.parsed["ppg_waveform"] != nil
                    }
                    return ConnectionTrace.firmwareLine(version: v, decodable: decodable)
                }())
            }

            if spo2Dumped < Spo2ReTrace.maxSamples, spo2Examined < Spo2ReTrace.maxExamined,
               connectionActive(), let connectionLog {
                for (raw, p) in zip(frames, parsed) where spo2Dumped < Spo2ReTrace.maxSamples {
                    if spo2Examined >= Spo2ReTrace.maxExamined { break }
                    spo2Examined += 1
                    guard let unix = p.parsed["unix"]?.intValue else { continue }

                    let ver = p.parsed["hist_version"]?.intValue ?? -1
                    let dumpedForVer = spo2DumpedByVersion[ver] ?? 0
                    if dumpedForVer >= Spo2ReTrace.maxPerVersion { continue }
                    connectionLog(Spo2ReTrace.recordLine(
                        frame: raw,
                        version: p.parsed["hist_version"]?.intValue,
                        unix: unix,
                        red: p.parsed["spo2_red"]?.intValue,
                        ir: p.parsed["spo2_ir"]?.intValue,
                        skinRaw: p.parsed["skin_temp_raw"]?.intValue))
                    spo2DumpedByVersion[ver] = dumpedForVer + 1
                    spo2Dumped += 1
                }
            }

            var signalByVersion: [Int: Bool] = [:]
            for p in parsed {
                guard let v = p.parsed["hist_version"]?.intValue else { continue }
                let carries = p.parsed["heart_rate"] != nil
                    || p.parsed["gravity_x"] != nil
                    || p.parsed["ppg_waveform"] != nil
                signalByVersion[v] = (signalByVersion[v] ?? false) || carries
            }
            for (v, carriesSignal) in signalByVersion.sorted(by: { $0.key < $1.key }) {
                guard !loggedUnmappedVersions.contains(v) else { continue }
                let support = historicalLayoutSupport(
                    version: v, family: family,
                    hasHeartRate: carriesSignal, hasGravity: false, hasPpgWaveform: false)
                guard support != .supported else { continue }
                loggedUnmappedVersions.insert(v)
                switch support {
                case .unmapped:
                    log?("Historical records use firmware layout v\(v), which NOOP doesn't decode yet: those records carry no heart rate or motion, so any night made only of them can't be staged from the strap. A strap emitting a mix of layouts still stages the nights it can. Please report this (issue #1992).")
                case .decodesWithoutNamedSignal:
                    log?("Historical records use firmware layout v\(v). NOOP decodes it, but these records carry no per-second heart rate and no motion (they hold raw sensor channels nothing scores yet), so any night made only of them can't be staged from the strap. A strap emitting a mix of layouts still stages the nights it can. Please report this (issue #1992).")
                case .supported:
                    break
                }
            }
            let decoded = d.decoded

            sessionDynAccel.merge(decoded.dynAccel)

            if decoded.droppedImplausible > 0 {
                let wasZero = sessionDroppedImplausible == 0
                sessionDroppedImplausible += decoded.droppedImplausible
                if wasZero {

                    let span = BadClockDiagnostics.droppedSpanClause(
                        oldest: decoded.droppedImplausibleOldestTs,
                        newest: decoded.droppedImplausibleNewestTs,
                        now: Int(Date().timeIntervalSince1970))
                    log?("Backfill: dropped record(s) with an implausible timestamp (trim=\(trim))\(span) — the strap's clock is wrong (records dated far in the past or future), so those samples were skipped rather than misfiled onto the wrong day. Fully charge and reconnect the strap so its clock re-syncs.")
                }
            }

            let nowForRtc = Int(Date().timeIntervalSince1970)
            for ev in decoded.droppedRtcEvents {
                log?("Backfill: strap reported \(ev.kind) with an implausible own-timestamp \(BadClockDiagnostics.isoDay(ev.rawTs)) (\(BadClockDiagnostics.hoursOffset(ev.rawTs, now: nowForRtc)) vs now) — the strap's RTC reset to a wrong base (#324/#928); this is the ground-truth cause of the future-dated banking, not a NOOP decode bug.")
            }

            for (typeName, n) in decoded.unhandledPacketTypes.sorted(by: { $0.key < $1.key }) {
                let firstSighting = sessionUnhandledPacketTypes[typeName] == nil
                sessionUnhandledPacketTypes[typeName, default: 0] += n
                if firstSighting {
                    log?("Backfill: the strap sent \(n) record(s) of packet type \(typeName), which this " +
                         "decoder has no rows for — they are being dropped. If \(typeName) is not a name " +
                         "you recognise, this is a firmware record type NOOP has never mapped: please " +
                         "report it on #891 with the strap model and firmware build.")

                    if let line = Backfiller.unmappedTypeDumpLine(typeName: typeName, frames: frames,
                                                                  typeNames: parsed.map(\.typeName)) {
                        log?(line)
                    }
                }
            }

            let rejected = d.rejected

            onChunk?(!decoded.isEmpty, decoded.isEmpty && rejected.isEmpty)

            if decoded.isEmpty && rejected.isEmpty {
                log?("Backfill: \(frames.count) frame(s) this chunk carried no sensor records (strap console/diagnostic output) — normal, nothing to persist (trim=\(trim)).")
            }

            if !rejected.isEmpty {
                log?("Backfill: \(rejected.count) undecodable sensor record(s) of \(frames.count) frame(s) (trim=\(trim)) — archiving raw bytes before ack (CRC/unmapped layout).")

                rejectFramesSeen += rejected.count

                let sample = Array(rejected.prefix(Backfiller.hexDumpAllowance(rejected.count, rejectHexBudget)))
                var emptySkipped = 0
                for (i, f) in sample.enumerated() {

                    if isEmptyRecordFrame(f) { emptySkipped += 1; continue }
                    let hex = f.map { String(format: "%02x", $0) }.joined()
                    log?("Backfill: rejected frame[\(i)] \(f.count)B: \(hex)")
                    rejectHexBudget -= 1
                }
                if emptySkipped > 0 {
                    log?("Backfill: #1007 \(emptySkipped)/\(sample.count) sampled frame(s) all-zero (empty payload) - hex dump skipped")
                }

                if rejectHexBudget <= 0, !rejectHexSuppressedNoted {
                    rejectHexSuppressedNoted = true
                    log?("Backfill: hex dumps capped at \(Backfiller.rejectHexDumpBudget) frame(s) while this connection lasts "
                         + "(\(rejectFramesSeen) reject frame(s) seen so far); the complete records are in the "
                         + "reject archive. Sample is enough to map a layout (#1992)")
                }
            }

            let counts: (hr: Int, rr: Int, events: Int, battery: Int, spo2: Int, skinTemp: Int, resp: Int, gravity: Int)

            let rrCensus = RrEmissionStats.compute(decoded.rr.map { (ts: $0.ts, rrMs: $0.rrMs) })
            do {
                counts = try await store.insert(decoded, deviceId: deviceId)
            } catch {
                if outlived(token, trim: trim, stored: false) { return }

                log?("Backfill: failed to persist decoded rows (trim=\(trim)): \(error) — holding ack so the strap re-sends this chunk; history won't advance until the write succeeds.")
                persistStalled = true
                return
            }

            if outlived(token, trim: trim, stored: true) { return }
            onBankedOffload(counts)

            let tally = Backfiller.chunkTally(counts: counts, timestamps: decoded.gravity.map(\.ts) + decoded.hr.map(\.ts))
            sessionRowsPersisted += tally.rows

            sessionRrOffered += rrCensus.intervals
            sessionRrInserted += counts.rr
            sessionRrSumMs += rrCensus.sumRrMs
            if rrCensus.intervals > 0 {
                let lo = decoded.rr.map(\.ts).min() ?? 0
                let hi = decoded.rr.map(\.ts).max() ?? 0
                sessionRrMinTs = min(sessionRrMinTs ?? lo, lo)
                sessionRrMaxTs = max(sessionRrMaxTs ?? hi, hi)
                for i in 0..<4 { sessionRrHist[i] += rrCensus.perSecond[i] }
                for i in 0..<8 { sessionRrGapHist[i] += rrCensus.gapHist[i] }
                for i in 0..<4 { sessionRrFill[i] += rrCensus.fill[i] }
            }
            sessionMotionRows += tally.motion
            sessionSkinTempRows += counts.skinTemp
            sessionNightKeys.formUnion(tally.nights)

            emitConnection("offload progress trim=\(trim) chunkRows=\(tally.rows) "
                + "sessionRows=\(sessionRowsPersisted) sessionMotion=\(sessionMotionRows) nights=\(sessionNights)")

            if !rejected.isEmpty, let rejectedSink {
                let archived = await rejectedSink(rejected, trim, family)
                if outlived(token, trim: trim, stored: true) { return }
                guard archived else {
                    log?("Backfill: rejected-frame archive failed (trim=\(trim)) — holding ack so the strap re-sends.")
                    persistStalled = true
                    return
                }
            }

            if enableRawCapture {
                let meta = RawBatchMeta(
                    batchId: "hist-\(deviceId)-\(trim)",
                    deviceId: deviceId,
                    clockRef: ref,
                    capturedAt: Int(Date().timeIntervalSince1970),
                    startTs: ref.wall,
                    endTs: ref.wall,
                    frameCount: frames.count,
                    byteSize: frames.reduce(0) { $0 + $1.count })
                do { try await store.enqueueRawBatch(meta, frames: frames) } catch {
                    if outlived(token, trim: trim, stored: true) { return }

                    log?("Backfill: failed to enqueue raw batch (trim=\(trim)): \(error) — holding ack so the strap re-sends this chunk; raw capture must be durable before the trim advances.")
                    persistStalled = true
                    return
                }
                if outlived(token, trim: trim, stored: true) { return }
            }
        }

        if trim == 0xFFFFFFFF, !loggedNoCursor {
            loggedNoCursor = true
            log?(Backfiller.noCursorLine(rowsPersisted: sessionRowsPersisted, continuedAfterRows: continuedAfterRows,
                                         strapOffWrist: strapOffWrist))

            emitConnection(ConnectionTrace.noCursorLine())
        }

        if persistStalled {
            log?("Backfill: persist stalled earlier this session — NOT acking trim=\(trim) so the strap can't trim past un-stored history. Reconnect once the store is healthy (#57).")
            return
        }

        do { try await store.setCursor("strap_trim", Int(trim)) } catch {
            if outlived(token, trim: trim, stored: !frames.isEmpty) { return }

            log?("Backfill: failed to write strap_trim cursor (trim=\(trim)): \(error) — holding ack so the strap re-sends this chunk; history won't advance until the cursor write succeeds.")
            persistStalled = true
            return
        }

        if outlived(token, trim: trim, stored: !frames.isEmpty) { return }
        ackTrim(trim, endData)
        lastAckedTrim = trim
    }

    private func outlived(_ token: Int, trim: UInt32, stored: Bool) -> Bool {
        guard token != session else { return false }
        log?("Backfill: the offload session ended while chunk trim=\(trim) was in progress; "
             + (stored ? "its rows are stored, " : "")
             + "nothing more of it is written and it is not acked, so the strap keeps it to re-send")
        return true
    }

    public func linkEnded() {
        session &+= 1
    }

    func timeoutFired() {
        isBackfilling = false
        chunk.removeAll(keepingCapacity: true)
        chunkOpen = false
    }
}
