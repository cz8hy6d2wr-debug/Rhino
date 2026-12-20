import Foundation

public struct HRSample: Equatable, Codable {
    public let ts: Int
    public let bpm: Int
    public init(ts: Int, bpm: Int) { self.ts = ts; self.bpm = bpm }
}

public enum StandardHRContact: String, Equatable, Codable, Sendable {
    case unsupported
    case supportedNotDetected = "supported_not_detected"
    case supportedDetected = "supported_detected"

    public static func fromMeasurementFlags(_ flags: UInt8) -> StandardHRContact {
        if flags & 0x04 == 0 {
            return .unsupported
        } else if flags & 0x02 == 0 {
            return .supportedNotDetected
        } else {
            return .supportedDetected
        }
    }
}

public enum RRSourceChannel: Int, Equatable, Codable, Sendable, CaseIterable {

    case greenQuality = 1

    case spo2Ibi = 2

    case ibiAmplitude = 3

    case ibiBare = 4

    case whoop5Historical = 5

    case whoop5Realtime = 6

    case whoop5Standard = 7

    case whoop4Historical = 8

    case whoop4Realtime = 9

    case whoop4Standard = 10

    public var isWhoop5Transport: Bool { (5...7).contains(rawValue) }

    public var isOura: Bool { (1...4).contains(rawValue) }
}

public struct RRInterval: Equatable, Codable {
    public let ts: Int
    public let rrMs: Int

    public let srcChannel: RRSourceChannel?

    public let ord: Int?

    public let seq: Int
    public init(ts: Int, rrMs: Int, srcChannel: RRSourceChannel? = nil, ord: Int? = nil, seq: Int = 0) {
        self.ts = ts; self.rrMs = rrMs; self.srcChannel = srcChannel; self.ord = ord; self.seq = seq
    }

    private enum CodingKeys: String, CodingKey { case ts, rrMs, srcChannel, ord, seq }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = try c.decode(Int.self, forKey: .ts)
        rrMs = try c.decode(Int.self, forKey: .rrMs)
        srcChannel = try c.decodeIfPresent(RRSourceChannel.self, forKey: .srcChannel)
        ord = try c.decodeIfPresent(Int.self, forKey: .ord)
        seq = try c.decodeIfPresent(Int.self, forKey: .seq) ?? 0
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ts, forKey: .ts)
        try c.encode(rrMs, forKey: .rrMs)
        try c.encodeIfPresent(srcChannel, forKey: .srcChannel)
        try c.encodeIfPresent(ord, forKey: .ord)

        if seq != 0 { try c.encode(seq, forKey: .seq) }
    }
}

public extension Array where Element == RRInterval {

    func sortedByTsStable() -> [RRInterval] {
        enumerated()
            .sorted { ($0.element.ts, $0.offset) < ($1.element.ts, $1.offset) }
            .map(\.element)
    }
}

public struct WhoopEvent: Equatable, Codable {
    public let ts: Int
    public let kind: String
    public let payload: [String: ParsedValue]
    public init(ts: Int, kind: String, payload: [String: ParsedValue]) {
        self.ts = ts; self.kind = kind; self.payload = payload
    }
}

public struct BatterySample: Equatable, Codable {
    public let ts: Int
    public let soc: Double?
    public let mv: Int?
    public let charging: Bool?
    public init(ts: Int, soc: Double?, mv: Int?, charging: Bool? = nil) {
        self.ts = ts; self.soc = soc; self.mv = mv; self.charging = charging
    }
}

public struct SpO2Sample: Equatable, Codable {
    public let ts: Int
    public let red: Int
    public let ir: Int
    public let unit: String
    public init(ts: Int, red: Int, ir: Int, unit: String = "raw_adc") {
        self.ts = ts; self.red = red; self.ir = ir; self.unit = unit
    }
}

public struct SkinTempSample: Equatable, Codable {
    public let ts: Int
    public let raw: Int
    public let unit: String

    public let aux1Raw: Int?

    public let aux2Raw: Int?
    public init(ts: Int, raw: Int, unit: String = "raw_adc",
                aux1Raw: Int? = nil, aux2Raw: Int? = nil) {
        self.ts = ts; self.raw = raw; self.unit = unit
        self.aux1Raw = aux1Raw; self.aux2Raw = aux2Raw
    }
}

