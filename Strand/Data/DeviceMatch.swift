import Foundation

struct DeviceMatch: Equatable {
    enum Kind: Equatable {

        case ratio

        case offset
    }

    let kind: Kind
    let factor: Double
    let sharedNights: Int

    static let minimumNights = 14

    static let window = 60

    static func kind(forKey key: String) -> Kind? {
        switch key {
        case "hrv": return .ratio
        case "rhr", "resting_hr": return .offset
        default: return nil
        }
    }

    static func fit(main: [String: Double], other: [String: Double], kind: Kind) -> DeviceMatch? {
        let shared = Set(main.keys).intersection(other.keys).sorted().suffix(window)
        let values = shared.compactMap { day -> Double? in
            guard let m = main[day], let o = other[day] else { return nil }
            switch kind {
            case .ratio: return o > 0 && m > 0 ? m / o : nil
            case .offset: return m - o
            }
        }.sorted()
        guard values.count >= minimumNights else { return nil }
        let mid = values.count / 2
        let median = values.count % 2 == 0 ? (values[mid - 1] + values[mid]) / 2 : values[mid]
        return DeviceMatch(kind: kind, factor: median, sharedNights: values.count)
    }

    func apply(_ value: Double) -> Double {
        kind == .ratio ? value * factor : value + factor
    }
}
