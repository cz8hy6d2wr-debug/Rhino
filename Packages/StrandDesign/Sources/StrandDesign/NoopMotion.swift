import SwiftUI
#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import AppKit
#endif
#if canImport(UIKit) && !os(watchOS)

import UIKit
#endif

public enum NoopMotion {

    public static let screen = Animation.spring(response: 0.46, dampingFraction: 0.88)

    public static let card = Animation.spring(response: 0.40, dampingFraction: 0.85)

    public static let value = Animation.spring(response: 0.34, dampingFraction: 0.90)

    public static let stagger: Double = 0.04

    public static let riseOffset: CGFloat = 8

    @inline(__always)
    public static func gated(_ animation: Animation, reduced: Bool) -> Animation? {
        reduced ? nil : animation
    }
}

public enum QuietMotionPrefs {

    public static let enabledKey = "noop.quietMotion"
}

@MainActor
public final class NoopMotionState: ObservableObject {
    public static let shared = NoopMotionState()

    @Published public private(set) var sheetCovered = false
    public func setSheetCovered(_ covered: Bool) { if sheetCovered != covered { sheetCovered = covered } }

    @Published public private(set) var isLowPower: Bool

    @Published public private(set) var windowObscured: Bool = false

    @Published public private(set) var quietMotion: Bool

    @Published public private(set) var inactive: Bool = false

    @Published public private(set) var isHot: Bool

    @Published public private(set) var isWarm: Bool

    public var performanceMode: Bool { isLowPower || quietMotion || isHot }

    public func frameInterval(_ requested: TimeInterval) -> TimeInterval {
        max(requested, isCritical ? 1.0 / 10.0 : isHot ? 1.0 / 15.0 : (isWarm || isLowPower) ? 1.0 / 30.0 : 1.0 / 60.0)
    }

    @Published public private(set) var isCritical: Bool

    public func heroStill(_ reduceMotion: Bool) -> Bool {
        reduceMotion || quietMotion || windowObscured || inactive
    }

    public func heroInterval(_ requested: TimeInterval) -> TimeInterval {
        max(requested, isCritical ? 1.0 / 12.0 : isHot ? 1.0 / 20.0 : (isWarm || isLowPower) ? 1.0 / 24.0 : 1.0 / 30.0)
    }

    private init() {
        isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        quietMotion = UserDefaults.standard.bool(forKey: QuietMotionPrefs.enabledKey)
        let thermal = ProcessInfo.processInfo.thermalState
        isHot = thermal == .serious || thermal == .critical
        isWarm = thermal == .fair
        isCritical = thermal == .critical
        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                let now = ProcessInfo.processInfo.thermalState
                let hot = now == .serious || now == .critical, warm = now == .fair, critical = now == .critical
                if self?.isHot != hot { self?.isHot = hot }
                if self?.isWarm != warm { self?.isWarm = warm }
                if self?.isCritical != critical { self?.isCritical = critical }
            }
        }
        #if canImport(UIKit) && !os(watchOS)
        for (name, active) in [(UIApplication.didBecomeActiveNotification, true),
                               (UIApplication.willResignActiveNotification, false),
                               (UIApplication.didEnterBackgroundNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setActive(active) }
            }
        }
        #endif
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }

        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                let now = UserDefaults.standard.bool(forKey: QuietMotionPrefs.enabledKey)
                if self?.quietMotion != now { self?.quietMotion = now }
            }
        }
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)

        for name in [NSApplication.didHideNotification,
                     NSApplication.didUnhideNotification,
                     NSWindow.didChangeOcclusionStateNotification,
                     NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshWindowObscured() }
            }
        }
        #endif
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)

    private func refreshWindowObscured() {

        let windows = NSApplication.shared.windows
            .filter { $0.styleMask.contains(.titled) }
            .map { WindowVisibility(onScreen: $0.isVisible && $0.occlusionState.contains(.visible)) }
        let now = NoopMotionState.obscured(windows)
        if windowObscured != now { windowObscured = now }
    }
    #endif

    struct WindowVisibility: Equatable {

        let onScreen: Bool
    }

    nonisolated static func obscured(_ windows: [WindowVisibility]) -> Bool {
        !windows.isEmpty && !windows.contains { $0.onScreen }
    }

    @inline(__always)
    public func poseStill(_ reduceMotion: Bool) -> Bool {
        reduceMotion || quietMotion || windowObscured || inactive
    }

    public var poseStillIgnoringReduceMotion: Bool { quietMotion || windowObscured || inactive }

    private func setActive(_ active: Bool) {
        if inactive == active { inactive = !active }
    }
}

