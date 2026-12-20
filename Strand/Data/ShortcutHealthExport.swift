import Foundation
import WhoopStore
import WhoopProtocol
import StrandAnalytics

enum ShortcutHealthExport {

    static let enabledKey = "noop.shortcutSync.enabled"

    static let watermarkKey = "noop.shortcutSync.lastExportTs"

    static let pendingKey = "noop.shortcutSync.pendingThroughTs"
    static let fileName = "noop_sync.txt"

    static let windowSeconds = 900

    static let lookbackSeconds = 7 * 86_400

    static let maxStepDelta = 30_000

    static let readLimit = 2_000_000

    enum Outcome: Equatable {
        case written(lines: Int)
        case nothingNew
        case failure(String)
    }

    struct Window: Equatable {
        let start: Int
        var hr: Int? = nil
        var hrvMs: Double? = nil
        var steps: Int? = nil
    }

    @MainActor
    static func writeIfEnabled(repo: Repository) async {
        guard UserDefaults.standard.bool(forKey: enabledKey) else { return }
        _ = await writeNow(repo: repo)
    }

    @MainActor
    @discardableResult
    static func writeNow(repo: Repository) async -> Outcome {
        guard let store = await repo.storeHandle() else {
            return .failure("Couldn't open the local store.")
        }
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return .failure("No Documents directory.")
        }
        return await export(source: store, deviceId: repo.deviceId, now: Date(),
                            defaults: .standard, directory: docs, timeZone: .current)
    }

    @discardableResult
    static func export(source: ShortcutExportReads, deviceId: String, now: Date,
                       defaults: UserDefaults, directory: URL, timeZone: TimeZone) async -> Outcome {

        if defaults.integer(forKey: pendingKey) > 0,
           !FileManager.default.fileExists(atPath: directory.appendingPathComponent(fileName).path) {
            confirm(defaults: defaults)
        }
        let nowTs = Int(now.timeIntervalSince1970)
        let span = coverageSpan(nowTs: nowTs, watermark: defaults.integer(forKey: watermarkKey))
        guard span.from < span.end else {

            try? Data().write(to: directory.appendingPathComponent(fileName), options: .atomic)
            return .nothingNew
        }
        do {
            let hr = try await source.hrBuckets(deviceId: deviceId, from: span.from,
                                                to: span.end - 1, bucketSeconds: windowSeconds)
            let rr = try await source.rrIntervals(deviceId: deviceId, from: span.from,
                                                  to: span.end - 1, limit: readLimit)
            let steps = try await source.stepSamples(deviceId: deviceId, from: span.from,
                                                     to: span.end - 1, limit: readLimit)
            let windows = aggregate(hr: hr, rr: rr, steps: steps, end: span.end)

            try Data(render(windows, timeZone: timeZone).utf8)
                .write(to: directory.appendingPathComponent(fileName), options: .atomic)

            defaults.setIfChanged(span.end, forKey: pendingKey)
            return .written(lines: windows.count)
        } catch {
            return .failure("Shortcut export failed: \(error.localizedDescription)")
        }
    }

    static func resetWatermark(defaults: UserDefaults = .standard) {
        defaults.removeIfPresent(forKey: watermarkKey)
        defaults.removeIfPresent(forKey: pendingKey)
    }

    static func confirm(defaults: UserDefaults = .standard) {
        let pending = defaults.integer(forKey: pendingKey)
        guard pending > 0 else { return }

        if pending > defaults.integer(forKey: watermarkKey) {
            defaults.setIfChanged(pending, forKey: watermarkKey)
        }
        defaults.removeIfPresent(forKey: pendingKey)
    }

    static func coverageSpan(nowTs: Int, watermark: Int) -> (from: Int, end: Int) {
        ((max(watermark, nowTs - lookbackSeconds)), (nowTs / windowSeconds) * windowSeconds)
    }

    static func aggregate(hr: [HRBucket], rr: [RRInterval], steps: [StepSample], end: Int) -> [Window] {
        var byStart: [Int: Window] = [:]
        func update(_ start: Int, _ mutate: (inout Window) -> Void) {
            var w = byStart[start] ?? Window(start: start)
            mutate(&w)
            byStart[start] = w
        }
        func windowStart(_ ts: Int) -> Int { (ts / windowSeconds) * windowSeconds }

        for b in hr where b.ts < end {
            update(b.ts) { $0.hr = Int(b.bpm.rounded()) }
        }

        var rrByWindow: [Int: [Double]] = [:]
        for s in rr.sorted(by: { $0.ts < $1.ts }) where s.ts < end {
            rrByWindow[windowStart(s.ts), default: []].append(Double(s.rrMs))
        }
        for (start, values) in rrByWindow {
            if let rmssd = HRVAnalyzer.analyze(rawRR: values).rmssd {
                update(start) { $0.hrvMs = rmssd }
            }
        }

        let sorted = steps.sorted { $0.ts < $1.ts }
        if sorted.count >= 2 {
            for i in 1..<sorted.count {
                var delta = sorted[i].counter - sorted[i - 1].counter
                if delta < 0 { delta += 65_536 }
                guard delta >= 1 && delta <= maxStepDelta else { continue }
                let start = windowStart(sorted[i].ts)
                guard start < end else { continue }
                update(start) { $0.steps = ($0.steps ?? 0) + delta }
            }
        }

        return byStart.values.sorted { $0.start < $1.start }
    }

    static func line(_ w: Window, timeZone: TimeZone) -> String {
        let hr = w.hr.map(String.init) ?? ""
        let hrv = w.hrvMs.map { String(format: "%.1f", $0) } ?? ""
        let steps = w.steps.map(String.init) ?? ""
        return "\(hr),\(hrv),\(steps),\(timestamp(w.start, timeZone: timeZone))"
    }

    static func render(_ windows: [Window], timeZone: TimeZone) -> String {
        windows.map { line($0, timeZone: timeZone) }.joined(separator: "\n")
    }

    private static let lineFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func timestamp(_ ts: Int, timeZone: TimeZone) -> String {
        lineFormatter.timeZone = timeZone
        return lineFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
}

protocol ShortcutExportReads {
    func hrBuckets(deviceId: String, from: Int, to: Int, bucketSeconds: Int) async throws -> [HRBucket]
    func rrIntervals(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [RRInterval]
    func stepSamples(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [StepSample]
}

extension WhoopStore: ShortcutExportReads {}
