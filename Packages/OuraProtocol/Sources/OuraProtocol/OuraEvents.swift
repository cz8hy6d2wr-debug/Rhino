import Foundation

public enum OuraIBIChannel: Int, Equatable, Sendable, Codable, CaseIterable {

    case greenQuality = 1

    case spo2Ibi = 2

    case ibiAmplitude = 3

    case ibiBare = 4
}

public struct OuraIBI: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let ibiMs: Int
    public let amplitude: Int?

    public let channel: OuraIBIChannel?
    public init(ringTimestamp: UInt32, ibiMs: Int, amplitude: Int? = nil,
                channel: OuraIBIChannel? = nil) {
        self.ringTimestamp = ringTimestamp; self.ibiMs = ibiMs; self.amplitude = amplitude
        self.channel = channel
    }
}

public struct OuraHR: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let bpm: Int
    public let ibiMs: Int
    public init(ringTimestamp: UInt32, bpm: Int, ibiMs: Int) {
        self.ringTimestamp = ringTimestamp; self.bpm = bpm; self.ibiMs = ibiMs
    }
}

public struct OuraHRV: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32

    public let index: Int

    public let hrBpm: Int

    public let rmssdMs: Int

    public let count: Int
    public init(ringTimestamp: UInt32, index: Int, hrBpm: Int, rmssdMs: Int, count: Int = 1) {
        self.ringTimestamp = ringTimestamp; self.index = index; self.hrBpm = hrBpm
        self.rmssdMs = rmssdMs; self.count = count
    }
}

public struct OuraSpO2: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let value: Int
    public let unit: String

    public let index: Int

    public let count: Int
    public init(ringTimestamp: UInt32, value: Int, unit: String = "raw", index: Int = 0, count: Int = 1) {
        self.ringTimestamp = ringTimestamp; self.value = value; self.unit = unit
        self.index = index; self.count = count
    }
}

public enum OuraSpO2Channel: String, Equatable, Sendable, Codable {

    case percentage

    case perfusion

    case unknown

    public static let percentageUnit = "raw"

    public static let perfusionUnit = "dc_raw"

    public static func forUnit(_ unit: String) -> OuraSpO2Channel {
        switch unit {
        case percentageUnit: return .percentage
        case perfusionUnit:  return .perfusion
        default:             return .unknown
        }
    }

    public var logLabel: String {
        switch self {
        case .percentage: return "SpO2 percentage"
        case .perfusion:  return "SpO2 raw DC perfusion (NOT a percentage)"
        case .unknown:    return "SpO2 sample on an unrecognised channel (NOT known to be a percentage)"
        }
    }

    public static func firstDecodedLogLine(value: Int, unit: String) -> String {
        let c = forUnit(unit)
        return "first \(c.logLabel) decoded (last night) - \(value)\(c == .percentage ? " %" : "")"
            + " (channel \"\(unit)\")"
    }
}

public extension OuraSpO2 {

    var channel: OuraSpO2Channel { OuraSpO2Channel.forUnit(unit) }
}

public struct OuraTemp: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let celsius: Double
    public init(ringTimestamp: UInt32, celsius: Double) {
        self.ringTimestamp = ringTimestamp; self.celsius = celsius
    }
}

public struct OuraBattery: Equatable, Sendable, Codable {
    public let percent: Int
    public let voltageMv: Int?
    public let charging: Bool?
    public init(percent: Int, voltageMv: Int? = nil, charging: Bool? = nil) {
        self.percent = percent; self.voltageMv = voltageMv; self.charging = charging
    }
}

public enum OuraSleepStage: Int, Sendable, Equatable, Codable {
    case deep  = 0
    case light = 1
    case rem   = 2
    case awake = 3
}

public struct OuraSleepPhase: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let index: Int
    public let stage: OuraSleepStage

    public let unwritten: Bool
    public init(ringTimestamp: UInt32, index: Int, stage: OuraSleepStage, unwritten: Bool = false) {
        self.ringTimestamp = ringTimestamp; self.index = index; self.stage = stage
        self.unwritten = unwritten
    }
}

public enum OuraMotionState: Int, Sendable, Equatable, Codable {
    case noMotion = 0
    case restless = 1
    case tossing = 2
    case active = 3
}

public struct OuraMotion: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let index: Int
    public let state: OuraMotionState
    public init(ringTimestamp: UInt32, index: Int, state: OuraMotionState) {
        self.ringTimestamp = ringTimestamp; self.index = index; self.state = state
    }
}

public struct OuraMotionEvent: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32

    public let orientation: Int

    public let motionSeconds: Int

    public let avgX: Int
    public let avgY: Int
    public let avgZ: Int

    public let lowIntensity: Int?
    public let highIntensity: Int?
    public init(ringTimestamp: UInt32, orientation: Int, motionSeconds: Int, avgX: Int, avgY: Int,
                avgZ: Int, lowIntensity: Int?, highIntensity: Int?) {
        self.ringTimestamp = ringTimestamp; self.orientation = orientation
        self.motionSeconds = motionSeconds
        self.avgX = avgX; self.avgY = avgY; self.avgZ = avgZ
        self.lowIntensity = lowIntensity; self.highIntensity = highIntensity
    }
}

