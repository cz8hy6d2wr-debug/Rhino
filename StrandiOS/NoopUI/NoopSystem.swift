#if os(iOS)
import SwiftUI
import UIKit
import StrandDesign

enum NoopType {

    static let eyebrow: CGFloat = 12

    static let caption: CGFloat = 14

    static let footnote: CGFloat = 15

    static let subhead: CGFloat = 17

    static let body: CGFloat = 18

    static let title3: CGFloat = 24

    static let title2: CGFloat = 30

    static let title1: CGFloat = 36

    static let display: CGFloat = 84
}

enum NoopSpace {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    static let gutter: CGFloat = 20

    static let cardPadding: CGFloat = m

    static let cardGap: CGFloat = s

    static let sectionGap: CGFloat = xl

    static let headerToCard: CGFloat = xs

    static let rowGap: CGFloat = s
}

@discardableResult
func noopWithAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : animation, body)
}

@discardableResult
func noopWithAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result,
                               completion: @escaping () -> Void) rethrows -> Result {
    try withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : animation, body, completion: completion)
}

extension View {

    func noopPressableCard(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { self }.buttonStyle(NoopHTMLPressStyle())
    }

    func noopAnimation<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(NoopReduceMotionAnimation(animation: animation, value: value))
    }
}

private struct NoopReduceMotionAnimation<V: Equatable>: ViewModifier {
    let animation: Animation?
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noopPageHidden) private var pageHidden

    func body(content: Content) -> some View {

        content.animation(reduceMotion || pageHidden ? nil : animation, value: value)
    }
}

enum NoopRadius {

    static let control: CGFloat = 12

    static let button: CGFloat = 16

    static let card: CGFloat = 20

    static let panel: CGFloat = 22
}

enum NoopControlSize {

    case small

    case medium

    case large

    var height: CGFloat { switch self { case .small: 34; case .medium: 44; case .large: 52 } }
    var text: CGFloat { switch self { case .small: NoopType.footnote; case .medium, .large: NoopType.subhead } }
    var icon: CGFloat { switch self { case .small: 15; case .medium: 16; case .large: 17 } }
    var padding: CGFloat { switch self { case .small: 12; case .medium: 16; case .large: 20 } }
}

struct NoopAccent {
    let fill: Color

    let ink: Color

    init(fill: Color, ink: Color = NoopHTMLColor.canvas) {
        self.fill = fill
        self.ink = ink
    }

    static let blue = NoopAccent(fill: NoopHTMLColor.blue, ink: NoopHTMLColor.blueInk)
    static let volt = NoopAccent(fill: NoopHTMLColor.volt, ink: NoopHTMLColor.voltInk)
    static let aqua = NoopAccent(fill: NoopHTMLColor.aqua, ink: NoopHTMLColor.aquaInk)
    static let test = NoopAccent(fill: NoopHTMLColor.test, ink: NoopHTMLColor.testInk)

    static func of(_ color: Color) -> NoopAccent {
        if color == NoopHTMLColor.volt { return .volt }
        if color == NoopHTMLColor.aqua { return .aqua }
        if color == NoopHTMLColor.blue { return .blue }
        return NoopAccent(fill: color)
    }
}

extension View {
    func noopTestCard() -> some View {
        padding(NoopSpace.m)
            .background(NoopHTMLColor.test.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(NoopHTMLColor.test.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .environment(\.noopAccent, .test)
    }
}

struct NoopTestBadge: View {
    var body: some View {
        Label("Test", systemImage: "flask.fill")
            .labelStyle(.titleAndIcon)
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.test)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(NoopHTMLColor.test.opacity(0.14), in: Capsule())
    }
}

private struct NoopAccentKey: EnvironmentKey { static let defaultValue = NoopAccent.blue }

extension EnvironmentValues {
    var noopAccent: NoopAccent {
        get { self[NoopAccentKey.self] }
        set { self[NoopAccentKey.self] = newValue }
    }
}

extension View {

    func noopHitTarget() -> some View {
        background {
            Color.clear
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .contentShape(Rectangle())
    }
}

struct NoopActionButton: View {
    enum Variant { case primary, secondary, plain, destructive }

    let title: String
    var systemImage: String? = nil
    var variant: Variant = .primary
    var size: NoopControlSize = .large
    var fullWidth = true
    var enabled = true
    let action: () -> Void

    @Environment(\.noopAccent) private var accent

