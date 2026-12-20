import Foundation

public extension ParsedFrame {

    var isParsable: Bool { typeName != ParsedFrame.unparsableTypeName }

    static var unparsableTypeName: String { "INVALID/FRAGMENT" }

    var payloadCRCOKButEnvelopeRejected: Bool { !ok && crcOK == true }
}

public struct FrameRejectTally: Equatable, Sendable {

    public private(set) var counts: [FrameRejectReason: Int] = [:]

    public private(set) var payloadCRCOKButEnvelopeRejected = 0

    private var absorbedReassemblerDrops = 0

    private var absorbedReassemblerHeaderDrops = 0

    public init() {}

    @discardableResult
    public mutating func note(_ parsed: ParsedFrame) -> FrameRejectReason {
        guard !parsed.ok else { return .none }
        let reason = parsed.rejectReason
        counts[reason, default: 0] += 1
        if parsed.payloadCRCOKButEnvelopeRejected { payloadCRCOKButEnvelopeRejected += 1 }
        return reason
    }

    @discardableResult
    public mutating func note(_ check: FrameCheck) -> FrameRejectReason {
        guard !check.ok else { return .none }
        counts[check.reason, default: 0] += 1
        if check.crc32OK == true { payloadCRCOKButEnvelopeRejected += 1 }
        return check.reason
    }

    public mutating func absorbReassemblerDrops(_ monotonicTotal: Int) {
        guard monotonicTotal > absorbedReassemblerDrops else { return }
        counts[.belowMinimumLength, default: 0] += monotonicTotal - absorbedReassemblerDrops
        absorbedReassemblerDrops = monotonicTotal
    }

    public mutating func absorbReassemblerHeaderDrops(_ monotonicTotal: Int) {
        guard monotonicTotal > absorbedReassemblerHeaderDrops else { return }
        counts[.headerChecksumMismatch, default: 0] += monotonicTotal - absorbedReassemblerHeaderDrops
        absorbedReassemblerHeaderDrops = monotonicTotal
    }

    public func count(_ reason: FrameRejectReason) -> Int { counts[reason] ?? 0 }

    public var totalRejected: Int { counts.values.reduce(0, +) }

    public func summaryLine() -> String? {
        guard totalRejected > 0 else { return nil }
        let parts = FrameRejectReason.allCases
            .filter { $0 != .none && count($0) > 0 }
            .map { "\($0.rawValue)=\(count($0))" }
        return "frameReject total=\(totalRejected) " + parts.joined(separator: " ")
            + " payloadCRCOKButEnvelopeRejected=\(payloadCRCOKButEnvelopeRejected)"
    }
}

public func frameInspectionLine(index: Int, family: DeviceFamily, parsed: ParsedFrame) -> String {
    let crc = parsed.crcOK.map { $0 ? "ok" : "BAD" } ?? "—"
    var line = "[\(index)] \(family.rawValue) ok=\(parsed.ok) type=\(parsed.typeName)"
    line += " seq=\(parsed.seq.map(String.init) ?? "—") crc=\(crc)"

    if !parsed.ok { line += " reason=\(parsed.rejectReason.rawValue)" }
    return line
}
