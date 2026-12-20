import Foundation

enum BatchCAd {

    static func short(_ uuid: String) -> String {
        let u = uuid.uppercased()
        if u.count == 36, u.hasPrefix("0000"), u.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(u.dropFirst(4).prefix(4))
        }
        return u
    }

    static func services(_ ad: ScaleAdvertisement) -> Set<String> { Set(ad.serviceUUIDs.map(short)) }

    static func le32(_ value: Int) -> [UInt8] {
        let v = UInt32(truncatingIfNeeded: value)
        return [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24 & 0xFF)]
    }

    static func be32(_ value: Int) -> [UInt8] { le32(value).reversed() }
}