public struct NoopTimelineContext {
    public let date: Date
}

private struct NoopPageHiddenKey: EnvironmentKey { static let defaultValue = false }
private struct NoopOnSheetKey: EnvironmentKey { static let defaultValue = false }

public extension EnvironmentValues {

    var noopPageHidden: Bool {
        get { self[NoopPageHiddenKey.self] }
        set { self[NoopPageHiddenKey.self] = newValue }
    }

    var noopOnSheet: Bool {
        get { self[NoopOnSheetKey.self] }
        set { self[NoopOnSheetKey.self] = newValue }
    }
}

public struct NoopAnimatedTimeline<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noopPageHidden) private var pageHidden
    @Environment(\.noopOnSheet) private var onSheet
    @ObservedObject private var motion = NoopMotionState.shared

    @State private var appeared = false
    @State private var scrolledAway = false

    private let minimumInterval: TimeInterval
    private let paused: Bool

    private let hero: Bool
    private let content: (NoopTimelineContext) -> Content

    public init(
        minimumInterval: TimeInterval = 1.0 / 60.0,
        paused: Bool = false,
        hero: Bool = false,
        @ViewBuilder content: @escaping (NoopTimelineContext) -> Content
    ) {
        self.minimumInterval = minimumInterval
        self.paused = paused
        self.hero = hero
        self.content = content
    }

    public var body: some View {
        clock
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
            .modifier(ScrollAway(away: $scrolledAway))
    }

    @ViewBuilder private var clock: some View {

        if paused || pageHidden || (motion.sheetCovered && !onSheet) || !appeared || scrolledAway || (hero ? motion.heroStill(reduceMotion) : motion.poseStill(reduceMotion)) {
            content(NoopTimelineContext(date: Date()))
        } else {

            TimelineView(.animation(minimumInterval: hero ? motion.heroInterval(minimumInterval) : motion.frameInterval(minimumInterval))) { context in
                content(NoopTimelineContext(date: context.date))
            }
        }
    }
}

private struct ScrollAway: ViewModifier {
    @Binding var away: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, watchOS 11.0, *) {
            content.onScrollVisibilityChange(threshold: 0.01) { visible in
                if away == visible { away = !visible }
            }
        } else {
            content
        }
    }
}

public struct CountUpText: View {
    private let value: Double
    private let format: (Double) -> String
    private let font: Font
    private let color: Color
    private let animation: Animation

    @State private var target: Double = 0
    @State private var hasAppeared = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject private var motion = NoopMotionState.shared
    private var poseStill: Bool { motion.poseStill(reduceMotion) }

    public init(value: Double,
                format: @escaping (Double) -> String,
                font: Font,
                color: Color,
                animation: Animation = NoopMotion.value) {
        self.value = value
        self.format = format
        self.font = font
        self.color = color
        self.animation = animation
    }

    public var body: some View {

        _AnimatableNumber(number: target, format: format, font: font, color: color)
            .onAppear {
                guard !hasAppeared else { return }
                hasAppeared = true
                if poseStill {
                    target = value
                } else {
                    target = 0
                    withAnimation(animation) { target = value }
                }
            }
            .onChangeCompat(of: value) { newValue in
                if poseStill {
                    var tx = Transaction(); tx.disablesAnimations = true
                    withTransaction(tx) { target = newValue }
                } else {
                    withAnimation(animation) { target = newValue }
                }
            }

            .accessibilityElement()
            .accessibilityLabel(Text(format(value)))
    }
}

private struct _AnimatableNumber: View, Animatable {
    var number: Double
    let format: (Double) -> String
    let font: Font
    let color: Color

    var animatableData: Double {
        get { number }
        set { number = newValue }
    }

