import Foundation
import StrandAnalytics
import WhoopStore

enum TestBundleAssembler {

    static let redactionVersion = "v2"

    static let defaultCapBytes = 20 * 1024 * 1024

    static let ouraSidecarKinds: [String] = ["raw", "ibihr", "activity", "cva-ppg", "motion", "real-steps"]

    static let trimmableNames: Set<String> = Set(["raw-capture.jsonl"] + ouraSidecarKinds.map { "oura-\($0).jsonl" })

    static let ouraSidecarNames: Set<String> = Set(ouraSidecarKinds.map { "oura-\($0).jsonl" })

    private static let rawHexSidecarNames: Set<String> = ["oura-raw.jsonl"]

    static func redactEntries(_ entries: [FileExport.BundleEntry]) -> [FileExport.BundleEntry] {
        entries.map { entry in
            guard let text = String(data: entry.data, encoding: .utf8) else { return entry }
            var scrubbed = rawHexSidecarNames.contains(entry.name) ? text : LiveState.redactPii(text)

            if ouraSidecarNames.contains(entry.name) {
                scrubbed = scrubbed.replacingOccurrences(
                    of: "(\"deviceId\"\\s*:\\s*\")[^\"]*(\")",
                    with: "$1<device>$2", options: .regularExpression)
            }
            return FileExport.BundleEntry(name: entry.name, data: Data(scrubbed.utf8))
        }
    }

    static func capEntries(_ entries: [FileExport.BundleEntry],
                           capBytes: Int = defaultCapBytes) -> (entries: [FileExport.BundleEntry], truncated: Bool) {
        let total = entries.reduce(0) { $0 + $1.data.count }
        guard total > capBytes else { return (entries, false) }

        let nonTrimmable = entries.filter { !trimmableNames.contains($0.name) }.reduce(0) { $0 + $1.data.count }
        let budget = max(0, capBytes - nonTrimmable)
        let allowance = fairAllowances(
            sizes: entries.filter { trimmableNames.contains($0.name) }.map { ($0.name, $0.data.count) },
            budget: budget)
        var truncated = false
        let capped = entries.map { entry -> FileExport.BundleEntry in
            guard trimmableNames.contains(entry.name) else { return entry }
            let share = allowance[entry.name] ?? 0
            guard entry.data.count > share else { return entry }
            truncated = true

            return FileExport.BundleEntry(name: entry.name,
                                          data: Self.trimToLineBoundary(entry.data.suffix(share)))
        }
        return (capped, truncated)
    }

    static func fairAllowances(sizes: [(name: String, bytes: Int)], budget: Int) -> [String: Int] {

        let ordered = sizes.sorted { $0.bytes != $1.bytes ? $0.bytes < $1.bytes : $0.name < $1.name }
        var allowance: [String: Int] = [:]
        var left = max(0, budget)
        var unserved = ordered.count
        for stream in ordered {
            let share = unserved > 0 ? left / unserved : 0
            let give = min(max(0, stream.bytes), share)
            allowance[stream.name] = give
            left -= give
            unserved -= 1
        }
        return allowance
    }

    static func trimToLineBoundary(_ data: Data) -> Data {
        guard let newline = data.firstIndex(of: 0x0A) else { return data }
        let start = data.index(after: newline)
        return data.subdata(in: start..<data.endIndex)
    }

    private static func buildProvenance() -> TestBundleMeta.Build {
        let sideloaded = IOSDiagnostics.capture().isSideloaded ?? true
        return TestBundleMeta.Build(channel: sideloaded ? "sideload" : "App Store", signed: !sideloaded)
    }

    @MainActor
    static func assemble(profile: TestDomain, live: LiveState,
                         storage: TestBundleMeta.Storage? = nil,
                         strapModel: String? = nil) -> [FileExport.BundleEntry] {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let platform = "iOS"

        let baseReport = live.exportableLogText()

        let ouraDiagnostics = ouraDiagnosticEntries()
        let universalLines = [
            universalClockDriftLine(range: live.strapRange),
            universalRRTransportLine(transport: live.rrTransport),
            universalOuraRingEpochLine(entries: ouraDiagnostics),
        ].compactMap { $0 }
        let reportText = universalLines.isEmpty
            ? baseReport
            : baseReport + universalLines.map { "\n[universal] " + $0 }.joined()

        let reportEntry = FileExport.BundleEntry(name: "report.txt", data: Data(reportText.utf8))

        let wantsShot = profile == .display
            || (TestModeRegistry.mode(profile)?.includesScreenshot ?? false)
        let shot: FileExport.BundleEntry? = wantsShot
            ? DisplayScreenshot.capturePNG().map { FileExport.BundleEntry(name: DisplayScreenshot.bundleName, data: $0) }
            : nil

        let rawCapture: FileExport.BundleEntry? = live.puffinCaptureURL
            .flatMap { fileEntry(at: $0, name: "raw-capture.jsonl") }

        let crash: FileExport.BundleEntry? = crashLogURL()
            .flatMap { fileEntry(at: $0, name: "last-crash.txt") }

        let textEntries = [reportEntry] + (rawCapture.map { [$0] } ?? []) + (crash.map { [$0] } ?? []) + ouraDiagnostics
        let redacted = redactEntries(textEntries)
        let (capped, truncated) = capEntries(redacted + (shot.map { [$0] } ?? []))
        var entries = capped

        let redactedReport = capped.first { $0.name == "report.txt" }
            .flatMap { String(data: $0.data, encoding: .utf8) } ?? reportText
        let active = activeDomains()
        let checks = CaptureCompleteness.evaluate(activeDomains: active, reportText: redactedReport)
        let section = CaptureCompleteness.reportSection(checks)
        if !section.isEmpty {

            let appended = redactedReport + "\n" + section
            entries = entries.map { e in
                e.name == "report.txt"
                    ? redactEntries([FileExport.BundleEntry(name: "report.txt", data: Data(appended.utf8))])[0]
                    : e
            }
        }

        let started = TestCentre.startedAt(profile).map { ISO8601DateFormatter().string(from: $0) }
        let meta = TestBundleMeta(
            schema: 1,
            appVersion: version,
            platform: platform,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            strapModel: strapModel,
            source: ["Live Bluetooth"],
            testProfile: profile.id,
            profileStartedAt: started,
            questionnaire: TestCentre.answers(profile),
            build: buildProvenance(),
            storage: storage ?? TestBundleMeta.Storage(dbBytes: 0, rows: [:], rawCaptureBytes: 0, rowBytes: [:]),
            redaction: redactionVersion,
            truncated: truncated,
            captureCheck: checks)

        entries += redactEntries([FileExport.BundleEntry(name: "meta.json", data: meta.encoded())])
        return entries
    }

