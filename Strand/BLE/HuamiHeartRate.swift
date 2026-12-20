import Foundation

public enum HuamiHeartRate {

    public static func parse(_ data: [UInt8]) -> Int? {
        guard !data.isEmpty else { return nil }

        let hr: Int
        if data.count == 1 {
            hr = Int(data[0])
        } else {
            hr = Int(data[data.count - 1])
        }

        guard hr > 0, hr < 255 else { return nil }
        return hr
    }
}
