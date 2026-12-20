import Foundation

public enum BreathProtocolMode: String, Equatable, Sendable {

    case playable

    case guided
}

public enum BreathProtocolCategory: String, Equatable, Sendable {

    case ans

    case presence

    case biofeedback
}

public struct BreathStage: Equatable, Sendable {
    public let type: BreathPhase

    public let durationMs: Int

    public let label: String?

    public init(type: BreathPhase, durationMs: Int, label: String? = nil) {
        self.type = type
        self.durationMs = max(0, durationMs)
        self.label = label
    }
}

public struct BreathProtocol: Equatable, Sendable, Identifiable {
    public let id: String

    public let title: String

    public let subtitle: String

    public let edu: String

    public let caution: String?

    public let sessionHint: String?
    public let mode: BreathProtocolMode
    public let category: BreathProtocolCategory

    public let recommendedDurationMs: Int

    public let stages: [BreathStage]

    public init(id: String,
                title: String,
                subtitle: String,
                edu: String,
                caution: String? = nil,
                sessionHint: String? = nil,
                mode: BreathProtocolMode,
                category: BreathProtocolCategory,
                recommendedDurationMs: Int,
                stages: [BreathStage] = []) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.edu = edu
        self.caution = caution
        self.sessionHint = sessionHint
        self.mode = mode
        self.category = category
        self.recommendedDurationMs = max(0, recommendedDurationMs)
        self.stages = stages
    }

    public var cycleDurationMs: Int {
        stages.reduce(0) { $0 + $1.durationMs }
    }
}

public enum BreathProtocolPlayer {

    public static let holdLoops: Int = 0
    public static let textOnlyLoops: Int = 0

    public static func loops(for phase: BreathPhase) -> Int {
        switch phase {
        case .inhale: return BreathPacer.inhaleLoops
        case .exhale: return BreathPacer.exhaleLoops
        case .hold, .textOnly: return 0
        }
    }

    public static func schedule(_ proto: BreathProtocol, sessionMs: Int) -> [BreathCue] {
        guard proto.mode == .playable else { return [] }
        guard sessionMs >= 1 else { return [] }
        let stages = proto.stages.filter { $0.durationMs > 0 }
        guard !stages.isEmpty else { return [] }

        let cycleMs = stages.reduce(0) { $0 + $1.durationMs }
        guard cycleMs > 0 else { return [] }

        var out: [BreathCue] = []
        var base = 0
        var guardCycles = 0
        let maxCycles = max(1, (sessionMs / cycleMs) + 2)
        while base < sessionMs && guardCycles < maxCycles {
            var offset = base
            for stage in stages {
                if offset >= sessionMs { break }
                out.append(BreathCue(
                    offsetMs: offset,
                    phase: stage.type,
                    loops: loops(for: stage.type),
                    label: stage.label
                ))
                offset += stage.durationMs
            }
            base += cycleMs
            guardCycles += 1
        }
        return out
    }
}
