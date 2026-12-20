import SwiftUI
import StrandDesign
import Biscuit
import UIKit

enum NoopHTMLColor {
    static let canvas = Color(hex: 0x0A0C0B)
    static let card = Color(hex: 0x141817)
    static let cardRaised = Color(hex: 0x171C1A)
    static let ink = Color(hex: 0xEDF1EF)
    static let inkSoft = Color(hex: 0xC6CEC9)

    static let copy = Color(hex: 0xABB3AE)
    static let muted = Color(hex: 0x6C7570)

    static let faint = Color(hex: 0x7F8A85)

    static let chevronDim = Color(hex: 0x57605C)
    static let blue = Color(hex: 0x17A2E6)
    static let blueLight = Color(hex: 0x8FD3F5)
    static let blueInk = Color(hex: 0x04121A)
    static let night = Color(hex: 0x8B99D6)
    static let nightLight = Color(hex: 0x9AA7E0)

    static let nightDeep = Color(hex: 0x5462BC)
    static let amber = Color(hex: 0xF0742C)
    static let warm = Color(hex: 0xF2B45C)
    static let warmInk = Color(hex: 0x1E1405)
    static let blush = Color(hex: 0xE08A9B)
    static let blushInk = Color(hex: 0x2A0E14)
    static let green = Color(hex: 0x2ECC80)

    static let volt = Color(hex: 0xD2F04A)

    static let aqua = Color(hex: 0x3CD7C9)
    static let aquaInk = Color(hex: 0x04201D)
    static let voltInk = Color(hex: 0x161C05)
    static let red = Color(hex: 0xE66F62)
    static let gold = Color(hex: 0xD5AE62)

    static let paper = Color(hex: 0xDCDFDE)

    static let test = Color(hex: 0xFFB224)
    static let testInk = Color(hex: 0x1F1400)
    static let border = Color.white.opacity(0.06)
    static let borderStrong = Color.white.opacity(0.09)
}

extension NoopHTMLColor {

    static let skyGlassTop = Color.white.opacity(0.075)
    static let skyGlass = Color.white.opacity(0.045)

    static func card(sky: Bool) -> Color { sky ? skyGlass : card }
}

struct NoopCardFill<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.noopSkyBehind) private var skyBehind
    func body(content: Content) -> some View {
        content.background {
            if skyBehind {
                shape.fill(LinearGradient(colors: [NoopHTMLColor.skyGlassTop, NoopHTMLColor.skyGlass], startPoint: .top, endPoint: .bottom))
            } else {
                shape.fill(NoopHTMLColor.card)
            }
        }
    }
}

extension View {
    func noopCardFill<S: Shape>(_ shape: S) -> some View { modifier(NoopCardFill(shape: shape)) }
}

@MainActor
final class NoopAgeTone: ObservableObject {
    static let shared = NoopAgeTone()
    @Published private(set) var older = false

    @Published private(set) var colorScore = 0.0

    func update(bodyAge: Double?, chronoAge: Int) {
        let next = bodyAge.map { chronoAge > 0 && $0 > Double(chronoAge) } ?? false
        if next != older { older = next }
        let difference = bodyAge.flatMap { chronoAge > 0 ? $0 - Double(chronoAge) : nil }
        let score = NoopAuraOrbModel.colorScore(yearsDifference: difference)
        if score != colorScore { colorScore = score }
    }

    var accent: Color { NoopAuraOrbModel.palette(colorScore).top }
    var accentLight: Color { NoopAuraOrbModel.palette(colorScore).bottom }
}

struct NoopCSSLinearGradient: View {
    let gradient: Gradient
    let degrees: Double

    init(colors: [Color], degrees: Double = 158) {
        self.gradient = Gradient(colors: colors)
        self.degrees = degrees
    }

    init(stops: [Gradient.Stop], degrees: Double = 158) {
        self.gradient = Gradient(stops: stops)
        self.degrees = degrees
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let height = max(1, proxy.size.height)
            let radians = degrees * .pi / 180
            let dx = CGFloat(sin(radians))
            let dy = CGFloat(-cos(radians))
            let halfLine = (width * abs(dx) + height * abs(dy)) / 2
            let start = UnitPoint(
                x: 0.5 - halfLine * dx / width,
                y: 0.5 - halfLine * dy / height
            )
            let end = UnitPoint(
                x: 0.5 + halfLine * dx / width,
                y: 0.5 + halfLine * dy / height
            )
            LinearGradient(gradient: gradient, startPoint: start, endPoint: end)
        }
    }
}

enum NoopHTMLFont {

    static func outfit(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        scaled("Outfit", size).weight(weight)
    }

    static var sheetTitle: Font { outfit(22, weight: .semibold) }

    static func outfit200(_ size: CGFloat) -> Font {
        scaled("Outfit", size).weight(.thin)
    }

    static func act1Outfit200(_ size: CGFloat) -> Font {
        scaled("Outfit-Thin_ExtraLight", size)
    }

    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        scaled("Instrument Sans", size).weight(weight == .regular ? .medium : weight)
    }

    static func serif(_ size: CGFloat, italic: Bool = false) -> Font {
        scaled(italic ? "Instrument Serif Italic" : "Instrument Serif", size)
    }

    private static func scaled(_ name: String, _ size: CGFloat) -> Font {
        guard let style = textStyle(for: size) else { return .custom(name, fixedSize: size) }
        return .custom(name, size: size, relativeTo: style)
    }

    static func textStyle(for size: CGFloat) -> Font.TextStyle? {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14.5: .footnote
        case ..<16: .subheadline
        case ..<17: .callout
        case ..<19: .body
        case ..<21.5: .title3
        case ..<26: .title2
        case ..<34: .title
        default: nil
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: alpha
        )
    }
}

private struct NoopLiveBarInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var noopLiveBarInset: CGFloat {
        get { self[NoopLiveBarInsetKey.self] }
        set { self[NoopLiveBarInsetKey.self] = newValue }
    }
}

private struct NoopTabBarCoverKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var noopTabBarCover: CGFloat {
        get { self[NoopTabBarCoverKey.self] }
        set { self[NoopTabBarCoverKey.self] = newValue }
    }
}

private struct NoopScreenTopCapKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }

extension EnvironmentValues {

    var noopScreenTopCap: CGFloat? {
        get { self[NoopScreenTopCapKey.self] }
        set { self[NoopScreenTopCapKey.self] = newValue }
    }
}

struct NoopScreen<Content: View>: View {
    var bottomInset: CGFloat = 116
    var topInset: CGFloat = 10
    var horizontalInset: CGFloat = NoopSpace.gutter

    var initialScrollID: String? = nil

    var pullToSync: NoopPullSync? = nil
    @ViewBuilder var content: Content

    @Environment(\.noopLiveBarInset) private var liveBarInset
    @Environment(\.noopTabBarCover) private var tabBarCover
    @Environment(\.noopScreenTopCap) private var topCap
    @StateObject private var overscroll = NoopOverscroll()

