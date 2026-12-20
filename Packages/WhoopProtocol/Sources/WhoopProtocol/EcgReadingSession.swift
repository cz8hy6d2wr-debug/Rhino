import Foundation

public enum EcgCategory: String, Equatable, Sendable, CaseIterable {
    case unreadable
    case sinusRhythm
    case lowHeartRate
    case possibleAfib
    case afibHighHeartRate
    case highHeartRate
    case highHeartRateNoAfib
    case inconclusive

    public static func from(result: UInt8, heartRate hr: Int) -> EcgCategory {
        switch result {
        case 1: return (51...99).contains(hr) ? .sinusRhythm : .unreadable
        case 3: return hr <= 50 ? .lowHeartRate : .unreadable
        case 4:
            if (51...99).contains(hr) { return .possibleAfib }
            if (100...150).contains(hr) { return .afibHighHeartRate }
            if (151...200).contains(hr) { return .highHeartRate }
            return .unreadable
        case 5:
            if (100...150).contains(hr) { return .highHeartRateNoAfib }
            if (151...200).contains(hr) { return .highHeartRate }
            return .unreadable
        case 6: return .inconclusive
        default: return .unreadable
        }
    }
}

public struct EcgWindowPacket: Equatable, Sendable {
    public let sequence: UInt32
    public let strapSeconds: UInt32?
    public let subseconds: UInt16?
    public let samples: [Int16]
    public let isPlaceholder: Bool

    public init(_ packet: LabradorR17) {
        sequence = packet.sequence
        strapSeconds = packet.strapSeconds
        subseconds = packet.subseconds
        samples = packet.samples
        isPlaceholder = false
    }

    public static func placeholder(sequence: UInt32) -> EcgWindowPacket {
        EcgWindowPacket(sequence: sequence)
    }

    private init(sequence: UInt32) {
        self.sequence = sequence
        strapSeconds = nil
        subseconds = nil
        samples = []
        isPlaceholder = true
    }
}

public enum EcgReadingEnd: String, Equatable, Sendable {

    case completed

    case unreadable

    case inconclusiveOfferRetry

    case inconclusiveFinal
}

public struct EcgReadingOutcome: Equatable, Sendable {
    public let end: EcgReadingEnd
    public let liveCategory: EcgCategory
    public let savedCategory: EcgCategory
    public let terminal: LabradorR17
}

public enum EcgReadingPhase: String, Equatable, Sendable {
    case waiting, active, contactLost, done
}

public enum EcgReadingEffect: Equatable, Sendable {

    case sendRestart

    case fail(reason: String)

    case finished(EcgReadingOutcome)
}

public struct EcgReadingSession: Equatable, Sendable {
    public private(set) var phase: EcgReadingPhase = .waiting

    public private(set) var window: [EcgWindowPacket] = []

    public private(set) var interruptions = 0

    public let retriesUsed: Int

    private var previous: LabradorR17?

    public static let maxInterruptions = 3

    public init(retriesUsed: Int = 0) {
        self.retriesUsed = retriesUsed
    }

    public var sampleCount: Int { window.reduce(0) { $0 + $1.samples.count } }

    public var missingSegments: Int { window.filter(\.isPlaceholder).count }

    public func reduce(_ packet: LabradorR17) -> (session: EcgReadingSession, effects: [EcgReadingEffect]) {
        var next = self
        switch phase {
        case .done:

            return (self, [])

        case .waiting:
            guard Self.opensWindow(packet) else { return (self, []) }
            next.window = []
            next.previous = nil
            next.append(packet)
            next.phase = .active
            return (next, [])

        case .active:
            let lost = !packet.presence || packet.progress.raw == 0
                || (previous.map { packet.progress.raw < $0.progress.raw } ?? false)
            if lost {
                next.phase = .contactLost
                next.window = []
                next.previous = nil
                next.interruptions += 1
                return (next, [])
            }
            if packet.isTerminal { return next.finish(packet) }
            if packet.isInvalid {
                next.phase = .done
                next.window = []
                next.previous = nil
                return (next, [.fail(reason: "progress_255")])
            }
            if packet.flags.currentStateOne {
                next.append(packet)
                return (next, [])
            }

            next.window = []
            next.previous = nil
            return (next, [.sendRestart])

        case .contactLost:
            if Self.opensWindow(packet) {
                next.append(packet)
                next.phase = .active
                return (next, [])
            }
            if packet.isInvalid || interruptions >= Self.maxInterruptions {
                next.phase = .done
                next.window = []
                next.previous = nil
                return (next, [.fail(reason: packet.isInvalid ? "progress_255" : "interruptions")])
            }
            return (self, [])
        }
    }

    private static func opensWindow(_ p: LabradorR17) -> Bool {
        p.presence && p.progress.raw > 0 && p.progress.raw != 255
    }

    private mutating func append(_ packet: LabradorR17) {
        if let prev = previous, packet.sequence != prev.sequence &+ 1 {
            window.append(.placeholder(sequence: prev.sequence &+ 1))
        }
        window.append(EcgWindowPacket(packet))
        previous = packet
    }

    private func finish(_ packet: LabradorR17) -> (session: EcgReadingSession, effects: [EcgReadingEffect]) {
        let live = EcgCategory.from(result: packet.arrhythmiaCheckResultRaw, heartRate: Int(packet.liveHR))
        let saved = EcgCategory.from(result: packet.arrhythmiaCheckResultRaw, heartRate: Int(packet.averageHR))
        var next = self
        next.phase = .done
        let end: EcgReadingEnd
        if live == .unreadable {
            end = .unreadable
            next.window = []
        } else if live == .inconclusive && retriesUsed == 0 {
            end = .inconclusiveOfferRetry
            next.window = []
        } else {
            end = live == .inconclusive ? .inconclusiveFinal : .completed
            next.append(packet)
        }
        next.previous = packet
        return (next, [.finished(EcgReadingOutcome(end: end, liveCategory: live, savedCategory: saved,
                                                   terminal: packet))])
    }
}
