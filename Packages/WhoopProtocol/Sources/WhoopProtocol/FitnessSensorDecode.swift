import Foundation

public enum FitnessSensorKind: String, Sendable, Equatable, Codable {
    case runningSpeedCadence
    case cyclingSpeedCadence
    case cyclingPower

    public var characteristicUUID16: String {
        switch self {
        case .runningSpeedCadence: return "2A53"
        case .cyclingSpeedCadence: return "2A5B"
        case .cyclingPower:        return "2A63"
        }
    }

    public var displayName: String {
        switch self {
        case .runningSpeedCadence: return "Running Sensor"
        case .cyclingSpeedCadence: return "Cycling Sensor"
        case .cyclingPower:        return "Power Meter"
        }
    }
}

public struct FitnessSensorReading: Equatable, Sendable {
    public let kind: FitnessSensorKind

    public var speedMps: Double?

    public var runningCadenceSpm: Int?

    public var isRunning: Bool?

    public var totalDistanceM: Double?

    public var instantaneousPowerWatts: Int?

    public var cumulativeWheelRevolutions: UInt32?

    public var lastWheelEventTime1024: Int?

    public var cumulativeCrankRevolutions: Int?

    public var lastCrankEventTime1024: Int?

    public init(kind: FitnessSensorKind,
                speedMps: Double? = nil, runningCadenceSpm: Int? = nil, isRunning: Bool? = nil,
                totalDistanceM: Double? = nil, instantaneousPowerWatts: Int? = nil,
                cumulativeWheelRevolutions: UInt32? = nil, lastWheelEventTime1024: Int? = nil,
                cumulativeCrankRevolutions: Int? = nil, lastCrankEventTime1024: Int? = nil) {
        self.kind = kind
        self.speedMps = speedMps
        self.runningCadenceSpm = runningCadenceSpm
        self.isRunning = isRunning
        self.totalDistanceM = totalDistanceM
        self.instantaneousPowerWatts = instantaneousPowerWatts
        self.cumulativeWheelRevolutions = cumulativeWheelRevolutions
        self.lastWheelEventTime1024 = lastWheelEventTime1024
        self.cumulativeCrankRevolutions = cumulativeCrankRevolutions
        self.lastCrankEventTime1024 = lastCrankEventTime1024
    }

    public var speedKmh: Double? { speedMps.map { $0 * 3.6 } }
}

public enum FitnessSensorDecode {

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
        mutating func u32() -> UInt32? {
            guard idx + 3 < bytes.count else { return nil }
            defer { idx += 4 }
            return UInt32(bytes[idx]) | (UInt32(bytes[idx + 1]) << 8)
                | (UInt32(bytes[idx + 2]) << 16) | (UInt32(bytes[idx + 3]) << 24)
        }
        mutating func skip(_ n: Int) { idx = min(bytes.count, idx + n) }
    }

    public static func runningSpeedCadence(_ data: [UInt8]) -> FitnessSensorReading? {
        var r = Reader(bytes: data)
        guard let flags = r.u8() else { return nil }
        var out = FitnessSensorReading(kind: .runningSpeedCadence)

        if let raw = r.u16() { out.speedMps = Double(raw) / 256.0 }
        if let cad = r.u8() { out.runningCadenceSpm = cad }
        if flags & 0x01 != 0 { _ = r.u16() }
        if flags & 0x02 != 0, let d = r.u32() { out.totalDistanceM = Double(d) / 10.0 }
        out.isRunning = (flags & 0x04 != 0)
        return out
    }

    public static func cyclingSpeedCadence(_ data: [UInt8]) -> FitnessSensorReading? {
        var r = Reader(bytes: data)
        guard let flags = r.u8() else { return nil }
        var out = FitnessSensorReading(kind: .cyclingSpeedCadence)

        if flags & 0x01 != 0 {
            if let w = r.u32() { out.cumulativeWheelRevolutions = w }
            if let t = r.u16() { out.lastWheelEventTime1024 = t }
        }
        if flags & 0x02 != 0 {
            if let c = r.u16() { out.cumulativeCrankRevolutions = c }
            if let t = r.u16() { out.lastCrankEventTime1024 = t }
        }
        return out
    }

    public static func cyclingPower(_ data: [UInt8]) -> FitnessSensorReading? {
        var r = Reader(bytes: data)
        guard let flags = r.u16() else { return nil }
        var out = FitnessSensorReading(kind: .cyclingPower)

        if let p = r.s16() { out.instantaneousPowerWatts = p }
        if flags & 0x0001 != 0 { _ = r.u8() }
        if flags & 0x0004 != 0 { _ = r.u16() }
        if flags & 0x0010 != 0 {
            if let w = r.u32() { out.cumulativeWheelRevolutions = w }
            if let t = r.u16() { out.lastWheelEventTime1024 = t }
        }
        if flags & 0x0020 != 0 {
            if let c = r.u16() { out.cumulativeCrankRevolutions = c }
            if let t = r.u16() { out.lastCrankEventTime1024 = t }
        }
        if flags & 0x0040 != 0 { r.skip(4) }
        if flags & 0x0080 != 0 { r.skip(4) }
        if flags & 0x0100 != 0 { _ = r.u24() }
        if flags & 0x0200 != 0 { _ = r.u16() }
        if flags & 0x0400 != 0 { _ = r.u16() }
        if flags & 0x0800 != 0 { _ = r.u16() }
        return out
    }

    public static func decode(uuid16: String, _ data: [UInt8]) -> FitnessSensorReading? {
        switch uuid16.uppercased() {
        case "2A53": return runningSpeedCadence(data)
        case "2A5B": return cyclingSpeedCadence(data)
        case "2A63": return cyclingPower(data)
        default:     return nil
        }
    }
}