    @State private var statusClearance: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let viewportWidth = proxy.size.width
            ScrollViewReader { scrollProxy in
                ScrollView {
                    content
                        .noopSheetEntrance()
                        .frame(width: max(0, viewportWidth - horizontalInset * 2), alignment: .topLeading)
                        .padding(.horizontal, horizontalInset)
                        .padding(.top, min(topInset, topCap ?? topInset)
                                 + statusClearance)
                        .padding(.bottom, bottomInset + liveBarInset)
                        .id("noop-screen-top")
                }
                .scrollIndicators(.hidden)
                .modifier(NoopTopScrollEdge())
                .modifier(NoopTabBarScrollReporter())
                .modifier(NoopTabBarFade(cover: tabBarCover))
                .modifier(NoopScrollRestore(enabled: initialScrollID == nil))
                .modifier(NoopOverscrollReader(overscroll: overscroll))
                .modifier(NoopPullToSyncModifier(sync: pullToSync, overscroll: overscroll))
                .environment(\.noopOverscroll, overscroll)
                #if DEBUG

                .defaultScrollAnchor(Self.snapshotAnchor)
                #endif
                .onAppear {
                    guard let initialScrollID else { return }
                    DispatchQueue.main.async {
                        scrollProxy.scrollTo(initialScrollID, anchor: .center)
                    }
                }

                .onReceive(NotificationCenter.default.publisher(for: NoopPageLayout.showSection)) { note in
                    guard let id = note.object as? String else { return }
                    noopWithAnimation(NoopMotion.glide) { scrollProxy.scrollTo(NoopPageLayout.anchor(id), anchor: .center) }
                }
            }

            .background(Color.clear)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { pageTop in
            statusClearance = Self.extraStatusInset(pageTop: pageTop, topInset: min(topInset, topCap ?? topInset))
        }
        .frame(width: UIScreen.main.bounds.width)
        .background(Color.clear)
    }

    static func extraStatusInset(pageTop: CGFloat, topInset: CGFloat) -> CGFloat {
        guard topInset >= 24 else { return 0 }
        return max(0, (NoopWindow.statusInset - 6) - (pageTop + topInset))
    }

    #if DEBUG
    private static var snapshotAnchor: UnitPoint? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--noop-scroll"), args.indices.contains(i + 1),
              let y = Double(args[i + 1]) else { return nil }
        return UnitPoint(x: 0.5, y: y)
    }
    #endif
}

@MainActor
final class NoopTabBarScroll: ObservableObject {
    static let shared = NoopTabBarScroll()
    static let enabledKey = "noop.tabBarHidesOnScroll"

    @Published private(set) var hidden = false

    @Published private(set) var pageScrolled = false

    var onScroll: ((Double) -> Void)?
    private var last: CGFloat = 0

    private var travel: CGFloat = 0

    func report(_ y: CGFloat) {
        defer { last = y }
        let scrolled = y > 140
        if scrolled != pageScrolled { pageScrolled = scrolled }

        guard abs(y - last) < 80 else { travel = 0; return }
        onScroll?(Double(y - last))
        guard UserDefaults.standard.bool(forKey: Self.enabledKey), !UIAccessibility.isVoiceOverRunning else {
            show()
            return
        }
        guard y > 60 else { show(); travel = 0; return }
        let dy = y - last
        if (dy > 0) != (travel > 0) { travel = 0 }
        travel += dy
        if travel > 28, !hidden { hidden = true }
        if travel < -14, hidden { hidden = false }
    }

    func show() {
        if hidden { hidden = false }
    }

    func pageChanged() {
        show()
        pageScrolled = false
        travel = 0
        last = .greatestFiniteMagnitude
    }
}

private struct NoopScrollReportsKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {

    var noopScrollReports: Bool {
        get { self[NoopScrollReportsKey.self] }
        set { self[NoopScrollReportsKey.self] = newValue }
    }
}

private struct NoopTabBarScrollReporter: ViewModifier {
    @Environment(\.noopScrollReports) private var reports

    func body(content: Content) -> some View {

        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y + $0.contentInsets.top }) { _, y in
                if reports { NoopTabBarScroll.shared.report(y) }
            }
        } else {
            content
        }
    }
}

enum NoopWindow {
    static var statusInset: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.windows.first { $0.isKeyWindow }?.safeAreaInsets.top ?? 54
    }

    static var bottomInset: CGFloat {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.windows.first { $0.isKeyWindow }?.safeAreaInsets.bottom ?? 34
    }
}

struct NoopTopScrollEdge: ViewModifier {
    @State private var scrolled = false
    @State private var atWindowTop = false

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            edge(content)
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.contentInsets.top > 6
                } action: { _, now in
                    scrolled = now
                }
                .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < 1 } action: { atWindowTop = $0 }
                .overlay(alignment: .top) {
                    if Self.needsFade, atWindowTop {
                        LinearGradient(colors: [NoopHTMLColor.canvas, NoopHTMLColor.canvas.opacity(0)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: NoopWindow.statusInset + NoopSpace.l)
                            .opacity(scrolled ? 1 : 0)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            content
        }
    }

    private static var needsFade: Bool {
        if #available(iOS 27.0, *) { return false }
        return true
    }

    @ViewBuilder private func edge(_ content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(!scrolled, for: .top)
        } else {
            content
        }
    }
}

private struct NoopTabBarFade: ViewModifier {
    let cover: CGFloat

    func body(content: Content) -> some View {
        if cover > 0 {
            content.mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(stops: [.init(color: .black, location: 0),
                                           .init(color: .black.opacity(0.35), location: 0.55),
                                           .init(color: .black.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: cover)
                }
                .ignoresSafeArea()
            }
        } else {
            content
        }
    }
}

private struct NoopPullToSyncModifier: ViewModifier {
    let sync: NoopPullSync?
    let overscroll: NoopOverscroll

    func body(content: Content) -> some View {
        if let sync {
            if #available(iOS 18.0, *) {
                content
                    .modifier(NoopPullRelease(sync: sync, overscroll: overscroll))
                    .overlay(alignment: .top) { NoopPullRing(sync: sync, overscroll: overscroll) }
                    .accessibilityAction(named: Text("Sync strap")) { if sync.state.acts { sync.action() } }
            } else {
                content.refreshable {
                    if sync.state.acts { sync.action() }
                    try? await Task.sleep(for: .seconds(0.6))
                }
            }
        } else {
            content
        }
    }
}

final class NoopOverscroll: ObservableObject {
    @Published var pull: CGFloat = 0

    @Published var released = false
}

private struct NoopOverscrollReader: ViewModifier {
    let overscroll: NoopOverscroll

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self, of: { max(0, -($0.contentOffset.y + $0.contentInsets.top)) }) { _, pull in

                if pull != overscroll.pull { overscroll.pull = pull }
            }
        } else {
            content
        }
    }
}

extension View {

    func noopStretchesOnPull(height: CGFloat) -> some View {
        modifier(NoopStretchOnPull(height: height))
    }
}

private struct NoopOverscrollKey: EnvironmentKey { static let defaultValue: NoopOverscroll? = nil }

extension EnvironmentValues {
    var noopOverscroll: NoopOverscroll? {
        get { self[NoopOverscrollKey.self] }
        set { self[NoopOverscrollKey.self] = newValue }
    }
}

private struct NoopStretchOnPull: ViewModifier {
    let height: CGFloat
    @Environment(\.noopOverscroll) private var overscroll

    func body(content: Content) -> some View {
        if let overscroll {
            NoopStretchBody(content: content, height: height, overscroll: overscroll)
        } else {
            content
        }
    }
}

private struct NoopStretchBody<C: View>: View {
    let content: C
    let height: CGFloat
    @ObservedObject var overscroll: NoopOverscroll

    var body: some View {
        content.scaleEffect((height + overscroll.pull) / height, anchor: .bottom)
    }
}