public func skinTempCelsius(raw: Int, family: DeviceFamily,
                            anchorRaw: Double = Whoop4SkinTemp.anchorRaw) -> Double {
    switch family {
    case .whoop5:
        return Double(raw) / 100.0
    case .whoop4:

        return Whoop4SkinTemp.anchorCelsius
            + (Double(raw) - anchorRaw) * Whoop4SkinTemp.provisionalSlopeCPerRaw
    }
}

public enum Whoop4SkinTemp {

    public static let anchorRaw: Double = 826.0

    public static let anchorCelsius: Double = 33.0

    public static let provisionalSlopeCPerRaw: Double = 0.05

    public static let wornMinRaw: Int = 550

    public static let wornMaxRaw: Int = 2040

    public static let minAnchorSamples: Int = 100

    public static func deviceAnchorRaw(_ raws: [Int]) -> Double? {
        let inBand = raws.filter { $0 >= wornMinRaw && $0 <= wornMaxRaw }.sorted()
        if inBand.count < minAnchorSamples { return nil }
        let n = inBand.count
        return n % 2 == 1 ? Double(inBand[n / 2])
            : Double(inBand[n / 2 - 1] + inBand[n / 2]) / 2.0
    }
}

public struct RespSample: Equatable, Codable {
    public let ts: Int
    public let raw: Int
    public let unit: String
    public init(ts: Int, raw: Int, unit: String = "raw_adc") {
        self.ts = ts; self.raw = raw; self.unit = unit
    }
}

public struct GravitySample: Equatable, Codable {
    public let ts: Int
    public let x: Double
    public let y: Double
    public let z: Double
    public let unit: String

    public let dynAccel: Double?
    public init(ts: Int, x: Double, y: Double, z: Double, unit: String = "g",
                dynAccel: Double? = nil) {
        self.ts = ts; self.x = x; self.y = y; self.z = z; self.unit = unit
        self.dynAccel = dynAccel
    }
}

public struct StepSample: Equatable, Codable {
    public let ts: Int
    public let counter: Int
    public let activityClass: Int?
    public init(ts: Int, counter: Int, activityClass: Int? = nil) {
        self.ts = ts; self.counter = counter; self.activityClass = activityClass
    }
}

public struct SleepStateSample: Equatable, Codable {
    public let ts: Int
    public let state: Int

    public let rawByte: Int?
    public init(ts: Int, state: Int, rawByte: Int? = nil) {
        self.ts = ts; self.state = state; self.rawByte = rawByte
    }
}

public struct PpgWaveformSample: Equatable, Codable, Sendable {
    public let ts: Int

    public let samples: [Int]
    public let burstIndex: Int?

    public let baseCode: Int?
    public init(ts: Int, samples: [Int], burstIndex: Int? = nil, baseCode: Int? = nil) {
        self.ts = ts
        self.samples = samples
        self.burstIndex = burstIndex
        self.baseCode = baseCode
    }
}

public enum V18AuxSlot: Int, CaseIterable, Sendable {
    case recordIndex = 0
    case rrCount
    case cardiacFlags

    case hrQualityFlags
    case heartRateAlt
    case rrPacked
    case cardiacStatus
    case stepCadence
    case statusWord
    case statusWord1
    case statusWord2
    case auxByte82

    case opticalBaselineA
    case opticalBaselineB

    case opticalAmpA
    case opticalAmpB
    case unknownF32At113

    public var width: Int {
        switch self {
        case .recordIndex, .unknownF32At113: return 4
        case .rrPacked, .statusWord, .statusWord1, .statusWord2:
            return 2
        case .rrCount, .cardiacFlags, .hrQualityFlags, .heartRateAlt, .cardiacStatus, .stepCadence,
             .auxByte82, .opticalBaselineA, .opticalBaselineB, .opticalAmpA, .opticalAmpB:
            return 1
        }
    }

