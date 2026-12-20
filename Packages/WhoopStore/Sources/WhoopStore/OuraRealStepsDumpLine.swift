import Foundation

public enum OuraRealStepsDumpLine {

    public static let schema = 1

    public static func encode(deviceId: String, tag: String, ringTs: UInt32, utc: Int, iso: String,
                              fields: [Int]) -> String {
        let fieldsStr = fields.map { String($0) }.joined(separator: ",")
        return "{\"schema\":\(schema),\"deviceId\":\"\(deviceId)\",\"tag\":\"\(tag)\",\"ringTs\":\(ringTs),"
             + "\"utc\":\(utc),\"iso\":\"\(iso)\",\"fields\":[\(fieldsStr)]}"
    }
}