    var body: some View {
        Button(action: action) {
            HStack(spacing: NoopSpace.xs) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: size.icon, weight: .semibold)) }
                Text(title.noopLocalized).font(NoopHTMLFont.sans(size.text, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, variant == .plain ? 0 : size.padding)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: size.height)
            .background(background, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(variant == .secondary || variant == .destructive ? Color.white.opacity(0.08) : .clear,
                              lineWidth: 0.5))
            .noopHitTarget()
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!enabled)

        .opacity(enabled || variant == .primary ? 1 : 0.45)
        .noopAnimation(NoopMotion.arrive, value: enabled)
    }

    private var radius: CGFloat { switch size { case .large: size.height / 2; case .medium: 15; case .small: size.height / 2 } }

    private var foreground: Color {
        switch variant {
        case .primary: enabled ? accent.ink : NoopHTMLColor.ink
        case .secondary: NoopHTMLColor.ink
        case .plain: accent.fill
        case .destructive: NoopHTMLColor.red
        }
    }

    private var background: Color {
        switch variant {
        case .primary: enabled ? accent.fill : Color.white.opacity(0.22)
        case .secondary, .destructive: Color.white.opacity(0.07)
        case .plain: .clear
        }
    }
}

struct NoopIconButton: View {
    let systemImage: String
    var size: NoopControlSize = .medium
    var label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            NoopIconDiscShape(size: size) {
                Image(systemName: systemImage).font(.system(size: size.icon, weight: .semibold))
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(label.noopLocalized)
    }
}

struct NoopCloseButton: View {
    var label = "Close"
    let action: () -> Void

    static let side: CGFloat = 42

    var body: some View {
        NoopGlassDisc(symbol: "xmark", label: label, action: action)
    }
}

struct NoopHeaderButton<Glyph: View>: View {
    let label: String
    let action: () -> Void
    @ViewBuilder var glyph: Glyph

    static var side: CGFloat { NoopCloseButton.side }
    static var icon: CGFloat { 17 }

    var body: some View {
        Button(action: action) {
            glyph
                .foregroundStyle(NoopHTMLColor.ink)
                .frame(width: Self.side, height: Self.side)
                .modifier(NoopHeaderGlass(shape: Circle()))
                .noopHitTarget()
        }
        .buttonStyle(NoopPlainHitStyle())
        .accessibilityLabel(label.noopLocalized)
    }
}

struct NoopHeaderGlass<S: Shape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(Color.white.opacity(0.13), in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.10), lineWidth: 0.5))
        }
    }
}

struct NoopGlassDisc: View {
    let symbol: String
    let label: String
    var nudge: CGFloat = 0
    var tint: Color = NoopHTMLColor.ink
    let action: () -> Void

    var body: some View {
        if #available(iOS 26.0, *) {
            Button(action: action) {
                glyph
                    .glassEffect(.regular.interactive(), in: .circle)
                    .noopHitTarget()
            }
            .buttonStyle(NoopPlainHitStyle())
            .accessibilityLabel(label.noopLocalized)
        } else {
            Button(action: action) {
                glyph
                    .background(Color.white.opacity(0.13), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                    .noopHitTarget()
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel(label.noopLocalized)
        }
    }

    private var glyph: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .offset(x: nudge)
            .frame(width: NoopCloseButton.side, height: NoopCloseButton.side)
            .contentShape(Circle())
    }
}

struct NoopBackButton: View {
    var label = "Back"
    let action: () -> Void

    var body: some View {
        NoopGlassDisc(symbol: "chevron.left", label: label, nudge: -1, action: action)
    }
}

struct NoopSheetHeader<Trailing: View>: View {
    let title: String

    var subtitle: String? = nil
    var closeLabel = "Close"
    let close: () -> Void
    @ViewBuilder var trailing: Trailing

    @State private var side: CGFloat = NoopCloseButton.side

    var body: some View {
        HStack(spacing: NoopSpace.s) {
            NoopCloseButton(label: closeLabel, action: close)
                .frame(width: side, alignment: .leading)
            VStack(spacing: 1) {
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sheetTitle).tracking(-0.4)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .frame(maxWidth: .infinity)
            trailing
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                    side = max(NoopCloseButton.side, $0)
                }
                .frame(width: side, alignment: .trailing)
        }
        .frame(minHeight: NoopCloseButton.side)
    }
}

private struct NoopPinnedSheetHeader<Header: View>: ViewModifier {
    let inset: CGFloat
    let top: CGFloat
    let header: Header

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .safeAreaBar(edge: .top, spacing: 0) { bar }
                .modifier(NoopTopScrollEdge())
        } else {
            content.safeAreaInset(edge: .top, spacing: 0) { bar.background(NoopHTMLColor.canvas) }
        }
    }

    private var bar: some View {
        header
            .padding(.horizontal, inset)
            .padding(.top, top)
            .padding(.bottom, NoopSpace.xs)
    }
}