final class NoopScrollMemory {
    var offsets: [String: CGFloat] = [:]
}

private struct NoopScrollKeyKey: EnvironmentKey { static let defaultValue: String? = nil }
private struct NoopScrollMemoryKey: EnvironmentKey { static let defaultValue: NoopScrollMemory? = nil }

extension EnvironmentValues {
    var noopScrollKey: String? {
        get { self[NoopScrollKeyKey.self] }
        set { self[NoopScrollKeyKey.self] = newValue }
    }
    var noopScrollMemory: NoopScrollMemory? {
        get { self[NoopScrollMemoryKey.self] }
        set { self[NoopScrollMemoryKey.self] = newValue }
    }
}

private struct NoopScrollRestore: ViewModifier {
    let enabled: Bool
    @Environment(\.noopScrollKey) private var key
    @Environment(\.noopScrollMemory) private var memory

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), enabled, let key, let memory {
            NoopScrollRestoreBody(content: content, key: key, memory: memory)
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct NoopScrollRestoreBody<C: View>: View {
    let content: C
    let key: String
    let memory: NoopScrollMemory
    @State private var position = ScrollPosition(edge: .top)

    @State private var pending: CGFloat?

    init(content: C, key: String, memory: NoopScrollMemory) {
        self.content = content
        self.key = key
        self.memory = memory
        let saved = memory.offsets[key] ?? 0
        _pending = State(initialValue: saved > 1 ? saved : nil)

        _position = State(initialValue: saved > 1 ? ScrollPosition(y: saved) : ScrollPosition(edge: .top))
    }

    var body: some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y + $0.contentInsets.top }) { _, y in
                if let target = pending {

                    guard abs(y - target) < 2 else { return }
                    pending = nil
                }
                memory.offsets[key] = y
            }
            .onAppear {
                guard let target = pending else { return }
                DispatchQueue.main.async { position.scrollTo(y: target) }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { pending = nil }
            }
    }
}

struct NoopScreenHeader<Trailing: View>: View {
    let eyebrow: String
    let title: String

    var tabRoot = false

    var eyebrowAction: (label: String, action: () -> Void)? = nil
    @ViewBuilder var trailing: Trailing

    init(_ title: String, eyebrow: String, tabRoot: Bool = false,
         eyebrowAction: (label: String, action: () -> Void)? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.eyebrow = eyebrow
        self.tabRoot = tabRoot
        self.eyebrowAction = eyebrowAction
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: tabRoot ? 2 : 4) {

                if !tabRoot { eyebrowText }
                Text(title.noopLocalized)
                    .font(tabRoot ? NoopHTMLFont.outfit(NoopType.title3, weight: .medium) : NoopHTMLFont.outfit(23, weight: .regular))
                    .tracking(tabRoot ? -0.4 : -0.45)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
                if tabRoot { eyebrowText }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.top, 2)
        .padding(.bottom, 16)
    }
}

extension NoopScreenHeader {
    @ViewBuilder
    fileprivate var eyebrowText: some View {
        let text = Text(eyebrow.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.footnote))
            .foregroundStyle(NoopHTMLColor.copy)
        if let eyebrowAction {
            Button(action: eyebrowAction.action) { text.noopHitTarget() }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityLabel(eyebrow.noopLocalized)
                .accessibilityHint(eyebrowAction.label)
        } else {
            text
        }
    }
}

extension NoopScreenHeader where Trailing == EmptyView {
    init(_ title: String, eyebrow: String) {
        self.init(title, eyebrow: eyebrow) { EmptyView() }
    }
}

struct NoopBackHeader: View {
    let label: String

    var title: String? = nil
    let action: () -> Void

    @Environment(\.noopBackLabel) private var realBackLabel

    var body: some View {
        HStack(spacing: 12) {
            NoopBackButton(label: "Back to \(realBackLabel ?? label)", action: action)
            NoopBackTitle(title ?? label, named: title != nil)
            Spacer()
        }
        .padding(.top, 2)
        .padding(.bottom, 14)
    }
}

struct NoopBatteryChip: View {

    var percent: Int?

    var bare = false

    var syncing = false

    var charging = false
    var action: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLow: Bool { !charging && (percent.map { $0 <= 20 } ?? false) }
    private var fillFraction: CGFloat {
        CGFloat(max(0, min(100, percent ?? 0))) / 100
    }
    private var tint: Color {
        if charging { return NoopHTMLColor.green }
        guard let percent else { return NoopHTMLColor.blueLight }
        if percent <= 10 { return NoopHTMLColor.amber }
        if percent <= 20 { return NoopHTMLColor.warm }
        return NoopHTMLColor.blueLight
    }

    var body: some View {
        Button {
            action?()
        } label: {
            HStack(spacing: 7) {

                let k: CGFloat = bare ? 1.23 : 1
                let outline = isLow ? tint : NoopHTMLColor.ink.opacity(bare ? 0.6 : 0.4)
                HStack(spacing: 2 * k) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3.4 * k, style: .continuous)
                            .strokeBorder(outline, lineWidth: bare ? 1.2 : 1)
                            .frame(width: 21 * k, height: 11 * k)
                        RoundedRectangle(cornerRadius: 2.2 * k, style: .continuous)
                            .fill(tint)
                            .frame(width: 18.6 * k * fillFraction, height: 8.6 * k)
                            .overlay { if charging && !reduceMotion { NoopChargeSweep() } }
                            .clipShape(RoundedRectangle(cornerRadius: 2.2 * k, style: .continuous))
                            .offset(x: 1.2 * k)
                        if charging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 7.5 * k, weight: .black))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.35), radius: 0.6)
                                .frame(width: 21 * k, height: 11 * k)
                                .transition(.scale(scale: 0.3).combined(with: .opacity))
                        }
                    }
                    .noopAnimation(NoopMotion.dock, value: charging)
                    .noopAnimation(NoopMotion.driftLonger, value: fillFraction)
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 1.5,
                        topTrailingRadius: 1.5
                    )
                    .fill(outline)
                    .frame(width: 1.6 * k, height: 4.4 * k)
                }
                Text(percent.map { "\($0)%" } ?? "\u{2014}")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .tracking(-0.12)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(percent ?? 0)))
                    .noopAnimation(.smooth(duration: 0.5), value: percent)
                    .foregroundStyle(isLow ? tint : NoopHTMLColor.inkSoft)
            }
            .padding(.horizontal, 11)
            .frame(height: NoopControlSize.small.height)
            .background(
                isLow ? NoopHTMLColor.warm.opacity(0.12) : Color.white.opacity(bare ? 0 : 0.06),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    isLow ? NoopHTMLColor.warm.opacity(0.34) : Color.white.opacity(bare ? 0 : 0.10),
                    lineWidth: 0.5
                )
            )
            .overlay { if syncing { NoopSyncTrace() } }
            .noopAnimation(.easeInOut(duration: 0.3), value: syncing)
        }
        .buttonStyle(NoopPlainHitStyle())
        .accessibilityValue(charging ? "charging" : syncing ? "syncing" : "")
    }
}

struct NoopChargeSweep: View {
    var body: some View {
        NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2

            let x = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            GeometryReader { geo in
                let band = max(8, geo.size.width * 0.7)
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.75), .white.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: band)
                    .offset(x: -band + (geo.size.width + band) * x)
                    .blendMode(.plusLighter)
            }
        }
        .allowsHitTesting(false)
    }
}

