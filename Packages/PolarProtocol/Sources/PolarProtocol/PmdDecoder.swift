import Foundation

public enum PolarPmdMeasurement: UInt8, Sendable, Equatable, CaseIterable {
    case ecg = 0x00
    case ppg = 0x01
    case acc = 0x02
    case ppi = 0x03
    case gyro = 0x05
    case magnetometer = 0x06

    public var label: String {
        switch self {
        case .ecg:          return "ecg"
        case .ppg:          return "ppg"
        case .acc:          return "acc"
        case .ppi:          return "ppi"
        case .gyro:         return "gyro"
        case .magnetometer: return "mag"
        }
    }
}

public struct PolarPmdFrameHeader: Equatable, Sendable {

    public let measurement: PolarPmdMeasurement

    public let timestampNs: UInt64

    public let frameType: UInt8

    public let isCompressed: Bool

    public static let pmdEpochUnixOffsetNs: UInt64 = 946_684_800_000_000_000

    public var unixTimestampNs: UInt64 { timestampNs &+ Self.pmdEpochUnixOffsetNs }

    public init(measurement: PolarPmdMeasurement, timestampNs: UInt64, frameType: UInt8, isCompressed: Bool) {
        self.measurement = measurement
        self.timestampNs = timestampNs
        self.frameType = frameType
        self.isCompressed = isCompressed
    }
}

public struct PolarPpiSample: Equatable, Sendable {

    public let heartRate: Int

    public let ppiMs: Int

    public let errorEstimateMs: Int

    public let blocker: Bool

    public let skinContact: Bool

    public let skinContactSupported: Bool

    public init(heartRate: Int, ppiMs: Int, errorEstimateMs: Int,
                blocker: Bool, skinContact: Bool, skinContactSupported: Bool) {
        self.heartRate = heartRate
        self.ppiMs = ppiMs
        self.errorEstimateMs = errorEstimateMs
        self.blocker = blocker
        self.skinContact = skinContact
        self.skinContactSupported = skinContactSupported
    }
}

public enum PolarPmdDecoder {

    public static let headerLength = 10

    static let ppiSampleLength = 6

    public static func header(_ data: [UInt8]) -> PolarPmdFrameHeader? {

        guard data.count >= headerLength,
              let measurement = PolarPmdMeasurement(rawValue: data[0] & 0x3F) else { return nil }
        let timestamp = uint64LE(data, at: 1)
        let frameByte = data[9]
        return PolarPmdFrameHeader(
            measurement: measurement,
            timestampNs: timestamp,
            frameType: frameByte & 0x7F,
            isCompressed: (frameByte & 0x80) != 0)
    }

    public static func decodePPI(_ data: [UInt8]) -> [PolarPpiSample]? {
        guard let header = header(data), header.measurement == .ppi else { return nil }
        var samples: [PolarPpiSample] = []
        var i = headerLength
        while i + ppiSampleLength <= data.count {
            let flags = data[i + 5]
            samples.append(PolarPpiSample(
                heartRate: Int(data[i]),
                ppiMs: Int(uint16LE(data, at: i + 1)),
                errorEstimateMs: Int(uint16LE(data, at: i + 3)),
                blocker: (flags & 0x01) != 0,
                skinContact: (flags & 0x02) != 0,
                skinContactSupported: (flags & 0x04) != 0))
            i += ppiSampleLength
        }
        return samples
    }

    private static func uint16LE(_ data: [UInt8], at i: Int) -> UInt16 {
        UInt16(data[i]) | (UInt16(data[i + 1]) << 8)
    }

    private static func uint64LE(_ data: [UInt8], at i: Int) -> UInt64 {
        var v: UInt64 = 0
        for b in 0..<8 { v |= UInt64(data[i + b]) << (8 * b) }
        return v
    }
}
