import Foundation

public enum Whoop5Config {

    public static let setConfigCmd: UInt8 = 0x78

    public static let setDeviceConfigCmd: UInt8 = 0x77

    public struct Flag: Equatable, Sendable {
        public let name: String
        public let value: UInt8
        public init(_ name: String, _ value: UInt8) { self.name = name; self.value = value }
    }

    public static let enableR22Sequence: [Flag] = [
        Flag("enable_r22_packets", 0x32),
        Flag("enable_r22_v2_packets", 0x32),
        Flag("enable_r22_v3_packets", 0x32),
        Flag("enable_r22_v4_packets", 0x31),
        Flag("enable_r22_v5_packets", 0x32),
        Flag("enable_r22_v6_packets", 0x32),
        Flag("enable_r22_v8_packets", 0x32),
        Flag("make_hrfm_visible", 0x32),
        Flag("disable_pip_r26_packets", 0x32),
        Flag("wear_detect_bias", 0x32),
        Flag("hr_ch_switching", 0x32),
        Flag("ir_hw_switching", 0x32),
        Flag("enable_passive_strap_fit_gen5", 0x31),
        Flag("enable_sig11_during_sleep", 0x32),
        Flag("dorset_inhibit_wpt", 0x32),
        Flag("enable_sig12", 0x31),
    ]

    public static func payloadBody(name: String, value: UInt8) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 40)
        let bytes = Array(name.utf8)
        for i in 0..<min(32, bytes.count) { p[i] = bytes[i] }
        p[32] = value
        return p
    }

    public static func deviceConfigBody(name: String, value: UInt8) -> [UInt8] {
        var p = [UInt8](repeating: 0, count: 33)
        let bytes = Array(name.utf8)
        for i in 0..<min(32, bytes.count) { p[i] = bytes[i] }
        p[32] = value
        return p
    }

    public static func frame(flag: Flag, seq: UInt8) -> [UInt8] {
        puffinCommandFrame(cmd: setConfigCmd, seq: seq, payload: [0x01] + payloadBody(name: flag.name, value: flag.value))
    }

    public static func enableSequenceFrames(firstSeq: UInt8 = 1) -> [[UInt8]] {
        enableR22Sequence.enumerated().map { idx, flag in
            frame(flag: flag, seq: UInt8((Int(firstSeq) + idx) & 0xFF))
        }
    }

    public static let featureFlagOffValue: UInt8 = 0x30

    public static let disableR22Sequence: [Flag] = enableR22Sequence.map {
        Flag($0.name, featureFlagOffValue)
    }

    public static func disableSequenceFrames(firstSeq: UInt8 = 1) -> [[UInt8]] {
        disableR22Sequence.enumerated().map { idx, flag in
            frame(flag: flag, seq: UInt8((Int(firstSeq) + idx) & 0xFF))
        }
    }
}
