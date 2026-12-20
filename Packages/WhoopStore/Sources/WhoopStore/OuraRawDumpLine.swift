import Foundation

public enum OuraRawDumpLine {

    public static let schema = 1

    public static func encode(deviceId: String, utc: Int, iso: String, bytes: [UInt8]) -> String {
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        return "{\"schema\":\(schema),\"deviceId\":\"\(deviceId)\",\"utc\":\(utc),"
             + "\"iso\":\"\(iso)\",\"hex\":\"\(hex)\"}"
    }
}