    static func universalOuraRingEpochLine(entries: [FileExport.BundleEntry]) -> String? {

        let rows = entries
            .filter { $0.name.hasPrefix("oura-") && $0.name != "oura-raw.jsonl" }
            .flatMap { ouraSidecarRows(String(decoding: $0.data, as: UTF8.self)) }
        guard !rows.isEmpty else { return nil }
        return OuraRingEpochScan.summaryLine(OuraRingEpochScan.cluster(rows))
    }

    static func ouraSidecarRows(_ text: String) -> [(ringTs: UInt32, utc: Int)] {
        var out: [(ringTs: UInt32, utc: Int)] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let rt = ouraSidecarInt("ringTs", in: line), let utc = ouraSidecarInt("utc", in: line),
                  rt > 0, rt <= Int(UInt32.max) else { continue }
            out.append((UInt32(rt), utc))
        }
        return out
    }

    static func ouraSidecarInt(_ name: String, in line: Substring) -> Int? {
        guard let keyRange = line.range(of: "\"\(name)\":") else { return nil }
        var digits = ""
        var i = keyRange.upperBound
        if i < line.endIndex, line[i] == "-" { digits.append("-"); i = line.index(after: i) }
        while i < line.endIndex, line[i].isNumber {
            digits.append(line[i])
            i = line.index(after: i)
        }
        return Int(digits)
    }

    static func universalRRTransportLine(transport: LiveState.RRTransport?) -> String? {
        guard let transport else { return nil }
        return UniversalTrace.rrTransportLine(strictWhoop5: transport.strictWhoop5,
                                              firstRecordedUnix: transport.firstRecordedUnix,
                                              firstScorableUnix: transport.firstScorableUnix)
    }

    static func universalClockDriftLine(range: LiveState.StrapRange?,
                                        now: Int = Int(Date().timeIntervalSince1970)) -> String? {
        guard let range, range.newestUnix > 0 else { return nil }
        return UniversalTrace.clockDriftLine(newestUnix: range.newestUnix, wallNowUnix: now,
                                             oldestUnix: range.oldestUnix, firmwareLayout: range.firmwareLayout)
    }

    static func activeDomains() -> Set<TestDomain> {
        var s = Set(TestDomain.allCases.filter { $0 != .universal && TestCentre.active($0) })
        if !s.isEmpty { s.insert(.universal) }
        return s
    }

    static func fileEntry(at url: URL, name: String) -> FileExport.BundleEntry? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else { return nil }
        return FileExport.BundleEntry(name: name, data: data)
    }

    static func ouraDiagnosticsDir() -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: false) else { return nil }
        return base.appendingPathComponent("OpenWhoop/Diagnostics", isDirectory: true)
    }

    static func normalizedOuraEntryName(forFile filename: String) -> String? {
        guard let hit = OuraSidecarGenerations.classify(filename: filename, kinds: ouraSidecarKinds)
        else { return nil }
        return OuraSidecarGenerations.entryName(kind: hit.kind)
    }

    static func ouraDiagnosticEntries(capBytes: Int = defaultCapBytes,
                                      directory: URL? = nil) -> [FileExport.BundleEntry] {
        guard let dir = directory ?? ouraDiagnosticsDir(),
              let files = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.fileSizeKey])
        else { return [] }
        let sizes: [(name: String, bytes: Int)] = files.map { url in

            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return (url.lastPathComponent, bytes)
        }
        let plans = OuraSidecarGenerations.mergePlan(files: sizes, kinds: ouraSidecarKinds,
                                                     ceilingBytes: capBytes)
        return plans.compactMap { plan in
            var merged = Data()
            for filename in plan.files {
                guard let part = try? Data(contentsOf: dir.appendingPathComponent(filename)),
                      !part.isEmpty else { continue }

                if let last = merged.last, last != 0x0A { merged.append(0x0A) }
                merged.append(part)
            }
            guard !merged.isEmpty else { return nil }
            return FileExport.BundleEntry(name: plan.entryName, data: merged)
        }
    }

    static func crashLogURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("noop-last-crash.txt")
    }
}