    public var decoderKey: String {
        switch self {
        case .recordIndex: return "record_index"
        case .rrCount: return "rr_count"
        case .cardiacFlags: return "cardiac_flags"
        case .hrQualityFlags: return "hr_quality_flags"
        case .heartRateAlt: return "heart_rate_alt"
        case .rrPacked: return "rr_packed"
        case .cardiacStatus: return "cardiac_status"
        case .stepCadence: return "step_cadence"
        case .statusWord: return "status_word"
        case .statusWord1: return "status_word_1"
        case .statusWord2: return "status_word_2"
        case .auxByte82: return "aux_byte_82"
        case .opticalBaselineA: return "optical_baseline_a"
        case .opticalBaselineB: return "optical_baseline_b"
        case .opticalAmpA: return "optical_amp_a"
        case .opticalAmpB: return "optical_amp_b"
        case .unknownF32At113: return "unknown_f32_113"
        }
    }
}

public struct V18AuxSample: Equatable, Codable, Sendable {
    public let ts: Int
    public let recordIndex: Int?
    public let rrCount: Int?
    public let cardiacFlags: Int?

    public let hrQualityFlags: Int?

    public let heartRateAlt: Int?
    public let rrPacked: Int?
    public let cardiacStatus: Int?
    public let stepCadence: Int?
    public let statusWord: Int?
    public let statusWord1: Int?
    public let statusWord2: Int?
    public let auxByte82: Int?

    public let opticalBaselineA: Int?
    public let opticalBaselineB: Int?
    public let opticalAmpA: Int?
    public let opticalAmpB: Int?

    public let unknownF32Bits: Int?

    public init(ts: Int, recordIndex: Int? = nil, rrCount: Int? = nil, cardiacFlags: Int? = nil,
                hrQualityFlags: Int? = nil, heartRateAlt: Int? = nil, rrPacked: Int? = nil,
                cardiacStatus: Int? = nil, stepCadence: Int? = nil, statusWord: Int? = nil,
                statusWord1: Int? = nil, statusWord2: Int? = nil, auxByte82: Int? = nil,
                opticalBaselineA: Int? = nil, opticalBaselineB: Int? = nil,
                opticalAmpA: Int? = nil, opticalAmpB: Int? = nil, unknownF32Bits: Int? = nil) {
        self.ts = ts; self.recordIndex = recordIndex; self.rrCount = rrCount
        self.cardiacFlags = cardiacFlags; self.hrQualityFlags = hrQualityFlags
        self.heartRateAlt = heartRateAlt; self.rrPacked = rrPacked
        self.cardiacStatus = cardiacStatus; self.stepCadence = stepCadence
        self.statusWord = statusWord; self.statusWord1 = statusWord1; self.statusWord2 = statusWord2
        self.auxByte82 = auxByte82; self.opticalBaselineA = opticalBaselineA
        self.opticalBaselineB = opticalBaselineB
        self.opticalAmpA = opticalAmpA; self.opticalAmpB = opticalAmpB
        self.unknownF32Bits = unknownF32Bits
    }

    public init(ts: Int, slotValues values: [Int?]) {
        func v(_ s: V18AuxSlot) -> Int? { s.rawValue < values.count ? values[s.rawValue] : nil }
        self.init(ts: ts, recordIndex: v(.recordIndex), rrCount: v(.rrCount),
                  cardiacFlags: v(.cardiacFlags), hrQualityFlags: v(.hrQualityFlags),
                  heartRateAlt: v(.heartRateAlt), rrPacked: v(.rrPacked),
                  cardiacStatus: v(.cardiacStatus), stepCadence: v(.stepCadence),
                  statusWord: v(.statusWord), statusWord1: v(.statusWord1),
                  statusWord2: v(.statusWord2), auxByte82: v(.auxByte82),
                  opticalBaselineA: v(.opticalBaselineA), opticalBaselineB: v(.opticalBaselineB),
                  opticalAmpA: v(.opticalAmpA), opticalAmpB: v(.opticalAmpB),
                  unknownF32Bits: v(.unknownF32At113))
    }

    public var slotValues: [Int?] {
        [recordIndex, rrCount, cardiacFlags, hrQualityFlags, heartRateAlt, rrPacked, cardiacStatus,
         stepCadence, statusWord, statusWord1, statusWord2, auxByte82, opticalBaselineA,
         opticalBaselineB, opticalAmpA, opticalAmpB, unknownF32Bits]
    }

    public var unknownF32At113: Double? {
        unknownF32Bits.map { Double(Float(bitPattern: UInt32(truncatingIfNeeded: $0))) }
    }

