import Foundation
import CoreBluetooth

@MainActor
final class PuffinEventLog {

    private static let softCapBytes = 5 * 1024 * 1024

    private static let eventTypeByte: UInt8 = 0x30
    private static let innerRecordOffset = 8

    nonisolated static func isEventFrame(_ frame: [UInt8]) -> Bool {
        frame.count > innerRecordOffset && frame[innerRecordOffset] == eventTypeByte
    }

    private var handle: FileHandle?
    private var disabled = false

    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: PuffinFrameRecorder.enabledKey)
    }

    private static func logURL() throws -> URL {
        let fm = FileManager.default
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                             appropriateFor: nil, create: true)
            .appendingPathComponent("OpenWhoop", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("puffin-events.jsonl")
    }

    func appendIfEvent(frame: [UInt8], char: CBUUID) {

        guard !disabled, Self.isEventFrame(frame), isEnabled else { return }
        let tsMs = Int(Date().timeIntervalSince1970 * 1000)
        let hex = frame.map { String(format: "%02x", $0) }.joined()
        let line = "{\"ts_ms\":\(tsMs),\"char\":\"\(char.uuidString.lowercased())\",\"hex\":\"\(hex)\"}\n"
        do {
            var h = try openHandle()

            if try h.offset() > UInt64(Self.softCapBytes) {
                close()
                h = try openHandle()
            }
            try h.write(contentsOf: Data(line.utf8))
        } catch {

            disabled = true
        }
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    private func openHandle() throws -> FileHandle {
        if let handle = handle { return handle }
        let url = try Self.logURL()
        let fm = FileManager.default

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size > Self.softCapBytes {
            let old = url.deletingPathExtension().appendingPathExtension("jsonl.1")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: url, to: old)
        }
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil)
        }
        let h = try FileHandle(forWritingTo: url)
        try h.seekToEnd()
        handle = h
        return h
    }
}
