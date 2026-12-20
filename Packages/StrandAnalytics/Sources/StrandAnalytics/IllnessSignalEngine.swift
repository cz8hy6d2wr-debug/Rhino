import Foundation

public enum IllnessSignalEngine {

    public static let raiseThreshold: Double = 50.0

    public static let mildThreshold: Double = 25.0

    public static let minCorroboratingSignals: Int = 2

    public static let signalZThreshold: Double = 2.0

    public static let kZToScore: Double = 22.0
    public static let perSignalCap: Double = 40.0

    public static let confounderDampen: Double = 0.45

    public struct SignalReading: Equatable, Sendable {
        public let zIllnessward: Double
        public let present: Bool
        public init(zIllnessward: Double, present: Bool = true) {
            self.zIllnessward = zIllnessward
            self.present = present
        }
    }

    public struct Inputs: Equatable, Sendable {
        public var restingHR: SignalReading?
        public var skinTemp: SignalReading?
        public var hrv: SignalReading?
        public var respiration: SignalReading?
        public init(restingHR: SignalReading? = nil, skinTemp: SignalReading? = nil,
                    hrv: SignalReading? = nil, respiration: SignalReading? = nil) {
            self.restingHR = restingHR; self.skinTemp = skinTemp
            self.hrv = hrv; self.respiration = respiration
        }
    }

    public struct Context: Equatable, Sendable {
        public var alcohol: Bool
        public var stress: Bool
        public var sauna: Bool
        public var hardOrLateWorkout: Bool
        public var travelPhaseJump: Bool
        public var alreadyUnwell: Bool

        public var baselineTrusted: Bool
        public init(alcohol: Bool = false, stress: Bool = false, sauna: Bool = false,
                    hardOrLateWorkout: Bool = false, travelPhaseJump: Bool = false,
                    alreadyUnwell: Bool = false, baselineTrusted: Bool = true) {
            self.alcohol = alcohol; self.stress = stress; self.sauna = sauna
            self.hardOrLateWorkout = hardOrLateWorkout; self.travelPhaseJump = travelPhaseJump
            self.alreadyUnwell = alreadyUnwell; self.baselineTrusted = baselineTrusted
        }
    }

    public enum Level: String, Equatable, Sendable, Codable {
        case quiet
        case mild
        case raised
        case suppressed
        case alreadyUnwell
    }

    public enum Message: String, Equatable, Sendable, Codable {
        case learningBaseline, alreadyUnwellAgree, alreadyUnwell, normal, suppressed, mild, raised
    }

    public enum SuppressionReason: String, Equatable, Sendable, Codable {
        case alcohol, stress, sauna, hardOrLateWorkout, travel
    }

    public struct Result: Equatable, Sendable {

        public let score: Double
        public let level: Level

        public let firedSignals: [String]

        public let suppressedBy: [String]
        public let suppressionReasons: [SuppressionReason]

        public let signalCount: Int

        public let copy: String
        public let message: Message?

        public init(score: Double, level: Level, firedSignals: [String], suppressedBy: [String],
                    signalCount: Int, copy: String, message: Message? = nil,
                    suppressionReasons: [SuppressionReason] = []) {
            self.score = score; self.level = level; self.firedSignals = firedSignals
            self.suppressedBy = suppressedBy; self.signalCount = signalCount; self.copy = copy
            self.message = message
            self.suppressionReasons = suppressionReasons
        }
    }

    public static let disclaimerTail = "On-device estimate - not a diagnosis."

