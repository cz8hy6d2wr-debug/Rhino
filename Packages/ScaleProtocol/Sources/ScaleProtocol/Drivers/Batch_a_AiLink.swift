import Foundation

enum AiLinkLib {
    static let statusMeasuring = 0x00, statusAnalysing = 0x01, statusImpedanceReady = 0x02
    static let statusImpedanceFailed = 0x03, statusDataMode = 0x04, statusComplete = 0xFF
    private static let knownStatuses: Set<Int> = [0x00, 0x01, 0x02, 0x03, 0x04, 0xFF]
    static let unitKg = 0, unitJin = 1, unitLb = 6

    struct Broadcast: Equatable {
        let macAddress: String, sequence: Int, status: Int, weightUnit: Int, decimals: Int
        let isNegative: Bool, rawWeight: Int, weightKg: Double?, impedance: Int, algorithm: Int

        var isComplete: Bool { status == AiLinkLib.statusComplete }

        var usableWeightKg: Double? { !isNegative && rawWeight != 0 ? weightKg : nil }
        var isUsable: Bool { usableWeightKg != nil }
    }

    static func parse(companyId: Int, data: [UInt8]) -> Broadcast? {
        guard data.count >= 18 else { return nil }
        let encrypted = Array(data[8..<18])
        guard encrypted.reduce(0, { $0 + Int($1) }) & 0xFF == Int(data[7]) else { return nil }
        let p = decryptBroadcast(encrypted, cid: companyId & 0xFF, vid: (companyId >> 8) & 0xFF, pid: Int(data[0]))
        let status = Int(p[1])
        guard knownStatuses.contains(status) else { return nil }
        let unit = Int(p[2] >> 3) & 7, decimals = Int(p[2] >> 1) & 3
        let raw = Int(p[3] & 0x7F) << 8 | Int(p[4])
        return Broadcast(macAddress: data[1...6].reversed().map { String(format: "%02X", $0) }.joined(separator: ":"),
                         sequence: Int(p[0]), status: status, weightUnit: unit, decimals: decimals,
                         isNegative: p[3] & 0x80 != 0, rawWeight: raw,
                         weightKg: unit == unitKg ? applyDecimals(raw, decimals) : nil,
                         impedance: Int(p[5]) << 8 | Int(p[6]), algorithm: Int(p[7]))
    }

    private static func fold(_ id: Int) -> Int { id >= 0x10000 ? id - 0xFFFF : id }

    static func broadcastKey(cid: Int, vid: Int, pid: Int) -> [UInt32] {
        [UInt32(truncatingIfNeeded: fold(pid) + 0x41493000),
         UInt32(truncatingIfNeeded: fold(vid) + 0x4C327900),
         UInt32(truncatingIfNeeded: fold(cid) + 0x31783100),
         0x306C6531]
    }

    static func decryptBroadcast(_ payload: [UInt8], cid: Int, vid: Int, pid: Int) -> [UInt8] {
        var out = payload
        guard out.count >= 8 else { return out }
        let k = broadcastKey(cid: cid, vid: vid, pid: pid)
        func word(_ i: Int) -> UInt32 {
            UInt32(out[i]) | UInt32(out[i + 1]) << 8 | UInt32(out[i + 2]) << 16 | UInt32(out[i + 3]) << 24
        }
        var v0 = word(0), v1 = word(4), sum: UInt32 = 0xC6EF3720
        for _ in 0..<32 {
            v1 &-= ((v0 << 4) &+ k[2]) ^ (v0 &+ sum) ^ ((v0 >> 5) &+ k[3])
            v0 &-= ((v1 << 4) &+ k[0]) ^ (v1 &+ sum) ^ ((v1 >> 5) &+ k[1])
            sum &-= 0x9E3779B9
        }
        for i in 0..<4 {
            out[i] = UInt8(truncatingIfNeeded: v0 >> UInt32(8 * i))
            out[i + 4] = UInt8(truncatingIfNeeded: v1 >> UInt32(8 * i))
        }
        return out
    }

    private static func applyDecimals(_ raw: Int, _ decimals: Int) -> Double {
        switch decimals {
        case 1: return Double(raw) / 10
        case 2: return Double(raw) / 100
        case 3: return Double(raw) / 1000
        default: return Double(raw)
        }
    }
}

public struct AiLinkBroadcastDriver: ScaleBroadcastDriver {
    public let id = "ailink", displayName = "AiLink Body Fat Scale"
    private var published = false
    public init() {}

    private func frame(in ad: ScaleAdvertisement) -> AiLinkLib.Broadcast? {
        for record in ad.batchASortedRecords {
            if let f = AiLinkLib.parse(companyId: Int(record.key), data: record.value) { return f }
        }
        return nil
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ad.batchAAdvertises(service: "F0A0") && frame(in: ad) != nil
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard !published, let f = frame(in: ad) else { return .ignored }
        guard f.isComplete else { return .measuring(liveKg: f.usableWeightKg) }
        guard let kg = f.usableWeightKg, (1...300).contains(kg) else { return .measuring(liveKg: nil) }
        var m = ScaleMeasurement(weightKg: kg)
        if f.impedance > 0, user.heightCm > 0, user.age > 0 {
            StandardImpedance.apply(to: &m, resistance: Double(f.impedance), user: user)
        }
        published = true
        return .finished(m)
    }
}
