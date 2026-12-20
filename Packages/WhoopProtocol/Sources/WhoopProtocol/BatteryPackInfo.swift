import Foundation

public enum BatteryPackInfo {

    public struct Info: Equatable, Sendable {

        public let present: Bool

        public let socPct: Double?

        public let serial: String?

        public let btAddr: String?

        public let voltageMv: Int?

        public var displayable: Bool {
            guard present, let soc = socPct else { return false }
            return soc >= 0 && soc <= 100
        }

        public init(present: Bool, socPct: Double?, serial: String?, btAddr: String?, voltageMv: Int? = nil) {
            self.present = present; self.socPct = socPct; self.serial = serial
            self.btAddr = btAddr; self.voltageMv = voltageMv
        }
    }

    public static let eventRecordBase = 4

    public static let whoop5EventPayloadStart = 16

    public static let packInfoEvent = 109

    public static func decodeRecord(_ bytes: [UInt8], base: Int) -> Info? {
        guard base >= 0, bytes.count > base else { return nil }
        let present = bytes[base] == 1
        guard present else { return Info(present: false, socPct: nil, serial: nil, btAddr: nil) }

        let btStart = base + 1
        let serStart = base + 7
        let socStart = base + 23
        guard bytes.count >= socStart + 2 else { return nil }

        let btAddr = bytes[btStart..<btStart + 6].map { String(format: "%02x", $0) }.joined()
        let serBytes = Array(bytes[serStart..<serStart + 16].prefix { $0 != 0 })
        let serial = serBytes.isEmpty ? nil : String(bytes: serBytes, encoding: .ascii)
        let raw = Int(bytes[socStart]) | (Int(bytes[socStart + 1]) << 8)
        return Info(present: true, socPct: Double(raw) / 10.0, serial: serial, btAddr: btAddr)
    }

    public static func decodeEventPayload(_ payload: [UInt8]) -> Info? {
        decodeRecord(payload, base: eventRecordBase)
    }

    public static func decodeEventFrame(_ frame: [UInt8]) -> Info? {
        decodeRecord(frame, base: whoop5EventPayloadStart + eventRecordBase)
    }

    public static func decode(frame: [UInt8], cmdOff: Int = 10) -> Info? {

        guard cmdOff >= 0, frame.count > cmdOff + 4 else { return nil }
        guard Int(frame[cmdOff]) == 151, Int(frame[cmdOff + 2]) == 1 else { return nil }
        return decodeRecord(frame, base: cmdOff + 4)
    }

    public static func decodeExtended(frame: [UInt8], cmdOff: Int = 6) -> Info? {

        guard cmdOff >= 0, frame.count >= cmdOff + 14, Int(frame[cmdOff]) == 98 else { return nil }
        let mv = Int(frame[cmdOff + 8]) | (Int(frame[cmdOff + 9]) << 8)

        guard mv > 0 else { return Info(present: false, socPct: nil, serial: nil, btAddr: nil) }
        return Info(present: true, socPct: nil, serial: nil, btAddr: nil, voltageMv: mv)
    }
}
