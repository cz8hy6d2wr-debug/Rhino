import Foundation

private let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

public extension Array where Element == UInt8 {

    var hexLower: String {
        var out = [UInt8](repeating: 0, count: count * 2)
        var i = 0
        for b in self {
            out[i] = hexDigits[Int(b >> 4)]
            out[i + 1] = hexDigits[Int(b & 0x0F)]
            i += 2
        }
        return String(decoding: out, as: UTF8.self)
    }
}
