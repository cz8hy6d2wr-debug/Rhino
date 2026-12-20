import Foundation

public enum OuraActivityDumpLine {

    public static let schema = 1

    public static func encode(deviceId: String, ringTs: UInt32, utc: Int, iso: String,
                              state: Int, secPerSample: Int, met: [Double]) -> String {
        let metStr = met.map { String($0) }.joined(separator: ",")
        return "{\"schema\":\(schema),\"deviceId\":\"\(deviceId)\",\"ringTs\":\(ringTs),"
             + "\"utc\":\(utc),\"iso\":\"\(iso)\",\"state\":\(state),"
             + "\"secPerSample\":\(secPerSample),\"met\":[\(metStr)]}"
    }
}
