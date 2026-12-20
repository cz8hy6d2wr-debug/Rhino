import SwiftUI

private enum SyncRing {

    static let batteryWidth: CGFloat = 3.0
    static let spinnerWidth: CGFloat = 2.6

    static let trackWidth: CGFloat = 2.4
    static let trackOpacity: Double = 0.13

    static let numberSize: CGFloat = 9

    static let numberOpacity: Double = 0.9
    static let numberMinScale: Double = 0.92

    static let boltSize: CGFloat = 7
    static let boltOffset: CGFloat = -10

    static let symbolGlyphSize: CGFloat = 11
    static let ellipsisGlyphSize: CGFloat = 9
    static let dimGlyphOpacity: Double = 0.5

    static let labelOpacity: Double = 0.92

    static func width(eased: Double) -> CGFloat {
        batteryWidth + (spinnerWidth - batteryWidth) * eased
    }

    static func numberScale(opacity: Double) -> Double {
        numberMinScale + (1 - numberMinScale) * opacity
    }
}

public struct ChargeSyncIndicator: View {
    public enum BatteryState: Equatable {
        case offline
        case pending(charging: Bool)
        case charge(percent: Double, charging: Bool)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    private var poseStill: Bool { motion.poseStill(reduceMotion) }

    private let batteryState: BatteryState
    private let syncing: Bool

    private let chunks: Int
    private let label: LocalizedStringKey

    @State private var labelWidth: CGFloat = 0
    @State private var visualProgress = 0.0
    @State private var pillProgress = 0.0
    @State private var endingSync = false
    @State private var animationActive = false
    @State private var showsLabel = false
    @State private var spinStartedAt: Date?

    @State private var spinBaseDegrees = 0.0
    @State private var exitStartDegrees = 0.0
    @State private var exitStartArc = 0.30

    private var currentBatteryArc: Double {
        guard case .charge(let percent, _) = batteryState else { return 0 }
        return max(0.02, min(1, percent / 100))
    }
    @State private var announcementTask: Task<Void, Never>?
    @State private var settleTask: Task<Void, Never>?

    @State private var restartAfterSettle = false

    public init(
        batteryState: BatteryState,
        syncing: Bool,
        chunks: Int = 0,
        label: LocalizedStringKey = "Syncing"
    ) {
        self.batteryState = batteryState
        self.syncing = syncing
        self.chunks = chunks
        self.label = label
    }

    private var expandedWidth: CGFloat {
        Self.expandedWidth(labelWidth: labelWidth)
    }

