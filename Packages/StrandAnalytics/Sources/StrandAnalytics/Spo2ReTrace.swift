import Foundation

public enum Spo2ReTrace {

    public static let maxSamples = 12

    public static let maxPerVersion = 3

    public static let maxExamined = 512

    public static func recordLine(frame: [UInt8], version: Int?, unix: Int?,
                                  red: Int?, ir: Int?, skinRaw: Int?) -> String {
        let hex = frame.map { String(format: "%02x", $0) }.joined()
        func f(_ v: Int?) -> String { v.map(String.init) ?? "null" }
        return "spo2re v=\(f(version)) unix=\(f(unix)) red=\(f(red)) ir=\(f(ir)) "
            + "skinRaw=\(f(skinRaw)) len=\(frame.count) raw=\(hex)"
    }
}
