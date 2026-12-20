import Foundation
import WhoopProtocol

struct RawHistoryArchive {

    static let fileName = "rejected_history.jsonl"

    static let maxBytes = 5 * 1024 * 1024

    static let perVersionFloor = 64

    static let zeroPayloadFloor = 8

    static func payloadStart(_ family: DeviceFamily) -> Int { family == .whoop5 ? 21 : 17 }

    static let crcTrailerBytes = 4

    static let minPayloadBytesToJudge = 32

    static func hasZeroPayload(_ frame: [UInt8], family: DeviceFamily) -> Bool {
        let start = payloadStart(family)
        let end = frame.count - crcTrailerBytes
        guard end - start >= minPayloadBytesToJudge else { return false }
        for i in start..<end where frame[i] != 0 { return false }
        return true
    }

    enum Result {

        case written(count: Int)

        case capReached(count: Int)

        case failed
    }

    private let directory: URL

    private let maxBytes: Int
    private let perVersionFloor: Int
    private let zeroPayloadFloor: Int

    init(directory: URL? = nil,
         maxBytes: Int = RawHistoryArchive.maxBytes,
         perVersionFloor: Int = RawHistoryArchive.perVersionFloor,
         zeroPayloadFloor: Int = RawHistoryArchive.zeroPayloadFloor) {
        if let directory {
            self.directory = directory
        } else {
            let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                     in: .userDomainMask,
                                                     appropriateFor: nil, create: true))
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.directory = base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
        }
        self.maxBytes = maxBytes
        self.perVersionFloor = perVersionFloor
        self.zeroPayloadFloor = zeroPayloadFloor
        #if os(iOS)

        try? prepareStorageForBackgroundAccess()
        #endif
    }

    var fileURL: URL { directory.appendingPathComponent(RawHistoryArchive.fileName) }

    static func versionByte(_ frame: [UInt8], family: DeviceFamily) -> Int {
        let idx = family == .whoop5 ? 9 : 5
        return frame.count > idx ? Int(frame[idx]) : -1
    }

    private struct VersionKey: Hashable { let family: String; let version: Int }

    func archive(_ frames: [[UInt8]], trim: UInt32, family: DeviceFamily) -> Result {
        guard !frames.isEmpty else { return .written(count: 0) }
        let url = fileURL

        do {
            try prepareStorageForBackgroundAccess()
        } catch {
            return .failed
        }
        let capturedAtMs = Date().timeIntervalSince1970 * 1000

        let newLines: [String] = frames.map { f in

            let hex = f.hexLower

            return "{\"capturedAtMs\":\(capturedAtMs),\"trim\":\(Int(trim)),"
                + "\"family\":\"\(family.rawValue)\",\"frameHex\":\"\(hex)\"}\n"
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let existingSize = (attrs?[.size] as? Int) ?? 0
        let incomingBytes = newLines.reduce(0) { $0 + $1.utf8.count }

        if existingSize + incomingBytes <= maxBytes {
            let data = Data(newLines.joined().utf8)
            do {
                try appendDurably(data, to: url)
                return .written(count: frames.count)
            } catch {
                return .failed
            }
        }

        if incomingBytes > maxBytes {
            return .capReached(count: frames.count)
        }

        let existing = (try? String(contentsOf: url, encoding: .utf8))
            .map { $0.split(separator: "\n", omittingEmptySubsequences: true).map { String($0) + "\n" } } ?? []
        let kept = RawHistoryArchive.evictLines(existing + newLines, maxBytes: maxBytes,
                                               floor: perVersionFloor, zeroFloor: zeroPayloadFloor)
        let data = Data(kept.joined().utf8)
        do {
            try data.write(to: url, options: .atomic)
            applyBackgroundProtectionToArchive()
            return .written(count: frames.count)
        } catch {
            return .failed
        }
    }

    private func appendDurably(_ data: Data, to url: URL) throws {
        try prepareStorageForBackgroundAccess()
        if FileManager.default.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } else {
            try data.write(to: url, options: .atomic)
            applyBackgroundProtectionToArchive()
        }
    }

    private func prepareStorageForBackgroundAccess() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        let protection: [FileAttributeKey: Any] = [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
        ]
        try? fm.setAttributes(protection, ofItemAtPath: directory.path)
        if fm.fileExists(atPath: fileURL.path) {
            try? fm.setAttributes(protection, ofItemAtPath: fileURL.path)
        }
        #endif
    }

    private func applyBackgroundProtectionToArchive() {
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path
        )
        #endif
    }

    private struct LineClass { let key: VersionKey; let zeroPayload: Bool }

    private static func lineClass(_ line: String) -> LineClass? {
        guard let (bytes, family) = parseArchiveLine(line) else { return nil }
        return LineClass(key: VersionKey(family: family.rawValue,
                                         version: versionByte(bytes, family: family)),
                         zeroPayload: hasZeroPayload(bytes, family: family))
    }

    static func parseArchiveLine<S: StringProtocol>(_ line: S) -> (frame: [UInt8], family: DeviceFamily)? {
        guard let fr = line.range(of: "\"family\":\""),
              let hr = line.range(of: "\"frameHex\":\"") else { return nil }
        let fam = String(line[fr.upperBound...].prefix { $0 != "\"" })
        let hex = line[hr.upperBound...].prefix { $0 != "\"" }
        guard let family = DeviceFamily(rawValue: fam), hex.count % 2 == 0 else { return nil }
        var bytes = [UInt8](); bytes.reserveCapacity(hex.count / 2); var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let b = UInt8(hex[i..<j], radix: 16) else { return nil }
            bytes.append(b); i = j
        }
        return (bytes, family)
    }

    static let lowWaterDivisor = 8

    static func evictLines(_ lines: [String], maxBytes: Int, floor: Int,
                           zeroFloor: Int = RawHistoryArchive.zeroPayloadFloor) -> [String] {

        let classes = lines.map { lineClass($0) }
        var protectedIdx = Set<Int>()
        var seenInformative: [VersionKey: Int] = [:]
        var seenZero: [VersionKey: Int] = [:]
        for idx in lines.indices.reversed() {
            guard let c = classes[idx] else { continue }
            if c.zeroPayload {
                let n = (seenZero[c.key] ?? 0)
                if n < zeroFloor { protectedIdx.insert(idx); seenZero[c.key] = n + 1 }
            } else {
                let n = (seenInformative[c.key] ?? 0)
                if n < floor { protectedIdx.insert(idx); seenInformative[c.key] = n + 1 }
            }
        }
        var total = lines.reduce(0) { $0 + $1.utf8.count }
        guard total > maxBytes else { return lines }
        let target = maxBytes - maxBytes / lowWaterDivisor

        var dropped = Set<Int>()
        func evict(_ admits: (Int) -> Bool) {
            for idx in lines.indices where total > target {
                if protectedIdx.contains(idx) || dropped.contains(idx) { continue }
                guard admits(idx) else { continue }
                dropped.insert(idx)
                total -= lines[idx].utf8.count
            }
        }
        evict { classes[$0] == nil }
        evict { classes[$0]?.zeroPayload == true }
        evict { _ in true }
        return lines.enumerated().filter { !dropped.contains($0.offset) }.map(\.element)
    }

    func readAll() -> [(frame: [UInt8], family: DeviceFamily)] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { RawHistoryArchive.parseArchiveLine($0) }
    }

    @discardableResult
    func replay(into store: BackfillStoreWriting, deviceId: String) async throws -> Int {
        let archived = readAll()
        var rows = 0
        for family in Set(archived.map(\.family)) {
            let parsed = archived.filter { $0.family == family }.map { parseFrame($0.frame, family: family) }

            let streams = extractHistoricalStreams(parsed, deviceClockRef: 0, wallClockRef: 0,
                                                   family: family,
                                                   subLagInterp: PuffinExperiment.ppgHrSubLagInterpEnabled)

            rows += (try await store.insert(streams, deviceId: deviceId)).gravity
        }
        return rows
    }
}