public struct OuraState: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let stateCode: Int
    public let text: String?
    public init(ringTimestamp: UInt32, stateCode: Int, text: String? = nil) {
        self.ringTimestamp = ringTimestamp; self.stateCode = stateCode; self.text = text
    }
}

public struct OuraFeatureStatus: Equatable, Sendable, Codable {
    public let feature: Int
    public let mode: Int
    public let status: Int
    public let state: Int
    public let subscription: Int
    public init(feature: Int, mode: Int, status: Int, state: Int, subscription: Int) {
        self.feature = feature; self.mode = mode; self.status = status
        self.state = state; self.subscription = subscription
    }
}

public struct OuraTimeSync: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let epochMs: Int64
    public let tzOffsetSeconds: Int
    public init(ringTimestamp: UInt32, epochMs: Int64, tzOffsetSeconds: Int) {
        self.ringTimestamp = ringTimestamp; self.epochMs = epochMs; self.tzOffsetSeconds = tzOffsetSeconds
    }
}

public struct OuraRtcBeacon: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let unixSeconds: Int
    public init(ringTimestamp: UInt32, unixSeconds: Int) {
        self.ringTimestamp = ringTimestamp; self.unixSeconds = unixSeconds
    }
}

public struct OuraTierBSummary: Equatable, Sendable, Codable {
    public let tag: UInt8
    public let ringTimestamp: UInt32
    public let rawPayload: [UInt8]
    public let kind: String
    public init(tag: UInt8, ringTimestamp: UInt32, rawPayload: [UInt8], kind: String) {
        self.tag = tag; self.ringTimestamp = ringTimestamp; self.rawPayload = rawPayload; self.kind = kind
    }
}

public struct OuraActivityInfo: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32
    public let state: Int
    public let met: [Double]
    public init(ringTimestamp: UInt32, state: Int, met: [Double]) {
        self.ringTimestamp = ringTimestamp; self.state = state; self.met = met
    }
}

public struct OuraRealStepsFields: Equatable, Sendable, Codable {

    public let tag: UInt8
    public let ringTimestamp: UInt32
    public let fields: [Int]
    public init(tag: UInt8, ringTimestamp: UInt32, fields: [Int]) {
        self.tag = tag; self.ringTimestamp = ringTimestamp; self.fields = fields
    }
}

public struct OuraSleepPeriodInfo: Equatable, Sendable, Codable {
    public let ringTimestamp: UInt32

    public let averageHrBpm: Double

    public let hrTrend: Double

    public let mzci: Double

    public let dzci: Double

    public let breathsPerMin: Double

    public let breathVariability: Double

    public let motionCount: Int

    public let sleepState: Int

    public let cv: Double
    public init(ringTimestamp: UInt32, averageHrBpm: Double, hrTrend: Double, mzci: Double,
                dzci: Double, breathsPerMin: Double, breathVariability: Double, motionCount: Int,
                sleepState: Int, cv: Double) {
        self.ringTimestamp = ringTimestamp; self.averageHrBpm = averageHrBpm; self.hrTrend = hrTrend
        self.mzci = mzci; self.dzci = dzci; self.breathsPerMin = breathsPerMin
        self.breathVariability = breathVariability; self.motionCount = motionCount
        self.sleepState = sleepState; self.cv = cv
    }
}

public enum OuraEvent: Equatable, Sendable {
    case hr(OuraHR)
    case ibi(OuraIBI)
    case hrv(OuraHRV)
    case spo2(OuraSpO2)
    case temp(OuraTemp)
    case battery(OuraBattery)
    case sleepPhase(OuraSleepPhase)
    case motion(OuraMotion)

    case motionEvent(OuraMotionEvent)
    case state(OuraState)
    case timeSync(OuraTimeSync)
    case rtcBeacon(OuraRtcBeacon)
    case debugText(ringTimestamp: UInt32, text: String)

    case tierB(OuraTierBSummary)

    case activityInfo(OuraActivityInfo)

    case realStepsFields(OuraRealStepsFields)

    case sleepPeriodInfo(OuraSleepPeriodInfo)

    public var isTierB: Bool {
        switch self {
        case .tierB, .activityInfo, .realStepsFields, .sleepPeriodInfo: return true
        default: return false
        }
    }

    public var envelopeRingTimestamp: UInt32? {
        switch self {
        case .hr(let v): return v.ringTimestamp
        case .ibi(let v): return v.ringTimestamp
        case .hrv(let v): return v.ringTimestamp
        case .spo2(let v): return v.ringTimestamp
        case .temp(let v): return v.ringTimestamp
        case .battery: return nil
        case .sleepPhase(let v): return v.ringTimestamp
        case .motion(let v): return v.ringTimestamp
        case .motionEvent(let v): return v.ringTimestamp
        case .state(let v): return v.ringTimestamp
        case .timeSync(let v): return v.ringTimestamp
        case .rtcBeacon(let v): return v.ringTimestamp
        case .debugText(let rt, _): return rt
        case .tierB(let v): return v.ringTimestamp
        case .activityInfo(let v): return v.ringTimestamp
        case .realStepsFields(let v): return v.ringTimestamp
        case .sleepPeriodInfo(let v): return v.ringTimestamp
        }
    }
}