public struct FitnessRateComputer: Sendable {

    public var wheelCircumferenceM: Double

    private var lastWheelRevs: UInt32?
    private var lastWheelTime1024: Int?

    private var lastWheelKind: FitnessSensorKind?
    private var lastCrankRevs: Int?
    private var lastCrankTime1024: Int?

    public init(wheelCircumferenceM: Double = 2.105) {
        self.wheelCircumferenceM = wheelCircumferenceM
    }

    public struct Rates: Equatable, Sendable {

        public var speedMps: Double?

        public var crankRpm: Double?
        public init(speedMps: Double? = nil, crankRpm: Double? = nil) {
            self.speedMps = speedMps; self.crankRpm = crankRpm
        }

        public var speedKmh: Double? { speedMps.map { $0 * 3.6 } }
    }

    private static func timeDelta1024(_ now: Int, _ prev: Int) -> Int {
        ((now - prev) % 65536 + 65536) % 65536
    }

    public mutating func update(_ reading: FitnessSensorReading) -> Rates {
        var rates = Rates()

        if let revs = reading.cumulativeWheelRevolutions, let time = reading.lastWheelEventTime1024 {

            let wheelTicksPerSec: Double = reading.kind == .cyclingPower ? 2048.0 : 1024.0

            if lastWheelKind != reading.kind {
                lastWheelRevs = nil
                lastWheelTime1024 = nil
            }
            if let pRevs = lastWheelRevs, let pTime = lastWheelTime1024 {
                let dt = Self.timeDelta1024(time, pTime)
                if dt > 0 {

                    let dRev = Int(bitPattern: UInt(revs &- pRevs))
                    let seconds = Double(dt) / wheelTicksPerSec
                    rates.speedMps = Double(dRev) * wheelCircumferenceM / seconds
                }
            }
            lastWheelRevs = revs
            lastWheelTime1024 = time
            lastWheelKind = reading.kind
        }

        if let revs = reading.cumulativeCrankRevolutions, let time = reading.lastCrankEventTime1024 {
            if let pRevs = lastCrankRevs, let pTime = lastCrankTime1024 {
                let dt = Self.timeDelta1024(time, pTime)
                if dt > 0 {
                    let dRev = ((revs - pRevs) % 65536 + 65536) % 65536
                    let minutes = (Double(dt) / 1024.0) / 60.0
                    rates.crankRpm = Double(dRev) / minutes
                }
            }
            lastCrankRevs = revs
            lastCrankTime1024 = time
        }

        return rates
    }

    public mutating func reset() {
        lastWheelRevs = nil; lastWheelTime1024 = nil; lastWheelKind = nil
        lastCrankRevs = nil; lastCrankTime1024 = nil
    }
}
