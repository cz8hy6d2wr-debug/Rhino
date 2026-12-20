import Foundation
import WhoopStore

final class OuraRawDump {
    private let deviceId: String
    private let log: (String) -> Void
    private let directory: URL?
    private var fileURL: URL?
    private var resolveFailed = false
    private var announced = false
    private var sessionBytes = 0
    private var ceilingHit = false

    static let maxSessionBytes = 25 * 1024 * 1024

    static let retainedGenerations = 8

    static let minRolledBytes = 16 * 1024

    static let maxRetainedBytes = 64 * 1024 * 1024

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    init(deviceId: String, log: @escaping (String) -> Void, directory: URL? = nil) {
        self.deviceId = deviceId
        self.log = log
        self.directory = directory
    }

    func record(bytes: [UInt8]) {
        guard !bytes.isEmpty, let url = resolveURL() else { return }

        let now = Date()
        let line = OuraRawDumpLine.encode(
            deviceId: deviceId, utc: Int(now.timeIntervalSince1970),
            iso: Self.iso.string(from: now), bytes: bytes)

        guard let data = (line + "\n").data(using: .utf8) else { return }

        guard sessionBytes + data.count <= Self.maxSessionBytes else {
            if !ceilingHit {
                ceilingHit = true
                log("Oura: raw capture reached its \(Self.maxSessionBytes / (1024 * 1024)) MB session "
                    + "ceiling - no longer appending (the file is NOT rolled mid-session)")
            }
            return
        }

        do {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            handle.write(data)
            sessionBytes += data.count
        } catch {
            log("Oura: raw dump write failed - \(error.localizedDescription)")
            return
        }

        if !announced {
            announced = true
            log("Oura: raw notification capture → \(url.path) [undecoded TLV bytes, JSONL; reframe offline]")
        }
    }

    private func resolveURL() -> URL? {
        if let fileURL { return fileURL }
        if resolveFailed { return nil }
        do {
            let dir: URL
            if let directory {
                dir = directory
            } else {
                let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
                dir = base.appendingPathComponent("OpenWhoop/Diagnostics", isDirectory: true)
            }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let safeId = deviceId.replacingOccurrences(of: "/", with: "_")
            let url = dir.appendingPathComponent("oura-raw-\(safeId).jsonl")

            let existing = Self.byteSize(url)
            if existing >= Self.minRolledBytes {
                rollGenerations(in: dir, base: url)
                pruneRetained(in: dir, base: url)
            } else if existing > 0 {
                try? FileManager.default.removeItem(at: url)
            }
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            sessionBytes = 0
            fileURL = url
            return url
        } catch {
            resolveFailed = true
            log("Oura: raw dump unavailable - \(error.localizedDescription)")
            return nil
        }
    }

    static func generationURL(base: URL, index: Int) -> URL {
        base.deletingLastPathComponent()
            .appendingPathComponent(base.lastPathComponent + ".\(index)")
    }

    private static func byteSize(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
    }

    private func rollGenerations(in dir: URL, base url: URL) {
        let oldest = Self.generationURL(base: url, index: Self.retainedGenerations)
        try? FileManager.default.removeItem(at: oldest)
        var index = Self.retainedGenerations - 1
        while index >= 1 {
            let from = Self.generationURL(base: url, index: index)
            let to = Self.generationURL(base: url, index: index + 1)
            if FileManager.default.fileExists(atPath: from.path) {
                try? FileManager.default.removeItem(at: to)
                try? FileManager.default.moveItem(at: from, to: to)
            }
            index -= 1
        }
        try? FileManager.default.moveItem(at: url, to: Self.generationURL(base: url, index: 1))
    }

    private func pruneRetained(in dir: URL, base url: URL) {
        var total = 0
        var kept: [URL] = []
        for index in 1...Self.retainedGenerations {
            let gen = Self.generationURL(base: url, index: index)
            let size = Self.byteSize(gen)
            guard size > 0 else { continue }
            total += size
            kept.append(gen)
        }
        guard total > Self.maxRetainedBytes else { return }
        for gen in kept.reversed() {
            guard total > Self.maxRetainedBytes else { break }
            total -= Self.byteSize(gen)
            try? FileManager.default.removeItem(at: gen)
        }
        log("Oura: raw capture ring pruned to its \(Self.maxRetainedBytes / (1024 * 1024)) MB budget")
    }
}