    var body: some View {
        Text(format(number))
            .font(font)
            .foregroundStyle(color)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

private struct StaggeredAppear: ViewModifier {
    let index: Int
    let isVisible: Bool

    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject private var motion = NoopMotionState.shared
    private var poseStill: Bool { motion.poseStill(reduceMotion) }

    func body(content: Content) -> some View {

        let shown = hasAppeared || poseStill
        content
            .opacity(isVisible ? (shown ? 1 : 0) : 1)
            .offset(y: (isVisible && !shown) ? NoopMotion.riseOffset : 0)
            .onAppear {
                guard isVisible, !hasAppeared else { return }
                if poseStill {
                    hasAppeared = true
                } else {
                    let delay = Double(max(0, index)) * NoopMotion.stagger
                    withAnimation(NoopMotion.card.delay(delay)) {
                        hasAppeared = true
                    }
                }
            }
            .onChangeCompat(of: poseStill) { if $0 { hasAppeared = true } }
    }
}

public extension View {

    func staggeredAppear(index: Int, isVisible: Bool = true) -> some View {
        modifier(StaggeredAppear(index: index, isVisible: isVisible))
    }
}

public extension AnyTransition {

    static func softCard(reduced: Bool) -> AnyTransition {
        if reduced {
            return .opacity
        }
        let insertion = AnyTransition.opacity.combined(with: .scale(scale: 0.98, anchor: .center))
        let removal = AnyTransition.opacity.combined(with: .scale(scale: 0.98, anchor: .center))
        return .asymmetric(insertion: insertion, removal: removal)
    }
}

private struct SoftCardTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.transition(.softCard(reduced: reduceMotion))
    }
}

public extension View {

    func softCardTransition() -> some View {
        modifier(SoftCardTransition())
    }
}

#if DEBUG
private struct NoopMotionDemo: View {
    @State private var score: Double = 72
    @State private var revealKey = 0
    @State private var cards: [Int] = [0, 1, 2]
    private let labels = ["SLEEP", "RECOVERY", "STRAIN", "HRV", "RHR", "CALORIES"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {

                VStack(alignment: .leading, spacing: 8) {
                    Text("COUNT-UP SCORE").strandOverline()
                    CountUpText(value: score,
                                format: { "\(Int($0.rounded()))" },
                                font: StrandFont.display(72),
                                color: StrandPalette.textPrimary)
                        .tracking(StrandFont.displayTracking(72))
                    Button("Roll the number") {
                        withAnimation(NoopMotion.value) {
                            score = Double(Int.random(in: 12...99))
                        }
                    }
                    .foregroundStyle(StrandPalette.accent)
                }

                Divider().overlay(StrandPalette.hairline)

                VStack(alignment: .leading, spacing: 8) {
                    Text("STAGGERED APPEAR").strandOverline()
                    VStack(spacing: 10) {
                        ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                            HStack {
                                Text(label).font(StrandFont.headline)
                                Spacer()
                                Text("\(42 + i * 7)").font(StrandFont.number(20))
                            }
                            .foregroundStyle(StrandPalette.textPrimary)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(NoopPanelSurface(cornerRadius: 14))
                            .staggeredAppear(index: i)
                        }
                    }
                    .id(revealKey)
                    Button("Replay reveal") { revealKey += 1 }
                        .foregroundStyle(StrandPalette.accent)
                }

                Divider().overlay(StrandPalette.hairline)

                VStack(alignment: .leading, spacing: 8) {
                    Text("SOFT CARD TRANSITION").strandOverline()
                    VStack(spacing: 10) {
                        ForEach(cards, id: \.self) { c in
                            Text("Card \(c)")
                                .font(StrandFont.headline)
                                .foregroundStyle(StrandPalette.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .background(NoopPanelSurface(cornerRadius: 14))
                                .softCardTransition()
                        }
                    }
                    HStack {
                        Button("Add") {
                            withAnimation(NoopMotion.card) { cards.append((cards.max() ?? -1) + 1) }
                        }
                        Button("Remove") {
                            withAnimation(NoopMotion.card) { if !cards.isEmpty { cards.removeLast() } }
                        }
                    }
                    .foregroundStyle(StrandPalette.accent)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 420, height: 720)
        .background(StrandPalette.surfaceBase)
        .preferredColorScheme(.dark)
    }
}

#Preview("NoopMotion") { NoopMotionDemo() }
#endif