struct NoopSyncTrace: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1), h = max(geo.size.height, 1)
            let perimeter = 2 * (w - h) + .pi * h
            let length = perimeter * 0.22
            if reduceMotion {
                Capsule().stroke(NoopHTMLColor.green.opacity(0.7), lineWidth: 1.4)
            } else {
                NoopAnimatedTimeline() { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let phase = CGFloat(t.truncatingRemainder(dividingBy: 1.6) / 1.6) * perimeter
                    Capsule()
                        .stroke(NoopHTMLColor.green,
                                style: StrokeStyle(lineWidth: 1.6, lineCap: .round,
                                                   dash: [length, perimeter - length], dashPhase: -phase))
                        .shadow(color: NoopHTMLColor.green.opacity(0.6), radius: 3)
                }
            }
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

enum NoopSettingsColor {
    static let card = Color(hex: 0x1C1C1E)
    static let secondary = Color(hex: 0x98989F)
    static let chevron = Color(hex: 0x636366)
    static let selected = Color(hex: 0x636366)
    static let track = Color(hex: 0x2C2C2E)
    static let on = Color(hex: 0x34C759)

    static let note = Color(hex: 0x7F8A85)

    static let gate = Color(hex: 0x8B92AE)

    static let destructive = Color(hex: 0xFF453A)

    static let tileBlue = Color(hex: 0x0A84FF)
    static let tileGreen = Color(hex: 0x30D158)
}

enum NoopSettingsRow {
    static let minHeight: CGFloat = 52
    static let verticalPadding: CGFloat = 10
    static let tile: CGFloat = 29

    static let spacing: CGFloat = 13

    static let cardRadius: CGFloat = 22

    static let separatorInset: CGFloat = tile + 13
}

struct NoopSettingsTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 29

    var asset: String? = nil

    static let biscuitFace = "noop.biscuit.face"

    var body: some View {
        glyph
            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.88), tint], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .noopSettingsTileGround(size: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var glyph: some View {
        if symbol == Self.biscuitFace {

            BiscuitStillView(framing: .head, eyes: NoopBiscuitStyle.shared.eyes).frame(width: size * 0.84, height: size * 0.84)
        } else if let asset {
            Image(asset).resizable().scaledToFit().frame(width: size * 0.62, height: size * 0.62)
        } else {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: size * 0.58, weight: .medium))
        }
    }
}

extension View {

    func noopSettingsTileGround(size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        return background(shape.fill(LinearGradient(colors: [Color(hex: 0x303032), Color(hex: 0x0E0E10)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
    }
}

struct NoopHTMLCard<Content: View>: View {
    var radius: CGFloat = 22
    var padding: CGFloat = 16
    var tint: Color? = nil
    @ViewBuilder var content: Content
    @Environment(\.noopSettingsSurface) private var settingsSurface

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: settingsSurface ? 26 : radius, style: .continuous)
                    .fill(tint?.opacity(0.09) ?? (settingsSurface ? NoopSettingsColor.card : NoopHTMLColor.card))
            )
            .overlay(
                RoundedRectangle(cornerRadius: settingsSurface ? 26 : radius, style: .continuous)
                    .strokeBorder(tint?.opacity(0.22) ?? (settingsSurface ? .clear : NoopHTMLColor.border), lineWidth: 0.5)
            )
    }
}

extension Text {
    func noopCapsTracking(_ value: CGFloat) -> Text { tracking(String.noopHasCaps ? value : 0) }
}

extension View {
    func noopCapsTracking(_ value: CGFloat) -> some View { tracking(String.noopHasCaps ? value : 0) }
}

struct NoopSectionLabel: View {
    let text: String
    var color: Color = NoopHTMLColor.muted
    @Environment(\.noopSettingsSurface) private var settingsSurface

    init(_ text: String, color: Color = NoopHTMLColor.muted) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(verbatim: settingsSurface ? text.noopLocalized : text.noopLocalized.noopCaps)
            .font(settingsSurface ? .subheadline.weight(.semibold) : NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .tracking(settingsSurface || !String.noopHasCaps ? 0 : 1.2)
            .foregroundStyle(settingsSurface ? NoopSettingsColor.secondary : color)

            .lineLimit(1)
            .layoutPriority(1)
    }
}

struct NoopChevron: View {
    var color: Color = NoopHTMLColor.chevronDim
    @Environment(\.noopSettingsSurface) private var settingsSurface

    var body: some View {
        NoopFixedChevron(direction: .right, color: settingsSurface ? NoopSettingsColor.chevron : color)
    }
}

struct NoopFixedChevron: View {
    enum Direction { case left, right }
    let direction: Direction
    let color: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            if direction == .left {
                path.move(to: CGPoint(x: 8.2, y: 2.2))
                path.addLine(to: CGPoint(x: 3.2, y: 7))
                path.addLine(to: CGPoint(x: 8.2, y: 11.8))
            } else {
                path.move(to: CGPoint(x: 3.8, y: 2.2))
                path.addLine(to: CGPoint(x: 8.8, y: 7))
                path.addLine(to: CGPoint(x: 3.8, y: 11.8))
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 12, height: 14)
    }
}

struct NoopIconDisc: View {
    let symbol: String
    var color: Color = NoopHTMLColor.blue
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .medium))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.11), in: Circle())
            .overlay(Circle().stroke(color.opacity(0.22), lineWidth: 0.5))
    }
}

struct NoopHTMLRow: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var tint: Color = NoopHTMLColor.blue
    var value: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                if let symbol { NoopIconDisc(symbol: symbol, color: tint, size: 36) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .multilineTextAlignment(.leading)
                    if let detail {
                        Text(detail.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .multilineTextAlignment(.leading)
                            .lineSpacing(2)
                    }
                }
                Spacer(minLength: 8)
                if let value {
                    Text(value.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                NoopChevron()
            }
            .padding(.vertical, 14)
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopPill: View {
    let text: String
    var color: Color = NoopHTMLColor.blue
    var filled = false

    var body: some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .foregroundStyle(filled ? NoopHTMLColor.blueInk : color)
            .padding(.horizontal, 11)
            .frame(minHeight: 28)
            .background(filled ? color : color.opacity(0.11), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(filled ? 0 : 0.26), lineWidth: 0.5))
    }
}