extension View {
    func noopSheetHeader<Header: View>(inset: CGFloat = NoopSpace.l, top: CGFloat = NoopSpace.l,
                                       @ViewBuilder _ header: () -> Header) -> some View {
        modifier(NoopPinnedSheetHeader(inset: inset, top: top, header: header()))
    }
}

extension View {

    func noopPageSheetHeader(_ title: String) -> some View {
        noopSheetHeader { NoopDismissSheetHeader(title: title) }
    }
}

private struct NoopDismissSheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NoopSheetHeader(title: title) { dismiss() }
    }
}

extension NoopSheetHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, closeLabel: String = "Close", close: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, closeLabel: closeLabel, close: close) { EmptyView() }
    }
}

struct NoopSheetAction: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(enabled ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                .padding(.horizontal, 16)
                .frame(height: NoopCloseButton.side)
                .modifier(NoopGlassCapsule())
                .noopHitTarget()
        }
        .buttonStyle(NoopPlainHitStyle())
        .disabled(!enabled)
    }
}

private struct NoopGlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(Color.white.opacity(0.13), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
        }
    }
}

struct NoopBackTitle: View {
    let text: String
    let named: Bool
    @Environment(\.noopPageTitle) private var pageTitle
    @Environment(\.noopSettingsSurface) private var settingsSurface
    init(_ text: String, named: Bool = false) {
        self.text = text
        self.named = named
    }

    var body: some View {
        Text((named ? text : (pageTitle ?? text)).noopLocalized)
            .accessibilityAddTraits(.isHeader)
            .font(settingsSurface ? .system(size: 20, weight: .semibold) : NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
            .tracking(settingsSurface ? 0 : -0.4)
            .foregroundStyle(settingsSurface ? .white : NoopHTMLColor.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.82)
    }
}

struct NoopIconDiscShape<Content: View>: View {
    var size: NoopControlSize = .medium
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .frame(width: size.height, height: size.height)
            .background(Color.white.opacity(0.06), in: Circle())
            .overlay(Circle().stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5))
            .noopHitTarget()
    }
}

struct NoopChip: View {
    let title: String
    var systemImage: String? = nil

    var dot: Color? = nil
    let isOn: Bool
    var size: NoopControlSize = .small
    let action: () -> Void

    @Environment(\.noopAccent) private var accent

