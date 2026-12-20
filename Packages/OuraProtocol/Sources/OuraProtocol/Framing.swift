import Foundation

public struct OuraOuterFrame: Equatable, Sendable {
    public let op: UInt8
    public let body: [UInt8]
    public init(op: UInt8, body: [UInt8]) { self.op = op; self.body = body }

    public var totalLength: Int { 2 + body.count }
}

public struct OuraSecureFrame: Equatable, Sendable {
    public let subop: UInt8
    public let subBody: [UInt8]
    public init(subop: UInt8, subBody: [UInt8]) { self.subop = subop; self.subBody = subBody }
}

public enum OuraFraming {

    public static let secureSessionOp: UInt8 = 0x2F

    public static let getEventsResponseOp: UInt8 = 0x11

    public static let batteryResponseOp: UInt8 = 0x0D

    public static let syncTimeResponseOp: UInt8 = 0x13

    public static func parseSyncTimeResponse(_ body: [UInt8]) -> (deviceTimestamp: UInt32, status: UInt8)? {
        guard body.count >= 5 else { return nil }
        let ts = UInt32(body[0]) | (UInt32(body[1]) << 8) | (UInt32(body[2]) << 16) | (UInt32(body[3]) << 24)
        return (ts, body[4])
    }

    public static func parseGetEventsResponse(_ body: [UInt8]) -> (eventsReceived: UInt8, bytesLeft: UInt32, moreData: Bool)? {
        guard body.count >= 6 else { return nil }
        let eventsReceived = body[0]
        let bytesLeft = UInt32(body[2]) | (UInt32(body[3]) << 8) | (UInt32(body[4]) << 16) | (UInt32(body[5]) << 24)
        return (eventsReceived, bytesLeft, bytesLeft > 0)
    }

    public static func parseOuterFrame(_ bytes: [UInt8]) -> OuraOuterFrame? {
        guard bytes.count >= 2 else { return nil }
        let op = bytes[0]
        let len = Int(bytes[1])
        guard bytes.count >= 2 + len else { return nil }
        return OuraOuterFrame(op: op, body: Array(bytes[2..<(2 + len)]))
    }

    public static func parseOuterFrames(_ bytes: [UInt8]) -> [OuraOuterFrame] {
        var out: [OuraOuterFrame] = []
        var i = 0
        while i + 2 <= bytes.count {
            let len = Int(bytes[i + 1])
            let total = 2 + len
            guard i + total <= bytes.count else { break }
            out.append(OuraOuterFrame(op: bytes[i], body: Array(bytes[(i + 2)..<(i + total)])))
            i += total
        }
        return out
    }

    public static func parseSecureFrame(_ frame: OuraOuterFrame) -> OuraSecureFrame? {
        guard frame.op == secureSessionOp, let subop = frame.body.first else { return nil }
        return OuraSecureFrame(subop: subop, subBody: Array(frame.body.dropFirst()))
    }
}

public struct OuraRecord: Equatable, Sendable {
    public let type: UInt8
    public let ringTimestamp: UInt32
    public let payload: [UInt8]
    public init(type: UInt8, ringTimestamp: UInt32, payload: [UInt8]) {
        self.type = type
        self.ringTimestamp = ringTimestamp
        self.payload = payload
    }

    public var counter: UInt16 { UInt16(ringTimestamp & 0xFFFF) }

    public var session: UInt16 { UInt16((ringTimestamp >> 16) & 0xFFFF) }

    public var totalLength: Int { payload.count + 4 + 2 }
}

public extension OuraFraming {

    static let minRecordLen = 4

    static func parseRecord(_ bytes: [UInt8]) -> OuraRecord? {
        guard bytes.count >= 6 else { return nil }
        let type = bytes[0]
        let len = Int(bytes[1])
        guard len >= minRecordLen else { return nil }

        let rt = UInt32(bytes[2])
            | (UInt32(bytes[3]) << 8)
            | (UInt32(bytes[4]) << 16)
            | (UInt32(bytes[5]) << 24)

        let end = min(2 + len, bytes.count)
        let payload = end > 6 ? Array(bytes[6..<end]) : []
        return OuraRecord(type: type, ringTimestamp: rt, payload: payload)
    }

    static func tiledRecords(_ bytes: [UInt8]) -> [OuraRecord]? {
        var out: [OuraRecord] = []
        var i = 0
        while i < bytes.count {
            guard i + 2 <= bytes.count else { return nil }
            let len = Int(bytes[i + 1])
            let end = i + 2 + len
            guard len >= minRecordLen, end <= bytes.count,
                  let rec = parseRecord(Array(bytes[i..<end])) else { return nil }
            out.append(rec)
            i = end
        }
        return out.isEmpty ? nil : out
    }
}

public final class OuraReassembler {
    public init() {}

    public func feed(_ fragment: [UInt8]) -> [OuraRecord] {
        guard let rec = OuraFraming.parseRecord(fragment) else { return [] }

        if let packed = OuraFraming.tiledRecords(fragment), packed.count >= 2 { return packed }
        return [rec]
    }

    public func reset() {}

    public var bufferedByteCount: Int { 0 }
}
