import Foundation

public enum Whoop5EcgProbe {

    public static let resultCodeOffset = 12

    public enum CommandOutcome: Equatable, Sendable {
        case success
        case failure
        case pending
        case unsupported
        case unmapped(Int)

        case noReply

        public var token: String {
            switch self {
            case .success: return "SUCCESS(1)"
            case .failure: return "FAILURE(0)"
            case .pending: return "PENDING(2)"
            case .unsupported: return "UNSUPPORTED(3)"
            case .unmapped(let v): return "result\(v)"
            case .noReply: return "no reply"
            }
        }
    }

    public static func outcome(frame: [UInt8]) -> CommandOutcome? {
        guard frame.count > resultCodeOffset else { return nil }
        switch Int(frame[resultCodeOffset]) {
        case 0: return .failure
        case 1: return .success
        case 2: return .pending
        case 3: return .unsupported
        case let other: return .unmapped(other)
        }
    }

    public struct Step: Equatable, Sendable {
        public let label: String
        public let outcome: CommandOutcome

        public let requestsRealtimeData: Bool

        public let replyHex: String?

        public init(label: String,
                    outcome: CommandOutcome,
                    requestsRealtimeData: Bool,
                    replyHex: String? = nil) {
            self.label = label
            self.outcome = outcome
            self.requestsRealtimeData = requestsRealtimeData
            self.replyHex = replyHex
        }

        public var roleNote: String {
            requestsRealtimeData ? "asks for realtime ECG data"
                                 : "cannot produce ECG data (configuration or OFF)"
        }
    }

    public enum Verdict: Equatable, Sendable {

        case ecgCandidatesArrived(packets: Int)

        case dataRequestRefused(commands: [String])

        case commandRefused(commands: [String])

        case acceptedButSilent(windowSeconds: Int)

        case noDataRequested(commands: [String])

        case dataRequestNotAccepted(commands: [String])

        case opcodeUnsupported(commands: [String])

        case noReplies

        case inconclusive

        public var headline: String {
            switch self {
            case .ecgCandidatesArrived(let packets):
                return "\(packets) revision-17 ECG packet(s) decoded. The strap IS producing the filtered "
                    + "trace: each one arrived as type 43 revision 17 with both CRCs intact. What the samples "
                    + "MEAN is still unvalidated here — check the per-packet progress and presence below to see "
                    + "whether a reading actually advanced, rather than reading the count alone."
            case .dataRequestRefused(let commands):
                return "DATA REQUEST REFUSED — the firmware returned FAILURE for \(commands.joined(separator: ", ")), "
                    + "which asked it to produce ECG data: it knows the opcode and refused to run it. "
                    + "The reply says THAT it refused, not WHY — no cause is carried on the wire."
            case .commandRefused(let commands):
                return "REFUSED — the firmware returned FAILURE for \(commands.joined(separator: ", ")). "
                    + "That command asks for no ECG data, so this is a fact about that write and NOT evidence "
                    + "that ECG generation is blocked. Nothing here speaks to the block question."
            case .acceptedButSilent(let windowSeconds):
                return "Accepted but SILENT — a command that asks for realtime ECG data returned SUCCESS, every "
                    + "other command did too, yet no ECG packet arrived in \(windowSeconds)s. "
                    + "That is the observation; it does not identify a cause. Data banked to flash rather than "
                    + "streamed, a wrong opcode mapping, no start verb among these commands, an entitlement gate "
                    + "and an open electrode circuit all produce this same silence."
            case .noDataRequested(let commands):
                return "NOT A TEST of whether ECG is blocked — this run sent no command that could produce "
                    + "realtime ECG data (\(commands.joined(separator: ", "))), so zero packets is the EXPECTED "
                    + "outcome and says nothing either way. Run the turn-on sequence to test the block question."
            case .dataRequestNotAccepted(let commands):
                return "INCONCLUSIVE — data was requested (\(commands.joined(separator: ", "))) but the strap never "
                    + "returned SUCCESS for it, so the silence cannot be read as 'accepted, then not honoured'. "
                    + "Retry idle."
            case .opcodeUnsupported(let commands):
                return "Opcode UNSUPPORTED on this firmware for \(commands.joined(separator: ", ")) — "
                    + "the command is not implemented, which is a different and more final answer than a refusal."
            case .noReplies:
                return "No COMMAND_RESPONSE at all — the strap answered nothing. Silence is not evidence of a block "
                    + "(a mid-flight sync or a missed notification looks identical); retry idle."
            case .inconclusive:
                return "INCONCLUSIVE — the result codes do not match a known pattern. The raw replies below are the record."
            }
        }
    }

