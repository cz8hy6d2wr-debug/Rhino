import Foundation

private let crc8Table: [UInt8] = [
    0x00, 0x07, 0x0E, 0x09, 0x1C, 0x1B, 0x12, 0x15, 0x38, 0x3F, 0x36, 0x31, 0x24, 0x23, 0x2A, 0x2D,
    0x70, 0x77, 0x7E, 0x79, 0x6C, 0x6B, 0x62, 0x65, 0x48, 0x4F, 0x46, 0x41, 0x54, 0x53, 0x5A, 0x5D,
    0xE0, 0xE7, 0xEE, 0xE9, 0xFC, 0xFB, 0xF2, 0xF5, 0xD8, 0xDF, 0xD6, 0xD1, 0xC4, 0xC3, 0xCA, 0xCD,
    0x90, 0x97, 0x9E, 0x99, 0x8C, 0x8B, 0x82, 0x85, 0xA8, 0xAF, 0xA6, 0xA1, 0xB4, 0xB3, 0xBA, 0xBD,
    0xC7, 0xC0, 0xC9, 0xCE, 0xDB, 0xDC, 0xD5, 0xD2, 0xFF, 0xF8, 0xF1, 0xF6, 0xE3, 0xE4, 0xED, 0xEA,
    0xB7, 0xB0, 0xB9, 0xBE, 0xAB, 0xAC, 0xA5, 0xA2, 0x8F, 0x88, 0x81, 0x86, 0x93, 0x94, 0x9D, 0x9A,
    0x27, 0x20, 0x29, 0x2E, 0x3B, 0x3C, 0x35, 0x32, 0x1F, 0x18, 0x11, 0x16, 0x03, 0x04, 0x0D, 0x0A,
    0x57, 0x50, 0x59, 0x5E, 0x4B, 0x4C, 0x45, 0x42, 0x6F, 0x68, 0x61, 0x66, 0x73, 0x74, 0x7D, 0x7A,
    0x89, 0x8E, 0x87, 0x80, 0x95, 0x92, 0x9B, 0x9C, 0xB1, 0xB6, 0xBF, 0xB8, 0xAD, 0xAA, 0xA3, 0xA4,
    0xF9, 0xFE, 0xF7, 0xF0, 0xE5, 0xE2, 0xEB, 0xEC, 0xC1, 0xC6, 0xCF, 0xC8, 0xDD, 0xDA, 0xD3, 0xD4,
    0x69, 0x6E, 0x67, 0x60, 0x75, 0x72, 0x7B, 0x7C, 0x51, 0x56, 0x5F, 0x58, 0x4D, 0x4A, 0x43, 0x44,
    0x19, 0x1E, 0x17, 0x10, 0x05, 0x02, 0x0B, 0x0C, 0x21, 0x26, 0x2F, 0x28, 0x3D, 0x3A, 0x33, 0x34,
    0x4E, 0x49, 0x40, 0x47, 0x52, 0x55, 0x5C, 0x5B, 0x76, 0x71, 0x78, 0x7F, 0x6A, 0x6D, 0x64, 0x63,
    0x3E, 0x39, 0x30, 0x37, 0x22, 0x25, 0x2C, 0x2B, 0x06, 0x01, 0x08, 0x0F, 0x1A, 0x1D, 0x14, 0x13,
    0xAE, 0xA9, 0xA0, 0xA7, 0xB2, 0xB5, 0xBC, 0xBB, 0x96, 0x91, 0x98, 0x9F, 0x8A, 0x8D, 0x84, 0x83,
    0xDE, 0xD9, 0xD0, 0xD7, 0xC2, 0xC5, 0xCC, 0xCB, 0xE6, 0xE1, 0xE8, 0xEF, 0xFA, 0xFD, 0xF4, 0xF3,
]

public func crc8(_ bytes: [UInt8], _ from: Int = 0, _ to: Int? = nil) -> UInt8 {
    let upper = to ?? bytes.count
    var crc: UInt8 = 0
    var i = from
    while i < upper {
        crc = crc8Table[Int(crc ^ bytes[i])]
        i += 1
    }
    return crc
}

private let crc32Table: [UInt32] = {
    var table = [UInt32](repeating: 0, count: 256)
    for i in 0..<256 {
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        table[i] = c
    }
    return table
}()

public func crc32(_ bytes: [UInt8], _ from: Int = 0, _ to: Int? = nil) -> UInt32 {
    let upper = to ?? bytes.count
    var crc: UInt32 = 0xFFFFFFFF
    var i = from
    while i < upper {
        crc = crc32Table[Int((crc ^ UInt32(bytes[i])) & 0xFF)] ^ (crc >> 8)
        i += 1
    }
    return crc ^ 0xFFFFFFFF
}

