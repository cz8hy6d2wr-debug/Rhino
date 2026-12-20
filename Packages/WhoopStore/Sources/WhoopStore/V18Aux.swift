import Foundation
import WhoopProtocol

public enum V18AuxCodec {

    public static let formatVersion = 2

    static let headerBytes = 5

    public static func pack(_ sample: V18AuxSample) -> Data {
        let values = sample.slotValues
        var bitmap = 0
        var body = Data()
        for slot in V18AuxSlot.allCases {
            guard slot.rawValue < values.count, let v = values[slot.rawValue] else { continue }
            bitmap |= (1 << slot.rawValue)

            let u = UInt32(truncatingIfNeeded: v)
            for byte in 0..<slot.width { body.append(UInt8(truncatingIfNeeded: u >> (8 * byte))) }
        }
        if bitmap == 0 { return Data() }
        var out = Data(capacity: headerBytes + body.count)
        out.append(UInt8(formatVersion))
        for byte in 0..<4 { out.append(UInt8(truncatingIfNeeded: bitmap >> (8 * byte))) }
        out.append(body)
        return out
    }

    public static func unpack(_ data: Data, ts: Int) -> V18AuxSample {
        let bytes = [UInt8](data)
        let empty = V18AuxSample(ts: ts)
        guard bytes.count >= headerBytes, Int(bytes[0]) == formatVersion else { return empty }
        var bitmap = 0
        for byte in 0..<4 { bitmap |= Int(bytes[1 + byte]) << (8 * byte) }
        var values = [Int?](repeating: nil, count: V18AuxSlot.allCases.count)
        var i = headerBytes
        for slot in V18AuxSlot.allCases {
            guard bitmap & (1 << slot.rawValue) != 0 else { continue }
            guard i + slot.width <= bytes.count else { return V18AuxSample(ts: ts, slotValues: values) }
            var u = 0
            for byte in 0..<slot.width { u |= Int(bytes[i + byte]) << (8 * byte) }
            values[slot.rawValue] = u
            i += slot.width
        }
        return V18AuxSample(ts: ts, slotValues: values)
    }
}