    public static func evaluate(_ inputs: Inputs, context: Context,
                                firedLabels: [String: String] = [:]) -> Result {

        let ordered: [(key: String, reading: SignalReading?)] = [
            ("restingHR", inputs.restingHR),
            ("skinTemp", inputs.skinTemp),
            ("hrv", inputs.hrv),
            ("respiration", inputs.respiration),
        ]

        var rawScore = 0.0
        var firedKeys: [String] = []
        for (key, reading) in ordered {
            guard let r = reading, r.present else { continue }
            let over = r.zIllnessward - signalZThreshold
            guard over > 0 else { continue }
            firedKeys.append(key)
            rawScore += min(perSignalCap, kZToScore * over)
        }
        let score = min(100.0, rawScore)
        let signalCount = firedKeys.count
        let firedSignals = firedKeys.compactMap { firedLabels[$0] }

        if !context.baselineTrusted {
            return Result(score: score, level: .quiet, firedSignals: firedSignals,
                          suppressedBy: [], signalCount: signalCount,
                          copy: "Still learning your baseline - keeping an eye out.",
                          message: .learningBaseline)
        }

        if context.alreadyUnwell {
            let agreeing = score >= mildThreshold && signalCount >= 1
            let copy = agreeing
                ? "Rest up - you logged feeling unwell, and your numbers agree. \(disclaimerTail)"
                : "Rest up - you logged feeling unwell. Take it easy today. \(disclaimerTail)"
            return Result(score: score, level: .alreadyUnwell, firedSignals: firedSignals,
                          suppressedBy: [], signalCount: signalCount, copy: copy,
                          message: agreeing ? .alreadyUnwellAgree : .alreadyUnwell)
        }

        guard signalCount >= minCorroboratingSignals, score >= mildThreshold else {
            return Result(score: score, level: .quiet, firedSignals: firedSignals,
                          suppressedBy: [], signalCount: signalCount,
                          copy: "Nothing notable - your signals look like your normal range.",
                          message: .normal)
        }

        var suppressedBy: [String] = []
        var suppressionReasons: [SuppressionReason] = []
        if context.alcohol { suppressedBy.append("alcohol"); suppressionReasons.append(.alcohol) }
        if context.stress { suppressedBy.append("stress"); suppressionReasons.append(.stress) }
        if context.sauna { suppressedBy.append("sauna"); suppressionReasons.append(.sauna) }
        if context.hardOrLateWorkout {
            suppressedBy.append("a hard or late workout")
            suppressionReasons.append(.hardOrLateWorkout)
        }
        if context.travelPhaseJump { suppressedBy.append("travel"); suppressionReasons.append(.travel) }

        let signalsPhrase = firedSignals.isEmpty ? "Some signals are up" : firedSignals.joined(separator: ", ")

        if !suppressedBy.isEmpty {
            let dampened = score * confounderDampen
            let reason = joinReasons(suppressedBy)
            let copy = "Some signals are up (\(signalsPhrase)), but you logged \(reason) - likely that, "
                + "not illness. \(disclaimerTail)"
            return Result(score: dampened, level: .suppressed, firedSignals: firedSignals,
                          suppressedBy: suppressedBy, signalCount: signalCount, copy: copy,
                          message: .suppressed, suppressionReasons: suppressionReasons)
        }

        if score < raiseThreshold {
            let copy = "A few signals are mildly up (\(signalsPhrase)). Nothing alarming - worth a calmer "
                + "day. \(disclaimerTail)"
            return Result(score: score, level: .mild, firedSignals: firedSignals,
                          suppressedBy: [], signalCount: signalCount, copy: copy, message: .mild)
        }

        let ruledOut = "no alcohol or travel logged"
        let copy = "Heads-up - your body looks strained. \(signalsPhrase). With \(ruledOut), consider "
            + "taking it easy. \(disclaimerTail)"
        return Result(score: score, level: .raised, firedSignals: firedSignals,
                      suppressedBy: [], signalCount: signalCount, copy: copy, message: .raised)
    }

    static func joinReasons(_ reasons: [String]) -> String {
        switch reasons.count {
        case 0: return "something"
        case 1: return reasons[0]
        case 2: return "\(reasons[0]) and \(reasons[1])"
        default:
            let head = reasons.dropLast().joined(separator: ", ")
            return "\(head) and \(reasons.last!)"
        }
    }
}