    private var labelWidthReader: some View {
        Text(label, bundle: .module)
            .font(StrandFont.overline)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: SyncLabelWidthKey.self,
                        value: proxy.size.width
                    )
                }
            )
            .opacity(0)
            .accessibilityHidden(true)
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            indicatorContents
                .frame(
                    width: NoopMetrics.compactControlSize,
                    height: NoopMetrics.compactControlSize
                )

            Text(label, bundle: .module)
                .font(StrandFont.overline)
                .foregroundStyle(StrandPalette.textPrimary.opacity(SyncRing.labelOpacity))
                .lineLimit(1)
                .allowsTightening(true)
                .minimumScaleFactor(NoopMetrics.syncIndicatorMinimumLabelScale)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(
                    width: expandedWidth
                        - NoopMetrics.compactControlSize
                        - NoopMetrics.syncIndicatorLabelSpacing,
                    alignment: .leading
                )
                .offset(
                    x: NoopMetrics.compactControlSize
                        + NoopMetrics.syncIndicatorLabelSpacing
                )
                .opacity(showsLabel ? 1 : 0)
                .accessibilityHidden(true)
        }

        .background(labelWidthReader, alignment: .leading)
        .onPreferenceChange(SyncLabelWidthKey.self) { measured in

            guard measured > 0, abs(measured - labelWidth) > 0.5 else { return }
            labelWidth = measured
        }
        .frame(
            width: NoopMetrics.compactControlSize
                + (expandedWidth - NoopMetrics.compactControlSize)
                * CGFloat(pillProgress),
            height: NoopMetrics.compactControlSize,
            alignment: .leading
        )

        .clipShape(Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
        .onAppear { updateSyncState(syncing) }
        .onChangeCompat(of: syncing) { updateSyncState($0) }
        .onDisappear {
            announcementTask?.cancel()
            settleTask?.cancel()

            finishSyncImmediately()
            restartAfterSettle = false
        }
    }

    @ViewBuilder
    private var indicatorContents: some View {
        switch batteryState {
        case .charge(let percent, let charging):
            ChargeSyncMorph(
                progress: visualProgress,
                ending: endingSync,
                active: animationActive,
                reducedMotion: poseStill,
                percent: percent,
                charging: charging,
                batteryTint: Self.ringColor(percent),
                spinBaseDegrees: spinBaseDegrees,
                chunks: chunks,
                spinStartedAt: spinStartedAt,
                exitStartDegrees: exitStartDegrees,
                exitStartArc: exitStartArc
            )
        default:
            ZStack {
                batteryContents.opacity(1 - visualProgress)
                syncingContents.opacity(visualProgress)
            }
        }
    }

    @ViewBuilder
    private var batteryContents: some View {
        switch batteryState {
        case .charge(let percent, let charging):
            Circle()
                .trim(from: 0, to: max(0.02, min(1, percent / 100)))
                .stroke(
                    Self.ringColor(percent),
                    style: StrokeStyle(lineWidth: SyncRing.batteryWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .padding(NoopMetrics.syncIndicatorArcInset)
            Text("\(Int(percent.rounded()))")
                .font(StrandFont.number(SyncRing.numberSize, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary.opacity(SyncRing.numberOpacity))
            if charging {
                Image(systemName: "bolt.fill")
                    .font(StrandFont.number(SyncRing.boltSize, weight: .bold))
                    .foregroundStyle(StrandPalette.chargeColor)
                    .offset(y: SyncRing.boltOffset)
            }
        case .pending(let charging):
            Image(systemName: charging ? "bolt.fill" : "ellipsis")
                .font(
                    StrandFont.number(
                        charging ? SyncRing.symbolGlyphSize : SyncRing.ellipsisGlyphSize,
                        weight: .bold
                    )
                )
                .foregroundStyle(
                    charging
                        ? StrandPalette.chargeColor
                        : StrandPalette.textPrimary.opacity(SyncRing.dimGlyphOpacity)
                )
        case .offline:
            Image(systemName: "bolt.slash")
                .font(StrandFont.number(SyncRing.symbolGlyphSize))
                .foregroundStyle(StrandPalette.textPrimary.opacity(SyncRing.dimGlyphOpacity))
        }
    }

    @ViewBuilder
    private var syncingContents: some View {
        if animationActive && !poseStill {
            TimelineView(.animation(minimumInterval: StrandMotion.syncIndicatorFrameInterval)) { timeline in
                spinner(at: timeline.date)
            }
        } else {
            spinner(at: Date())
        }
    }

    private func spinner(at date: Date) -> some View {
        let phase = syncPhase(at: date)
        return ZStack {
            Circle()
                .stroke(
                    StrandPalette.liquidHeart.opacity(SyncRing.trackOpacity),
                    lineWidth: SyncRing.trackWidth
                )
                .padding(NoopMetrics.syncIndicatorArcInset)
            Circle()
                .trim(from: 0, to: phase.arc)
                .stroke(
                    StrandPalette.liquidHeart,
                    style: StrokeStyle(lineWidth: SyncRing.spinnerWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(phase.degrees - 90))
                .padding(NoopMetrics.syncIndicatorArcInset)
            chunkNumber
        }
    }

    @ViewBuilder
    private var chunkNumber: some View {
        if chunks > 0 {
            Text("\(chunks)")
                .font(StrandFont.number(SyncRing.numberSize, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary.opacity(SyncRing.numberOpacity))
                .accessibilityHidden(true)
        }
    }

    private func updateSyncState(_ active: Bool) {
        if active {
            beginSync()
        } else {
            endSync()
        }
    }

    private func finishSyncImmediately() {
        visualProgress = 0
        pillProgress = 0
        showsLabel = false
        animationActive = false
        spinStartedAt = nil
        spinBaseDegrees = 0
        endingSync = false
    }

    private var alignsRingOnExit: Bool {
        if case .charge = batteryState { return true }
        return false
    }

    private func restartIfPending() {
        settleTask = nil
        guard restartAfterSettle else { return }
        restartAfterSettle = false
        beginSync()
    }

    private func beginSync() {

        if endingSync {
            restartAfterSettle = true
            return
        }

        settleTask?.cancel()
        announcementTask?.cancel()
        restartAfterSettle = false
        endingSync = false

        if animationActive {

        } else {
            spinStartedAt = Date()
            animationActive = true

            spinBaseDegrees = 0
        }
        showsLabel = false
        animate(poseStill ? nil : StrandMotion.syncIndicatorVisual) {
            visualProgress = 1
        }
        animate(poseStill ? nil : StrandMotion.syncIndicatorMorph) {
            pillProgress = 1
        }

        if poseStill {
            showsLabel = true
        }

        announcementTask = Task { @MainActor in
            if !poseStill {
                try? await Task.sleep(
                    nanoseconds: StrandMotion.syncIndicatorLabelDelayNanoseconds
                )
                guard !Task.isCancelled else { return }
            }
            animate(poseStill ? nil : StrandMotion.syncIndicatorLabelIn) {
                showsLabel = true
            }

            try? await Task.sleep(
                nanoseconds: StrandMotion.syncIndicatorLabelVisibilityNanoseconds
            )
            guard !Task.isCancelled else { return }
            animate(poseStill ? nil : StrandMotion.syncIndicatorLabelOut) {
                showsLabel = false
            }
            try? await Task.sleep(
                nanoseconds: StrandMotion.syncIndicatorCollapseDelayNanoseconds
            )
            guard !Task.isCancelled else { return }
            animate(poseStill ? nil : StrandMotion.syncIndicatorMorph) {
                pillProgress = 0
            }
        }
    }

    private func endSync() {
        announcementTask?.cancel()
        restartAfterSettle = false

        guard animationActive else {
            settleTask?.cancel()
            visualProgress = 0
            pillProgress = 0
            showsLabel = false
            return
        }

        if poseStill {
            settleTask?.cancel()
            finishSyncImmediately()
            return
        }

        guard !endingSync else { return }
        settleTask?.cancel()

        let rate = StrandMotion.syncIndicatorSpinRateDegrees
        let target = StrandMotion.syncIndicatorExitTravelDegrees
        let duration = StrandMotion.syncIndicatorMorphDuration

        let phase = syncPhase(at: Date())

        let renderedTail = currentBatteryArc * 360
            + (phase.degrees - spinBaseDegrees)
            - phase.arc * 360
        let wrapped = renderedTail.truncatingRemainder(dividingBy: 360)
        let tailAngle = wrapped < 0 ? wrapped + 360 : wrapped
        let alignment = ((target - tailAngle).truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360) / rate

        let lead = alignsRingOnExit ? alignment : 0

        animate(StrandMotion.syncIndicatorMorph) {
            showsLabel = false
            pillProgress = 0
        }

        settleTask = Task { @MainActor in

            if lead > 0 {
                try? await Task.sleep(nanoseconds: UInt64(lead * 1_000_000_000))
                guard !Task.isCancelled else { return }
            }

            guard !poseStill else {
                finishSyncImmediately()
                restartIfPending()
                return
            }

            let atStart = syncPhase(at: Date())
            exitStartDegrees = currentBatteryArc * 360
                + (atStart.degrees - spinBaseDegrees)
                - atStart.arc * 360
            exitStartArc = atStart.arc
            endingSync = true

            animate(.linear(duration: duration)) {
                visualProgress = 0
            }

            try? await Task.sleep(
                nanoseconds: UInt64(
                    (duration + StrandMotion.syncIndicatorExitSettleMargin) * 1_000_000_000
                )
            )
            guard !Task.isCancelled else { return }
            animationActive = false
            spinStartedAt = nil
            spinBaseDegrees = 0
            endingSync = false

            restartIfPending()
        }
    }

    private func syncPhase(at date: Date) -> (degrees: Double, arc: Double) {
        StrandMotion.syncIndicatorPhase(since: spinStartedAt, at: date, posed: poseStill)
    }

    private func animate(_ animation: Animation?, changes: () -> Void) {
        withAnimation(animation, changes)
    }

    enum ChargeBand: Equatable {
        case critical
        case warning
        case healthy
    }

    static func chargeBand(_ percent: Double) -> ChargeBand {
        if percent < 15 { return .critical }
        if percent < 35 { return .warning }
        return .healthy
    }

    static func ringColor(_ percent: Double) -> Color {
        switch chargeBand(percent) {
        case .critical: return StrandPalette.statusCritical
        case .warning:  return StrandPalette.statusWarning
        case .healthy:  return StrandPalette.chargeColor
        }
    }

    static func expandedWidth(labelWidth: CGFloat) -> CGFloat {
        let hugged = NoopMetrics.compactControlSize
            + NoopMetrics.syncIndicatorLabelSpacing
            + labelWidth
            + NoopMetrics.syncIndicatorLabelSpacing
        return min(
            NoopMetrics.syncIndicatorExpandedWidth,
            max(NoopMetrics.compactControlSize, hugged)
        )
    }
}

private struct SyncLabelWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ChargeSyncMorph: View, Animatable {
    var progress: Double
    let ending: Bool
    let active: Bool
    let reducedMotion: Bool
    let percent: Double
    let charging: Bool

    static let capPadTurns = 0.03

    let batteryTint: Color

    let spinBaseDegrees: Double
    let chunks: Int
    let spinStartedAt: Date?
    let exitStartDegrees: Double
    let exitStartArc: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {

        if !active || reducedMotion {
            frame(at: Date())
        } else {
            TimelineView(.animation(minimumInterval: StrandMotion.syncIndicatorFrameInterval)) { timeline in
                frame(at: timeline.date)
            }
        }
    }

    @ViewBuilder
    private func frame(at date: Date) -> some View {
        let p = max(0, min(1, progress))
        let phase = syncPhase(at: date)
        let batteryArc = max(0.02, min(1, percent / 100))

        if ending {
            exitBody(progress: p, batteryArc: batteryArc)
        } else {
            entryBody(
                progress: p,
                batteryArc: batteryArc,
                spinnerArc: phase.arc,

                spinDegrees: phase.degrees - spinBaseDegrees
            )
        }
    }

    private func exitBody(progress: Double, batteryArc: Double) -> some View {
        let exit = 1 - progress

        let eased = StrandMotion.syncIndicatorEaseOutQuad(exit)

        let wrapped = exitStartDegrees.truncatingRemainder(dividingBy: 360)
        let remainder = wrapped < 0 ? wrapped + 360 : wrapped
        let degreesToTop = remainder == 0 ? 0 : 360 - remainder
        let degrees = exitStartDegrees + degreesToTop * eased

        let arc = exitStartArc + (batteryArc - exitStartArc) * eased

        let inset = NoopMetrics.syncIndicatorArcInset

        let lineWidth = SyncRing.width(eased: 1 - eased)

        return ZStack {
            Circle()
                .stroke(
                    StrandPalette.liquidHeart.opacity(SyncRing.trackOpacity * (1 - eased)),
                    lineWidth: SyncRing.trackWidth
                )
                .padding(inset)

            Circle()
                .trim(from: 0, to: arc)
                .stroke(
                    arcSweep(tint: 1 - eased, arc: arc),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(degrees - 90))
                .padding(inset)
            batteryNumber(opacity: eased)
            chunkNumber(opacity: 1 - eased)
        }
    }

    private func entryBody(
        progress: Double,
        batteryArc: Double,
        spinnerArc: Double,
        spinDegrees: Double
    ) -> some View {
        let eased = StrandMotion.syncIndicatorSmootherStep(progress)
        let arc = batteryArc + (spinnerArc - batteryArc) * eased

        let travel = reducedMotion ? 0 : spinDegrees * eased
        let head = batteryArc * 360 + travel
        let degrees = head - arc * 360

        let tint = reducedMotion
            ? eased
            : min(1, travel / StrandMotion.syncIndicatorColourTravelDegrees)

        let inset = NoopMetrics.syncIndicatorArcInset
        let lineWidth = SyncRing.width(eased: eased)

        return ZStack {
            Circle()
                .stroke(
                    StrandPalette.liquidHeart.opacity(SyncRing.trackOpacity * tint),
                    lineWidth: SyncRing.trackWidth
                )
                .padding(inset)

            Circle()
                .trim(from: 0, to: arc)
                .stroke(
                    arcSweep(tint: tint, arc: arc),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(degrees - 90))
                .padding(inset)
            batteryNumber(opacity: 1 - tint)
            chunkNumber(opacity: tint)
        }
    }

    private func arcSweep(tint: Double, arc: Double) -> AngularGradient {
        let band = StrandMotion.syncIndicatorTintBandTurns
        let boundary = StrandMotion.syncIndicatorTintBoundary(tint: tint, arc: arc)

        let tailColor = boundary > 0 ? batteryTint : StrandPalette.liquidHeart
        let headColor = boundary < arc ? StrandPalette.liquidHeart : batteryTint

        let headPad = min(1, arc + ChargeSyncMorph.capPadTurns)
        let low = max(0, min(headPad, boundary - band))
        let high = max(low, min(headPad, boundary + band))
        return AngularGradient(
            stops: [
                .init(color: tailColor, location: 0),
                .init(color: tailColor, location: low),
                .init(color: headColor, location: high),
                .init(color: headColor, location: headPad),
                .init(color: tailColor, location: 1),
            ],
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360)
        )
    }

    @ViewBuilder
    private func chunkNumber(opacity: Double) -> some View {
        if chunks > 0 {
            Text("\(chunks)")
                .font(StrandFont.number(SyncRing.numberSize, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary.opacity(SyncRing.numberOpacity))
                .scaleEffect(SyncRing.numberScale(opacity: opacity))
                .opacity(opacity)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func batteryNumber(opacity: Double) -> some View {
        Text("\(Int(percent.rounded()))")
            .font(StrandFont.number(SyncRing.numberSize, weight: .bold))
            .foregroundStyle(StrandPalette.textPrimary.opacity(SyncRing.numberOpacity))
            .scaleEffect(SyncRing.numberScale(opacity: opacity))
            .opacity(opacity)
        if charging {
            Image(systemName: "bolt.fill")
                .font(StrandFont.number(SyncRing.boltSize, weight: .bold))
                .foregroundStyle(StrandPalette.chargeColor)
                .offset(y: SyncRing.boltOffset)
                .opacity(opacity)
        }
    }

    private func syncPhase(at date: Date) -> (degrees: Double, arc: Double) {
        StrandMotion.syncIndicatorPhase(since: spinStartedAt, at: date, posed: reducedMotion)
    }
}

public extension View {

    func headerTrailingControlFadeMask(
        reserving reserve: CGFloat = NoopMetrics.headerControlReserveWidth
    ) -> some View {
        mask {
            HStack(spacing: 0) {
                Color.black
                LinearGradient(
                    colors: [.black, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: NoopMetrics.headerTextFadeWidth)
                Color.clear.frame(width: max(0, reserve))
            }
        }
    }
}

#if DEBUG
private struct ChargeSyncIndicatorPreview: View {
    @State private var syncing = false
    private let greeting = "Good evening, Maximilian Alexander"
    private var toggleTitle: String {
        syncing ? "Finish sync" : "Start sync"
    }

    var body: some View {
        VStack(spacing: NoopMetrics.space5) {
            HStack(spacing: NoopMetrics.space2) {
                Text(verbatim: greeting)
                    .font(StrandFont.title1)
                    .foregroundStyle(StrandPalette.onDarkPrimary)
                    .lineLimit(2)
                    .headerTrailingControlFadeMask()
                HStack(spacing: NoopMetrics.space1) {
                    Circle()
                        .fill(StrandPalette.onDarkPrimary.opacity(0.16))
                        .frame(
                            width: NoopMetrics.compactControlSize,
                            height: NoopMetrics.compactControlSize
                        )
                    ChargeSyncIndicator(
                        batteryState: .charge(percent: 68, charging: false),
                        syncing: syncing
                    )
                    Circle()
                        .fill(StrandPalette.onDarkPrimary.opacity(0.16))
                        .frame(
                            width: NoopMetrics.compactControlSize,
                            height: NoopMetrics.compactControlSize
                        )
                }
            }

            Button {
                syncing.toggle()
            } label: {
                Text(verbatim: toggleTitle)
            }
            .font(StrandFont.body)
        }
        .padding(NoopMetrics.space5)
        .frame(width: 440, height: 180)
        .background(StrandPalette.accent)
        .preferredColorScheme(.dark)
    }
}

private struct ChargeSyncIndicatorHosted: View {
    var syncing = true

    var body: some View {
        ChargeSyncIndicator(
            batteryState: .charge(percent: 68, charging: false),
            syncing: syncing,
            chunks: 3
        )
        .padding(NoopMetrics.syncIndicatorGlassPadding)
        .background(Capsule(style: .continuous).fill(StrandPalette.heroFill))
        .overlay(Capsule(style: .continuous).strokeBorder(StrandPalette.heroBorder, lineWidth: 1))
        .padding(NoopMetrics.space5)
    }
}

#Preview("Charge to sync morph") {
    ChargeSyncIndicatorPreview()
}

#Preview("Charge sync active — Dark") {
    ChargeSyncIndicatorHosted()
        .preferredColorScheme(.dark)
}

#Preview("Charge sync active — Light") {
    ChargeSyncIndicatorHosted()
        .preferredColorScheme(.light)
}

#Preview("Charge idle — Light") {
    ChargeSyncIndicatorHosted(syncing: false)
        .preferredColorScheme(.light)
}
#endif
