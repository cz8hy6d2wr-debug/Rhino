import Foundation

enum QnBroadcastAdv {
    static let companyId: UInt16 = 0xFFFF
    static let flagStableBit = 0x20

    static let flagStableBitFT26R = 0x01
    private static let ft26rSignature: [UInt8] = [0x51, 0x0E, 0x03]

    struct Frame: Equatable {
        let weightKg: Double, statusByte: Int, stable: Bool, isFt26rFamily: Bool
    }

    static func hasAabbMagic(_ data: [UInt8]) -> Bool {
        data.count >= 2 && data[0] == 0xAA && data[1] == 0xBB
    }

    static func hasFt26rSignature(_ data: [UInt8]) -> Bool {
        data.count >= 22 && Array(data[19..<22]) == ft26rSignature
    }

    static func parse(companyId company: UInt16, data: [UInt8]?) -> Frame? {
        guard company == companyId, let data, data.count >= 19, hasAabbMagic(data),
              let raw = ScaleBytes.u16le(data, 17) else { return nil }
        let kg = Double(raw) / 100
        guard (0.5...300).contains(kg) else { return nil }
        let status = Int(data[15]), ft26r = hasFt26rSignature(data)
        let mask = ft26r ? flagStableBit | flagStableBitFT26R : flagStableBit
        return Frame(weightKg: kg, statusByte: status, stable: status & mask != 0, isFt26rFamily: ft26r)
    }
}

public struct QNBroadcastDriver: ScaleBroadcastDriver {
    public let id = "qn-broadcast", displayName = "QN Scale (Broadcast)"
    private var published = false
    public init() {}

    public func matches(_ ad: ScaleAdvertisement) -> Bool {
        ad.manufacturerData[QnBroadcastAdv.companyId].map(QnBroadcastAdv.hasAabbMagic) ?? false
    }

    public mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult {
        guard !published,
              let frame = QnBroadcastAdv.parse(companyId: QnBroadcastAdv.companyId,
                                               data: ad.manufacturerData[QnBroadcastAdv.companyId]) else { return .ignored }
        guard frame.stable else { return .measuring(liveKg: frame.weightKg) }
        published = true
        return .finished(ScaleMeasurement(weightKg: frame.weightKg))
    }
}