    public static func verdict(steps: [Step], ecgPacketsSeen: Int, windowSeconds: Int) -> Verdict {
        let failures = steps.filter { $0.outcome == .failure }
        if !failures.isEmpty {

            let dataFailures = failures.filter(\.requestsRealtimeData).map(\.label)
            if !dataFailures.isEmpty { return .dataRequestRefused(commands: dataFailures) }
            return .commandRefused(commands: failures.map(\.label))
        }
        let unsupported = steps.filter { $0.outcome == .unsupported }.map(\.label)
        if !unsupported.isEmpty { return .opcodeUnsupported(commands: unsupported) }
        if ecgPacketsSeen > 0 { return .ecgCandidatesArrived(packets: ecgPacketsSeen) }
        guard !steps.isEmpty else { return .noReplies }
        if steps.allSatisfy({ $0.outcome == .noReply }) { return .noReplies }

        let requests = steps.filter(\.requestsRealtimeData)
        guard !requests.isEmpty else { return .noDataRequested(commands: steps.map(\.label)) }
        guard requests.contains(where: { $0.outcome == .success }) else {
            return .dataRequestNotAccepted(commands: requests.map(\.label))
        }
        if steps.allSatisfy({ $0.outcome == .success }) {
            return .acceptedButSilent(windowSeconds: windowSeconds)
        }
        return .inconclusive
    }

    public static func report(steps: [Step],
                              ecgPacketsSeen: Int,
                              candidateFrames: [String],
                              windowSeconds: Int) -> String {
        var sb = ""
        sb += "WHOOP MG ECG (Labrador) TURN-ON PROBE\n"
        sb += "Verdict: \(verdict(steps: steps, ecgPacketsSeen: ecgPacketsSeen, windowSeconds: windowSeconds).headline)\n"
        sb += "\nCommands sent:\n"
        if steps.isEmpty {
            sb += "  (none)\n"
        } else {

            for step in steps {
                sb += "  \(step.label): \(step.outcome.token) — \(step.roleNote)\n"
            }
        }
        sb += "\nECG-shaped packets seen in \(windowSeconds)s: \(ecgPacketsSeen)\n"
        if !steps.isEmpty, !steps.contains(where: \.requestsRealtimeData) {
            sb += "Zero is the EXPECTED result here: nothing in this run asked the strap for realtime ECG data.\n"
        }

        if ecgPacketsSeen == 0, steps.contains(where: \.requestsRealtimeData) {
            sb += "Were the leads closed? An MG measures across the wrist electrode AND the two indents on "
                + "the clasp, held with the fingers of your OTHER hand for the whole window. Lead state is "
                + "not on the wire, so this report cannot tell an open circuit from a strap that ignored "
                + "the command — if the clasp was not held, re-run holding it before reading anything into "
                + "the zero.\n"
        }
        if candidateFrames.isEmpty {
            sb += "Revision-17 packets decoded: none — no frame arrived as type 43 revision 17.\n"
        } else {
            sb += "Revision-17 packets decoded (type 43, revision 17, both CRCs checked):\n"
            for line in candidateFrames { sb += "  \(line)\n" }
        }
        let replies = steps.compactMap { step in step.replyHex.map { "  \(step.label): \($0)" } }
        if !replies.isEmpty {
            sb += "\nRaw replies:\n"
            sb += replies.joined(separator: "\n") + "\n"
        }
        sb += "\nThis is unvalidated instrumentation, not a medical measurement or a diagnosis.\n"
        return sb
    }
}
