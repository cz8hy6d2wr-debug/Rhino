import Foundation

public enum OuraMotionDumpLine {

    public static let schema = 2

    public static func encode(deviceId: String, ringTs: UInt32, utc: Int, iso: String,
                              orientation: Int, motionSeconds: Int, x: Int, y: Int, z: Int,
                              lowIntensity: Int?, highIntensity: Int?) -> String {
        let lo = lowIntensity.map(String.init) ?? "null"
        let hi = highIntensity.map(String.init) ?? "null"
        return "{\"schema\":\(schema),\"deviceId\":\"\(deviceId)\",\"ringTs\":\(ringTs),"
             + "\"utc\":\(utc),\"iso\":\"\(iso)\",\"orientation\":\(orientation),"
             + "\"motion_seconds\":\(motionSeconds),\"x\":\(x),\"y\":\(y),\"z\":\(z),"
             + "\"low_intensity\":\(lo),\"high_intensity\":\(hi)}"
    }
}
