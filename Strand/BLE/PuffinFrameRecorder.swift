import Foundation
import CoreBluetooth
import WhoopProtocol

@MainActor
final class PuffinFrameRecorder {

    static let enabledKey = "noopPuffinCapture"

    private static let flushEvery = 25

    private nonisolated static let directorySoftCapBytes = 50 * 1024 * 1024

    private weak var state: LiveState?
    private let buffer = PuffinCapture()
    private var sinceFlush = 0
    private var fileURL: URL?

    private let fileWriter = PuffinFileWriter()

    private var flushTask: Task<Void, Never>?

    init(state: LiveState) {
        self.state = state
    }

    private var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    private nonisolated static func captureDirectory() throws -> URL {
        let fm = FileManager.default
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                             appropriateFor: nil, create: true)
            .appendingPathComponent("OpenWhoop", isDirectory: true)
            .appendingPathComponent("puffin-captures", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func capture(frame: [UInt8], char: CBUUID) {
        guard isEnabled else { return }
        let tsMs = Int(Date().timeIntervalSince1970 * 1000)
        buffer.record(frame: frame, char: char.uuidString.lowercased(),
                      tsMs: tsMs, hr: state?.heartRate)
        sinceFlush += 1
        state?.puffinCaptureCount = buffer.count
        if sinceFlush >= Self.flushEvery && flushTask == nil {
            flushTask = Task { [weak self] in
                guard let self else { return }
                await self.runFlush()
            }
        }
    }

    func flush() async {

        if let inFlight = flushTask { await inFlight.value }
        guard buffer.count > 0, let url = try? sessionFileURL() else { return }
        if await fileWriter.write(records: buffer.records, to: url) {
            sinceFlush = 0
            state?.puffinCaptureURL = url
        }
    }

    private func runFlush() async {
        defer { flushTask = nil }
        guard buffer.count > 0, let url = try? sessionFileURL() else { return }
        let snapshot = buffer.records
        let ok = await fileWriter.write(records: snapshot, to: url)
        if ok {
            sinceFlush = 0
            state?.puffinCaptureURL = url
        }

    }

    fileprivate nonisolated static func evictOldCaptures(keeping keep: URL) {
        let fm = FileManager.default
        guard let dir = try? captureDirectory() else { return }
        guard let entries = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]) else { return }

        let files = entries
            .filter { $0.pathExtension == "json" }
            .map { (url: $0, size: (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
            .sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
        var total = files.reduce(0) { $0 + $1.size }
        for file in files {
            guard total > directorySoftCapBytes else { break }
            if file.url == keep { continue }
            do {
                try fm.removeItem(at: file.url)
                total -= file.size
            } catch {

            }
        }
    }

    private func sessionFileURL() throws -> URL {
        if let url = fileURL { return url }
        let stamp = Self.fileStampFormatter.string(from: Date())
        let url = try Self.captureDirectory().appendingPathComponent("puffin-\(stamp).json")
        fileURL = url
        return url
    }

    private static let fileStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()
}

private actor PuffinFileWriter {

    func write(records: [PuffinCaptureRecord], to url: URL) -> Bool {
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try enc.encode(records)
            try data.write(to: url, options: .atomic)

            PuffinFrameRecorder.evictOldCaptures(keeping: url)
            return true
        } catch {
            return false
        }
    }
}
