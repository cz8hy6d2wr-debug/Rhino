import Foundation

public struct XiaomiS400Packet: Equatable, Sendable {
    public let weightKg: Double?
    public let heartRate: Int?
    public let lowOhm: Double?
    public let highOhm: Double?
}

public enum XiaomiS400Frame {

    public static func bindKey(hex: String) -> [UInt8]? { bytes(hex: hex, count: 16) }

    public static func mac(_ string: String) -> [UInt8]? {
        bytes(hex: string.replacingOccurrences(of: ":", with: ""), count: 6)
    }

    public static func macFromPlainFrame(_ data: [UInt8]) -> [UInt8]? {
        guard data.count == 11, data[2] == 0xD5, data[3] == 0x3B else { return nil }
        return Array(data[5..<11].reversed())
    }

    public static func decode(_ frame: [UInt8], mac: [UInt8], key: [UInt8]) -> XiaomiS400Packet? {
        guard mac.count == 6, frame.count == 24 || frame.count == 26 else { return nil }
        let data = frame.count == 26 ? Array(frame[2...]) : frame
        let n = data.count
        let nonce = Array(mac.reversed()) + Array(data[2..<5]) + Array(data[(n - 7)..<(n - 4)])
        guard let plain = AESCCM.open(ciphertext: Array(data[5..<(n - 7)]), tag: Array(data[(n - 4)...]),
                                      nonce: nonce, aad: [0x11], key: key),
              plain.count == 12 else { return nil }

        let value = UInt32(plain[4]) | UInt32(plain[5]) << 8 | UInt32(plain[6]) << 16 | UInt32(plain[7]) << 24
        let weightRaw = value & 0x7FF
        let heartRaw = (value >> 11) & 0x7F
        let resistanceRaw = value >> 18
        let resistance = resistanceRaw > 0 ? Double(resistanceRaw) / 10 : nil
        if weightRaw > 0 {
            return XiaomiS400Packet(weightKg: Double(weightRaw) / 10,
                                    heartRate: (1...126).contains(heartRaw) ? Int(heartRaw) + 50 : nil,
                                    lowOhm: resistance, highOhm: nil)
        }
        return XiaomiS400Packet(weightKg: nil, heartRate: nil, lowOhm: nil, highOhm: resistance)
    }

    private static func bytes(hex: String, count: Int) -> [UInt8]? {
        let chars = Array(hex)
        guard chars.count == count * 2 else { return nil }
        var out = [UInt8]()
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let byte = UInt8(String(chars[i...(i + 1)]), radix: 16) else { return nil }
            out.append(byte)
        }
        return out
    }
}

public struct XiaomiS400Session: Sendable {
    public struct Reading: Equatable, Sendable {
        public let weightKg: Double

        public let lowOhm: Double?
        public let highOhm: Double?
        public let heartRate: Int?

        public init(weightKg: Double, lowOhm: Double?, highOhm: Double?, heartRate: Int?) {
            self.weightKg = weightKg; self.lowOhm = lowOhm; self.highOhm = highOhm; self.heartRate = heartRate
        }
    }

    private var weightKg: Double?, lowOhm: Double?, highOhm: Double?, heartRate: Int?
    private var firstSeen: TimeInterval?
    private var last: (reading: Reading, at: TimeInterval)?
    private let timeout: TimeInterval

    public init(timeout: TimeInterval = 10) { self.timeout = timeout }

    public mutating func flush() -> Reading? {
        guard let weightKg else { return nil }
        let reading = Reading(weightKg: weightKg, lowOhm: lowOhm, highOhm: highOhm, heartRate: heartRate)
        self.weightKg = nil; self.lowOhm = nil; self.highOhm = nil; self.heartRate = nil; firstSeen = nil
        return reading
    }

    public mutating func ingest(_ packet: XiaomiS400Packet, at now: TimeInterval) -> Reading? {
        if firstSeen == nil { firstSeen = now }
        if let v = packet.weightKg { weightKg = v }
        if let v = packet.lowOhm { lowOhm = v }
        if let v = packet.highOhm { highOhm = v }
        if let v = packet.heartRate { heartRate = v }
        guard let weightKg else { return nil }
        guard (lowOhm != nil && highOhm != nil) || now - (firstSeen ?? now) >= timeout else { return nil }

        let reading = Reading(weightKg: weightKg, lowOhm: lowOhm, highOhm: highOhm, heartRate: heartRate)
        self.weightKg = nil; self.lowOhm = nil; self.highOhm = nil; self.heartRate = nil; firstSeen = nil
        if let last, now - last.at < timeout, abs(last.reading.weightKg - reading.weightKg) < 0.05,
           abs((last.reading.lowOhm ?? 0) - (reading.lowOhm ?? 0)) < 1 { return nil }
        last = (reading, now)
        return reading
    }
}
