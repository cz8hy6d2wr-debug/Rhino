import Foundation

public struct EtekcityFit8SDriver: ScaleBroadcastDriver {
    public let id = "etekcity-fit8s", displayName = "Etekcity Fit 8S"
    private static let company: UInt16 = 0x06D0
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ad.manufacturerData[Self.company] != nil && ad.serviceUUIDs.contains { $0.uppercased() == "FFD0" }
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard let p = ad.manufacturerData[Self.company], p.count == 20 else { return .ignored }
        let grams = Int(p[10]) | Int(p[11]) << 8 | Int(p[12]) << 16
        guard p[15] == 1 else { return .measuring(liveKg: grams > 0 ? Double(grams) / 1000 : nil) }
        guard grams > 0 else { return .measuring(liveKg: nil) }
        var m = ScaleMeasurement(weightKg: Double(grams) / 1000)
        let resistance = Int(p[13]) | Int(p[14]) << 8
        if resistance != 0 { StandardImpedance.apply(to: &m, resistance: Double(resistance), user: user) }
        return .finished(m)
    }
}

public struct AAAxDriver: ScaleBroadcastDriver {
    public let id = "aaax", displayName = "AAA-series scale"
    private static let names: Set<String> = ["AAA002", "AAA007", "AAA013", "AAA07A"]
    private var published = false
    public init() {}

    static func decode(company: UInt16, data: [UInt8]) -> [UInt8]? {
        guard data.count >= 12 else { return nil }
        let key = UInt8(company >> 8)
        let p = data[6..<12].map { $0 ^ key }
        let sum = p[0..<5].reduce(0) { $0 + Int($1) }
        return sum & 0x1F == Int(p[5]) & 0x1F ? p : nil
    }

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        Self.names.contains(ad.name.trimmingCharacters(in: .whitespaces))
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        for (company, data) in ad.manufacturerData {
            guard let p = Self.decode(company: company, data: data) else { continue }
            if p[4] == 0xA6 { return .measuring(liveKg: nil) }
            guard p[4] == 0xAD else { continue }
            let value = UInt32(p[0]) << 24 | UInt32(p[1]) << 16 | UInt32(p[2]) << 8 | UInt32(p[3])
            let grams = Int(value & 0x3FFFF)
            guard value >> 31 == 1, grams > 0, !published else {
                return .measuring(liveKg: grams > 0 ? Double(grams) / 1000 : nil)
            }
            published = true
            return .finished(ScaleMeasurement(weightKg: Double(grams) / 1000))
        }
        return .ignored
    }
}

public struct ScaleUpDriver: ScaleBroadcastDriver {
    public let id = "scaleup", displayName = "Scale Up"
    private var published = false
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        if ad.name.trimmingCharacters(in: .whitespaces).lowercased() == "da" { return true }
        return ad.manufacturerData.keys.contains { $0 & 0xFF == 0xD0 || $0 & 0xFF == 0xE0 }
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        for (key, data) in ad.manufacturerData where data.count >= 9 {
            let flag = key & 0xFF
            guard flag == 0xD0 || flag == 0xE0 else { continue }
            if flag == 0xD0 { published = false }
            let kg = Double(Int(key >> 8) << 8 | Int(data[0])) / 100
            guard (0.5...300).contains(kg) else { continue }
            if flag == 0xD0 || published { return .measuring(liveKg: kg) }
            published = true
            return .finished(ScaleMeasurement(weightKg: kg))
        }
        return .ignored
    }
}