    public var isEmpty: Bool { slotValues.allSatisfy { $0 == nil } }
}

public struct Streams: Equatable, Codable {
    public var hr: [HRSample]
    public var rr: [RRInterval]
    public var spo2: [SpO2Sample]
    public var skinTemp: [SkinTempSample]
    public var resp: [RespSample]
    public var gravity: [GravitySample]
    public var steps: [StepSample]

    public var sleepState: [SleepStateSample]

    public var ppgHr: [PpgHrSample]

    public var ppgWaveform: [PpgWaveformSample]

    public var v18Aux: [V18AuxSample]
    public var events: [WhoopEvent]
    public var battery: [BatterySample]

    public var droppedImplausible: Int = 0

    public var droppedImplausibleOldestTs: Int? = nil
    public var droppedImplausibleNewestTs: Int? = nil

    public var droppedRtcEvents: [DroppedRtcEvent] = []

    public var unhandledPacketTypes: [String: Int] = [:]

    public var dynAccel = DynAccelDiag()

    public struct DynAccelDiag: Equatable, Codable, Sendable {
        public var count = 0
        public var still = 0
        public var min: Double?
        public var max: Double?

        public var sum = 0.0
        public var mean: Double? { count > 0 ? sum / Double(count) : nil }

        public var stillFraction: Double? { count > 0 ? Double(still) / Double(count) : nil }

        public init() {}

        public mutating func merge(_ other: DynAccelDiag) {
            guard other.count > 0 else { return }
            count += other.count
            still += other.still
            sum += other.sum
            if let lo = other.min { min = min.map { Swift.min($0, lo) } ?? lo }
            if let hi = other.max { max = max.map { Swift.max($0, hi) } ?? hi }
        }

        static func mg(_ g: Double) -> Int { Int((g * 1000).rounded()) }

        static func pct(_ fraction: Double) -> Int { Int((fraction * 100).rounded()) }

        public func logLine(threshold: Double) -> String? {
            guard count > 0, let lo = min, let hi = max, let avg = mean, let frac = stillFraction else {
                return nil
            }
            return "Backfill: dynaccel n=\(count) still=\(Self.pct(frac))% mean=\(Self.mg(avg))mg "
                + "range=\(Self.mg(lo))..\(Self.mg(hi))mg (thr \(Self.mg(threshold))mg) "
                + "— diagnostic only, not stored or scored (#520)"
        }

        public mutating func add(_ g: Double, threshold: Double) {
            guard g.isFinite else { return }
            count += 1
            sum += g
            if g < threshold { still += 1 }
            if let m = min { self.min = Swift.min(m, g) } else { min = g }
            if let m = max { self.max = Swift.max(m, g) } else { max = g }
        }
    }
    public init(hr: [HRSample] = [], rr: [RRInterval] = [],
                spo2: [SpO2Sample] = [], skinTemp: [SkinTempSample] = [],
                resp: [RespSample] = [], gravity: [GravitySample] = [],
                steps: [StepSample] = [], sleepState: [SleepStateSample] = [],
                ppgHr: [PpgHrSample] = [], ppgWaveform: [PpgWaveformSample] = [],
                v18Aux: [V18AuxSample] = [],
                events: [WhoopEvent] = [], battery: [BatterySample] = []) {
        self.hr = hr; self.rr = rr
        self.spo2 = spo2; self.skinTemp = skinTemp; self.resp = resp; self.gravity = gravity
        self.steps = steps; self.sleepState = sleepState; self.ppgHr = ppgHr
        self.ppgWaveform = ppgWaveform
        self.v18Aux = v18Aux
        self.events = events; self.battery = battery
    }

