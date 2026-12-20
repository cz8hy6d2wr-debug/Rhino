import Foundation

public enum FTMSMachineKind: String, Sendable, Equatable, Codable {
    case treadmill, indoorBike, rower, crossTrainer

    public var characteristicUUID16: String {
        switch self {
        case .treadmill:    return "2ACD"
        case .crossTrainer: return "2ACE"
        case .rower:        return "2AD1"
        case .indoorBike:   return "2AD2"
        }
    }

    public var displayName: String {
        switch self {
        case .treadmill:    return "Treadmill"
        case .indoorBike:   return "Indoor Bike"
        case .rower:        return "Rower"
        case .crossTrainer: return "Cross Trainer"
        }
    }
}

public struct FTMSReading: Equatable, Sendable {
    public let kind: FTMSMachineKind

    public var speedKmh: Double?

    public var cadence: Double?

    public var powerWatts: Int?

    public var distanceM: Int?

    public var totalEnergyKcal: Int?

    public var heartRate: Int?

    public var elapsedTimeSec: Int?

    public init(kind: FTMSMachineKind,
                speedKmh: Double? = nil, cadence: Double? = nil, powerWatts: Int? = nil,
                distanceM: Int? = nil, totalEnergyKcal: Int? = nil, heartRate: Int? = nil,
                elapsedTimeSec: Int? = nil) {
        self.kind = kind
        self.speedKmh = speedKmh; self.cadence = cadence; self.powerWatts = powerWatts
        self.distanceM = distanceM; self.totalEnergyKcal = totalEnergyKcal
        self.heartRate = heartRate; self.elapsedTimeSec = elapsedTimeSec
    }
}

public enum FTMSDecode {

    private struct Reader {
        let bytes: [UInt8]
        var idx: Int = 0

        mutating func u8() -> Int? {
            guard idx < bytes.count else { return nil }
            defer { idx += 1 }
            return Int(bytes[idx])
        }
        mutating func u16() -> Int? {
            guard idx + 1 < bytes.count else { return nil }
            defer { idx += 2 }
            return Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
        }

        mutating func s16() -> Int? {
            guard let raw = u16() else { return nil }
            return raw >= 0x8000 ? raw - 0x10000 : raw
        }
        mutating func u24() -> Int? {
            guard idx + 2 < bytes.count else { return nil }
            defer { idx += 3 }
            return Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8) | (Int(bytes[idx + 2]) << 16)
        }

        mutating func skip(_ n: Int) { idx = min(bytes.count, idx + n) }