struct NoopHTMLButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet, destructive }
    let kind: Kind
    var fullWidth = false

    @Environment(\.noopAccent) private var accent

    func makeBody(configuration: Configuration) -> some View {
        let size = NoopControlSize.medium
        let foreground: Color = {
            switch kind {
            case .primary: accent.ink
            case .destructive: NoopHTMLColor.red
            case .quiet: accent.fill
            case .secondary: NoopHTMLColor.ink
            }
        }()
        let background: Color = {
            switch kind {
            case .primary: accent.fill
            case .destructive: NoopHTMLColor.red.opacity(0.12)
            case .secondary: Color.white.opacity(0.07)
            case .quiet: .clear
            }
        }()

        configuration.label
            .font(NoopHTMLFont.sans(size.text, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .quiet ? 0 : size.padding)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: size.height)
            .background(background, in: Capsule())
            .noopHitTarget()
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .noopAnimation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct NoopHTMLPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.988 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .noopAnimation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct NoopSettingsRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background {
                Rectangle()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.08 : 0))
                    .padding(.horizontal, -NoopSpace.cardPadding)
            }

            .animation(configuration.isPressed ? nil : .smooth(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {

    @ViewBuilder
    func noopRowPressStyle(settings: Bool) -> some View {
        if settings { buttonStyle(NoopSettingsRowPressStyle()) } else { buttonStyle(NoopHTMLPressStyle()) }
    }
}

struct NoopHTMLToggle: View {
    let isOn: Bool
    var color: Color = NoopHTMLColor.blue
    var action: () -> Void

    var body: some View { NoopSwitch(isOn: isOn, action: action) }
}

struct NoopSegmentedControl: View {
    let items: [String]
    let selection: String
    var action: (String) -> Void

    var body: some View {
        NoopTabs(options: items.map { ($0, $0) },
                 selection: Binding(get: { selection }, set: { action($0) }))
    }
}

struct NoopBreatheSphereArtwork: View {
    enum Treatment { case screen, icon }

    let treatment: Treatment
    let diameter: CGFloat
    var shadowBlur: CGFloat = 0
    var shadowY: CGFloat = 0
    var shadowOpacity: Double = 0

    var body: some View {
        let icon = treatment == .icon
        let center = icon ? UnitPoint(x: 0.42, y: 0.36) : UnitPoint(x: 0.38, y: 0.32)
        let farthestX = max(center.x, 1 - center.x)
        let farthestY = max(center.y, 1 - center.y)
        let farthestCorner = diameter * sqrt(farthestX * farthestX + farthestY * farthestY)

        Circle()
            .fill(
                RadialGradient(
                    stops: icon
                        ? [
                            .init(color: Color(hex: 0xE4F6FF), location: 0),
                            .init(color: NoopHTMLColor.blueLight, location: 0.50),
                            .init(color: NoopHTMLColor.blue, location: 1)
                        ]
                        : [
                            .init(color: Color(hex: 0x9FE2FB), location: 0),
                            .init(color: Color(hex: 0x2FB2F0), location: 0.55),
                            .init(color: Color(hex: 0x0A5F92), location: 1)
                        ],
                    center: center,
                    startRadius: 0,
                    endRadius: farthestCorner
                )
            )
            .frame(width: diameter, height: diameter)
            .shadow(
                color: Color(hex: 0x0B6FA8).opacity(shadowOpacity),
                radius: shadowBlur / 2,
                y: shadowY
            )
    }
}

struct NoopSveaBlobArtwork: View {
    let diameter: CGFloat

    var colors: (light: Color, body: Color, rim: Color) = (Color(hex: 0xDDE3F6), NoopHTMLColor.night, Color(hex: 0x4A56A8))

    var body: some View {
        let center = UnitPoint(x: 0.44, y: 0.38)
        let farthestX = max(center.x, 1 - center.x)
        let farthestY = max(center.y, 1 - center.y)

        NoopA4BlobShape(radii: .init(
            tlx: 0.58, tly: 0.49,
            trx: 0.42, try_: 0.55,
            brx: 0.46, bry: 0.45,
            blx: 0.54, bly: 0.51
        ))
        .fill(
            RadialGradient(
                stops: [
                    .init(color: colors.light, location: 0),
                    .init(color: colors.body, location: 0.58),
                    .init(color: colors.rim, location: 1)
                ],
                center: center,
                startRadius: 0,
                endRadius: diameter * sqrt(farthestX * farthestX + farthestY * farthestY)
            )
        )
        .frame(width: diameter, height: diameter)
    }
}

struct NoopIconTile<Mark: View>: View {
    let tint: Color
    var size: CGFloat = 30
    @ViewBuilder let mark: (Color) -> Mark
    @Environment(\.noopSettingsSurface) private var settingsSurface

    private var ink: Color {
        var white: CGFloat = 0
        UIColor(tint).getWhite(&white, alpha: nil)
        return white > 0.72 ? Color(hex: 0x0F1312) : .white
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        if settingsSurface {
            mark(tint)
                .frame(width: NoopSettingsRow.tile, height: NoopSettingsRow.tile)
                .noopSettingsTileGround(size: NoopSettingsRow.tile)
                .accessibilityHidden(true)
        } else {
        mark(ink)
            .frame(width: size, height: size)
            .background(shape.fill(LinearGradient(colors: [tint.opacity(0.82), tint], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
            .shadow(color: tint.opacity(0.22), radius: size * 0.16, y: size * 0.06)
            .accessibilityHidden(true)
        }
    }
}

extension NoopIconTile where Mark == AnyView {
    init(symbol: String, tint: Color, size: CGFloat = 30) {
        self.init(tint: tint, size: size) { ink in
            AnyView(Image(systemName: symbol).font(.system(size: size * 0.52, weight: .semibold)).foregroundStyle(ink))
        }
    }
}

enum NoopAppIconChoice: String, CaseIterable, Identifiable {

    case skies = "Skies"
    case dusk = "Dusk"
    case spooky = "Spooky"
    case titanium = "Titanium"
    case aura = "Aura"

    case volt = "Volt"

    case mono = "Mono"
    case navy = "Navy"
    case breathe = "Breathe"
    case orb = "Orb"

    case orbRose = "Rose"
    case orbMint = "Mint"
    case orbSky = "Sky"
    case ember = "Ember"
    case frost = "Frost"
    case aurora = "Aurora"

    case crema = "Crema"

    var id: String { rawValue }

    var wonWith: String? {
        switch self {
        case .ember: "icon-ember"
        case .frost: "icon-frost"
        case .aurora: "icon-aurora"
        case .crema: "icon-crema"
        default: nil
        }
    }

    var flame: NoopFlameSkin? {
        switch self {
        case .ember: .ember
        case .frost: NoopFlameSkin.named("ice")
        case .aurora: NoopFlameSkin.named("aurora")
        default: nil
        }
    }

    static func available(owned: [String]) -> [Self] {
        allCases.filter { c in c.wonWith.map(owned.contains) ?? true }
    }

    var alternateIconName: String? {
        switch self {
        case .titanium: "AppIcon-Titanium"
        case .spooky: "AppIcon-Spooky"
        case .aura: "AppIcon-Aura"
        case .volt: "AppIcon-Volt"
        case .mono: "AppIcon-Mono"
        case .crema: "AppIcon-Crema"
        case .skies: nil
        case .dusk: "AppIcon-Dusk"
        case .navy: "AppIcon-Navy"
        case .breathe: "AppIcon-Breathe"
        case .orb: "AppIcon-Orb"
        case .orbRose: "AppIcon-Rose"
        case .orbMint: "AppIcon-Mint"
        case .orbSky: "AppIcon-Sky"
        case .ember: "AppIcon-Ember"
        case .frost: "AppIcon-Frost"
        case .aurora: "AppIcon-Aurora"
        }
    }

    var detail: String {
        switch self {
        case .titanium: "Titanium · the one that matches the strap"
        case .spooky: String(localized: "Spooky · the Halloween one")
        case .aura: "Aura · on the app’s own ground with the bloom"
        case .volt: "Volt · the Aura ring in Fitness lime"
        case .mono: String(localized: "Mono · the ring in white on black, nothing else")
        case .skies: String(localized: "Skies · the weather one, the default")
        case .dusk: String(localized: "Dusk · the Aura ring in Sleep violet")
        case .navy: "Navy · the blue alternate you already had"
        case .breathe: "Breathe · the today orb, caught mid-breath"
        case .orb: "Orb · Svea, rendered from the app’s own drawing"
        case .orbRose: "Rose · Svea’s orb in the You pink"
        case .orbMint: "Mint · Svea’s orb in Aura’s green"
        case .orbSky: "Sky · Svea’s orb in Aura blue"
        case .ember: "Ember · won from a chest"
        case .frost: "Frost · won from a chest"
        case .aurora: "Aurora · won from a chest"
        case .crema: String(localized: "Crema · for supporters")
        }
    }

    static var current: Self {
        switch UIApplication.shared.alternateIconName {
        case "AppIcon-Aura": .aura
        case "AppIcon-Volt": .volt
        case "AppIcon-Mono": .mono
        case "AppIcon-Dusk": .dusk
        case "AppIcon-Spooky": .spooky
        case "AppIcon-Titanium": .titanium
        case "AppIcon-Navy": .navy
        case "AppIcon-Breathe": .breathe
        case "AppIcon-Orb": .orb
        case "AppIcon-Rose": .orbRose
        case "AppIcon-Mint": .orbMint
        case "AppIcon-Sky": .orbSky
        case "AppIcon-Ember": .ember
        case "AppIcon-Frost": .frost
        case "AppIcon-Aurora": .aurora
        case "AppIcon-Crema": .crema
        default: .skies
        }
    }
}

enum NoopAppIconAppearance: CaseIterable {
    case standard
    case dark

    var exportSuffix: String {
        switch self {
        case .standard: ""
        case .dark: "-Dark"
        }
    }
}

struct NoopAppIconArtwork: View {
    let choice: NoopAppIconChoice
    var appearance: NoopAppIconAppearance = .standard

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                ground(size)
                switch choice {
                case .spooky:
                    Image("IconSpooky").resizable().scaledToFill()
                case .skies:
                    Image("IconSkies").resizable().scaledToFill()
                case .titanium, .aura, .volt, .dusk, .mono, .crema:
                    instrument(size)
                case .navy:
                    if appearance == .dark {
                        instrument(size)
                    } else {
                        Image("NavyTitanium")
                            .resizable()
                            .interpolation(.high)
                            .frame(width: size, height: size)
                    }
                case .breathe:
                    breathingOrb(size)
                case .orb, .orbRose, .orbMint, .orbSky:
                    sveaOrb(size)
                case .ember, .frost, .aurora:
                    NoopTierFlame(skin: choice.flame ?? .ember, size: size * 0.62)
                }
            }
            .frame(width: size, height: size)
            .clipped()
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func ground(_ size: CGFloat) -> some View {
        if appearance == .dark {

            Color.clear
        } else {
            switch choice {
            case .spooky, .mono, .skies:
                Color.black
            case .titanium:
                NoopCSSLinearGradient(
                    stops: [
                        .init(color: Color(hex: 0xE7E3DA), location: 0),
                        .init(color: Color(hex: 0xC2BCB0), location: 0.38),
                        .init(color: Color(hex: 0xDAD5CA), location: 0.58),
                        .init(color: Color(hex: 0xA49E92), location: 1)
                    ],
                    degrees: 147
                )
            case .aura:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.40, y: 0.34),
                    stops: [
                        .init(color: Color(hex: 0x1D2E38), location: 0),
                        .init(color: Color(hex: 0x0C1216), location: 0.46),
                        .init(color: Color(hex: 0x060808), location: 1)
                    ]
                )
            case .volt:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.40, y: 0.34),
                    stops: [
                        .init(color: Color(hex: 0x252D16), location: 0),
                        .init(color: Color(hex: 0x10130B), location: 0.46),
                        .init(color: Color(hex: 0x070806), location: 1)
                    ]
                )
            case .crema:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.40, y: 0.34),
                    stops: [
                        .init(color: Color(hex: 0x3A2618), location: 0),
                        .init(color: Color(hex: 0x1A110A), location: 0.46),
                        .init(color: Color(hex: 0x0A0705), location: 1)
                    ]
                )
            case .dusk:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.40, y: 0.34),
                    stops: [
                        .init(color: Color(hex: 0x22243C), location: 0),
                        .init(color: Color(hex: 0x0E0F1A), location: 0.46),
                        .init(color: Color(hex: 0x06070A), location: 1)
                    ]
                )
            case .navy:
                Color.clear
            case .breathe:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.44, y: 0.36),
                    stops: [
                        .init(color: Color(hex: 0x0E2430), location: 0),
                        .init(color: Color(hex: 0x071016), location: 0.52),
                        .init(color: Color(hex: 0x04080B), location: 1)
                    ]
                )
            case .orb, .orbRose, .orbMint, .orbSky:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.44, y: 0.36),
                    stops: [
                        .init(color: Color(hex: 0x161B28), location: 0),
                        .init(color: Color(hex: 0x0A0C12), location: 0.52),
                        .init(color: Color(hex: 0x06070A), location: 1)
                    ]
                )
            case .ember, .frost, .aurora:
                iconRadial(
                    size: size,
                    center: UnitPoint(x: 0.5, y: 0.52),
                    stops: [
                        .init(color: (choice.flame?.glow ?? .white).opacity(0.28), location: 0),
                        .init(color: Color(hex: 0x0F1312), location: 0.62),
                        .init(color: Color(hex: 0x070909), location: 1)
                    ]
                )
            }
        }
    }

    private func iconRadial(size: CGFloat, center: UnitPoint, stops: [Gradient.Stop]) -> some View {
        let farthestX = max(center.x, 1 - center.x)
        let farthestY = max(center.y, 1 - center.y)
        return Rectangle()
            .fill(
                RadialGradient(
                    stops: stops,
                    center: center,
                    startRadius: 0,
                    endRadius: size * sqrt(farthestX * farthestX + farthestY * farthestY)
                )
            )
            .frame(width: size, height: size)
    }

    private func instrument(_ size: CGFloat) -> some View {
        let glowColor: Color? = switch choice {
        case .aura: NoopHTMLColor.blue
        case .volt: NoopHTMLColor.volt
        case .dusk: NoopHTMLColor.night
        case .crema: Color(hex: 0xE3A867)
        default: nil
        }
        let glow = glowColor != nil
        return ZStack {
            NoopInstrumentArc(choice: choice, appearance: appearance)
                .frame(width: size, height: size)
                .shadow(
                    color: glow ? (glowColor ?? .clear).opacity(appearance == .dark ? 0.56 : 0.70) : .clear,
                    radius: glow ? size * 0.045 : 0
                )

            Circle()
                .fill(instrumentCoreColor)
                .frame(width: size * 0.18, height: size * 0.18)
                .shadow(
                    color: glow ? (glowColor ?? .clear).opacity(appearance == .dark ? 0.56 : 0.70) : .clear,
                    radius: glow ? size * 0.045 : 0
                )
        }
    }

    private var instrumentCoreColor: Color {
        switch (choice, appearance) {
        case (.aura, _): NoopHTMLColor.blueLight
        case (.volt, _): Color(hex: 0xE6F79A)
        case (.dusk, _): Color(hex: 0xC4CCF2)
        case (.mono, _): .white
        case (.crema, _): Color(hex: 0xF7E4C8)
        case (.navy, .dark): Color(hex: 0xE8B84B)
        case (.titanium, .dark): Color(hex: 0xDAD5CA)
        default: NoopHTMLColor.blue
        }
    }

    private func breathingOrb(_ size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: NoopHTMLColor.blue.opacity(0.50), location: 0),
                            .init(color: NoopHTMLColor.blue.opacity(0), location: 0.68),
                            .init(color: .clear, location: 1)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.66 / 2 * sqrt(2)
                    )
                )
                .frame(width: size * 0.66, height: size * 0.66)

            Circle()
                .stroke(NoopHTMLColor.blueLight, lineWidth: max(2, size * 0.055))
                .frame(width: size * 0.78, height: size * 0.78)

            NoopBreatheSphereArtwork(treatment: .icon, diameter: size * 0.40)
        }
    }

    private var orbColors: (light: Color, body: Color, rim: Color) {
        switch choice {
        case .orbRose: (Color(hex: 0xFBE4EA), NoopHTMLColor.blush, Color(hex: 0x9C3F56))
        case .orbMint: (Color(hex: 0xDDF8EA), Color(hex: 0x5FD8A0), Color(hex: 0x1E7A53))
        case .orbSky: (Color(hex: 0xE0F3FC), Color(hex: 0x4FB8EC), Color(hex: 0x0B6591))
        default: (Color(hex: 0xDDE3F6), NoopHTMLColor.night, Color(hex: 0x4A56A8))
        }
    }

    private func sveaOrb(_ size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: orbColors.body.opacity(0.42), location: 0),
                            .init(color: orbColors.body.opacity(0), location: 0.66),
                            .init(color: .clear, location: 1)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.84 / 2 * sqrt(2)
                    )
                )
                .frame(width: size * 0.84, height: size * 0.84)

            NoopSveaBlobArtwork(diameter: size * 0.50, colors: orbColors)
        }
    }
}

