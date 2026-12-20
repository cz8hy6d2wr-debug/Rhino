import Foundation

enum XiaomiS800Lib {
    static let s800PID = 0x51E2
    static let s200PIDs: Set<Int> = [0x45C9, 0x4C04, 0x4DCB]

    private static let fcEncrypted = 0x08, fcMacIncluded = 0x10, fcCapabilityIncluded = 0x20
    private static let capabilityIO = 0x20, objMeasurement = 0x4E16

    static func macFrameOrder(fromFrame data: [UInt8]) -> [UInt8]? {
        guard data.count >= 11, let fc = ScaleBytes.u16le(data, 0), fc & fcMacIncluded != 0 else { return nil }
        return Array(data[5..<11])
    }

    static func macFrameOrder(fromAddress address: String) -> [UInt8]? {
        let parts = address.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        var out = [UInt8]()
        for part in parts {
            guard let byte = UInt8(part, radix: 16) else { return nil }
            out.append(byte)
        }
        return out.reversed()
    }

    static func decryptMiBeaconV5(_ data: [UInt8], bindKey: [UInt8], macFrameOrder mac: [UInt8]) -> [UInt8]? {
        guard data.count >= 12, bindKey.count == 16, mac.count == 6, let fc = ScaleBytes.u16le(data, 0),
              fc & fcEncrypted != 0 else { return nil }
        var start = fc & fcMacIncluded != 0 ? 11 : 5
        if fc & fcCapabilityIncluded != 0 {
            guard data.count > start else { return nil }
            start += Int(data[start]) & capabilityIO != 0 ? 2 : 1
        }
        guard data.count >= start + 7 else { return nil }
        let cipher = Array(data[start..<(data.count - 7)])
        let extCnt = Array(data[(data.count - 7)..<(data.count - 4)])
        let mic = Array(data[(data.count - 4)...])
        return AESCCM.open(ciphertext: cipher, tag: mic, nonce: mac + data[2..<5] + extCnt, aad: [0x11], key: bindKey)
    }

    static func parseWeightKg(_ decrypted: [UInt8], productId: Int = s800PID) -> Double? {
        guard decrypted.count >= 3, ScaleBytes.u16le(decrypted, 0) == objMeasurement else { return nil }
        let len = Int(decrypted[2])
        guard len >= 9, decrypted.count >= 3 + len else { return nil }
        let value = Array(decrypted[3..<(3 + len)])
        let raw = s200PIDs.contains(productId) ? ScaleBytes.u32le(value, 1) : ScaleBytes.u16le(value, 7)
        guard let raw else { return nil }
        let kg = Double(raw) / 100
        return (10...250).contains(kg) ? kg : nil
    }

    static func parseS200TimestampSec(_ decrypted: [UInt8]) -> Int? {
        guard decrypted.count >= 12, ScaleBytes.u16le(decrypted, 0) == objMeasurement else { return nil }
        return ScaleBytes.u32le(decrypted, 8)
    }
}

public struct XiaomiS800Driver: ScaleBroadcastDriver {
    public let id = "xiaomi-s800", displayName = "Xiaomi S800 / S200"
    private static let s800Names = ["MIJIA SCALE S800", "MS116"]
    private static let s200Names = ["SCALE S200", "MJTZC02YM"]

    private let bindKey: [UInt8]?

    public private(set) var learnedMac: [UInt8]?

    public private(set) var lastS200Stamp: Int?
    private var published = false

    public init(bindKeyHex: String? = nil, macFrameOrder: [UInt8]? = nil, lastS200Stamp: Int? = nil) {
        bindKey = bindKeyHex.flatMap { $0.allSatisfy(\.isHexDigit) ? XiaomiS400Frame.bindKey(hex: $0) : nil }
        learnedMac = macFrameOrder?.count == 6 ? macFrameOrder : nil
        self.lastS200Stamp = lastS200Stamp
    }

    public static func macFrameOrder(fromAddress address: String) -> [UInt8]? {
        XiaomiS800Lib.macFrameOrder(fromAddress: address)
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        let name = ad.name.uppercased()
        if Self.s200Names.contains(where: name.contains) { return true }

        if let fe95 = ad.batchAServiceData("FE95"), let pid = ScaleBytes.u16le(fe95, 2),
           XiaomiS800Lib.s200PIDs.contains(pid) { return true }
        return Self.s800Names.contains(where: name.contains)
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard !published, let bindKey, let frame = ad.batchAServiceData("FE95"),
              let pid = ScaleBytes.u16le(frame, 2),
              pid == XiaomiS800Lib.s800PID || XiaomiS800Lib.s200PIDs.contains(pid) else { return .ignored }
        if let mac = XiaomiS800Lib.macFrameOrder(fromFrame: frame) { learnedMac = mac }
        guard let mac = learnedMac,
              let plain = XiaomiS800Lib.decryptMiBeaconV5(frame, bindKey: bindKey, macFrameOrder: mac),
              let kg = XiaomiS800Lib.parseWeightKg(plain, productId: pid) else { return .measuring(liveKg: nil) }
        if XiaomiS800Lib.s200PIDs.contains(pid), let stamp = XiaomiS800Lib.parseS200TimestampSec(plain) {
            if stamp == lastS200Stamp { return .measuring(liveKg: nil) }
            lastS200Stamp = stamp
        }
        published = true
        return .finished(ScaleMeasurement(weightKg: kg))
    }
}