    var body: some View {
        Button { noopWithAnimation(NoopMotion.swap) { action() } } label: {
            HStack(spacing: NoopSpace.xxs + 2) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                if let systemImage { Image(systemName: systemImage).font(.system(size: size.icon, weight: .semibold)) }
                Text(title.noopLocalized).font(NoopHTMLFont.sans(size.text, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(isOn ? accent.fill : NoopHTMLColor.inkSoft)
            .padding(.horizontal, size.padding + 2)
            .frame(height: size.height)
            .background(isOn ? accent.fill.opacity(0.12) : Color.white.opacity(0.07), in: Capsule())
            .overlay(Capsule().strokeBorder(isOn ? accent.fill.opacity(0.30) : Color.white.opacity(0.06), lineWidth: 0.5))
            .noopHitTarget()
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct NoopTabs<Value: Hashable>: View {
    let options: [(label: String, value: Value)]
    @Binding var selection: Value

    var disabled: Set<Value> = []

    var symbols: [Value: String] = [:]

    var tints: [Value: Color] = [:]

    var settingsTint: Color? = nil

    @Environment(\.noopAccent) private var accent

    @Environment(\.noopSettingsSurface) private var settingsSurface
    @Namespace private var pill

    var body: some View {
        HStack(spacing: settingsSurface ? 4 : NoopSpace.xxs) {
            ForEach(options, id: \.value) { option in
                let off = disabled.contains(option.value)
                let on = !off && option.value == selection
                let hue = tints[option.value] ?? accent.fill
                Button { noopWithAnimation(NoopMotion.pop) { selection = option.value } } label: {
                    Group {
                        if let symbol = symbols[option.value] {
                            Image(systemName: symbol)
                                .font(.system(size: NoopControlSize.small.icon, weight: on ? .bold : .semibold))
                                .accessibilityLabel(option.label.noopLocalized)
                        } else {
                            Text(option.label.noopLocalized)
                                .font(settingsSurface ? .subheadline.weight(on ? .semibold : .regular)
                                                      : NoopHTMLFont.sans(NoopType.footnote, weight: on ? .semibold : .regular))
                                .lineLimit(1)
                        }
                    }
                        .foregroundStyle(on ? (settingsSurface ? (settingsTint == nil ? .white : Color.black.opacity(0.82)) : hue)
                                            : (settingsSurface ? NoopSettingsColor.secondary : NoopHTMLColor.copy))
                        .frame(maxWidth: .infinity).frame(height: NoopControlSize.small.height)

                        .background {
                            if on { selectedPill(hue).matchedGeometryEffect(id: "pill", in: pill) }
                        }
                        .noopHitTarget()
                }
                .buttonStyle(NoopHTMLPressStyle())
                .disabled(off)
                .opacity(off ? 0.34 : 1)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(settingsSurface ? 3 : 4)
        .background { track }
        .sensoryFeedback(.selection, trigger: selection)
    }

    @ViewBuilder private func selectedPill(_ hue: Color) -> some View {
        if settingsSurface {
            Capsule().fill(settingsTint ?? NoopSettingsColor.selected)
        } else {
            RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                .fill(hue.opacity(0.20))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                    .strokeBorder(hue.opacity(0.42), lineWidth: 0.5))
        }
    }

    @ViewBuilder private var track: some View {
        if settingsSurface {
            Capsule().fill(NoopSettingsColor.track)
        } else {
            RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).fill(Color.white.opacity(0.05))
        }
    }
}

struct NoopSwitch: View {
    let isOn: Bool

    var label: String? = nil
    let action: () -> Void
    static let tint = NoopHTMLColor.green

    var body: some View {
        Toggle((label ?? "").noopLocalized, isOn: Binding(get: { isOn }, set: { if $0 != isOn { action() } }))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Self.tint)
            .fixedSize()
    }
}

struct NoopToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var enabled = true

    var body: some View {
        HStack(alignment: .center, spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                if let subtitle {
                    Text(subtitle.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            .contentShape(Rectangle())
            .onTapGesture { if enabled { isOn.toggle() } }
            NoopSwitch(isOn: isOn) { if enabled { isOn.toggle() } }
                .disabled(!enabled)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if enabled { isOn.toggle() } }
    }
}

struct NoopSectionHeader<Trailing: View>: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @ViewBuilder var trailing: Trailing

    @Environment(\.noopAccent) private var accent

    var body: some View {
        HStack(spacing: NoopSpace.s) {
            NoopSectionLabel(title)
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle.noopLocalized, action: action)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(accent.fill)
                    .noopHitTarget()
            }
            trailing
        }
        .frame(minHeight: 44)
    }
}

struct NoopLabeledSection<Content: View>: View {
    let title: String
    var color: Color = NoopHTMLColor.muted

    var topGap: CGFloat = NoopSpace.sectionGap
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.headerToCard) {
            NoopSectionLabel(title, color: color)
                .padding(.horizontal, 2)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(.top, topGap)
    }
}

extension View {

    func noopCardGap() -> some View { padding(.top, NoopSpace.cardGap) }

    func noopSectionGap(stacked: Bool = false) -> some View {
        padding(.top, stacked ? NoopSpace.sectionGap - NoopSpace.cardGap : NoopSpace.sectionGap)
    }
}

extension NoopSectionHeader where Trailing == EmptyView {
    init(_ title: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.init(title: title, actionTitle: actionTitle, action: action) { EmptyView() }
    }
}

enum NoopStackLook {
    static let height: CGFloat = 174
}

struct NoopStackSurface: ViewModifier {
    var tint: Color = .clear

    var on = true
    @Environment(\.noopSkyBehind) private var skyBehind
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let wash = LinearGradient(colors: [(skyBehind ? .clear : tint).opacity(0.13), .clear],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        if !on {
            content
        } else if #available(iOS 26.0, *) {

            content.glassEffect(.clear.tint(skyBehind || tint == .clear ? .black.opacity(0.22) : tint.opacity(0.2)), in: shape)
        } else {
            content.background {
                shape.fill(NoopHTMLColor.card)
                    .overlay(shape.fill(wash))
                    .overlay(shape.strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            }
        }
    }
}

struct NoopPopupGlass<S: Shape>: ViewModifier {
    let shape: S

    var tint: Color? = nil
    @Environment(\.noopAccent) private var accent
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.clear.tint((tint ?? accent.fill).opacity(0.55)).interactive(), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(NoopHTMLColor.border, lineWidth: 0.5))
        }
    }
}

extension View {
    func noopPopupGlass<S: Shape>(_ shape: S, tint: Color? = nil) -> some View {
        modifier(NoopPopupGlass(shape: shape, tint: tint))
    }
}

