import CoreHaptics
import SwiftUI

extension Notification.Name {

    static let noopWelcomeWave = Notification.Name("noop.welcomeWave")
}

struct NoopSurfaceWave: Equatable {

    var origin: CGRect

    var delay: TimeInterval = 0

    var source: String?

    static let duration: TimeInterval = 2.0

    private static let speed: Double = 900
    private static let push: Double = 18

    func motion(of id: String, frame: CGRect?, elapsed: TimeInterval) -> (dy: CGFloat, scale: CGFloat) {
        let t = elapsed - delay
        guard t > 0, t < Self.duration else { return (0, 1) }
        if id == source {
            return (0, 1 - 0.05 * sin(12 * t) * exp(-3.8 * t))
        }
        guard let frame else { return (0, 1) }
        let gap = Double(max(0, max(frame.minY - origin.maxY, origin.minY - frame.maxY)))
        let arrived = t - gap / Self.speed
        guard arrived > 0 else { return (0, 1) }
        let swing = sin(11 * arrived) * exp(-3.4 * arrived) / (1 + gap / 700)
        let away: Double = frame.midY >= origin.midY ? 1 : -1
        return (CGFloat(away * Self.push * swing), CGFloat(1 + 0.02 * swing))
    }
}

@MainActor
enum NoopHaptics {
    enum Kind {
        case enterEdit, lift, pass, land, save, remove, add, cancel, edge, tick, grab, settle, anticipate, countdown, welcome, hello, milestone
        case morningGreen, morningYellow, morningRed, streakUp, streakCheck, goalReached, ahead, newBest
        case setDone, lastSet, restSoon, restDone, split, zoneUp, zoneDown, pause, resume, sessionDone, offRoute, backOnRoute
        case plop, hydrated, paired, syncDone, syncBig, frozen, pageTurn
        case giggle, grumble, squish, perch, crouch
    }

    static let streakHitAt: TimeInterval = 1.15

    private static var engine: CHHapticEngine?
    private static var players: [Kind: CHHapticPatternPlayer] = [:]

