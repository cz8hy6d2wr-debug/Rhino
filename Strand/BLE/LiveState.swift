import Foundation
import Combine
import StrandAnalytics
import WhoopProtocol
import WhoopStore
import OuraProtocol

@MainActor
public final class LiveState: ObservableObject {
    @Published public var connected: Bool = false

    @Published public var bonded: Bool = false

    @Published public var encryptedBond: Bool = false

    @Published public var historyReady: Bool = false

    @Published public var connectSettled: Int = 0

    @Published public var streamingLiveHR: Bool = false
    @Published public var heartRate: Int? = nil

    @Published public var liveFeedActive: Bool = false

    @Published public var rr: [Int] = []

    @Published public private(set) var rrSeq: Int = 0

    @Published public private(set) var rrRecent: [Int] = []

    @Published public var batteryPct: Double? = nil

    @Published public var batteryMv: Int? = nil

    @Published public var charging: Bool? = nil

    public static let chargeBurstGraceS: TimeInterval = 15 * 60

    public private(set) var chargeEdgeSeen = false

    public private(set) var packAttached: Bool? = nil
    private var lastChargeOnAt: Date? = nil
    private var chargeGraceToken = 0

    public enum ChargeEdge { case on, off, packConnected, packRemoved }

    public func chargeEdge(_ edge: ChargeEdge, at: Date = Date()) {
        chargeEdgeSeen = true
        chargeGraceToken += 1
        switch edge {
        case .on:
            lastChargeOnAt = at
            charging = true
        case .packConnected:
            packAttached = true
            charging = true
        case .packRemoved:
            packAttached = false
            charging = false
        case .off:
            let burstEnded = packAttached != false
                && lastChargeOnAt.map { at.timeIntervalSince($0) < Self.chargeBurstGraceS } == true
            guard burstEnded else { charging = false; return }
            let until = at.addingTimeInterval(Self.chargeBurstGraceS)
            guard until > Date() else { charging = false; return }
            charging = true
            let token = chargeGraceToken
            DispatchQueue.main.asyncAfter(deadline: .now() + until.timeIntervalSinceNow) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.chargeGraceToken == token else { return }
                    self.charging = false
                }
            }
        }
    }

    public func batteryLevelChargingBit(_ on: Bool) {
        guard !chargeEdgeSeen else { return }
        charging = on
    }

    public func seedChargeEdges(_ events: [(ts: Int, kind: String)]) {
        guard !chargeEdgeSeen, !events.isEmpty else { return }
        for e in events.sorted(by: { $0.ts < $1.ts }) {
            let at = Date(timeIntervalSince1970: TimeInterval(e.ts))
            if e.kind.hasPrefix("CHARGING_ON") { chargeEdge(.on, at: at) }
            else if e.kind.hasPrefix("CHARGING_OFF") { chargeEdge(.off, at: at) }
            else if e.kind.hasPrefix("BATTERY_PACK_CONNECTED") { chargeEdge(.packConnected, at: at) }
            else if e.kind.hasPrefix("BATTERY_PACK_REMOVED") { chargeEdge(.packRemoved, at: at) }
        }
    }

    public func resetChargeEdges() {
        chargeEdgeSeen = false
        packAttached = nil
        lastChargeOnAt = nil
        chargeGraceToken += 1
    }

    @Published public var ouraWearState: OuraWearState? = nil

    @Published public var ouraBatteryPct: Int? = nil

    @Published public var activeIsWhoop: Bool = true

    @Published public private(set) var batterySamples: [(ts: Int, soc: Double)] = []

    static let maxBatterySamples = 400

    @Published public private(set) var recentHrSamples: [HRSample] = []

    @Published public private(set) var recentGravitySamples: [GravitySample] = []

    static let maxSleepReadoutSamples = 2000

    public func recordSleepLiveHr(ts: Int, bpm: Int) {
        recentHrSamples.append(HRSample(ts: ts, bpm: bpm))
        if recentHrSamples.count > Self.maxSleepReadoutSamples {
            recentHrSamples.removeFirst(recentHrSamples.count - Self.maxSleepReadoutSamples)
        }
    }

    public func recordSleepLiveGravity(_ samples: [GravitySample]) {
        guard !samples.isEmpty else { return }
        recentGravitySamples.append(contentsOf: samples)
        if recentGravitySamples.count > Self.maxSleepReadoutSamples {
            recentGravitySamples.removeFirst(recentGravitySamples.count - Self.maxSleepReadoutSamples)
        }
    }

    @Published public var batteryRatedHours: Double = BatteryEstimator.ratedLifeHoursWhoop4

    public var batteryEstimate: BatteryEstimator.Estimate? {
        BatteryEstimator.estimate(samples: batterySamples, ratedHours: batteryRatedHours)
    }

    public var batteryEstimateTraceLines: [String] {
        BatteryEstimator.estimateTrace(samples: batterySamples, ratedHours: batteryRatedHours).trace
    }

    public func emitBatteryTrace() {
        guard TestCentre.active(.battery) else { return }
        for line in batteryEstimateTraceLines { append(log: line, domain: .battery) }
    }

    public func batteryReadout(_ id: String) -> String {
        guard let e = batteryEstimate else { return "--" }
        switch id {
        case "currentSoc":       return "\(Int(e.currentSoc.rounded()))%"
        case "estimateDaysLeft": return BatteryEstimator.label(hours: e.remainingHours)
        case "slopeSource":      return e.source.rawValue
        default:                 return "--"
        }
    }

    public struct StrapRange: Equatable, Sendable {
        public var newestUnix: Int
        public var oldestUnix: Int?
        public var firmwareLayout: Int?
        public init(newestUnix: Int, oldestUnix: Int? = nil, firmwareLayout: Int? = nil) {
            self.newestUnix = newestUnix; self.oldestUnix = oldestUnix; self.firmwareLayout = firmwareLayout
        }
    }
    @Published public private(set) var strapRange: StrapRange?

    public struct RRTransport: Equatable, Sendable {
        public var strictWhoop5: Bool
        public var firstRecordedUnix: Int?
        public var firstScorableUnix: Int?
        public init(strictWhoop5: Bool, firstRecordedUnix: Int?, firstScorableUnix: Int?) {
            self.strictWhoop5 = strictWhoop5
            self.firstRecordedUnix = firstRecordedUnix
            self.firstScorableUnix = firstScorableUnix
        }
    }
    @Published public private(set) var rrTransport: RRTransport?

    public func setRRTransport(strictWhoop5: Bool, firstRecordedUnix: Int?, firstScorableUnix: Int?) {
        rrTransport = RRTransport(strictWhoop5: strictWhoop5, firstRecordedUnix: firstRecordedUnix,
                                  firstScorableUnix: firstScorableUnix)
    }

    public func clearRRTransport() { rrTransport = nil }

    public func setStrapRange(newestUnix: Int, oldestUnix: Int?) {
        let firmware = strapRange?.firmwareLayout
        let oldest = oldestUnix ?? strapRange?.oldestUnix
        strapRange = StrapRange(newestUnix: newestUnix, oldestUnix: oldest, firmwareLayout: firmware)

        UserDefaults.standard.set(newestUnix, forKey: "strap.newestRecordTs")
    }

    public func setStrapFirmwareLayout(_ version: Int) {
        if let r = strapRange {
            strapRange = StrapRange(newestUnix: r.newestUnix, oldestUnix: r.oldestUnix, firmwareLayout: version)
        } else {
            strapRange = StrapRange(newestUnix: 0, oldestUnix: nil, firmwareLayout: version)
        }
    }

    public func clearStrapRange() { strapRange = nil }

    @Published public var lastFrameType: String? = nil
    @Published public var lastEvent: String? = nil

    public private(set) var lastFrameAtUnix: Int?

    public func noteFrameRouted(now: Int = Int(Date().timeIntervalSince1970)) { lastFrameAtUnix = now }

    @Published public var advertisingName: String? = nil

    @Published public var strapFirmware: String? = nil

    @Published public var rebootInProgress: Bool = false

    @Published public var renameStatus: String? = nil

    @Published public var extendedBatteryProbe: String? = nil

    @Published public var bodyLocationProbe: String? = nil

    @Published public var featureFlagProbe: String? = nil

    @Published public var ecgProbe: String? = nil

    @Published public var whoop5Variant: String? = nil

    @Published public var deviceConfigProbe: String? = nil

    @Published public var r22DisableReport: String? = nil

    @Published public var ecgRawDataGate: EcgRawDataGateReport? = nil

    @Published public var worn: Bool = true

    public var wristEventThisLink: Bool?

    @Published public var historySyncExperimental: Bool = false

    @Published public var strapLockStatus: String? = nil

    @Published public var pagesBehindAtConnect: Int? = nil

    @Published public var sustainedEmptyOffload: Bool = false

    @Published public var sensorSpeedKmh: Double? = nil

    @Published public var sensorCadence: Double? = nil

    @Published public var sensorPowerWatts: Int? = nil

    public func clearSensorMetrics() {
        sensorSpeedKmh = nil
        sensorCadence = nil
        sensorPowerWatts = nil
    }

    public var hasSensorMetrics: Bool {
        sensorSpeedKmh != nil || sensorCadence != nil || sensorPowerWatts != nil
    }

    static func formatSpeedKmh(_ kmh: Double?) -> String? {
        guard let kmh, kmh.isFinite, kmh >= 0 else { return nil }
        return String(format: "%.1f", kmh)
    }
    static func formatCadence(_ perMin: Double?) -> String? {
        guard let perMin, perMin.isFinite, perMin >= 0 else { return nil }
        return String(Int(perMin.rounded()))
    }
    static func formatPowerWatts(_ watts: Int?) -> String? {
        guard let watts, watts >= 0 else { return nil }
        return String(watts)
    }

    public var log: [String] { logBuffer }

    private var logBuffer: [String] = []

    @Published public private(set) var logRevision: UInt64 = 0

    public var connectionStatusLabel: String {
        if connected && encryptedBond { return "Bonded · streaming" }
        if connected && bonded { return "Live HR (not fully paired)" }
        if connected { return "Connected" }
        if encryptedBond { return "Bonded · idle" }

        return "Disconnected"
    }

    public var connectionStatusIsActive: Bool { connected && encryptedBond }

    public var connectionStatusIsIdle: Bool { (!connected && bonded) || (connected && !encryptedBond) }

    public var onDoubleTap: (() -> Void)?

    public var onWristChange: ((Bool) -> Void)?

    public var onSmartAlarmFired: (() -> Void)?

    @Published public var strapNeedsReboot = false

    @Published public var lastSyncedAt: TimeInterval?

    @Published public var lastSyncError: String? = nil

    @Published public var backfilling = false

    @Published public var historyPendingSync = false

    @Published public var syncChunksThisSession: Int = 0

    @Published public var lastBackfillChunkAt: TimeInterval?

    @Published public var rejectedFramesThisSession: Int = 0

    @Published public var rejectedFramesUnarchived: Int = 0

    @Published public var decodedChunksThisSession: Int = 0
    @Published public var consoleChunksThisSession: Int = 0

    @Published public var r22FlagsAccepted: Int = 0

    @Published public var deepPacketsThisSession: Int = 0

    public var onBatteryUpdate: ((Double) -> Void)?

    @Published public var puffinCaptureCount: Int = 0

    @Published public var puffinCaptureURL: URL?

    @Published public var pairingHint: String? = nil

    @Published public var reconnectGuide: String? = nil

    @Published public var standardHRMode: String? = nil

    public init() {}

    public func setBattery(_ pct: Double) {
        batteryPct = pct
        bankBatterySample(pct)
        onBatteryUpdate?(pct)
    }

    func bankBatterySample(_ pct: Double, now: Int = Int(Date().timeIntervalSince1970)) {
        if let last = batterySamples.last, last.soc == pct, now - last.ts < 600 { return }
        batterySamples.append((ts: now, soc: pct))
        if batterySamples.count > Self.maxBatterySamples {
            batterySamples.removeFirst(batterySamples.count - Self.maxBatterySamples)
        }

        if TestCentre.active(.battery) {
            append(log: "bank soc=\(String(format: "%.1f", pct)) t=\(now)s", domain: .battery)

            emitBatteryTrace()
        }
    }

    public func seedBatterySamples(_ seed: [(ts: Int, soc: Double)]) {
        guard !seed.isEmpty else { return }
        let existing = Set(batterySamples.map { $0.ts })
        let fresh = seed.filter { !existing.contains($0.ts) }
        guard !fresh.isEmpty else { return }
        batterySamples.append(contentsOf: fresh)
        batterySamples.sort { $0.ts < $1.ts }
        if batterySamples.count > Self.maxBatterySamples {
            batterySamples.removeFirst(batterySamples.count - Self.maxBatterySamples)
        }
    }

    public func clearBatterySamples() {
        batterySamples.removeAll()
    }

    public func setRRIntervals(_ intervals: [Int], recentLimit: Int = 60) {
        rr = intervals
        rrSeq += 1
        let valid = intervals.filter { $0 > 0 }
        guard !valid.isEmpty else { return }
        rrRecent.append(contentsOf: valid)
        if rrRecent.count > recentLimit {
            rrRecent.removeFirst(rrRecent.count - recentLimit)
        }
    }

    public func clearLiveHeartRate() {
        if !rr.isEmpty { rr.removeAll() }
        if heartRate != nil { heartRate = nil }
    }

    public static let heartRateSilenceSeconds: TimeInterval = 10

    var heartRateSilence: TimeInterval = LiveState.heartRateSilenceSeconds
    private var heartRateSilenceTimer: DispatchSourceTimer?
    private var heartRateSilenceArmedAt: DispatchTime?

    public func noteReadableHeartRate() {
        let now = DispatchTime.now()
        let rearmNanos = UInt64(heartRateSilence / 10 * 1_000_000_000)
        if let armed = heartRateSilenceArmedAt, now.uptimeNanoseconds &- armed.uptimeNanoseconds < rearmNanos { return }
        heartRateSilenceArmedAt = now
        let timer = heartRateSilenceTimer ?? {
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.heartRateWentSilent() } }
            t.resume()
            heartRateSilenceTimer = t
            return t
        }()
        timer.schedule(deadline: now + heartRateSilence, leeway: .nanoseconds(Int(rearmNanos)))
    }

    private func heartRateWentSilent() {
        heartRateSilenceArmedAt = nil
        guard heartRate != nil else { return }
        append(log: AppModel.stamped("HR: no readable heart-rate sample for \(Int(heartRateSilence)) s; "
                                     + "live heart rate cleared"))
        clearLiveHeartRate()
    }

    public func clearBiometrics() {
        heartRate = nil
        rr.removeAll()
        rrRecent.removeAll()
        clearBatterySamples()
        recentHrSamples.removeAll()
        recentGravitySamples.removeAll()
        clearStrapRange()
        lastFrameAtUnix = nil
        ouraWearState = nil
        ouraBatteryPct = nil
    }

    nonisolated static func renderedTail(_ log: [String], tailLines: Int) -> ArraySlice<String> {
        guard tailLines > 0 else { return log[log.endIndex..<log.endIndex] }
        return log.suffix(tailLines)
    }

    static let maxLogLines = 5_000

    private static let trimSlack = 256

    private static let mirrorLogToStdout = ProcessInfo.processInfo.environment["NOOP_LOG_STDOUT"] == "1"

    public func append(log line: String, domain: TestDomain? = nil) {

        let stamp = Self.hasLeadingTimestamp(line) ? "" : "[\(Self.logStamp())] "
        let tagged = stamp + (domain.map { "[\($0.id)] " + line } ?? line)
        let safe = Self.redactPii(tagged)

        if Self.mirrorLogToStdout { fputs("[noop] \(safe)\n", stderr) }
        logBuffer.append(safe)

        if logBuffer.count > Self.maxLogLines + Self.trimSlack {
            logBuffer.removeFirst(logBuffer.count - Self.maxLogLines)
        }

        Self.archive.append(safe)
        publishLogCoalesced()

        if line.contains("session persisted"), let rows = ConnectionReadout.drainedRowsFromSummary(line) {
            TestCentre.noteDrainedRows(rows)
        }
    }

    private static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    static func logStamp(_ date: Date = Date()) -> String { logTimeFormatter.string(from: date) }

    static func hasLeadingTimestamp(_ line: String) -> Bool {
        let b = Array(line.utf8.prefix(10))
        guard b.count == 10, b[0] == UInt8(ascii: "["), b[9] == UInt8(ascii: "]"),
              b[3] == UInt8(ascii: ":"), b[6] == UInt8(ascii: ":") else { return false }
        for i in [1, 2, 4, 5, 7, 8] where !(b[i] >= UInt8(ascii: "0") && b[i] <= UInt8(ascii: "9")) {
            return false
        }
        return true
    }

    static func withoutLeadingTimestamp(_ line: String) -> String {
        hasLeadingTimestamp(line) ? String(line.dropFirst(11)) : line
    }

    nonisolated static let publishCoalesceSeconds: Double = 0.25

    enum LogPublishDecision: Equatable {

        case publishNow

        case scheduleIn(Double)

        case alreadyQueued
    }

    nonisolated static func logPublishDecision(
        now: Double, lastPublish: Double, flushQueued: Bool, interval: Double = publishCoalesceSeconds,
    ) -> LogPublishDecision {
        let elapsed = now - lastPublish
        if elapsed >= interval { return .publishNow }
        if flushQueued { return .alreadyQueued }

        return .scheduleIn(min(interval, max(0, interval - elapsed)))
    }

    private var lastLogPublish: Double = -.greatestFiniteMagnitude
    private var logFlushQueued = false

    private func publishLogCoalesced() {
        let now = ProcessInfo.processInfo.systemUptime
        switch Self.logPublishDecision(now: now, lastPublish: lastLogPublish, flushQueued: logFlushQueued) {
        case .alreadyQueued:
            return
        case .publishNow:
            lastLogPublish = now
            logRevision &+= 1
        case .scheduleIn(let wait):
            logFlushQueued = true
            Task { @MainActor [weak self] in

                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self else { return }
                self.logFlushQueued = false
                self.lastLogPublish = ProcessInfo.processInfo.systemUptime
                self.logRevision &+= 1
            }
        }
    }

    public func taggedTail(domain: TestDomain) -> [String] {
        let prefix = "[\(domain.id)] "
        return log.filter { Self.withoutLeadingTimestamp($0).hasPrefix(prefix) }
    }

    nonisolated static let archive: StrapLogArchive = {
        let fm = FileManager.default
        let directory = (try? StorePaths.strapLogDirectory())
            ?? fm.temporaryDirectory.appendingPathComponent("strap-log", isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let archive = StrapLogArchive(directory: directory)
        let defaults = UserDefaults.standard
        archive.importLegacy(StrapLogArchive.legacyRingLines(
            generations: (defaults.array(forKey: legacyGenerationsKey) as? [[String]]) ?? [],
            tail: (defaults.array(forKey: legacyTailKey) as? [String]) ?? [],
            now: Date()))
        defaults.removeObject(forKey: legacyGenerationsKey)
        defaults.removeObject(forKey: legacyTailKey)
        return archive
    }()

    private nonisolated static let legacyTailKey = "strapLog.tail"
    private nonisolated static let legacyGenerationsKey = "strapLog.generations"

    nonisolated static func buildProvenanceLines() -> [String] {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let rawCommit = info?["NoopCommitSHA"] as? String ?? "unknown"
        let commit = rawCommit.isEmpty || rawCommit.hasPrefix("$(") ? "unknown" : rawCommit
        return ["App: \(version)", "Build: \(build)", "Commit: \(commit)"]
    }

    nonisolated public static func scheduledExportText(extraHeaderLines: [String] = []) -> String {
        let osName = "iOS"
        var header = "NOOP strap log (scheduled export) — \(osName)\n"
            + buildProvenanceLines().joined(separator: "\n") + "\n\(osName): "
            + ProcessInfo.processInfo.operatingSystemVersionString + "\n"

        if !extraHeaderLines.isEmpty {
            header += extraHeaderLines.map { Self.redactPii($0) }.joined(separator: "\n") + "\n"
        }
        header += String(repeating: "-", count: 40) + "\n"

        return header + archive.exportText()
    }

    nonisolated static var appIdentityLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let bundleID = Bundle.main.bundleIdentifier ?? "?"
        return "\(version) (\(build)) \(bundleID)"
    }

    nonisolated static func redactHexDump(_ hex: String) -> String {
        let chars = Array(hex)

        guard chars.count >= 16 else { return hex }
        var bytes = [UInt8](); bytes.reserveCapacity(chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            guard let b = UInt8(String(chars[i...(i + 1)]), radix: 16) else { return hex }
            bytes.append(b); i += 2
        }
        var out = chars
        var runStart = -1
        func closeRun(_ end: Int) {
            defer { runStart = -1 }
            guard runStart >= 0 else { return }

            var i = runStart
            while i < end {
                let b = bytes[i]
                let isLetter = (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
                if isLetter, end - i >= 9 {
                    for k in i..<end { out[k * 2] = "•"; out[k * 2 + 1] = "•" }
                    return
                }
                i += 1
            }
        }
        for (idx, b) in bytes.enumerated() {
            let alnum = (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
            if alnum { if runStart < 0 { runStart = idx } } else { closeRun(idx) }
        }
        closeRun(bytes.count)
        return String(out)
    }

    private static let safeDeviceNameToken = try? NSRegularExpression(
        pattern: "^(whoop|mg|polar|verity|sense|wahoo|tickr|garmin|hrm|forerunner|fenix|vantage|ignite|amazfit|huami|zepp|xiaomi|mi|band|coospo|magene|suunto|scosche|rhythm|kickr|tacx|elite|cateye|decathlon|kalenji|geonaute|h6|h7|h9|h10|h64|h808s|oh1|dual|\\d+(\\.\\d+)?)$", options: [.caseInsensitive])

    nonisolated static func logSafeDeviceName(_ name: String?) -> String {
        let n = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty || n == "unknown" { return "unknown" }
        let tokens = n.split(whereSeparator: { $0.isWhitespace })
        let safe = tokens.filter { tok in
            guard let re = Self.safeDeviceNameToken else { return false }
            let t = String(tok)
            return re.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil
        }

        if safe.count == tokens.count { return n }
        return safe.isEmpty ? "<name>" : "<name> " + safe.joined(separator: " ")
    }

    private static let hexRunRegex = try? NSRegularExpression(pattern: "[0-9a-fA-F]{16,}")

    nonisolated static func redactPii(_ s: String) -> String {
        var out = s

        if let re = Self.hexRunRegex {
            let ns = out as NSString
            let matches = re.matches(in: out, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                var rebuilt = ""
                var last = 0
                for m in matches {
                    rebuilt += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                    rebuilt += Self.redactHexDump(ns.substring(with: m.range))
                    last = m.range.location + m.range.length
                }
                rebuilt += ns.substring(from: last)
                out = rebuilt
            }
        }
        out = out.replacingOccurrences(
            of: "([0-9A-Fa-f]{2}):[0-9A-Fa-f]{2}:[0-9A-Fa-f]{2}:[0-9A-Fa-f]{2}:[0-9A-Fa-f]{2}:([0-9A-Fa-f]{2})",
            with: "$1:••:••:••:••:$2", options: .regularExpression)

        out = out.replacingOccurrences(
            of: "WHOOP (?=[0-9A-Za-z]{6,})[0-9A-Za-z]*[0-9][0-9A-Za-z]*", with: "WHOOP <serial>", options: .regularExpression)

        out = out.replacingOccurrences(
            of: "(?![0-9A-Fa-f]{8}-(?:0000-1000-8000-00805f9b34fb|8d6d-82b8-614a-1c8cb0f8dcc6))[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}",
            with: "<device>", options: [.regularExpression, .caseInsensitive])

        out = out.replacingOccurrences(
            of: "whoop-([A-Za-z0-9]{3})[A-Za-z0-9-]{3,}(-noop)",
            with: "whoop-$1…$2", options: .regularExpression)
        out = out.replacingOccurrences(
            of: "whoop-([A-Za-z0-9]{3})[A-Za-z0-9-]{3,}",
            with: "whoop-$1…", options: .regularExpression)

        out = out.replacingOccurrences(
            of: "oura-([A-Za-z0-9]{3})[A-Za-z0-9-]{3,}(-noop)",
            with: "oura-$1…$2", options: .regularExpression)
        out = out.replacingOccurrences(
            of: "oura-([A-Za-z0-9]{3})[A-Za-z0-9-]{3,}",
            with: "oura-$1…", options: .regularExpression)

        out = out.replacingOccurrences(
            of: "[\\p{L}\\p{N}_.\\-]+(['\u{2019}]s\\s+(?i:whoop))",
            with: "<name>$1", options: .regularExpression)
        return out
    }

    func exportableLogText(extraHeaderLines: [String] = []) -> String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let osName = "iOS"
        var header = "NOOP strap log - \(osName)\n"
            + Self.buildProvenanceLines().joined(separator: "\n") + "\n\(osName): "
            + ProcessInfo.processInfo.operatingSystemVersionString + "\n"
        #if os(iOS)
        let diagLines = IOSDiagnostics.capture().summaryLines()
        if !diagLines.isEmpty { header += diagLines.joined(separator: "\n") + "\n" }

        let healthLines = HealthSyncStats.summaryLines()
        if !healthLines.isEmpty { header += healthLines.joined(separator: "\n") + "\n" }
        #endif

        if !extraHeaderLines.isEmpty {
            header += extraHeaderLines.map { Self.redactPii($0) }.joined(separator: "\n") + "\n"
        }
        header += String(repeating: "-", count: 40) + "\n"

        return header + Self.archive.exportText()
    }
}

public enum LiveConsoleReadout {

    public static func activeIsWhoop(devices: [PairedDevice], activeId: String?) -> Bool {
        guard let activeId, let active = devices.first(where: { $0.id == activeId }) else { return true }
        return SourceIdentity.isWhoop(active)
    }

    public static func activeIsOura(devices: [PairedDevice], activeId: String?) -> Bool {
        guard let activeId, let active = devices.first(where: { $0.id == activeId }) else { return false }
        return active.brand.caseInsensitiveCompare(ExperimentalBrand.oura.displayBrand) == .orderedSame
    }

    public static func batteryPercent(activeIsWhoop: Bool, whoopPct: Double?, ringPct: Int?) -> Int? {

        if activeIsWhoop { return whoopPct.map { Int($0.rounded()) } }
        return ringPct
    }
}