    public var isEmpty: Bool {
        hr.isEmpty && rr.isEmpty && spo2.isEmpty && skinTemp.isEmpty && resp.isEmpty
            && gravity.isEmpty && steps.isEmpty && sleepState.isEmpty && ppgHr.isEmpty
            && ppgWaveform.isEmpty && v18Aux.isEmpty && events.isEmpty && battery.isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case hr, rr, spo2, skinTemp = "skin_temp", resp, gravity, steps
        case sleepState = "sleep_state"
        case ppgHr = "ppg_hr"
        case ppgWaveform = "ppg_waveform"
        case v18Aux = "v18_aux"
        case events, battery
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hr = try c.decodeIfPresent([HRSample].self, forKey: .hr) ?? []
        rr = try c.decodeIfPresent([RRInterval].self, forKey: .rr) ?? []
        spo2 = try c.decodeIfPresent([SpO2Sample].self, forKey: .spo2) ?? []
        skinTemp = try c.decodeIfPresent([SkinTempSample].self, forKey: .skinTemp) ?? []
        resp = try c.decodeIfPresent([RespSample].self, forKey: .resp) ?? []
        gravity = try c.decodeIfPresent([GravitySample].self, forKey: .gravity) ?? []
        steps = try c.decodeIfPresent([StepSample].self, forKey: .steps) ?? []
        sleepState = try c.decodeIfPresent([SleepStateSample].self, forKey: .sleepState) ?? []
        ppgHr = try c.decodeIfPresent([PpgHrSample].self, forKey: .ppgHr) ?? []
        ppgWaveform = try c.decodeIfPresent([PpgWaveformSample].self, forKey: .ppgWaveform) ?? []
        v18Aux = try c.decodeIfPresent([V18AuxSample].self, forKey: .v18Aux) ?? []
        events = try c.decodeIfPresent([WhoopEvent].self, forKey: .events) ?? []
        battery = try c.decodeIfPresent([BatterySample].self, forKey: .battery) ?? []
    }
}

extension Streams { public static let empty = Streams() }

public struct DroppedRtcEvent: Equatable, Codable, Sendable {
    public let kind: String
    public let rawTs: Int
    public init(kind: String, rawTs: Int) { self.kind = kind; self.rawTs = rawTs }

    public static func isRtcStateKind(_ kind: String) -> Bool {
        kind.hasPrefix("RTC_LOST") || kind.hasPrefix("SET_RTC") || kind.hasPrefix("BOOT")
    }
}

private func toWall(_ deviceTs: Int?, _ deviceClockRef: Int, _ wallClockRef: Int) -> Int? {
    guard let deviceTs = deviceTs else { return nil }
    return wallClockRef + (deviceTs - deviceClockRef)
}

public func extractStreams(_ parsed: [ParsedFrame],
                           deviceClockRef: Int, wallClockRef: Int,
                           family: DeviceFamily? = nil) -> Streams {
    var out = Streams()
    for r in parsed {

        if !r.ok || r.crcOK == false { continue }
        let p = r.parsed
        switch r.typeName {
        case "REALTIME_DATA":
            let ts = toWall(p["timestamp"]?.intValue, deviceClockRef, wallClockRef)

            if let ts = ts, let bpm = p["heart_rate"]?.intValue, bpm > 0 {
                out.hr.append(HRSample(ts: ts, bpm: bpm))
            }

            if let ts = ts, let rrs = p["rr_intervals"]?.intArrayValue {

                let source = p["rr_source_channel"]?.intValue.flatMap(RRSourceChannel.init(rawValue:))
                    ?? (family == .whoop4 ? .whoop4Realtime : family == .whoop5 ? .whoop5Realtime : nil)
                for rr in rrs { out.rr.append(RRInterval(ts: ts, rrMs: rr, srcChannel: source)) }
            }
        case "EVENT":

            guard let ts = p["event_timestamp"]?.intValue else { continue }
            let kind = p["event"]?.stringValue ?? ""

            if kind.hasPrefix("BATTERY_LEVEL") { appendBattery(&out, ts: ts, p: p) }
            var payload = p
            payload.removeValue(forKey: "event")
            payload.removeValue(forKey: "event_timestamp")
            out.events.append(WhoopEvent(ts: ts, kind: kind, payload: payload))
        case "COMMAND_RESPONSE":

            appendBattery(&out, ts: wallClockRef, p: p)
        default:
            continue
        }
    }
    return out
}

func appendBattery(_ out: inout Streams, ts: Int, p: [String: ParsedValue]) {
    let soc = p["battery_pct"]?.doubleValue
    let mv = p["battery_mV"]?.intValue
    guard soc != nil || mv != nil else { return }
    let charging = p["battery_charging"]?.intValue.map { $0 != 0 }
    out.battery.append(BatterySample(ts: ts, soc: soc, mv: mv, charging: charging))
}
