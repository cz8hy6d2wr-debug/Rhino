import Foundation

private let waveformEffects: [UInt8] = [47, 152, 0, 0, 0, 0, 0, 0]

public enum MaverickHaptics {

    public static func notificationBuzz(loops: Int) -> [UInt8] {
        [0x01] + waveformEffects + [0x00, 0x00, UInt8(min(max(loops, 1), 8) - 1)]
    }
}

public enum AlarmPayload {

    public static func setAlarmRev4(wakeEpochMs: Int64, alarmId: UInt8 = 1) -> [UInt8] {

        let seconds = UInt32(clamping: wakeEpochMs / 1000)
        let subseconds = UInt16(clamping: (max(0, wakeEpochMs % 1000) * 32768) / 1000)
        return [0x04, alarmId,
                UInt8(seconds & 0xFF), UInt8((seconds >> 8) & 0xFF),
                UInt8((seconds >> 16) & 0xFF), UInt8((seconds >> 24) & 0xFF),
                UInt8(subseconds & 0xFF), UInt8((subseconds >> 8) & 0xFF)]
            + waveformEffects
            + [0x00, 0x00, 0x07, 30]
    }

    public static func disableRev2() -> [UInt8] { [0x02, 0xFF] }

    public static func runAlarmRev2(alarmId: UInt8 = 1) -> [UInt8] { [0x02, alarmId] }
}
