import Foundation
import WhoopProtocol

public enum OuraRespScale {

    public static let unitTag = "milli_bpm"

    public static let milliBpmPerBpm: Double = 1000.0

    public static func milliBpm(fromBreathsPerMin bpm: Double) -> Int {
        Int((bpm * milliBpmPerBpm).rounded())
    }

    public static func breathsPerMin(raw: Int) -> Double {
        Double(raw) / milliBpmPerBpm
    }

    public static func isRingRateStream(deviceId: String) -> Bool {
        DeviceBrandCatalog.isOura(deviceId)
    }

    public static func displayValue(raw: Int, deviceId: String) -> Double {
        isRingRateStream(deviceId: deviceId) ? breathsPerMin(raw: raw) : Double(raw)
    }

    public static func forVendorRate(_ rows: [RespSample], deviceId: String) -> [RespSample] {
        isRingRateStream(deviceId: deviceId) ? rows : []
    }

    public static func forScoring(_ rows: [RespSample], deviceId: String) -> [RespSample] {
        isRingRateStream(deviceId: deviceId) ? [] : rows
    }
}
