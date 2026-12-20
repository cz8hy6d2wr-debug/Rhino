import Foundation

public struct ScaleUser: Equatable, Sendable {
    public let age: Int
    public let male: Bool
    public let heightCm: Double
    public init(age: Int, male: Bool, heightCm: Double) {
        self.age = age; self.male = male; self.heightCm = heightCm
    }
}

public struct ScaleMeasurement: Equatable, Sendable {
    public var weightKg: Double
    public var resistanceOhm: Double?
    public var heartRate: Int?
    public var bodyFatPercent: Double?
    public var waterPercent: Double?
    public var musclePercent: Double?
    public var boneKg: Double?
    public var basalMetabolismKcal: Double?
    public var fatFreeMassKg: Double?
    public var visceralFat: Double?

    public var timestamp: Date?

    public init(weightKg: Double) { self.weightKg = weightKg }
}

public struct ScaleAdvertisement: Equatable, Sendable {
    public var name: String

    public var manufacturerData: [UInt16: [UInt8]]
    public var serviceData: [String: [UInt8]]
    public var serviceUUIDs: [String]

    public init(name: String = "", manufacturerData: [UInt16: [UInt8]] = [:],
                serviceData: [String: [UInt8]] = [:], serviceUUIDs: [String] = []) {
        self.name = name; self.manufacturerData = manufacturerData
        self.serviceData = serviceData; self.serviceUUIDs = serviceUUIDs
    }

    public init(name: String?, rawManufacturerData: [UInt8]?, serviceData: [String: [UInt8]], serviceUUIDs: [String]) {
        var data: [UInt16: [UInt8]] = [:]
        if let raw = rawManufacturerData, raw.count >= 2 {
            data[UInt16(raw[0]) | UInt16(raw[1]) << 8] = Array(raw[2...])
        }
        self.init(name: name ?? "", manufacturerData: data, serviceData: serviceData, serviceUUIDs: serviceUUIDs)
    }
}

public enum ScaleBroadcastResult: Equatable, Sendable {

    case ignored

    case measuring(liveKg: Double?)
    case finished(ScaleMeasurement)
}

public protocol ScaleBroadcastDriver: Sendable {

    var id: String { get }
    var displayName: String { get }

    func matches(_ ad: ScaleAdvertisement) -> Bool
    mutating func handle(_ ad: ScaleAdvertisement, user: ScaleUser) -> ScaleBroadcastResult

    mutating func flush(user: ScaleUser) -> ScaleMeasurement?
}

public extension ScaleBroadcastDriver {
    mutating func flush(user: ScaleUser) -> ScaleMeasurement? { nil }
}

public enum StandardImpedance {
    public static func apply(to m: inout ScaleMeasurement, resistance: Double, user: ScaleUser) {
        guard resistance > 0, user.heightCm > 0, m.weightKg > 0 else { return }
        let w = m.weightKg, index = user.heightCm * user.heightCm / resistance
        let ffm = user.male ? -10.68 + 0.65 * index + 0.26 * w + 0.02 * resistance
                            : -9.53 + 0.69 * index + 0.17 * w + 0.02 * resistance
        let liters = user.male ? 1.2 + 0.45 * index + 0.18 * w : 3.75 + 0.45 * index + 0.11 * w
        let skeletal = 0.401 * index + (user.male ? 3.825 : 0) - 0.071 * Double(user.age) + 5.102
        m.resistanceOhm = resistance
        m.fatFreeMassKg = ffm
        m.bodyFatPercent = (1 - ffm / w) * 100
        m.waterPercent = 0.99513 * liters / w * 100
        m.musclePercent = skeletal / w * 100
        m.boneKg = (user.male ? 0.057 : 0.05) * ffm
        m.basalMetabolismKcal = ffm * 21.6 + 370
    }
}
