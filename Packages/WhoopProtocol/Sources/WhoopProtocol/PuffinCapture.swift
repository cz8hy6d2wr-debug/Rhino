import Foundation

public struct PuffinCaptureRecord: Codable, Equatable, Sendable {

    public let hex: String

    public let char: String

    public let tsMs: Int

    public let hr: Int?

    public let typeName: String?

    public let seq: Int?

    public let crcOK: Bool?

    public let ok: Bool

    public let rejectReason: FrameRejectReason

    enum CodingKeys: String, CodingKey {
        case hex, char
        case tsMs = "ts_ms"
        case hr
        case typeName = "type_name"
        case seq
        case crcOK = "crc_ok"
        case ok
        case rejectReason = "reject_reason"
    }

    public init(hex: String, char: String, tsMs: Int, hr: Int?, typeName: String?, seq: Int?,
                crcOK: Bool?, ok: Bool, rejectReason: FrameRejectReason = .none) {
        self.hex = hex
        self.char = char
        self.tsMs = tsMs
        self.hr = hr
        self.typeName = typeName
        self.seq = seq
        self.crcOK = crcOK
        self.ok = ok
        self.rejectReason = rejectReason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hex = try c.decode(String.self, forKey: .hex)
        char = try c.decode(String.self, forKey: .char)
        tsMs = try c.decode(Int.self, forKey: .tsMs)
        hr = try c.decodeIfPresent(Int.self, forKey: .hr)
        typeName = try c.decodeIfPresent(String.self, forKey: .typeName)
        seq = try c.decodeIfPresent(Int.self, forKey: .seq)
        crcOK = try c.decodeIfPresent(Bool.self, forKey: .crcOK)
        ok = try c.decode(Bool.self, forKey: .ok)
        rejectReason = try c.decodeIfPresent(FrameRejectReason.self, forKey: .rejectReason) ?? .none
    }
}

public final class PuffinCapture {
    public private(set) var records: [PuffinCaptureRecord] = []

    public init() {}

    public var count: Int { records.count }

    public func reset() { records.removeAll() }

    @discardableResult
    public func record(frame: [UInt8], char: String, tsMs: Int, hr: Int?) -> PuffinCaptureRecord {

        let parsed = parseFrame(frame, family: .whoop5, collectFields: true)
        let rec = PuffinCaptureRecord(
            hex: parsed.rawHex,
            char: char,
            tsMs: tsMs,
            hr: hr,

            typeName: parsed.isParsable ? parsed.typeName : nil,
            seq: parsed.seq,
            crcOK: parsed.crcOK,
            ok: parsed.ok,
            rejectReason: parsed.rejectReason
        )
        records.append(rec)
        return rec
    }

    public func encodedJSON() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(records)
    }

    public func framesFixtureJSON() throws -> Data {
        struct HexOnly: Encodable { let hex: String }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try enc.encode(records.map { HexOnly(hex: $0.hex) })
    }
}