public func crc16Modbus(_ bytes: [UInt8], _ from: Int = 0, _ to: Int? = nil) -> UInt16 {
    let upper = to ?? bytes.count
    var crc: UInt16 = 0xFFFF
    var i = from
    while i < upper {
        crc ^= UInt16(bytes[i])
        for _ in 0..<8 {
            if crc & 1 == 1 {
                crc = (crc >> 1) ^ 0xA001
            } else {
                crc >>= 1
            }
        }
        i += 1
    }
    return crc
}

public enum FrameRejectReason: String, Codable, Equatable, Sendable, CaseIterable {

    case none

    case noStartOfFrame

    case belowMinimumLength

    case lengthMismatch

    case headerChecksumMismatch

    case payloadCRCMismatch
}

public enum FrameLimits {
    public static let whoop4MinimumFrameBytes = 11
    public static let whoop5MinimumFrameBytes = 13

    public static func minimumFrameBytes(for family: DeviceFamily) -> Int {
        switch family {
        case .whoop4: return whoop4MinimumFrameBytes
        case .whoop5: return whoop5MinimumFrameBytes
        }
    }
}

public struct FrameCheck: Equatable {

    public let ok: Bool
    public let length: Int?
    public let crc8OK: Bool?
    public let crc32OK: Bool?

    public let reason: FrameRejectReason
    public init(ok: Bool, length: Int? = nil, crc8OK: Bool? = nil, crc32OK: Bool? = nil,
                reason: FrameRejectReason = .none) {
        self.ok = ok
        self.length = length
        self.crc8OK = crc8OK
        self.crc32OK = crc32OK
        self.reason = reason
    }
}

@inline(__always)
private func integrityRejectReason(headerCRCOK: Bool, payloadCRCOK: Bool) -> FrameRejectReason {
    if !headerCRCOK { return .headerChecksumMismatch }
    return payloadCRCOK ? .none : .payloadCRCMismatch
}

@inline(__always)
private func u16le(_ bytes: [UInt8], _ off: Int) -> Int {
    Int(bytes[off]) | (Int(bytes[off + 1]) << 8)
}

@inline(__always)
private func u32le(_ bytes: [UInt8], _ off: Int) -> UInt32 {
    UInt32(bytes[off]) | (UInt32(bytes[off + 1]) << 8)
        | (UInt32(bytes[off + 2]) << 16) | (UInt32(bytes[off + 3]) << 24)
}

public func verifyFrame(_ frame: [UInt8]) -> FrameCheck {
    guard frame.first == 0xAA else {
        return FrameCheck(ok: false, reason: .noStartOfFrame)
    }
    guard frame.count >= FrameLimits.whoop4MinimumFrameBytes else {

        return FrameCheck(ok: false, reason: .belowMinimumLength)
    }
    let length = u16le(frame, 1)
    let total = length + 4

    let crc8OK = crc8(frame, 1, 3) == frame[3]
    if total < FrameLimits.whoop4MinimumFrameBytes {
        return FrameCheck(ok: false, length: length, crc8OK: crc8OK, reason: .belowMinimumLength)
    }
    if total != frame.count {

        let crc32OK = total <= frame.count
            ? crc32(frame, 4, length) == u32le(frame, length)
            : nil
        return FrameCheck(ok: false, length: length, crc8OK: crc8OK, crc32OK: crc32OK,
                          reason: .lengthMismatch)
    }

    let crc32OK = crc32(frame, 4, length) == u32le(frame, length)
    let reason = integrityRejectReason(headerCRCOK: crc8OK, payloadCRCOK: crc32OK)
    return FrameCheck(ok: reason == .none, length: length, crc8OK: crc8OK, crc32OK: crc32OK,
                      reason: reason)
}

public func verifyFrame(_ frame: [UInt8], family: DeviceFamily) -> FrameCheck {
    switch family {
    case .whoop4:
        return verifyFrame(frame)
    case .whoop5:
        return verifyFrameWhoop5(frame)
    }
}

private func verifyFrameWhoop5(_ frame: [UInt8]) -> FrameCheck {
    guard frame.first == 0xAA else {
        return FrameCheck(ok: false, reason: .noStartOfFrame)
    }

    guard frame.count >= FrameLimits.whoop5MinimumFrameBytes else {
        return FrameCheck(ok: false, reason: .belowMinimumLength)
    }

    let declaredLength = u16le(frame, 2)
    let total = declaredLength + 8

    let wantHeaderCRC = crc16Modbus(frame, 0, 6)
    let gotHeaderCRC = UInt16(frame[6]) | (UInt16(frame[7]) << 8)
    let headerCRCOK = wantHeaderCRC == gotHeaderCRC

    if total < FrameLimits.whoop5MinimumFrameBytes {
        let diagnosticCRC32OK: Bool? = declaredLength >= 4 && total <= frame.count
            ? crc32(frame, 8, total - 4) == u32le(frame, total - 4)
            : nil
        return FrameCheck(ok: false, length: declaredLength, crc8OK: headerCRCOK,
                          crc32OK: diagnosticCRC32OK, reason: .belowMinimumLength)
    }
    if total != frame.count {

        let diagnosticCRC32OK: Bool? = total <= frame.count
            ? crc32(frame, 8, total - 4) == u32le(frame, total - 4)
            : nil
        return FrameCheck(ok: false, length: declaredLength, crc8OK: headerCRCOK,
                          crc32OK: diagnosticCRC32OK, reason: .lengthMismatch)
    }

    let payloadEnd = total - 4
    let crc32OK = crc32(frame, 8, payloadEnd) == u32le(frame, payloadEnd)
    let reason = integrityRejectReason(headerCRCOK: headerCRCOK, payloadCRCOK: crc32OK)

    return FrameCheck(ok: reason == .none, length: declaredLength, crc8OK: headerCRCOK,
                      crc32OK: crc32OK, reason: reason)
}

