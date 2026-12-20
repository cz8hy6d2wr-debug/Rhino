import Foundation

public struct RawImuSample: Equatable, Codable, Sendable {
    public let ax: Double, ay: Double, az: Double
    public let gx: Double, gy: Double, gz: Double
    public init(ax: Double, ay: Double, az: Double, gx: Double, gy: Double, gz: Double) {
        self.ax = ax; self.ay = ay; self.az = az; self.gx = gx; self.gy = gy; self.gz = gz
    }
}

public struct Whoop5ImuFrame: Equatable, Sendable {
    public let baseTs: Int
    public let sampleRateHz: Int
    public let samples: [RawImuSample]
    public init(baseTs: Int, sampleRateHz: Int, samples: [RawImuSample]) {
        self.baseTs = baseTs; self.sampleRateHz = sampleRateHz; self.samples = samples
    }

    public func ts(of i: Int) -> Double { Double(baseTs) + Double(i) / Double(max(1, sampleRateHz)) }
}

public enum Whoop5RawImu {

    public static let bufferLength = 1244
    public static let sampleCount = 100
    public static let accelScale = 1.0 / 4096.0
    public static let gyroScale = 2000.0 / 32768.0

    static let tsOff = 15, countAOff = 24, axOff = 28, ayOff = 228, azOff = 428
    static let countBOff = 630, gxOff = 640, gyOff = 840, gzOff = 1040

    public static func decode(_ f: [UInt8]) -> Whoop5ImuFrame? {
        guard f.count == bufferLength,
              u16(f, countAOff) == sampleCount, u16(f, countBOff) == sampleCount,
              gzOff + 2 * sampleCount <= f.count else { return nil }
        let baseTs = Int(u32(f, tsOff))
        var samples = [RawImuSample]()
        samples.reserveCapacity(sampleCount)
        for i in 0..<sampleCount {
            let o = 2 * i
            samples.append(RawImuSample(
                ax: Double(i16(f, axOff + o)) * accelScale,
                ay: Double(i16(f, ayOff + o)) * accelScale,
                az: Double(i16(f, azOff + o)) * accelScale,
                gx: Double(i16(f, gxOff + o)) * gyroScale,
                gy: Double(i16(f, gyOff + o)) * gyroScale,
                gz: Double(i16(f, gzOff + o)) * gyroScale))
        }
        return Whoop5ImuFrame(baseTs: baseTs, sampleRateHz: sampleCount, samples: samples)
    }

    public static func rawColumns(_ f: [UInt8]) -> [Int16]? {
        guard f.count == bufferLength,
              u16(f, countAOff) == sampleCount, u16(f, countBOff) == sampleCount,
              gzOff + 2 * sampleCount <= f.count else { return nil }
        let cols = [axOff, ayOff, azOff, gxOff, gyOff, gzOff]
        var out = [Int16](repeating: 0, count: 6 * sampleCount)
        for c in 0..<6 {
            for i in 0..<sampleCount { out[c * sampleCount + i] = Int16(truncatingIfNeeded: i16(f, cols[c] + 2 * i)) }
        }
        return out
    }

    public static func baseTs(_ f: [UInt8]) -> Int? {
        guard f.count > tsOff + 3 else { return nil }
        return Int(u32(f, tsOff))
    }

    static func u16(_ f: [UInt8], _ o: Int) -> Int { Int(f[o]) | (Int(f[o + 1]) << 8) }
    static func u32(_ f: [UInt8], _ o: Int) -> UInt32 {
        UInt32(f[o]) | (UInt32(f[o + 1]) << 8) | (UInt32(f[o + 2]) << 16) | (UInt32(f[o + 3]) << 24)
    }
    static func i16(_ f: [UInt8], _ o: Int) -> Int { let v = u16(f, o); return v >= 32768 ? v - 65536 : v }
}