    static func prepare() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if engine == nil {
            guard let made = try? CHHapticEngine() else { return }
            made.isAutoShutdownEnabled = true
            made.playsHapticsOnly = true
            made.resetHandler = { [weak made] in
                try? made?.start()
                Task { @MainActor in players = [:] }
            }
            made.stoppedHandler = { _ in Task { @MainActor in players = [:] } }
            engine = made
        }
        try? engine?.start()
    }

    static func play(_ kind: Kind, after delay: TimeInterval = 0) {
        guard !UIAccessibility.isReduceMotionEnabled || kind == .tick || kind == .pass else {

            later(delay) { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7) }
            return
        }
        prepare()
        guard let engine else {
            later(delay) { UIImpactFeedbackGenerator(style: kind == .pass || kind == .tick ? .light : .medium).impactOccurred() }
            return
        }
        do {
            let player = try players[kind] ?? engine.makePlayer(with: pattern(kind))
            players[kind] = player
            try player.start(atTime: delay > 0 ? engine.currentTime + delay : CHHapticTimeImmediate)
        } catch {
            players[kind] = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private static func later(_ delay: TimeInterval, _ work: @escaping () -> Void) {
        if delay > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) } else { work() }
    }

    static func stop(_ kind: Kind) {
        try? players[kind]?.stop(atTime: CHHapticTimeImmediate)
    }

    static func tick(strength: Float) {
        let s = min(max(strength, 0), 1)
        playOnce(try? CHHapticPattern(events: [hum(0, 0.03, 0.25 + 0.6 * s, 0.45 + 0.45 * s)], parameters: []))
    }

    static func detent(strength: Float, latched: Bool = false) {
        let s = min(max(strength, 0), 1)
        playOnce(try? CHHapticPattern(events: [latched ? tap(0, 0.9, 1) : tap(0, 0.3 + 0.25 * s, 0.8)], parameters: []))
    }

    static func tally() {
        guard !UIAccessibility.isReduceMotionEnabled else { detent(strength: 0.6); return }
        playOnce(try? CHHapticPattern(events: [tap(0, 0.45, 0.85), tap(0.05, 0.55, 0.85), tap(0.1, 0.7, 0.9)], parameters: []))
    }

    private static var breathPlayer: CHHapticPatternPlayer?

    static func breath(inhale: Bool, seconds: Double) {
        stopBreath()
        guard seconds > 0.2, !UIAccessibility.isReduceMotionEnabled else { return }

        let points: [(TimeInterval, Float)] = (0...11).map { i in
            let p = Double(i) / 11
            let eased = Float(0.5 - 0.5 * cos(.pi * p))
            return (seconds * p, 0.04 + 0.24 * (inhale ? eased : 1 - eased))
        }
        breathPlayer = playOnce(try? CHHapticPattern(events: [hum(0, seconds, 1, inhale ? 0.12 : 0.04)],
                                                    parameterCurves: [curve(.hapticIntensityControl, at: 0, points)]))
    }

    static func stopBreath() {
        try? breathPlayer?.stop(atTime: CHHapticTimeImmediate)
        breathPlayer = nil
    }

    @discardableResult
    private static func playOnce(_ pattern: CHHapticPattern?) -> CHHapticPatternPlayer? {
        prepare()
        guard let engine, let pattern, let player = try? engine.makePlayer(with: pattern) else { return nil }
        try? player.start(atTime: CHHapticTimeImmediate)
        return player
    }

    private static func tap(_ t: TimeInterval, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)
        ], relativeTime: t)
    }

    private static func hum(_ t: TimeInterval, _ d: TimeInterval, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)
        ], relativeTime: t, duration: d)
    }

    private static func curve(_ id: CHHapticDynamicParameter.ID, at t: TimeInterval, _ points: [(TimeInterval, Float)]) -> CHHapticParameterCurve {
        CHHapticParameterCurve(parameterID: id, controlPoints: points.map { .init(relativeTime: $0.0, value: $0.1) }, relativeTime: t)
    }

    private static func pattern(_ kind: Kind) throws -> CHHapticPattern {
        switch kind {
        case .enterEdit:

            return try CHHapticPattern(events: [tap(0, 0.42, 0.55), tap(0.075, 0.6, 0.7)], parameters: [])
        case .lift:

            return try CHHapticPattern(events: [hum(0, 0.11, 0.6, 0.25), tap(0.11, 0.75, 0.65)],
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 0.25), (0.11, 1)])])
        case .pass:

            return try CHHapticPattern(events: [tap(0, 0.5, 0.9)], parameters: [])
        case .tick:
            return try CHHapticPattern(events: [tap(0, 0.38, 0.8)], parameters: [])
        case .grab:

            return try CHHapticPattern(events: [hum(0, 0.06, 0.35, 0.3), tap(0.06, 0.55, 0.6)],
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 0.3), (0.06, 1)])])
        case .settle:

            return try CHHapticPattern(events: [tap(0, 0.5, 0.25), tap(0.07, 0.18, 0.3)], parameters: [])
        case .anticipate:

            var tremble: [CHHapticEvent] = []
            var t: TimeInterval = 1.0, step = 0.13
            while t < 3.3 {
                let strain = Float((t - 0.9) / 2.4)
                tremble.append(tap(t, 0.15 + 0.35 * strain, 0.85))

                step = max(0.035, step * 0.93)
                t += step * (tremble.count % 2 == 0 ? 1.3 : 0.7)
            }
            return try CHHapticPattern(events:
                [hum(0.9, 2.4, 0.7, 0.55)] + tremble + [tap(3.3, 0.5, 0.3)],
                parameterCurves: [
                    curve(.hapticIntensityControl, at: 0, [(0.9, 0.1), (3.3, 1)]),
                    curve(.hapticSharpnessControl, at: 0, [(0.9, -0.3), (3.3, 0.3)])
                ])
        case .countdown:

            let peaks = OnboardingFinaleScene.flashPeaks
            var events: [CHHapticEvent] = []
            var curves: [CHHapticParameterCurve] = []
            for (i, t) in peaks.enumerated() {
                let u = Float(i + 1) / Float(peaks.count)
                let gap = i + 1 < peaks.count ? peaks[i + 1] - t : 0.12
                let d = min(0.16, gap * 0.5)
                let peak = 0.3 + 0.45 * u
                events.append(hum(t - 0.02, d, 1, 0.15 + 0.75 * u))
                curves.append(curve(.hapticIntensityControl, at: t - 0.02,
                                    [(0, 0.05), (0.02, peak), (d * 0.5, peak * 0.8), (d, 0)]))
            }
            return try CHHapticPattern(events: events, parameterCurves: curves)
        case .welcome:

            return try CHHapticPattern(events: [hum(0, 1.6, 1, 0), hum(0, 0.05, 0.8, 0.9)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 1), (0.08, 0.85), (0.25, 0.6), (0.5, 0.38), (0.75, 0.24),
                                                       (1.0, 0.14), (1.3, 0.07), (1.6, 0)]),
                curve(.hapticSharpnessControl, at: 0, [(0, 0.85), (0.6, 0.75), (1.1, 0.55), (1.4, 0.25), (1.6, 0)])
            ])
        case .hello:

            return try CHHapticPattern(events: [
                hum(0, 0.6, 1, 0),
                hum(0.62, 0.11, 1, 0.1), hum(0.82, 0.16, 1, 0.15),
                hum(1.0, 0.7, 1, 0.5)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.02), (0.3, 0.16), (0.6, 0.3), (0.62, 0.02), (0.66, 0.5),
                                                       (0.73, 0.02), (0.82, 0.02), (0.87, 0.72), (0.98, 0.02),
                                                       (1.0, 0.02), (1.15, 0.22), (1.4, 0.12), (1.7, 0)]),
                curve(.hapticSharpnessControl, at: 0, [(0, -0.2), (0.6, 0), (1.0, 0), (1.2, 0.35), (1.7, 0)])
            ])
        case .milestone:

            let ticks = (1...7).map { i -> CHHapticEvent in
                let u = Double(i) / 7
                let eased = u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2
                return hum(0.15 + 0.9 * eased - 0.03, 0.025, 0.3 + 0.05 * Float(i), 0.6)
            }
            return try CHHapticPattern(events: [hum(0, 0.3, 0.8, 0)] + ticks + [
                hum(1.08, 0.7, 1, 0), hum(1.08, 0.06, 0.75, 0.85)
            ], parameterCurves: [

                curve(.hapticIntensityControl, at: 0, [(0, 0.05), (0.25, 0.8), (0.5, 1)]),
                curve(.hapticIntensityControl, at: 1.08, [(0, 1), (0.12, 0.7), (0.4, 0.22), (0.7, 0)])
            ])
        case .morningGreen, .morningYellow, .morningRed:

            let rise = curve(.hapticIntensityControl, at: 0, [(0, 0.02), (0.5, 0.12), (0.8, 0.22)])
            switch kind {
            case .morningGreen:
                return try CHHapticPattern(events: [
                    hum(0, 0.8, 1, 0.2),
                    hum(0.85, 0.05, 0.9, 0.85), hum(0.85, 0.32, 1, 0.35), hum(1.02, 0.04, 0.55, 0.95)
                ], parameterCurves: [rise, curve(.hapticIntensityControl, at: 0.85, [(0, 1), (0.1, 0.6), (0.32, 0)])])
            case .morningYellow:
                return try CHHapticPattern(events: [hum(0, 0.8, 1, 0.15), hum(0.85, 0.26, 1, 0.12)],
                                           parameterCurves: [rise, curve(.hapticIntensityControl, at: 0.85, [(0, 0.8), (0.08, 0.6), (0.26, 0)])])
            default:
                return try CHHapticPattern(events: [hum(0, 0.8, 1, 0.05), hum(0.8, 1.0, 1, 0)], parameterCurves: [
                    curve(.hapticIntensityControl, at: 0, [(0, 0.02), (0.8, 0.12), (1.25, 0.32), (1.8, 0)]),
                    curve(.hapticSharpnessControl, at: 0, [(0, -0.2), (1.8, -0.2)])
                ])
            }
        case .streakUp:

            let crackles: [(TimeInterval, Float, Float)] = [
                (0.10, 0.40, 0.9), (0.14, 0.35, 0.4), (0.42, 0.50, 0.9), (0.46, 0.45, 0.35),
                (0.62, 0.65, 0.7), (0.67, 0.55, 0.3), (0.76, 0.72, 0.7), (0.84, 0.62, 0.25),
                (0.92, 0.85, 0.85), (1.00, 0.95, 0.95), (1.06, 1.00, 1.00)
            ]
            let embers: [(TimeInterval, Float, Float)] = [(1.62, 0.55, 0.9), (1.78, 0.40, 0.7), (1.98, 0.28, 0.9)]
            let hit = streakHitAt
            return try CHHapticPattern(events: (crackles + embers).map { hum($0.0, 0.025, $0.1, $0.2) } + [
                hum(hit, 0.09, 1, 0.75), hum(hit, 1.2, 1, 0.3)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: hit, [(0, 1), (0.15, 0.8), (0.5, 0.4), (1.2, 0)])
            ])
        case .streakCheck:

            return try CHHapticPattern(events: [hum(0, 0.04, 0.8, 0.45)], parameterCurves: [])
        case .goalReached:

            return try CHHapticPattern(events: [
                hum(0, 0.5, 1, 0.1), hum(0.52, 0.05, 0.9, 0.9), hum(0.52, 0.42, 1, 0.25)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.08), (0.5, 0.55)]),
                curve(.hapticSharpnessControl, at: 0, [(0, 0), (0.5, 0.5), (0.52, 0)]),
                curve(.hapticIntensityControl, at: 0.52, [(0, 1), (0.12, 0.55), (0.42, 0)])
            ])
        case .ahead:

            return try CHHapticPattern(events: [hum(0, 0.035, 0.55, 0.75)], parameterCurves: [
                curve(.hapticSharpnessControl, at: 0, [(0, -0.2), (0.035, 0.15)])
            ])
        case .newBest:

            return try CHHapticPattern(events: [
                hum(0, 0.05, 0.9, 0.9), hum(0, 0.18, 1, 0.3),
                hum(0.16, 0.06, 1, 1), hum(0.16, 0.7, 1, 0.45)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.85), (0.15, 0.3)]),
                curve(.hapticIntensityControl, at: 0.16, [(0, 1), (0.12, 0.65), (0.35, 0.3), (0.7, 0)]),
                curve(.hapticSharpnessControl, at: 0.16, [(0, 0.2), (0.7, -0.25)])
            ])
        case .setDone:

            return try CHHapticPattern(events: [hum(0, 0.04, 0.85, 0.55), hum(0.04, 0.08, 0.3, 0.2)], parameters: [])
        case .lastSet:

            return try CHHapticPattern(events: [hum(0, 0.05, 1, 0.6), hum(0, 0.35, 1, 0.1), hum(0.12, 0.03, 0.6, 0.9)],
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 1), (0.1, 0.6), (0.35, 0)])])
        case .restSoon:

            return try CHHapticPattern(events: [hum(0, 0.03, 0.5, 0.35)], parameters: [])
        case .restDone:

            return try CHHapticPattern(events: [hum(0, 0.035, 0.8, 0.5), hum(0.16, 0.035, 0.95, 0.55)], parameters: [])
        case .split:

            return try CHHapticPattern(events: [hum(0, 0.12, 1, 0.3)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.2), (0.04, 0.7), (0.12, 0)])
            ])
        case .zoneUp:

            return try CHHapticPattern(events: [hum(0, 0.04, 0.5, 0.4), hum(0.11, 0.04, 0.8, 0.75)], parameters: [])
        case .zoneDown:

            return try CHHapticPattern(events: [hum(0, 0.04, 0.8, 0.75), hum(0.11, 0.04, 0.45, 0.3)], parameters: [])
        case .offRoute:

            return try CHHapticPattern(events: [hum(0, 0.05, 1, 0.6), hum(0.16, 0.05, 1, 0.6), hum(0.32, 0.05, 1, 0.6)], parameters: [])
        case .backOnRoute:

            return try CHHapticPattern(events: [hum(0, 0.06, 0.7, 0.3), hum(0.1, 0.04, 0.35, 0.2)], parameters: [])
        case .pause:

            return try CHHapticPattern(events: [hum(0, 0.22, 1, 0.1)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.6), (0.22, 0)])
            ])
        case .resume:

            return try CHHapticPattern(events: [hum(0, 0.15, 1, 0.3), hum(0.15, 0.03, 0.7, 0.7)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.1), (0.15, 0.7), (0.16, 1)])
            ])
        case .sessionDone:

            let sparks: [(TimeInterval, Float)] = [(1.08, 0.45), (1.18, 0.35), (1.3, 0.25), (1.44, 0.15)]
            return try CHHapticPattern(events: [hum(0.15, 0.84, 1, 0.1), hum(1.0, 0.05, 0.9, 0.85), hum(1.0, 0.25, 1, 0.2)]
                                       + sparks.map { hum($0.0, 0.02, $0.1, 0.95) },
                                       parameterCurves: [
                                           curve(.hapticIntensityControl, at: 0.15, [(0, 0.05), (0.84, 0.4)]),
                                           curve(.hapticSharpnessControl, at: 0.15, [(0, 0), (0.84, 0.5), (0.85, 0)]),

                                           curve(.hapticIntensityControl, at: 1.0, [(0, 1), (0.1, 0.6), (0.24, 0.05), (0.25, 1)])
                                       ])
        case .plop:

            return try CHHapticPattern(events: [hum(0, 0.09, 1, 0.5)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.75), (0.02, 0.5), (0.09, 0)]),
                curve(.hapticSharpnessControl, at: 0, [(0, 0.2), (0.09, -0.3)])
            ])
        case .hydrated:

            return try CHHapticPattern(events: [hum(0, 0.09, 1, 0.5), hum(0.14, 0.45, 1, 0.15)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.75), (0.09, 0)]),
                curve(.hapticIntensityControl, at: 0.14, [(0, 0.1), (0.15, 0.6), (0.45, 0)])
            ])
        case .paired:

            return try CHHapticPattern(events: [hum(0, 0.12, 1, 0.3), hum(0.12, 0.04, 0.9, 0.7), hum(0.2, 0.05, 1, 0.5)],
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 0.1), (0.12, 0.5), (0.121, 1)])])
        case .syncDone:

            return try CHHapticPattern(events: [hum(0, 0.25, 1, 0.1)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.05), (0.08, 0.35), (0.25, 0)])
            ])
        case .syncBig:

            return try CHHapticPattern(events: [hum(0, 0.45, 1, 0.1), hum(0.45, 0.04, 0.6, 0.3)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.05), (0.25, 0.55), (0.44, 0.1), (0.45, 1)])
            ])
        case .frozen:

            return try CHHapticPattern(events: [hum(0, 0.03, 0.9, 1), hum(0.05, 0.02, 0.5, 1), hum(0.09, 0.02, 0.3, 1),
                                                hum(0, 0.2, 0.25, 0.6)], parameters: [])
        case .pageTurn:

            return try CHHapticPattern(events: [hum(0, 0.07, 1, 0.3)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.15), (0.03, 0.45), (0.07, 0)]),
                curve(.hapticSharpnessControl, at: 0, [(0, 0), (0.07, 0.5)])
            ])
        case .giggle:

            return try CHHapticPattern(events: [
                hum(0, 0.045, 0.55, 0.3), hum(0.1, 0.04, 0.42, 0.38), hum(0.19, 0.035, 0.3, 0.46)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.4), (0.02, 1), (0.045, 0.2)]),
                curve(.hapticIntensityControl, at: 0.1, [(0, 0.4), (0.02, 1), (0.04, 0.2)]),
                curve(.hapticIntensityControl, at: 0.19, [(0, 0.4), (0.02, 1), (0.035, 0.2)])
            ])
        case .grumble:

            return try CHHapticPattern(events: [hum(0, 0.07, 0.6, 0.08), hum(0.11, 0.12, 0.9, 0.04)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 1), (0.07, 0.2)]),
                curve(.hapticIntensityControl, at: 0.11, [(0, 1), (0.12, 0)])
            ])
        case .squish:

            return try CHHapticPattern(events: [hum(0, 0.3, 0.55, 0.12)], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.2), (0.18, 1), (0.3, 0.4)])
            ])
        case .crouch:

            return try CHHapticPattern(events: [
                hum(0, 0.34, 0.55, 0.2),
                tap(0.1, 0.25, 0.6), tap(0.18, 0.32, 0.65), tap(0.24, 0.4, 0.7), tap(0.29, 0.48, 0.75), tap(0.32, 0.55, 0.8)
            ], parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 0.2), (0.34, 1)])])
        case .perch:

            return try CHHapticPattern(events: [
                tap(0, 0.7, 0.2), hum(0.004, 0.07, 0.4, 0.05), tap(0.17, 0.18, 0.3)
            ], parameterCurves: [curve(.hapticIntensityControl, at: 0.004, [(0, 1), (0.07, 0)])])
        case .edge:

            return try CHHapticPattern(events: [hum(0, 0.14, 0.45, 0.1)],
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 1), (0.14, 0)])])
        case .land:

            return try CHHapticPattern(events: [
                tap(0, 0.95, 0.22), hum(0.005, 0.12, 0.55, 0.05),
                tap(0.12, 0.34, 0.35), tap(0.22, 0.18, 0.35)
            ], parameterCurves: [curve(.hapticIntensityControl, at: 0.005, [(0, 1), (0.12, 0)])])
        case .save:

            let ripples: [(TimeInterval, Float, Float)] = [(0.13, 0.55, 0.45), (0.27, 0.4, 0.4), (0.44, 0.28, 0.35),
                                                          (0.64, 0.18, 0.3), (0.88, 0.1, 0.25)]
            return try CHHapticPattern(events: [tap(0, 1, 0.55), hum(0.01, 0.4, 0.65, 0.04)]
                                       + ripples.map { tap($0.0, $0.1, $0.2) },
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0.01, [(0, 1), (0.1, 0.55), (0.4, 0)])])
        case .remove:

            return try CHHapticPattern(events: [tap(0, 0.72, 0.95), tap(0.045, 0.28, 0.6)], parameters: [])
        case .add:

            return try CHHapticPattern(events: [hum(0, 0.09, 0.45, 0.3), tap(0.09, 0.65, 0.45)],
                                       parameterCurves: [curve(.hapticIntensityControl, at: 0, [(0, 0.2), (0.09, 1)])])
        case .cancel:
            return try CHHapticPattern(events: [tap(0, 0.45, 0.2)], parameters: [])
        }
    }
}