private struct NoopInstrumentArc: View {
    let choice: NoopAppIconChoice
    let appearance: NoopAppIconAppearance

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let stroke = side * 0.135
            let centerRadius = side * 0.39 - stroke / 2
            let dabRadius = stroke / 2
            let steps = max(240, Int(side * 1.65))
            let palette: [UInt32]
            switch (choice, appearance) {
            case (.aura, _):
                palette = [0x9BDDF8, 0x17A2E6, 0x0B6591]
            case (.volt, _):
                palette = [0xEDFBAE, 0xD2F04A, 0x6F8A16]
            case (.dusk, _):
                palette = [0xD3D9F8, 0x8B99D6, 0x46508F]
            case (.mono, _):
                palette = [0xFFFFFF, 0xFFFFFF]
            case (.crema, _):
                palette = [0xFBEBD3, 0xDDA566, 0x8C5A2C]
            case (.navy, .dark):
                palette = [0xFCEBA8, 0xE8B84B, 0xC8902F]
            case (.titanium, .dark):
                palette = [0xF4F0E6, 0xB8B0A2, 0x736E66]
            default:
                palette = [0x4A453C, 0x2A2720, 0x171510]
            }

            for index in 0...steps {
                let t = Double(index) / Double(steps)

                let degrees = 241 - 302 * t
                let radians = degrees * Double.pi / 180
                let point = CGPoint(
                    x: center.x + centerRadius * cos(radians),
                    y: center.y + centerRadius * sin(radians)
                )
                let color = interpolate(palette, t)
                context.fill(
                    Path(ellipseIn: CGRect(
                        x: point.x - dabRadius,
                        y: point.y - dabRadius,
                        width: stroke,
                        height: stroke
                    )),
                    with: .color(color)
                )
            }
        }
    }

    private func interpolate(_ colors: [UInt32], _ t: Double) -> Color {
        let segment = min(colors.count - 2, Int(t * Double(colors.count - 1)))
        let local = t * Double(colors.count - 1) - Double(segment)
        func channel(_ hex: UInt32, _ shift: UInt32) -> Double {
            Double((hex >> shift) & 0xff) / 255
        }
        let a = colors[segment]
        let b = colors[segment + 1]
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * local }
        return Color(
            .sRGB,
            red: mix(channel(a, 16), channel(b, 16)),
            green: mix(channel(a, 8), channel(b, 8)),
            blue: mix(channel(a, 0), channel(b, 0)),
            opacity: 1
        )
    }
}

