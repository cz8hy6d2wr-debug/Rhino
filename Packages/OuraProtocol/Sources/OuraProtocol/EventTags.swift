import Foundation

public enum TrustTier: String, Sendable, Equatable, Codable {
    case tierA
    case tierB
}

public enum OuraEventTag: UInt8, Sendable, CaseIterable, Codable {

    case ringStart        = 0x41
    case timeSync         = 0x42
    case debugText        = 0x43
    case stateChange      = 0x45
    case wearEvent        = 0x53
    case rtcBeacon        = 0x85

    case ibiAmplitude     = 0x60
    case greenIbiAmp      = 0x71

    case spo2IbiAmplitude = 0x6E
    case greenIbiQuality  = 0x80
    case ibi              = 0x44

    case hrvRmssd         = 0x5D

    case spo2PerSample    = 0x6F
    case spo2Stable       = 0x7B
    case spo2Dc           = 0x77

    case temp             = 0x46
    case tempPeriod       = 0x69
    case sleepTemp        = 0x75

    case motion           = 0x47
    case motionPeriod     = 0x6B

    case sleepSummary1    = 0x49
    case sleepSummaryC    = 0x4C
    case sleepSummaryD    = 0x4F
    case sleepSummaryE    = 0x57
    case sleepSummaryF    = 0x58

    case sleepPeriodInfo  = 0x6A

    case sleepPhaseB      = 0x4B
    case sleepPhase       = 0x4E
    case sleepPhaseAlt    = 0x5A

    case activityInfo     = 0x50
    case activitySummary1 = 0x51
    case activitySummary2 = 0x52

    case realSteps1       = 0x7E
    case realSteps2       = 0x7F

    case spo2Smoothed     = 0x70

    public var tier: TrustTier {
        switch self {
        case .sleepSummary1, .sleepSummaryC, .sleepSummaryD, .sleepSummaryE,
             .sleepSummaryF, .activityInfo, .activitySummary1, .activitySummary2,
             .realSteps1, .realSteps2, .spo2Smoothed,

             .sleepPeriodInfo,

             .greenIbiAmp:
            return .tierB
        default:
            return .tierA
        }
    }

    public var name: String {
        switch self {
        case .ringStart: return "RING_START"
        case .timeSync: return "TIME_SYNC"
        case .debugText: return "DEBUG_TEXT"
        case .stateChange: return "STATE_CHANGE"
        case .wearEvent: return "WEAR_EVENT"
        case .rtcBeacon: return "RTC_BEACON"
        case .ibiAmplitude: return "IBI_AMPLITUDE"
        case .greenIbiAmp: return "GREEN_IBI_AMP"
        case .spo2IbiAmplitude: return "SPO2_IBI_AMPLITUDE"
        case .greenIbiQuality: return "GREEN_IBI_QUALITY"
        case .ibi: return "IBI"
        case .hrvRmssd: return "HRV_RMSSD"
        case .spo2PerSample: return "SPO2_PER_SAMPLE"
        case .spo2Stable: return "SPO2_STABLE"
        case .spo2Dc: return "SPO2_DC"
        case .temp: return "TEMP"
        case .tempPeriod: return "TEMP_PERIOD"
        case .sleepTemp: return "SLEEP_TEMP"
        case .motion: return "MOTION"
        case .motionPeriod: return "MOTION_PERIOD"
        case .sleepSummary1: return "SLEEP_SUMMARY_1"
        case .sleepSummaryC: return "SLEEP_SUMMARY_4C"
        case .sleepSummaryD: return "SLEEP_SUMMARY_4F"
        case .sleepSummaryE: return "SLEEP_SUMMARY_57"
        case .sleepSummaryF: return "SLEEP_SUMMARY_58"
        case .sleepPeriodInfo: return "SLEEP_PERIOD_INFO"
        case .sleepPhaseB: return "SLEEP_PHASE_4B"
        case .sleepPhase: return "SLEEP_PHASE"
        case .sleepPhaseAlt: return "SLEEP_PHASE_ALT"
        case .activityInfo: return "ACTIVITY_INFO"
        case .activitySummary1: return "ACTIVITY_SUMMARY_1"
        case .activitySummary2: return "ACTIVITY_SUMMARY_2"
        case .realSteps1: return "REAL_STEPS_1"
        case .realSteps2: return "REAL_STEPS_2"
        case .spo2Smoothed: return "SPO2_SMOOTHED"
        }
    }
}
