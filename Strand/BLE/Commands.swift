import Foundation
import WhoopProtocol

public enum WhoopCommand: UInt8, CaseIterable {
    case toggleRealtimeHR      = 3
    case reportVersionInfo     = 7
    case setClock              = 10
    case getClock              = 11

    case toggleGenericHRProfile = 14

    case abortHistoricalTransmits = 20
    case sendHistoricalData    = 22
    case historicalDataResult  = 23
    case getBatteryLevel       = 26

    case rebootStrap           = 29

    case powerCycleStrap       = 32
    case getDataRange          = 34
    case getHelloHarvard       = 35

    case getHello              = 145
    case getAdvertisingNameHarvard = 76

    case setAdvertisingNameHarvard = 77
    case startRawData          = 81
    case stopRawData           = 82

    case enterHighFreqSync     = 96

    case exitHighFreqSync      = 97

    case getExtendedBatteryInfo = 98

    case getBatteryPackInfo = 151

    case getBodyLocationAndStatus = 84

    case startFeatureFlagKeyExchange = 117

    case sendNextFeatureFlag = 118

    case selectWrist = 123

    case toggleLabradorDataGeneration = 124

    case toggleLabradorRawSave = 125

    case toggleLabradorFiltered = 139

    case getDeviceConfigValue = 121

    case getFeatureFlagValue = 128
    case toggleIMUMode         = 106
    case enableOpticalData     = 107

    case setConfig             = 120

    case setDeviceConfig       = 119

    case runHapticsPattern     = 79

    case stopHaptics           = 122

    case sendR10R11Realtime    = 63

    case setAlarmTime          = 66

    case getAlarmTime          = 67

    case runAlarm              = 68

    case disableAlarm          = 69

    public var label: String {
        switch self {
        case .toggleRealtimeHR:      return "Toggle Realtime HR"
        case .reportVersionInfo:     return "Report Version Info"
        case .setClock:              return "Set Clock"
        case .getClock:              return "Get Clock"
        case .toggleGenericHRProfile:return "Toggle Generic HR Profile"
        case .abortHistoricalTransmits: return "Abort Historical Transmits"
        case .sendHistoricalData:    return "Send Historical Data"
        case .historicalDataResult:  return "Historical Data Result"
        case .getBatteryLevel:       return "Get Battery Level"
        case .rebootStrap:           return "Reboot Strap"
        case .powerCycleStrap:       return "Power Cycle Strap"
        case .getDataRange:          return "Get Data Range"
        case .getHelloHarvard:       return "Get Hello (Harvard)"
        case .getHello:              return "Get Hello (5/MG)"
        case .getAdvertisingNameHarvard: return "Get Advertising Name (Harvard)"
        case .setAdvertisingNameHarvard: return "Set Advertising Name (Harvard)"
        case .startRawData:          return "Start Raw Data"
        case .stopRawData:           return "Stop Raw Data"
        case .enterHighFreqSync:     return "Enter High-Freq Sync"
        case .exitHighFreqSync:      return "Exit High-Freq Sync"
        case .getExtendedBatteryInfo:return "Get Extended Battery Info"
        case .getBatteryPackInfo:    return "Get Battery Pack Info"
        case .getBodyLocationAndStatus:return "Get Body Location And Status"
        case .startFeatureFlagKeyExchange: return "Start Feature-Flag Key Exchange"
        case .sendNextFeatureFlag:   return "Send Next Feature Flag"
        case .selectWrist:           return "Select Wrist (MG ECG, persistent)"
        case .toggleLabradorDataGeneration: return "ECG Data Generation (MG)"
        case .toggleLabradorRawSave: return "ECG Raw Save (MG)"
        case .toggleLabradorFiltered:return "ECG Filtered Stream (MG)"
        case .getDeviceConfigValue:  return "Get Device Config Value"
        case .getFeatureFlagValue:   return "Get Feature Flag Value"
        case .toggleIMUMode:         return "Toggle IMU Mode"
        case .enableOpticalData:     return "Enable Optical Data"
        case .setConfig:             return "Set Config (R22 feature flag)"
        case .setDeviceConfig:       return "Set Device Config (broadcast HR)"
        case .runHapticsPattern:     return "Run Haptics Pattern"
        case .stopHaptics:           return "Stop Haptics"
        case .sendR10R11Realtime:    return "R10/R11 Realtime (raw stream)"
        case .setAlarmTime:          return "Set Alarm Time"
        case .getAlarmTime:          return "Get Alarm Time"
        case .runAlarm:              return "Run Alarm"
        case .disableAlarm:          return "Disable Alarm"
        }
    }

    public static func setAlarmPayload(epochSec: UInt32) -> [UInt8] {
        [0x01,
         UInt8(epochSec & 0xFF),
         UInt8((epochSec >> 8) & 0xFF),
         UInt8((epochSec >> 16) & 0xFF),
         UInt8((epochSec >> 24) & 0xFF),
         0x00, 0x00,
         0x00, 0x00]
    }

    public static let maxAdvertisingNameBytes = 24

    public static func advertisingNamePayload(_ name: String) -> [UInt8] {
        var clamped = name
        while clamped.utf8.count > maxAdvertisingNameBytes { clamped.removeLast() }
        return [0x00, 0x00] + Array(clamped.utf8) + [0x00]
    }

    static let commandType: UInt8 = 35

    public func frame(seq: UInt8, payload: [UInt8] = [0x00]) -> [UInt8] {
        let inner: [UInt8] = [Self.commandType, seq, rawValue] + payload
        let length = UInt16(inner.count + 4)
        let lenBytes: [UInt8] = [UInt8(length & 0xFF), UInt8(length >> 8)]
        let headerCRC = crc8(lenBytes)
        let trailer = crc32(inner)
        let trailerBytes: [UInt8] = [
            UInt8(trailer & 0xFF),
            UInt8((trailer >> 8) & 0xFF),
            UInt8((trailer >> 16) & 0xFF),
            UInt8((trailer >> 24) & 0xFF),
        ]
        return [0xAA] + lenBytes + [headerCRC] + inner + trailerBytes
    }
}

public enum RebootProbeVariant: String, CaseIterable, Sendable {

    case reboot29Empty

    case powerCycle32Empty

    case reboot29Payload1

    case powerCycle32Payload1

    case reboot29Payload0

    var command: WhoopCommand {
        switch self {
        case .powerCycle32Empty, .powerCycle32Payload1: return .powerCycleStrap
        default:                                         return .rebootStrap
        }
    }
    var payload: [UInt8] {
        switch self {
        case .reboot29Payload1, .powerCycle32Payload1: return [0x01]
        case .reboot29Payload0:                        return [0x00]
        default:                                       return []
        }
    }

    public var menuLabel: String {
        switch self {
        case .reboot29Empty:        return "A · REBOOT_STRAP(29) empty"
        case .powerCycle32Empty:    return "B · POWER_CYCLE(32) empty"
        case .reboot29Payload1:     return "C · REBOOT_STRAP(29) payload=01"
        case .powerCycle32Payload1: return "D · POWER_CYCLE(32) payload=01"
        case .reboot29Payload0:     return "E · REBOOT_STRAP(29) payload=00"
        }
    }

    public var logTag: String {
        switch self {
        case .reboot29Empty:        return "A/reboot29-empty"
        case .powerCycle32Empty:    return "B/powercycle32-empty"
        case .reboot29Payload1:     return "C/reboot29-payload01"
        case .powerCycle32Payload1: return "D/powercycle32-payload01"
        case .reboot29Payload0:     return "E/reboot29-payload00"
        }
    }
}