#if DEBUG
@MainActor
enum NoopAppIconAssetExporter {
    static func exportIfRequested() {
        guard CommandLine.arguments.contains("--export-noop-icons") else { return }
        DispatchQueue.main.async {
            let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("NoopIconExports", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for choice in NoopAppIconChoice.allCases {
                for appearance in NoopAppIconAppearance.allCases {
                    let view = NoopAppIconArtwork(choice: choice, appearance: appearance)
                        .frame(width: 1024, height: 1024)
                        .environment(\.colorScheme, appearance == .dark ? .dark : .light)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 1
                    renderer.isOpaque = appearance == .standard
                    renderer.proposedSize = ProposedViewSize(width: 1024, height: 1024)
                    guard let data = renderer.uiImage?.pngData() else { continue }
                    let name = "AppIcon-\(choice.rawValue)\(appearance.exportSuffix)-1024.png"
                    try? data.write(to: directory.appendingPathComponent(name), options: .atomic)
                }
            }
        }
    }
}
#endif

struct NoopProgressBar: View {
    var progress: Double
    var color: Color = NoopHTMLColor.blue
    var height: CGFloat = 7
    var trackOpacity: Double = 0.06

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(trackOpacity))
                Capsule().fill(color).frame(width: geo.size.width * max(0, min(1, progress)))
            }
        }
        .frame(height: height)
    }
}

struct NoopBackdropBlur: UIViewRepresentable {
    let style: UIBlurEffect.Style
    let intensity: CGFloat

    final class Coordinator {
        var animator: UIViewPropertyAnimator?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: nil)

        if context.environment.accessibilityReduceTransparency {
            view.backgroundColor = UIColor(white: 0, alpha: 0.3)
            return view
        }
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) {
            view.effect = UIBlurEffect(style: style)
        }
        animator.fractionComplete = min(max(intensity, 0), 1)
        context.coordinator.animator = animator
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        context.coordinator.animator?.fractionComplete = min(max(intensity, 0), 1)
    }

    static func dismantleUIView(_ view: UIVisualEffectView, coordinator: Coordinator) {
        coordinator.animator?.stopAnimation(true)
        coordinator.animator = nil
    }
}

struct NoopBottomSheet<Content: View>: View {
    let title: String
    let dismiss: () -> Void
    let showsDone: Bool
    @ViewBuilder var content: Content

    init(
        title: String,
        dismiss: @escaping () -> Void,
        showsDone: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.dismiss = dismiss
        self.showsDone = showsDone
        self.content = content()
    }

    var body: some View {
        GeometryReader { proxy in
            let viewportWidth = proxy.size.width
            ZStack(alignment: .bottom) {
                NoopBackdropBlur(style: .regular, intensity: 0.18)
                Color(hex: 0x040605, alpha: 0.66)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: dismiss)

                VStack(spacing: 16) {
                    NoopSheetGrabber()
                        .padding(.top, 10)
                    HStack {
                        Text(title.noopLocalized)
                            .font(NoopHTMLFont.sheetTitle)
                            .foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                        if showsDone {
                            Button("Done", action: dismiss)
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.blue)
                        }
                    }
                    content
                }
                .frame(width: max(0, viewportWidth - 40))
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .background(NoopHTMLColor.card, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                        .stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.6), radius: 22, y: -8)
                .noopDragToDismiss(dismiss)
            }
            .frame(width: viewportWidth, height: proxy.size.height)
        }

        .ignoresSafeArea(.container, edges: .all)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct NoopPlainHitStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
    }
}