public func frameFromPayload(_ data: [UInt8], type: UInt8, seq: UInt8 = 0, cmd: UInt8 = 0) -> [UInt8] {
    let inner: [UInt8] = [type, seq, cmd] + data
    let length = inner.count + 4
    var frame: [UInt8] = [0xAA, UInt8(length & 0xFF), UInt8((length >> 8) & 0xFF)]
    frame.append(crc8(frame, 1, 3))
    frame.append(contentsOf: inner)
    let c = crc32(inner)
    frame.append(UInt8(c & 0xFF))
    frame.append(UInt8((c >> 8) & 0xFF))
    frame.append(UInt8((c >> 16) & 0xFF))
    frame.append(UInt8((c >> 24) & 0xFF))
    return frame
}

public func puffinCommandFrame(cmd: UInt8, seq: UInt8, payload: [UInt8] = [0x00],
                               type: UInt8 = 35, header: [UInt8] = [0x00, 0x01]) -> [UInt8] {

    var inner: [UInt8] = [type, seq, cmd] + payload
    let pad = (4 - inner.count % 4) % 4
    if pad > 0 { inner += [UInt8](repeating: 0, count: pad) }
    let declLen = inner.count + 4
    var frame: [UInt8] = [0xAA, 0x01,
                          UInt8(declLen & 0xFF), UInt8((declLen >> 8) & 0xFF),
                          header[0], header[1]]
    let c16 = crc16Modbus(Array(frame[0..<6]))
    frame.append(UInt8(c16 & 0xFF)); frame.append(UInt8((c16 >> 8) & 0xFF))
    frame.append(contentsOf: inner)
    let c32 = crc32(inner)
    frame.append(UInt8(c32 & 0xFF)); frame.append(UInt8((c32 >> 8) & 0xFF))
    frame.append(UInt8((c32 >> 16) & 0xFF)); frame.append(UInt8((c32 >> 24) & 0xFF))
    return frame
}

public final class Reassembler {

    private var buf: [UInt8] = []
    private var head = 0
    private let family: DeviceFamily

    static let maxFrameBytes = 8192

    public private(set) var belowMinimumLengthDrops = 0

    public private(set) var headerChecksumDrops = 0

    public init(family: DeviceFamily = .whoop4) {
        self.family = family
    }

    public func feed(_ fragment: [UInt8]) -> [[UInt8]] {
        buf.append(contentsOf: fragment)
        var out: [[UInt8]] = []
        while true {
            guard let sof = indexOfSOF() else {

                buf.removeAll(keepingCapacity: true)
                head = 0
                break
            }

            if sof > head { head = sof }
            let avail = buf.count - head

            if avail < 4 {
                break
            }
            let total: Int
            switch family {
            case .whoop4:
                total = (Int(buf[head + 1]) | (Int(buf[head + 2]) << 8)) + 4
            case .whoop5:
                total = (Int(buf[head + 2]) | (Int(buf[head + 3]) << 8)) + 8
            }
            if total < FrameLimits.minimumFrameBytes(for: family) {

                belowMinimumLengthDrops += 1
                head += 1
                continue
            }
            if total > Reassembler.maxFrameBytes {

                head += 1
                continue
            }

            let headerBytes = family == .whoop4 ? 4 : 8
            if avail < headerBytes { break }
            let headerOK: Bool
            switch family {
            case .whoop4:
                headerOK = crc8(buf, head + 1, head + 3) == buf[head + 3]
            case .whoop5:
                let got = UInt16(buf[head + 6]) | (UInt16(buf[head + 7]) << 8)
                headerOK = crc16Modbus(buf, head, head + 6) == got
            }
            if !headerOK {
                headerChecksumDrops += 1
                head += 1
                continue
            }
            if avail < total {
                break
            }
            out.append(Array(buf[head..<(head + total)]))
            head += total
        }
        compact()
        return out
    }

    private func indexOfSOF() -> Int? {
        var i = head
        while i < buf.count {
            if buf[i] == 0xAA { return i }
            i += 1
        }
        return nil
    }

    private func compact() {
        if head == 0 { return }
        if head >= buf.count {
            buf.removeAll(keepingCapacity: true)
        } else {
            buf.removeFirst(head)
        }
        head = 0
    }
}
