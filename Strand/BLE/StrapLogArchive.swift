import Foundation

final class StrapLogArchive: @unchecked Sendable {

    static let budgetBytes = 2 * 1024 * 1024

    static let segmentBytes = 256 * 1024

    static let currentRunMarker = "===== current app session ====="

    static let legacyFileName = "legacy.log"

    let directory: URL

    let runStart: Int64
    private let budget: Int
    private let segmentLimit: Int

    private let lock = NSLock()
    private var handle: FileHandle?
    private var segment = 0

    private var segmentSize = 0

    private var openLines: [String] = []

    private var unwritten: [String] = []
    private var unwrittenBytes = 0

    private var openAttemptIn = 0

    private var rendered: (previous: String, closed: String)?

    init(directory: URL, budgetBytes: Int = StrapLogArchive.budgetBytes,
         segmentBytes: Int = StrapLogArchive.segmentBytes, now: Date = Date()) {
        self.directory = directory
        self.budget = budgetBytes
        self.segmentLimit = segmentBytes
        self.runStart = Int64((now.timeIntervalSince1970 * 1000).rounded())
    }

    func append(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        unwritten.append(line)
        unwrittenBytes += line.utf8.count + 1
        writeUnwritten()
        guard unwrittenBytes > budget else { return }
        var dropped = 0
        while unwrittenBytes > budget {
            unwrittenBytes -= unwritten[dropped].utf8.count + 1
            dropped += 1
        }
        unwritten.removeFirst(dropped)

        if segment == 0, openLines.isEmpty { segment = 1 }
    }

    private func writeUnwritten() {
        if handle == nil {
            guard openAttemptIn == 0 else { openAttemptIn -= 1; return }
            openSegment()
            guard handle != nil else { openAttemptIn = 63; return }
        }
        var written = 0
        defer { unwritten.removeFirst(written) }
        for line in unwritten {
            let data = Data((line + "\n").utf8)
            if !openLines.isEmpty, segmentSize + data.count > segmentLimit {
                closeSegment()
                openSegment()
                guard handle != nil else { openAttemptIn = 63; return }
            }
            guard (try? handle?.write(contentsOf: data)) != nil else {
                try? handle?.close()
                handle = nil
                openAttemptIn = 63
                return
            }
            segmentSize += data.count
            unwrittenBytes -= data.count
            openLines.append(line)
            written += 1
        }
    }

    func exportText() -> String {
        lock.lock(); defer { lock.unlock() }
        let earlier = renderedEarlier()
        let open = (openLines + unwritten).joined(separator: "\n")
        let current = earlier.closed.isEmpty ? open : open.isEmpty ? earlier.closed : earlier.closed + "\n" + open
        return earlier.previous + current
    }

    func importLegacy(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        let url = directory.appendingPathComponent(Self.legacyFileName)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
        rendered = nil
    }

    private struct File {
        var url: URL
        var run: Int64?
        var index: Int
        var bytes: Int
    }

    static func fileName(run: Int64, segment: Int) -> String {
        String(format: "%013lld-%04ld.log", run, segment)
    }

    private func files() -> [File] {
        let keys: [URLResourceKey] = [.fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys))
            ?? []
        return urls.compactMap { url -> File? in
            let name = url.lastPathComponent
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if name == Self.legacyFileName { return File(url: url, run: nil, index: 0, bytes: bytes) }
            let parts = name.dropLast(4).split(separator: "-")
            guard name.hasSuffix(".log"), parts.count == 2,
                  let run = Int64(parts[0]), let index = Int(parts[1]) else { return nil }
            return File(url: url, run: run, index: index, bytes: bytes)
        }
        .sorted { ($0.run ?? -1, $0.index) < ($1.run ?? -1, $1.index) }
    }

    private func openSegment() {
        let url = directory.appendingPathComponent(Self.fileName(run: runStart, segment: segment))
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        prune()
    }

    private func closeSegment() {
        try? handle?.close()
        handle = nil
        if let earlier = rendered {
            let closing = openLines.joined(separator: "\n")
            rendered = (earlier.previous, earlier.closed.isEmpty ? closing : earlier.closed + "\n" + closing)
        }
        segment += 1
        segmentSize = 0
        openLines = []
    }

    private func prune() {
        let open = Self.fileName(run: runStart, segment: segment)
        var all = files()
        var total = all.reduce(0) { $0 + $1.bytes }
        while total > budget, let oldest = all.first(where: { $0.url.lastPathComponent != open }) {
            try? FileManager.default.removeItem(at: oldest.url)
            total -= oldest.bytes
            all.removeAll { $0.url == oldest.url }
            rendered = nil
        }
    }

    private func renderedEarlier() -> (previous: String, closed: String) {
        if let rendered { return rendered }
        let open = Self.fileName(run: runStart, segment: segment)
        var legacy: [String] = []
        var runs: [(start: Int64, lines: [String], clipped: Bool)] = []
        var closed: [String] = []
        for file in files() where file.url.lastPathComponent != open {
            let lines = Self.lines(of: file.url)
            guard let run = file.run else { legacy += lines; continue }
            if run == runStart { closed += lines; continue }
            if let last = runs.last, last.start == run {
                runs[runs.count - 1].lines += lines
            } else {
                runs.append((run, lines, file.index > 0))
            }
        }
        let result = (previous: Self.render(legacy: legacy, runs: runs, currentStart: runStart),
                      closed: closed.joined(separator: "\n"))
        rendered = result
        return result
    }

    static func legacyRingLines(generations: [[String]], tail: [String], now: Date) -> [String] {
        var lines = generations.flatMap { $0 }
        if !tail.isEmpty {
            lines.append(header(lines: tail.count, clipped: false,
                                rolledAt: Int64((now.timeIntervalSince1970 * 1000).rounded())))
            lines += tail
        }
        return lines
    }

    static func header(lines: Int, clipped: Bool, rolledAt: Int64) -> String {
        let iso = ISO8601DateFormatter()
        iso.timeZone = TimeZone(identifier: "UTC")
        let rolled = iso.string(from: Date(timeIntervalSince1970: TimeInterval(rolledAt / 1000)))
        let count = "\(lines) line(s)" + (clipped ? ", head clipped" : "")
        return "===== previous app session, \(count), rolled at \(rolled) (this launch) ====="
    }

    static func render(legacy: [String], runs: [(start: Int64, lines: [String], clipped: Bool)],
                       currentStart: Int64) -> String {
        guard !legacy.isEmpty || !runs.isEmpty else { return "" }
        var out = legacy
        for (i, run) in runs.enumerated() {
            let next = i + 1 < runs.count ? runs[i + 1].start : currentStart
            out.append(header(lines: run.lines.count, clipped: run.clipped, rolledAt: next))
            out += run.lines
        }
        return out.joined(separator: "\n") + "\n" + currentRunMarker + "\n"
    }

    private static func lines(of url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return [] }
        var lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }
}
