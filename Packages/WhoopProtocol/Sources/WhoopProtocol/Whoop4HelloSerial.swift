import Foundation

public enum Whoop4HelloSerial {

    public static let serialOffset = 14

    public static let serialLength = 9

    public static func decode(payload: [UInt8]) -> String? {
        guard payload.count >= serialOffset + serialLength else { return nil }
        var out = ""
        out.reserveCapacity(serialLength)
        for i in serialOffset..<(serialOffset + serialLength) {
            let b = payload[i]
            let isDigit = b >= 0x30 && b <= 0x39
            let isUpper = b >= 0x41 && b <= 0x5A
            let isLower = b >= 0x61 && b <= 0x7A
            guard isDigit || isUpper || isLower else { return nil }
            out.append(Character(UnicodeScalar(b)))
        }
        return out
    }
}

public struct RepeatedSerialGate {
    private var candidate: String?
    private var confirmed: String?

    public init() {}

    public mutating func offer(_ serial: String) -> String? {
        if confirmed == serial { return nil }
        guard candidate == serial else {
            candidate = serial
            return nil
        }
        confirmed = serial
        return serial
    }
}
