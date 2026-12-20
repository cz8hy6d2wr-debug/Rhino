import Foundation
import CoreBluetooth
import WhoopProtocol
import StrandAnalytics

enum PuffinOpticalExperimentPhase: String, CaseIterable, Sendable {
    case onWristStill = "on_wrist_still"
    case gentlePressure = "gentle_pressure"
    case offWristDark = "off_wrist_dark"
    case offWristRoomLight = "off_wrist_room_light"
    case onWristAgain = "on_wrist_again"
    case pacedBreathingSlow = "paced_breathing_slow"
    case pacedBreathingNormal = "paced_breathing_normal"
    case experimentEnd = "experiment_end"

    var displayName: String {
        switch self {
        case .onWristStill: return String(localized: "On wrist · still")
        case .gentlePressure: return String(localized: "On wrist · gentle pressure")
        case .offWristDark: return String(localized: "Off wrist · sensor covered")
        case .offWristRoomLight: return String(localized: "Off wrist · room light")
        case .onWristAgain: return String(localized: "On wrist · again")
        case .pacedBreathingSlow: return String(localized: "On wrist · slow paced breathing")
        case .pacedBreathingNormal: return String(localized: "On wrist · normal breathing")
        case .experimentEnd: return String(localized: "End experiment")
        }
    }
}

@MainActor
final class PuffinDeepBufferLog {

    private static let softCapBytes = 60 * 1024 * 1024

    private static let deepTypeByte: UInt8 = 0x2F
    private static let innerRecordOffset = 8

    private static let minBufferBytes = 1000

    nonisolated static func isDeepBuffer(_ frame: [UInt8]) -> Bool {
        frame.count > innerRecordOffset
            && frame.count >= minBufferBytes
            && frame[innerRecordOffset] == deepTypeByte
    }

    private var handle: FileHandle?
    private var disabled = false

    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: PuffinFrameRecorder.enabledKey)
    }

    private struct MarkerLine: Encodable {
        let kind: String
        let label: String
        let unixTs: Int
        let tsMs: Int

        enum CodingKeys: String, CodingKey {
            case kind, label
            case unixTs = "unix_ts"
            case tsMs = "ts_ms"
        }
    }

    private static func logURL() throws -> URL {
        let fm = FileManager.default
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                             appropriateFor: nil, create: true)
            .appendingPathComponent("OpenWhoop", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("puffin-deepbuffers.jsonl")
    }

    private static func strapTs(_ frame: [UInt8]) -> UInt32? {
        guard frame.count > 18 else { return nil }
        return UInt32(frame[15]) | (UInt32(frame[16]) << 8) | (UInt32(frame[17]) << 16) | (UInt32(frame[18]) << 24)
    }

    nonisolated static func decodedImuField(_ frame: [UInt8]) -> String {
        guard frame.count == Whoop5RawImu.bufferLength,
              let decoded = Whoop5RawImu.decode(frame) else { return "" }
        let features = ImuFeatureExtractor.extract(decoded.samples, sampleRateHz: decoded.sampleRateHz)
        guard let data = try? JSONEncoder().encode(features),
              let json = String(data: data, encoding: .utf8) else { return "" }
        return ",\"imu\":\(json)"
    }

    func appendIfDeepBuffer(frame: [UInt8], char: CBUUID, isOffload: Bool) {
        guard !disabled, Self.isDeepBuffer(frame), isEnabled else { return }
        let tsMs = Int(Date().timeIntervalSince1970 * 1000)
        let strapTs = Self.strapTs(frame).map { String($0) } ?? "null"

        let hex = frame.hexLower

        let imu = Self.decodedImuField(frame)
        let line = "{\"ts_ms\":\(tsMs),\"strap_ts\":\(strapTs),\"size\":\(frame.count),"
            + "\"offload\":\(isOffload),\"char\":\"\(char.uuidString.lowercased())\",\"hex\":\"\(hex)\"\(imu)}\n"
        do {
            try append(line)
        } catch {

            disabled = true
        }
    }

    @discardableResult
    func appendOpticalPhase(_ phase: PuffinOpticalExperimentPhase, now: Date = Date()) -> Bool {
        guard !disabled, isEnabled else { return false }
        let tsMs = Int(now.timeIntervalSince1970 * 1000)
        let unixTs = Int(now.timeIntervalSince1970)
        guard let line = Self.markerJSONLine(phase: phase, tsMs: tsMs, unixTs: unixTs) else {
            return false
        }
        do {
            try append(line + "\n")
            return true
        } catch {
            disabled = true
            return false
        }
    }

    nonisolated static func markerJSONLine(
        phase: PuffinOpticalExperimentPhase, tsMs: Int, unixTs: Int
    ) -> String? {
        let marker = MarkerLine(kind: "optical_phase", label: phase.rawValue,
                                unixTs: unixTs, tsMs: tsMs)
        guard let data = try? JSONEncoder().encode(marker) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func opticalExperimentURL() -> URL? {
        close()
        guard let url = try? Self.logURL(), FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    private func append(_ line: String) throws {
        var h = try openHandle()
        if try h.offset() > UInt64(Self.softCapBytes) {
            close()
            h = try openHandle()
        }
        try h.write(contentsOf: Data(line.utf8))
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