extension NoopHaptics {

    static func chestIdle() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        playOnce(try? CHHapticPattern(events: [hum(0, 0.9, 1, 0)], parameterCurves: [
            curve(.hapticIntensityControl, at: 0, [(0, 0.01), (0.2, 0.09), (0.4, 0.3), (0.5, 0.3), (0.7, 0.11), (0.9, 0.01)]),
            curve(.hapticSharpnessControl, at: 0, [(0, 0), (0.3, 0), (0.4, 0.39), (0.5, 0.39), (0.6, 0)])
        ]))
    }

    static func chestTap(step: Int, of steps: Int) {
        let s = Float(step) / Float(max(1, steps))
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: CGFloat(0.4 + 0.5 * s)); return
        }
        playOnce(try? CHHapticPattern(events: [hum(0, 0.14, 1, 0)], parameterCurves: [
            curve(.hapticIntensityControl, at: 0, [(0, 0.2), (0.03, 0.45 + 0.5 * s), (0.14, 0)]),
            curve(.hapticSharpnessControl, at: 0, [(0, 0), (0.03, 0.15 + 0.35 * s), (0.14, 0)])
        ]))
    }

    private static var holdPlayer: CHHapticPatternPlayer?

    static func chestHold(_ down: Bool, seconds: Double = 3) {
        try? holdPlayer?.stop(atTime: CHHapticTimeImmediate)
        holdPlayer = nil
        guard down, !UIAccessibility.isReduceMotionEnabled else { return }
        var tremble: [CHHapticEvent] = []
        var t: TimeInterval = 0.25, step = 0.2
        while t < seconds {
            let strain = Float(t / seconds)
            tremble.append(hum(t, 0.03, 0.15 + 0.5 * strain, 0.3 + 0.4 * strain))
            step = max(0.04, step * 0.9)
            t += step * (tremble.count % 2 == 0 ? 1.25 : 0.75)
        }
        holdPlayer = playOnce(try? CHHapticPattern(events: [hum(0, seconds, 1, 0)] + tremble, parameterCurves: [
            curve(.hapticIntensityControl, at: 0, [(0, 0.05), (seconds * 0.5, 0.35), (seconds, 0.85)]),
            curve(.hapticSharpnessControl, at: 0, [(0, 0), (seconds, 0.45)])
        ]))
    }

    static let openDelay: TimeInterval = 0.55

    static func chestOpen(tier: Int, build: Bool = true) {
        try? holdPlayer?.stop(atTime: CHHapticTimeImmediate)
        holdPlayer = nil
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred(); return
        }
        let peak = Float(0.7 + 0.1 * Double(tier))
        let tail = 0.8 + 0.25 * Double(tier)
        let hit = build ? openDelay : 0
        var events = [hum(hit, tail, 1, 0)]
        var curves = [
            curve(.hapticIntensityControl, at: hit, [(0, peak), (0.1, peak * 0.85), (tail * 0.5, peak * 0.4), (tail, 0)]),
            curve(.hapticSharpnessControl, at: hit, [(0, 0.85), (tail * 0.4, 0.45), (tail, 0)])
        ]
        if build {
            events.append(hum(0, 0.5, 1, 0))
            curves += [curve(.hapticIntensityControl, at: 0, [(0, 0.1), (0.2, 0.18), (0.38, 0.32), (0.5, peak)]),
                       curve(.hapticSharpnessControl, at: 0, [(0, 0), (0.2, 0.26), (0.35, 0.56), (0.5, 0.96)])]
        }
        if tier == 3 { events += [0.35, 0.7, 1.0].map { hum(hit + $0, 0.05, 0.6, 0.5) } }
        playOnce(try? CHHapticPattern(events: events, parameterCurves: curves))
    }

    static func rewardReveal(tier: Int) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            UINotificationFeedbackGenerator().notificationOccurred(.success); return
        }
        let ticks = [3, 4, 5, 7][min(3, max(0, tier))]
        var events = [hum(0, 0.1 + 0.05 * Double(tier), 0.5 + 0.1 * Float(tier), 0)]
        for i in 0..<ticks {
            let lift = Float(i % 2 == 0 ? 0.1 : -0.05)
            events.append(hum(0.15 + 0.08 * Double(i), 0.03, 0.4 + 0.08 * Float(tier) + lift, 0.39))
        }
        if tier == 3 {
            let at = 0.15 + 0.08 * Double(ticks) + 0.05
            events.append(hum(at, 0.9, 1, 0.6))
            playOnce(try? CHHapticPattern(events: events, parameterCurves: [
                curve(.hapticIntensityControl, at: at, [(0, 0.05), (0.25, 0.55), (0.9, 0)]),
                curve(.hapticSharpnessControl, at: at, [(0, 0.3), (0.3, 0.9), (0.9, 0.2)])
            ]))
            return
        }
        playOnce(try? CHHapticPattern(events: events, parameters: []))
    }
}
