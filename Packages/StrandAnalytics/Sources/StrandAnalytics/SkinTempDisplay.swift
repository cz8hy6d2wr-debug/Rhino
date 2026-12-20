import Foundation

public enum SkinTempDisplay {

    public enum Kind: String, Sendable, Equatable {

        case absolute

        case deviation
    }

    public static func kind(of value: Double) -> Kind {
        VitalBands.isAbsoluteSkinTemp(value) ? .absolute : .deviation
    }

    public static func dominantKind(valuesAscendingByDay values: [Double]) -> Kind? {
        values.last.map(kind(of:))
    }

    public struct Reading: Sendable, Equatable {
        public let value: Double
        public let kind: Kind
        public init(value: Double, kind: Kind) { self.value = value; self.kind = kind }
    }

    public static func leadReading(absC: Double?, devC: Double?, prefer: Kind = .absolute) -> Reading? {
        let first = prefer == .absolute ? absC : devC
        if let f = first { return Reading(value: f, kind: prefer) }
        let other = prefer == .absolute ? devC : absC
        let otherKind: Kind = prefer == .absolute ? .deviation : .absolute
        if let o = other { return Reading(value: o, kind: otherKind) }
        return nil
    }

    public static func formatReading(_ reading: Reading, fahrenheit: Bool, decimals: Int = 1) -> String {
        let n = numberString(reading.value, kind: reading.kind, fahrenheit: fahrenheit, decimals: decimals)
        return "\(n) \(unitSymbol(kind: reading.kind, fahrenheit: fahrenheit))"
    }

    public static func unitSymbol(kind: Kind, fahrenheit: Bool) -> String {
        let base = fahrenheit ? "°F" : "°C"
        return kind == .absolute ? base : "Δ\(base)"
    }

    public static func numberString(
        _ value: Double,
        kind: Kind,
        fahrenheit: Bool,
        decimals: Int = 1
    ) -> String {
        let display: Double
        if fahrenheit {
            display = kind == .absolute
                ? (value * 9.0 / 5.0 + 32.0)
                : (value * 9.0 / 5.0)
        } else {
            display = value
        }
        if kind == .absolute {
            return String(format: "%.\(decimals)f", display)
        }
        let signed = String(format: "%+.\(decimals)f", display)

        if Double(signed.dropFirst()) == 0 { return String(signed.dropFirst()) }
        return signed
    }

    public static func format(
        _ value: Double,
        fahrenheit: Bool,
        decimals: Int = 1
    ) -> String {
        let k = kind(of: value)
        let n = numberString(value, kind: k, fahrenheit: fahrenheit, decimals: decimals)
        return "\(n) \(unitSymbol(kind: k, fahrenheit: fahrenheit))"
    }
}