struct NoopDiscRow<Trailing: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var detail: String? = nil
    var detailColor: Color = NoopHTMLColor.copy
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(detailColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

extension NoopDiscRow where Trailing == EmptyView {
    init(symbol: String, tint: Color, title: String, detail: String? = nil, detailColor: Color = NoopHTMLColor.copy) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail, detailColor: detailColor) { EmptyView() }
    }
}

struct NoopDiscCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, NoopSpace.cardPadding)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(NoopHTMLColor.card))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

struct NoopDiscDivider: View {
    var body: some View { Divider().overlay(NoopHTMLColor.border).padding(.leading, 48) }
}

struct NoopCapsuleAction: View {
    let title: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(tint.opacity(0.14), in: Capsule())
                .noopHitTarget()
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopNoticeCard<Icon: View>: View {
    let tint: Color
    var eyebrow: String? = nil
    let title: String
    let message: String
    let decline: String
    let accept: String
    var enabled = true
    let onDecline: () -> Void
    let onAccept: () -> Void

    var onOpen: (() -> Void)? = nil

    @ViewBuilder let icon: () -> Icon

    @State private var arrived = false

    @Environment(\.noopReturning) private var returning

    @Environment(\.noopInStack) private var inStack

    var body: some View {
        if inStack { stackBody } else { pageBody }
    }

    private var stackBody: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                icon()
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: 24, height: 24)
                    .background(tint, in: Circle())
                    .accessibilityHidden(true)
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
            }
            Text(message.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .lineSpacing(2)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.55),
                                             .init(color: .black.opacity(message.count < 110 ? 1 : 0.2), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .contentShape(Rectangle())
                .onTapGesture { onOpen?() }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if let eyebrow {
                    Text(eyebrow.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(decline.noopLocalized, action: onDecline)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .buttonStyle(NoopHTMLPressStyle())
                    .frame(minHeight: 44)
                    .padding(.horizontal, 4)
                    .disabled(!enabled)
                Button(action: onAccept) {
                    Text(accept.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.canvas)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(tint, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .disabled(!enabled)
            }
        }

        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 12)
        .frame(maxWidth: .infinity, minHeight: NoopStackLook.height, alignment: .topLeading)
        .modifier(NoopStackSurface(tint: tint))
        .accessibilityElement(children: .contain)
    }

    private var pageBody: some View {
        let shape = RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                icon()
                    .foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: 34, height: 34)
                    .background(tint, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    if let eyebrow {
                        Text(eyebrow.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                            .noopCapsTracking(0.8)
                            .textCase(.uppercase)
                            .foregroundStyle(tint)
                    }
                    Text(title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                NoopActionButton(title: decline, variant: .secondary, size: .small, fullWidth: true, enabled: enabled, action: onDecline)
                NoopActionButton(title: accept, size: .small, fullWidth: true, enabled: enabled, action: onAccept)
                    .environment(\.noopAccent, NoopAccent.of(tint))
            }
        }
        .padding(16)
        .background(tint.opacity(0.17), in: shape)
        .background(NoopHTMLColor.card, in: shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [tint.opacity(0.85), tint.opacity(0.4)], startPoint: .top, endPoint: .bottom),
                                    lineWidth: 0.75))
        .accessibilityElement(children: .contain)
        .opacity(arrived || returning ? 1 : 0)
        .offset(y: arrived || returning ? 0 : 8)
        .onAppear { noopWithAnimation(NoopMotion.arrive) { arrived = true } }
    }
}

struct NoopSkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 12
    var radius: CGFloat = 6

    @Environment(\.noopSkeletonMask) private var isMask

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(isMask ? Color.white : NoopHTMLColor.ink.opacity(0.07))
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

private struct NoopShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    private static let period: TimeInterval = 1.6

    func body(content: Content) -> some View {
        content
            .overlay {
                if !motion.poseStill(reduceMotion) {
                    NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0) { t in
                        GeometryReader { g in
                            let phase = t.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: Self.period) / Self.period
                            let band = g.size.width * 0.6
                            LinearGradient(colors: [.clear, NoopHTMLColor.ink.opacity(0.08), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: band)
                                .offset(x: -band + phase * (g.size.width + band))
                        }
                    }
                    .mask(content.environment(\.noopSkeletonMask, true))
                    .allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Loading"))
    }
}

extension EnvironmentValues {
    @Entry var noopSkeletonMask = false

    @Entry var noopInStack = false

    @Entry var noopSkyBehind = false
}

extension View {

    func noopSkeleton() -> some View { modifier(NoopShimmer()) }
}
#endif