        var hasMore: Bool { idx < bytes.count }
    }

    public static func treadmill(_ data: [UInt8]) -> FTMSReading? {
        var r = Reader(bytes: data)
        guard let flags = r.u16() else { return nil }
        var out = FTMSReading(kind: .treadmill)

        if flags & 0x0001 == 0, let raw = r.u16() { out.speedKmh = Double(raw) * 0.01 }
        if flags & 0x0002 != 0 { _ = r.u16() }
        if flags & 0x0004 != 0, let d = r.u24() { out.distanceM = d }
        if flags & 0x0008 != 0 { r.skip(4) }
        if flags & 0x0010 != 0 { r.skip(4) }
        if flags & 0x0020 != 0 { _ = r.u8() }
        if flags & 0x0040 != 0 { _ = r.u8() }
        if flags & 0x0080 != 0 {
            if let e = r.u16() { out.totalEnergyKcal = e }
            _ = r.u16()
            _ = r.u8()
        }
        if flags & 0x0100 != 0, let hr = r.u8() { out.heartRate = hr }
        if flags & 0x0200 != 0 { _ = r.u8() }
        if flags & 0x0400 != 0, let t = r.u16() { out.elapsedTimeSec = t }

        return out
    }

    public static func indoorBike(_ data: [UInt8]) -> FTMSReading? {
        var r = Reader(bytes: data)
        guard let flags = r.u16() else { return nil }
        var out = FTMSReading(kind: .indoorBike)

        if flags & 0x0001 == 0, let raw = r.u16() { out.speedKmh = Double(raw) * 0.01 }
        if flags & 0x0002 != 0 { _ = r.u16() }
        if flags & 0x0004 != 0, let c = r.u16() { out.cadence = Double(c) * 0.5 }
        if flags & 0x0008 != 0 { _ = r.u16() }
        if flags & 0x0010 != 0, let d = r.u24() { out.distanceM = d }
        if flags & 0x0020 != 0 { _ = r.u16() }
        if flags & 0x0040 != 0, let p = r.s16() { out.powerWatts = p }
        if flags & 0x0080 != 0 { _ = r.s16() }
        if flags & 0x0100 != 0 {
            if let e = r.u16() { out.totalEnergyKcal = e }
            _ = r.u16(); _ = r.u8()
        }
        if flags & 0x0200 != 0, let hr = r.u8() { out.heartRate = hr }
        if flags & 0x0400 != 0 { _ = r.u8() }
        if flags & 0x0800 != 0, let t = r.u16() { out.elapsedTimeSec = t }
        return out
    }

    public static func rower(_ data: [UInt8]) -> FTMSReading? {
        var r = Reader(bytes: data)
        guard let flags = r.u16() else { return nil }
        var out = FTMSReading(kind: .rower)

        if flags & 0x0001 == 0 {
            if let sr = r.u8() { out.cadence = Double(sr) * 0.5 }
            _ = r.u16()
        }
        if flags & 0x0002 != 0 { _ = r.u8() }
        if flags & 0x0004 != 0, let d = r.u24() { out.distanceM = d }
        if flags & 0x0008 != 0 { _ = r.u16() }
        if flags & 0x0010 != 0 { _ = r.u16() }
        if flags & 0x0020 != 0, let p = r.s16() { out.powerWatts = p }
        if flags & 0x0040 != 0 { _ = r.s16() }
        if flags & 0x0080 != 0 { _ = r.s16() }
        if flags & 0x0100 != 0 {
            if let e = r.u16() { out.totalEnergyKcal = e }
            _ = r.u16(); _ = r.u8()
        }
        if flags & 0x0200 != 0, let hr = r.u8() { out.heartRate = hr }
        if flags & 0x0400 != 0 { _ = r.u8() }
        if flags & 0x0800 != 0, let t = r.u16() { out.elapsedTimeSec = t }
        return out
    }

    public static func crossTrainer(_ data: [UInt8]) -> FTMSReading? {
        var r = Reader(bytes: data)
        guard let lo = r.u16(), let hi = r.u8() else { return nil }
        let flags = lo | (hi << 16)
        var out = FTMSReading(kind: .crossTrainer)

        if flags & 0x000001 == 0, let raw = r.u16() { out.speedKmh = Double(raw) * 0.01 }
        if flags & 0x000002 != 0 { _ = r.u16() }
        if flags & 0x000004 != 0, let d = r.u24() { out.distanceM = d }
        if flags & 0x000008 != 0 {
            if let spm = r.u16() { out.cadence = Double(spm) }
            _ = r.u16()
        }
        if flags & 0x000010 != 0 { _ = r.u16() }
        if flags & 0x000020 != 0 { r.skip(4) }
        if flags & 0x000040 != 0 { r.skip(4) }
        if flags & 0x000080 != 0 { _ = r.s16() }
        if flags & 0x000100 != 0, let p = r.s16() { out.powerWatts = p }
        if flags & 0x000200 != 0 { _ = r.s16() }
        if flags & 0x000400 != 0 {
            if let e = r.u16() { out.totalEnergyKcal = e }
            _ = r.u16(); _ = r.u8()
        }
        if flags & 0x000800 != 0, let hr = r.u8() { out.heartRate = hr }
        if flags & 0x001000 != 0 { _ = r.u8() }
        if flags & 0x002000 != 0, let t = r.u16() { out.elapsedTimeSec = t }
        return out
    }

    public static func decode(uuid16: String, _ data: [UInt8]) -> FTMSReading? {
        switch uuid16.uppercased() {
        case "2ACD": return treadmill(data)
        case "2AD2": return indoorBike(data)
        case "2AD1": return rower(data)
        case "2ACE": return crossTrainer(data)
        default:     return nil
        }
    }
}

public enum StandardBattery {

    public static func parse(_ data: [UInt8]) -> Int? {
        guard let first = data.first else { return nil }
        return min(100, Int(first))
    }
}
