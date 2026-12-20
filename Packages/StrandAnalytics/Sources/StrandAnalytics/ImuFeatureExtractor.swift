import Foundation
import WhoopProtocol

public struct ImuActivityFeatures: Equatable, Sendable, Codable {

    public let accelEnergyG: Double

    public let gyroEnergyDps: Double

    public let jerkRms: Double

    public let cadenceHz: Double?

    public let cadenceStrength: Double
    public let sampleCount: Int

    public init(accelEnergyG: Double, gyroEnergyDps: Double, jerkRms: Double,
                cadenceHz: Double?, cadenceStrength: Double, sampleCount: Int) {
        self.accelEnergyG = accelEnergyG; self.gyroEnergyDps = gyroEnergyDps; self.jerkRms = jerkRms
        self.cadenceHz = cadenceHz; self.cadenceStrength = cadenceStrength; self.sampleCount = sampleCount
    }
}

public enum ImuFeatureExtractor {

    public static let cadenceBand: ClosedRange<Double> = 1.2...3.5

    public static let minCadenceStrength = 0.20

    public static func extract(_ samples: [RawImuSample], sampleRateHz: Int) -> ImuActivityFeatures {
        let n = samples.count
        guard n >= 8, sampleRateHz > 0 else {
            return ImuActivityFeatures(accelEnergyG: 0, gyroEnergyDps: 0, jerkRms: 0,
                                       cadenceHz: nil, cadenceStrength: 0, sampleCount: n)
        }
        let amag = samples.map { ($0.ax * $0.ax + $0.ay * $0.ay + $0.az * $0.az).squareRoot() }
        let gmag = samples.map { ($0.gx * $0.gx + $0.gy * $0.gy + $0.gz * $0.gz).squareRoot() }

        let gyroEnergy = gmag.reduce(0, +) / Double(n)

        let mean = amag.reduce(0, +) / Double(n)
        let ac = amag.map { $0 - mean }
        let accelEnergy = (ac.reduce(0) { $0 + $1 * $1 } / Double(n)).squareRoot()

        var jerkSq = 0.0
        for i in 1..<n { let d = amag[i] - amag[i - 1]; jerkSq += d * d }
        let jerk = (jerkSq / Double(n - 1)).squareRoot()

        let ac0 = ac.reduce(0) { $0 + $1 * $1 }
        var bestFreq: Double? = nil, bestStrength = 0.0
        if ac0 > 0 {
            let loLag = max(1, Int((Double(sampleRateHz) / cadenceBand.upperBound).rounded()))
            let hiLag = min(n - 1, Int((Double(sampleRateHz) / cadenceBand.lowerBound).rounded()))
            if loLag < hiLag {
                for lag in loLag...hiLag {
                    var s = 0.0
                    for i in 0..<(n - lag) { s += ac[i] * ac[i + lag] }
                    let strength = s / ac0
                    if strength > bestStrength { bestStrength = strength; bestFreq = Double(sampleRateHz) / Double(lag) }
                }
            }
        }
        let cadence = bestStrength >= minCadenceStrength ? bestFreq : nil
        return ImuActivityFeatures(accelEnergyG: accelEnergy, gyroEnergyDps: gyroEnergy, jerkRms: jerk,
                                   cadenceHz: cadence, cadenceStrength: max(0, bestStrength), sampleCount: n)
    }

    public static func extract(frames: [Whoop5ImuFrame]) -> ImuActivityFeatures {
        let rate = frames.first?.sampleRateHz ?? 100
        return extract(frames.flatMap { $0.samples }, sampleRateHz: rate)
    }
}