private struct NoopDragToDismiss: ViewModifier {
    let dismiss: () -> Void
    @State private var drag: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(y: drag)
            .gesture(
                DragGesture(minimumDistance: 8, coordinateSpace: .global)
                    .onChanged { value in
                        let dy = value.translation.height

                        drag = dy > 0 ? dy : -sqrt(-dy) * 2
                    }
                    .onEnded { value in
                        if value.translation.height > 110 || value.predictedEndTranslation.height > 260 {
                            noopWithAnimation(.timingCurve(0.22, 0.61, 0.36, 1, duration: 0.24)) { drag = 900 }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                dismiss()
                                drag = 0
                            }
                        } else {
                            noopWithAnimation(NoopMotion.pop) { drag = 0 }
                        }
                    }
            )
    }
}

struct NoopSheetGrabber: View {
    var body: some View { EmptyView() }
}

@MainActor
final class NoopSheetCover {
    static let shared = NoopSheetCover()
    private var count = 0
    private var pending: Task<Void, Never>?

    func opened() {
        count += 1
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, self.count > 0 else { return }
            NoopMotionState.shared.setSheetCovered(true)
        }
    }
    func closed() {
        count = max(0, count - 1)
        if count == 0 { pending?.cancel(); NoopMotionState.shared.setSheetCovered(false) }
    }
}

private struct NoopSheetStyle: ViewModifier {
    let detents: Set<PresentationDetent>
    @Environment(\.noopAccent) private var accent

    func body(content: Content) -> some View {
        content
            .presentationDetents(detents)
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(32)

            .presentationBackground {

                NoopFrostedSheetFill(tint: accent.fill)
            }
            .environment(\.noopInSheet, true)
            .presentationContentInteraction(.scrolls)

            .environment(\.noopTabBarCover, 0)

            .environment(\.noopPageHidden, false)
            .environment(\.noopOnSheet, true)
            .onAppear { if detents.contains(.large) { NoopSheetCover.shared.opened() } }
            .onDisappear { if detents.contains(.large) { NoopSheetCover.shared.closed() } }

            .noopToastHost(bottom: 24)
            .modifier(NoopSheetStackHost())
    }
}

private struct NoopShellZoomKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

extension EnvironmentValues {

    var noopShellZoom: Namespace.ID? {
        get { self[NoopShellZoomKey.self] }
        set { self[NoopShellZoomKey.self] = newValue }
    }
}

extension View {

    func noopShellZoomSource(_ id: String) -> some View { modifier(NoopShellZoomSource(id: id)) }
}

private struct NoopShellZoomSource: ViewModifier {
    let id: String
    @Environment(\.noopShellZoom) private var zoom

    @ViewBuilder func body(content: Content) -> some View {
        if let zoom { content.zoomSource(id: id, namespace: zoom) } else { content }
    }
}

final class NoopPushOriginBox { var frame: CGRect = .zero }

extension View {

    func noopTracksFrame(_ box: NoopPushOriginBox) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
    }
}

struct NoopOriginCard<Content: View>: View {
    let navigation: NoopNavigation
    @ViewBuilder let content: (_ open: @escaping (NoopRoute) -> Void) -> Content
    @State private var box = NoopPushOriginBox()

    var body: some View {
        content { route in
            navigation.pushOriginFrame = box.frame
            navigation.push(route)
        }
        .noopTracksFrame(box)
    }
}

private struct NoopInSheetKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {

    var noopInSheet: Bool {
        get { self[NoopInSheetKey.self] }
        set { self[NoopInSheetKey.self] = newValue }
    }
}

struct NoopCanvasFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        (environment.noopInSheet ? Color.clear : NoopHTMLColor.canvas).resolve(in: environment)
    }
}

extension View {

    func noopSheetEntrance(_ index: Int = 0) -> some View { modifier(NoopSheetEntrance(index: index)) }
}

private struct NoopSheetEntrance: ViewModifier {
    let index: Int
    @Environment(\.noopInSheet) private var inSheet
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(!inSheet || shown ? 1 : 0)
            .offset(y: !inSheet || shown || reduceMotion ? 0 : 12)
            .onAppear {
                guard inSheet, !shown else { return }
                withAnimation(NoopMotion.settle.delay(0.04 + 0.04 * Double(min(index, 4)))) { shown = true }
            }
    }
}

struct NoopSheetStackContext {
    let navigation: NoopNavigation
    let build: (NoopRoute) -> AnyView
}

private struct NoopSheetStackKey: EnvironmentKey { static let defaultValue: NoopSheetStackContext? = nil }
private struct NoopSheetLevelKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    var noopSheetStack: NoopSheetStackContext? {
        get { self[NoopSheetStackKey.self] }
        set { self[NoopSheetStackKey.self] = newValue }
    }

    var noopSheetLevel: Int {
        get { self[NoopSheetLevelKey.self] }
        set { self[NoopSheetLevelKey.self] = newValue }
    }
}

private struct NoopSheetStackHost: ViewModifier {
    @Environment(\.noopSheetStack) private var stack
    @Environment(\.noopSheetLevel) private var level

    func body(content: Content) -> some View {
        if let stack {
            content.modifier(NoopSheetStackLayer(navigation: stack.navigation, build: stack.build, level: level))
        } else {
            content
        }
    }
}

private struct NoopSheetStackLayer: ViewModifier {
    var navigation: NoopNavigation
    let build: (NoopRoute) -> AnyView
    let level: Int

    func body(content: Content) -> some View {
        content

            .environment(\.noopSheetLevel, level + 1)
            .onAppear { navigation.sheetOpened(level: level) }
            .onDisappear { navigation.sheetClosed(level: level) }
            .sheet(item: Binding(get: { navigation.stackedSheets.first { $0.parentLevel == level } },
                                 set: { if $0 == nil, let top = navigation.stackedSheets.first(where: { $0.parentLevel == level }) {
                                     navigation.closeStackedSheet(top.id)
                                 } })) { entry in
                build(entry.route)
                    .environment(\.noopSheetLevel, level + 1)
            }
    }
}

struct NoopFrostedSheetFill: View {
    let tint: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                NoopHTMLColor.canvas
            } else if #available(iOS 26.0, *) {

                Color.clear.glassEffect(.clear.tint(.black.opacity(0.35)), in: Rectangle())
            } else {
                Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
                NoopHTMLColor.canvas.opacity(0.15)
            }
            if let tint {
                LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.07)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

private struct NoopFloatingSheetStyle: ViewModifier {
    let height: CGFloat
    @State private var measured: CGFloat?

    func body(content: Content) -> some View {
        content
            .padding(.top, 6)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured = $0 }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .presentationDetents([.height(measured ?? height)])
            .presentationDragIndicator(.hidden)
            .presentationBackground { NoopFrostedSheetFill(tint: nil) }
            .presentationContentInteraction(.scrolls)

            .environment(\.noopTabBarCover, 0)
            .modifier(NoopSheetStackHost())
    }
}

extension View {
    func noopFloatingSheet(height: CGFloat) -> some View {
        modifier(NoopFloatingSheetStyle(height: height))
    }

    func noopSheet(_ detents: Set<PresentationDetent> = [.large]) -> some View {
        modifier(NoopSheetStyle(detents: detents))
    }

    func noopDragToDismiss(_ dismiss: @escaping () -> Void) -> some View {
        modifier(NoopDragToDismiss(dismiss: dismiss))
    }
}
