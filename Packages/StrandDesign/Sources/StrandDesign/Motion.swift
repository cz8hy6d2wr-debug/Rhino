import SwiftUI

public enum StrandMotion {

    public static let interactive = Animation.interactiveSpring(response: 0.28, dampingFraction: 0.82, blendDuration: 0.1)

    public static let gentle = Animation.spring(response: 0.5, dampingFraction: 0.8)

    public static let hero = Animation.spring(response: 0.85, dampingFraction: 0.85)

    public static let durationFast: Double = 0.18

    public static let durationStandard: Double = 0.30

    public static let durationSlow: Double = 0.9

    public static let breathPeriod: Double = 3.2

    public static let drawIn = Animation.easeOut(duration: durationSlow)

    public static func drawIn(reduced: Bool) -> Animation? {
        reduced ? nil : drawIn
    }

    public static var breathe: Animation {
        .easeInOut(duration: breathPeriod).repeatForever(autoreverses: true)
    }

    public static func breathe(reduced: Bool) -> Animation? {
        reduced ? nil : breathe
    }

    public static let pulse = Animation.easeOut(duration: 0.6)

    public static let fade = Animation.easeInOut(duration: durationStandard)

    static let syncIndicatorMorph = Animation.spring(
        response: 0.60,
        dampingFraction: 0.94,
        blendDuration: 0.14
    )

    static var syncIndicatorVisual: Animation {
        .linear(duration: syncIndicatorMorphDuration)
    }

    static var syncIndicatorMorphDuration: Double {
        2 * syncIndicatorExitTravelDegrees / syncIndicatorSpinRateDegrees
    }

    static let syncIndicatorTintBandTurns: Double = 0.10

    static let syncIndicatorLabelIn = Animation.easeOut(duration: 0.26)
    static let syncIndicatorLabelOut = Animation.easeInOut(duration: 0.26)

    static let syncIndicatorFrameInterval = 1.0 / 60.0
    static let syncIndicatorSpinPeriod = 1.25

    static let syncIndicatorSpinnerArcTurns = 0.38

    static let syncIndicatorExitTravelDegrees: Double = 180

    public static let syncIndicatorSignalDebounceNanoseconds: UInt64 = 3_000_000_000

    static let syncIndicatorLabelDelayNanoseconds: UInt64 = 650_000_000
    static let syncIndicatorLabelVisibilityNanoseconds: UInt64 = 1_900_000_000
    static let syncIndicatorCollapseDelayNanoseconds: UInt64 = 240_000_000

    static var syncIndicatorSpinRateDegrees: Double { 360 / syncIndicatorSpinPeriod }

    static let syncIndicatorExitSettleMargin: Double = 0.06

    static let syncIndicatorColourTravelDegrees: Double = 360

    static func syncIndicatorPhase(
        since start: Date?,
        at date: Date,
        posed: Bool
    ) -> (degrees: Double, arc: Double) {
        let arc = syncIndicatorSpinnerArcTurns
        guard !posed else { return (0, arc) }
        let seconds = max(0, date.timeIntervalSince(start ?? date))
        return ((seconds / syncIndicatorSpinPeriod) * 360, arc)
    }

    static func syncIndicatorSmootherStep(_ value: Double) -> Double {
        let t = max(0, min(1, value))
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    static func syncIndicatorEaseOutQuad(_ value: Double) -> Double {
        let t = max(0, min(1, value))
        return 1 - (1 - t) * (1 - t)
    }

    static func syncIndicatorTintBoundary(tint: Double, arc: Double) -> Double {
        let band = syncIndicatorTintBandTurns
        return arc + band - tint * (arc + 2 * band)
    }
}

#if DEBUG
private struct MotionDemo: View {
    @State private var on = false
    @State private var breathing = false
    var body: some View {
        VStack(spacing: 32) {
            Circle()
                .fill(StrandPalette.accent)
                .frame(width: 60, height: 60)
                .offset(y: on ? -24 : 24)
                .animation(StrandMotion.gentle, value: on)
            Circle()
                .fill(StrandPalette.recovery100)
                .frame(width: 60, height: 60)
                .scaleEffect(breathing ? 1.12 : 0.9)
                .opacity(breathing ? 0.9 : 0.5)
                .onAppear { breathing = true }
                .animation(StrandMotion.breathe, value: breathing)
            Button("Toggle gentle spring") { on.toggle() }
                .foregroundStyle(StrandPalette.textPrimary)
        }
        .frame(width: 360, height: 320)
        .background(StrandPalette.surfaceBase)
        .preferredColorScheme(.dark)
    }
}

#Preview("Motion") { MotionDemo() }
#endif
