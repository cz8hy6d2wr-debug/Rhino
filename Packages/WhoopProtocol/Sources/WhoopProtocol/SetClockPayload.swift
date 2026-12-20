import Foundation

public enum SetClockPayload {

    public static func withSubseconds(epochMs: Int64) -> [UInt8] {
        let ms = max(0, epochMs)
        let seconds = UInt32(clamping: ms / 1000)
        let subseconds = UInt32((ms % 1000) * 32768 / 1000)
        return [UInt8(seconds & 0xFF), UInt8((seconds >> 8) & 0xFF),
                UInt8((seconds >> 16) & 0xFF), UInt8((seconds >> 24) & 0xFF),
                UInt8(subseconds & 0xFF), UInt8((subseconds >> 8) & 0xFF), 0, 0]
    }
}
