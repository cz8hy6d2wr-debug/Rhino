import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public struct NoopSpecCard<Content: View>: View {
    public enum Kind {
        case standard, row, hero, list
        var radius: CGFloat {
            switch self {
            case .hero: return NoopSpecTokens.Radius.hero
            default: return NoopSpecTokens.Radius.card
            }
        }
        var insets: EdgeInsets {
            switch self {
            case .standard: return EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
            case .row:      return EdgeInsets(top: 15, leading: 16, bottom: 15, trailing: 16)
            case .hero:     return EdgeInsets(top: 20, leading: 18, bottom: 18, trailing: 18)

            case .list:     return EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)
            }
        }
    }

    private let kind: Kind
    private let tint: Color?
    private let content: Content

    public init(_ kind: Kind = .standard, tint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.tint = tint
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: kind.radius, style: .continuous)
        content
            .padding(kind.insets)
            .background(shape.fill(tint.map { NoopSpecTokens.tint($0) } ?? NoopPalette.card))
            .overlay(
                shape.strokeBorder(
                    tint.map { NoopSpecTokens.tintBorder($0) } ?? NoopPalette.cardBorder,
                    lineWidth: NoopSpecTokens.hairlineWidth
                )
            )
    }
}

public struct NoopSpecRow<Leading: View, Trailing: View>: View {
    private let label: String
    private let subline: String?
    private let isFirst: Bool
    private let minHeight: CGFloat
    private let action: (() -> Void)?
    private let leading: Leading
    private let trailing: Trailing

    public init(
        label: String,
        subline: String? = nil,
        isFirst: Bool = false,
        minHeight: CGFloat = 62,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.label = label
        self.subline = subline
        self.isFirst = isFirst
        self.minHeight = minHeight
        self.action = action
        self.leading = leading()
        self.trailing = trailing()
    }

    @Environment(\.sizeCategory) private var sizeCategory

    public var body: some View {
        let row = HStack(spacing: 12) {
            leading

            if sizeCategory.isAccessibilityCategory {
                VStack(alignment: .leading, spacing: 4) {
                    labelStack
                    trailing
                }
            } else {
                labelStack
                Spacer(minLength: 8)
                trailing
            }
        }
        .padding(.vertical, 11)
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
        .overlay(alignment: .top) {
            if !isFirst {
                Rectangle()
                    .fill(NoopSpecTokens.hairline)
                    .frame(height: NoopSpecTokens.hairlineWidth)
            }
        }

        if let action {
            Button(action: action) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }

    private var labelStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .noopText(NoopSpecType.Role.rowLabel)
                .foregroundStyle(NoopPalette.textPrimary)
            if let subline {
                Text(subline)
                    .noopText(NoopSpecType.Role.subline)
                    .foregroundStyle(NoopPalette.textQuiet)
            }
        }
    }
}

public struct NoopSpecBackChevron: View {
    public init() {}
    public var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(width: 9, height: 9)
            .overlay(alignment: .leading) {
                Path { p in
                    p.move(to: CGPoint(x: 9, y: 0))
                    p.addLine(to: CGPoint(x: 0, y: 4.5))
                    p.addLine(to: CGPoint(x: 9, y: 9))
                }
                .stroke(NoopPalette.textPrimary, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .frame(width: 9, height: 9)
            }
            .offset(x: -2)
            .allowsHitTesting(false)
    }
}

public struct NoopSpecHeader: View {
    private let parent: String
    private let onBack: () -> Void

    public init(parent: String, onBack: @escaping () -> Void) {
        self.parent = parent
        self.onBack = onBack
    }

    public var body: some View {
        HStack(spacing: NoopSpecTokens.headerGap) {
            Button(action: onBack) {
                Circle()
                    .fill(NoopPalette.controlFill)
                    .overlay(Circle().strokeBorder(NoopSpecTokens.controlBorder, lineWidth: NoopSpecTokens.hairlineWidth))
                    .frame(width: 34, height: 34)
                    .overlay { NoopSpecBackChevron() }

                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            .accessibilityValue(parent)

            .padding(.horizontal, -5)

            Text(parent)
                .noopText(NoopSpecType.Role.rowLabel)
                .foregroundStyle(NoopPalette.textSecondary)

            Spacer(minLength: 0)
        }
        .padding(NoopSpecTokens.headerInsets)
    }
}

public struct NoopSpecToggle: View {
    @Binding private var isOn: Bool
    private let hue: Color

    public init(isOn: Binding<Bool>, hue: Color = NoopPalette.accent) {
        self._isOn = isOn
        self.hue = hue
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(isOn ? hue : NoopPalette.track)
            .animation(NoopSpecMotion.toggleTrack, value: isOn)
            .frame(width: 46, height: 28)
            .overlay(alignment: .leading) {
                Circle()
                    .fill(NoopPalette.textPrimary)
                    .frame(width: 24, height: 24)
                    .offset(x: isOn ? 20 : 2)
                    .animation(NoopSpecMotion.toggleKnob, value: isOn)
            }
            .allowsHitTesting(false)
    }
}

public struct NoopSpecSegmented<T: Hashable>: View {
    private let options: [(value: T, label: String)]
    @Binding private var selection: T
    private let hue: Color
    private let hueText: Color

    public init(
        options: [(value: T, label: String)],
        selection: Binding<T>,
        hue: Color = NoopPalette.accent,
        hueText: Color = NoopSpecTokens.auraPale
    ) {
        self.options = options
        self._selection = selection
        self.hue = hue
        self.hueText = hueText
    }

    @Environment(\.sizeCategory) private var sizeCategory

    public var body: some View {

        let layout = sizeCategory.isAccessibilityCategory
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 0))

        layout {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Text(option.label)
                    .font(on
                          ? Font.custom(NoopSpecType.Face.sansSemiBold, size: 11.5)
                          : Font.custom(NoopSpecType.Face.sansRegular, size: 11.5))
                    .foregroundStyle(on ? hueText : NoopPalette.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: sizeCategory.isAccessibilityCategory ? 44 : 32)
                    .background(
                        RoundedRectangle(cornerRadius: NoopSpecTokens.Radius.segment, style: .continuous)
                            .fill(on ? hue.opacity(0.20) : .clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NoopSpecTokens.Radius.segment, style: .continuous)
                            .strokeBorder(on ? hue.opacity(0.42) : .clear, lineWidth: NoopSpecTokens.hairlineWidth)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(NoopSpecMotion.segment) { selection = option.value } }
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: NoopSpecTokens.Radius.control, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
    }
}

public struct NoopSpecChip: View {
    private let text: String
    private let hue: Color
    private let hueText: Color

    public init(_ text: String, hue: Color = NoopPalette.accent, hueText: Color = NoopSpecTokens.auraPale) {
        self.text = text
        self.hue = hue
        self.hueText = hueText
    }

    public var body: some View {
        Text(text)
            .font(NoopSpecType.chipValue)
            .foregroundStyle(hueText)
            .padding(.vertical, 5)
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: NoopSpecTokens.Radius.chip, style: .continuous)
                    .fill(hue.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NoopSpecTokens.Radius.chip, style: .continuous)
                    .strokeBorder(hue.opacity(0.26), lineWidth: NoopSpecTokens.hairlineWidth)
            )
    }
}

public struct NoopSpecButton: View {
    public enum Kind {
        case primary, secondary, destructive

        var height: CGFloat { self == .primary ? 48 : 44 }
        var radius: CGFloat {
            self == .primary ? NoopSpecTokens.Radius.buttonPrimary : NoopSpecTokens.Radius.buttonSecondary
        }
        var fill: Color { self == .primary ? NoopPalette.accent : NoopPalette.controlFill }
        var ink: Color {
            switch self {
            case .primary: return NoopSpecTokens.onAura
            case .secondary: return NoopSpecTokens.textBody
            case .destructive: return NoopSpecTokens.hot
            }
        }
        var bordered: Bool { self != .primary }
    }

    private let title: String
    private let kind: Kind
    private let height: CGFloat
    private let radius: CGFloat
    private let accent: Color
    private let ink: Color
    private let action: () -> Void

    public init(_ title: String,
                kind: Kind = .primary,
                height: CGFloat? = nil,
                radius: CGFloat? = nil,
                accent: Color? = nil,
                ink: Color? = nil,
                action: @escaping () -> Void) {
        self.title = title
        self.kind = kind
        self.height = height ?? kind.height
        self.radius = radius ?? kind.radius
        self.accent = accent ?? kind.fill
        self.ink = ink ?? kind.ink
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .noopText(NoopSpecType.Role.buttonLabel)
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
        .buttonStyle(NoopSpecButtonStyle(radius: radius, fill: accent, bordered: kind.bordered))
    }
}

public struct NoopSpecButtonStyle: ButtonStyle {
    private let radius: CGFloat
    private let fill: Color
    private let bordered: Bool

    public init(radius: CGFloat, fill: Color, bordered: Bool = false) {
        self.radius = radius
        self.fill = fill
        self.bordered = bordered
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        let pressedOverlay = configuration.isPressed ? (bordered ? 0.03 : 0.10) : 0
        return configuration.label
            .background(shape.fill(fill))
            .overlay(shape.fill(Color.white.opacity(pressedOverlay)))
            .overlay(
                shape.strokeBorder(bordered ? NoopSpecTokens.controlBorder : .clear,
                                   lineWidth: NoopSpecTokens.hairlineWidth)
            )
            .clipShape(shape)
            .animation(NoopSpecMotion.buttonPress, value: configuration.isPressed)
    }
}

public struct NoopSpecCaption: View {
    private let text: String
    private let color: Color

    public init(_ text: String, color: Color = NoopPalette.textTertiary) {
        self.text = text
        self.color = color
    }

    public var body: some View {
        Text(text.uppercased())
            .font(NoopSpecType.caption)
            .tracking(NoopSpecType.Tracking.caption)
            .foregroundStyle(color)
    }
}

public struct NoopSpecScreen<Content: View>: View {
    private let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        ScrollView {
            VStack(spacing: NoopPalette.cardGap) { content }
                .padding(.horizontal, NoopPalette.screenPadding)
                .padding(.top, 8)
                .padding(.bottom, NoopSpecTokens.scrollBottomInset)
        }
        .background(NoopPalette.canvas)
        .scrollIndicators(.hidden)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : (reduceMotion ? 0 : NoopSpecMotion.enterRise))
        .onAppear {
            withAnimation(reduceMotion ? NoopSpecMotion.enterReduced : NoopSpecMotion.enter) {
                appeared = true
            }
        }
    }
}

public struct NoopSpecTabDestination: Identifiable {
    public let id: String
    public let label: String
    public let icon: Image
    public let action: () -> Void

    public init(id: String, label: String, icon: Image, action: @escaping () -> Void) {
        self.id = id
        self.label = label
        self.icon = icon.renderingMode(.template)
        self.action = action
    }
}

public struct NoopSpecTabBar: View {
    private let destinations: [NoopSpecTabDestination]
    private let active: String?
    private let accent: Color
    private let onAccent: Color
    private let onAdd: () -> Void

    public init(destinations: [NoopSpecTabDestination],
                active: String?,
                accent: Color,
                onAccent: Color,
                onAdd: @escaping () -> Void) {
        self.destinations = destinations
        self.active = active
        self.accent = accent
        self.onAccent = onAccent
        self.onAdd = onAdd
    }

    private static let plusBlock: CGFloat = 48
    private static let chrome: CGFloat = 12 + 12 + plusBlock

    public var body: some View {
        GeometryReader { geo in
            let usable = max(0, geo.size.width - Self.chrome)
            let unit = usable / (active == nil ? 4.0 : 4.7)
            HStack(spacing: 3) {
                ForEach(Array(destinations.enumerated()), id: \.element.id) { index, tab in
                    item(tab, width: unit * (tab.id == active ? 1.7 : 1))
                    if index == 1 { plus }
                }
            }
            .padding(6)
            .background(barBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(NoopSpecTokens.tabBarBorder, lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.5), radius: 13, x: 0, y: 8)
            .frame(width: geo.size.width, alignment: .center)
        }
        .frame(height: 58)
        .padding(.horizontal, 14)
        .padding(.bottom, 26)
    }

    private var barBackground: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(NoopSpecTokens.tabBarFill)
            .background(NoopGlass(radius: NoopSpecTokens.tabBarBlurRadius))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func item(_ tab: NoopSpecTabDestination, width: CGFloat) -> some View {
        let on = tab.id == active
        return Button(action: tab.action) {
            HStack(spacing: 7) {
                tab.icon
                    .foregroundStyle(on ? onAccent : NoopPalette.chevronDim)
                if on {
                    Text(tab.label)
                        .noopText(NoopSpecType.Role.buttonLabel)
                        .foregroundStyle(onAccent)
                }
            }
            .frame(width: width, height: 46)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(on ? accent : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)

    }

    private var plus: some View {
        Button(action: onAdd) {
            Text("+")
                .font(.custom(NoopSpecType.Face.outfitLight, size: 23))
                .foregroundStyle(NoopSpecTokens.onAura)
                .offset(y: -2)
                .frame(width: 44, height: 44)
                .background(Circle().fill(NoopPalette.accent))
                .shadow(color: NoopPalette.accent.opacity(0.4), radius: 7, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .accessibilityLabel("Add")
    }
}

public struct NoopGlass: View {
    private let radius: CGFloat

    public init(radius: CGFloat) {
        self.radius = radius
        #if DEBUG
        assert(radius == 20, """
        The tab bar's backdrop is measured at 20 pt (backdrop-filter: blur(20px), every act \
        source). This is \(radius). Public UIKit cannot take a radius, so changing this token \
        changes nothing on screen — fix the token or the HTML, not this assert, and adjust \
        tabBarFill's opacity if the bar needs to match again.
        """)
        #endif
    }

    public var body: some View {
        #if canImport(UIKit)
        NoopBlurBackdrop()
        #else
        Rectangle().fill(.ultraThinMaterial)
        #endif
    }
}

#if canImport(UIKit)

private struct NoopBlurBackdrop: UIViewRepresentable {
    func makeUIView(context: Context) -> UIVisualEffectView {
        UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    }
    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        view.effect = UIBlurEffect(style: .systemUltraThinMaterialDark)
    }
}
#endif

public struct NoopBreathPacer {

    public static let period: Double = NoopSpecMotion.breathDuration
    public static let phase: Double = NoopSpecMotion.breathPhase
    public static let words = ["In", "Hold", "Out", "Hold"]

    public let start: Date
    public init(start: Date = .now) { self.start = start }

    public func elapsed(at now: Date) -> Double { max(0, now.timeIntervalSince(start)) }

    public func t(at now: Date) -> Double {
        elapsed(at: now).truncatingRemainder(dividingBy: Self.period) / Self.period
    }
    public func phaseIndex(at now: Date) -> Int { min(3, Int(t(at: now) * 4)) }
    public func word(at now: Date) -> String { Self.words[phaseIndex(at: now)] }
    public func cycles(at now: Date) -> Double { elapsed(at: now) / Self.period }

    public func bpm(at now: Date) -> Int {
        let settle = min(7.0, (cycles(at: now)).rounded(.down) * 1.5)
        return 70 - Int(settle) + [3, 1, -3, -1][phaseIndex(at: now)]
    }

    public func sheenAngle(at now: Date) -> Double {
        (elapsed(at: now) / NoopSpecMotion.sheenDuration).truncatingRemainder(dividingBy: 1) * 360
    }

    private static func easeInOut(_ x: Double) -> Double {
        x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
    }

    public static func track(_ t: Double, from lo: Double, to hi: Double) -> Double {
        switch t {
        case ..<0.25:  return lo + (hi - lo) * easeInOut(t / 0.25)
        case ..<0.50:  return hi
        case ..<0.75:  return hi + (lo - hi) * easeInOut((t - 0.50) / 0.25)
        default:       return lo
        }
    }

    public func orbScale(at now: Date) -> CGFloat { CGFloat(Self.track(t(at: now), from: 0.82, to: 1.16)) }
    public func glowScale(at now: Date) -> CGFloat { CGFloat(Self.track(t(at: now), from: 0.86, to: 1.24)) }
    public func glowOpacity(at now: Date) -> Double { Self.track(t(at: now), from: 0.32, to: 0.80) }
    public func ringScale(at now: Date) -> CGFloat { CGFloat(Self.track(t(at: now), from: 0.80, to: 1.32)) }
    public func ringOpacity(at now: Date) -> Double { Self.track(t(at: now), from: 0.55, to: 0.12) }
}

public struct NoopSpecOrb: View {
    private let pacer: NoopBreathPacer
    private let bpmOverride: Int?
    private let charge: Double
    private let onSphere: () -> Void
    private let onSurround: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(pacer: NoopBreathPacer,
                bpmOverride: Int? = nil,
                charge: Double,
                onSphere: @escaping () -> Void,
                onSurround: @escaping () -> Void) {
        self.pacer = pacer
        self.bpmOverride = bpmOverride
        self.charge = charge
        self.onSphere = onSphere
        self.onSurround = onSurround
    }

    public var body: some View {
        if reduceMotion {
            TimelineView(.periodic(from: pacer.start, by: NoopBreathPacer.phase)) { ctx in
                orb(at: ctx.date)
            }
        } else {
            NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0) { ctx in
                orb(at: ctx.date)
            }
        }
    }

    private func orb(at now: Date) -> some View {
        let scaleOrb: CGFloat = reduceMotion ? NoopSpecMotion.breathHeldScale : pacer.orbScale(at: now)
        let scaleGlow: CGFloat = reduceMotion ? NoopSpecMotion.breathHeldScale : pacer.glowScale(at: now)
        let scaleRing: CGFloat = reduceMotion ? NoopSpecMotion.breathHeldScale : pacer.ringScale(at: now)
        let opGlow: Double = reduceMotion ? 0.56 : pacer.glowOpacity(at: now)
        let opRing: Double = reduceMotion ? 0.34 : pacer.ringOpacity(at: now)
        let bpm: String
        if let bpmOverride {
            bpm = String(bpmOverride)
        } else {

            #if DEBUG
            bpm = NoopCharge.isDemoSeeded ? String(pacer.bpm(at: now)) : "—"
            #else
            bpm = "—"
            #endif
        }
        let word = pacer.word(at: now)

        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [NoopPalette.accent.opacity(0.4), NoopPalette.accent.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 91))
                .frame(width: 268, height: 268)
                .blur(radius: 6)
                .scaleEffect(scaleGlow)
                .opacity(opGlow)

            Circle()
                .strokeBorder(NoopSpecTokens.auraPale.opacity(0.5), lineWidth: 1)
                .frame(width: 224, height: 224)
                .scaleEffect(scaleRing)
                .opacity(opRing)

            Circle()
                .fill(RadialGradient(stops: NoopPalette.orbStops,
                                     center: UnitPoint(x: 0.38, y: 0.32),
                                     startRadius: 0, endRadius: 108))
                .frame(width: 176, height: 176)
                .overlay(
                    Ellipse()
                        .fill(Color(red: 4/255, green: 42/255, blue: 66/255).opacity(0.5))
                        .frame(width: 176, height: 60)
                        .offset(y: 96)
                        .blur(radius: 12)
                        .mask(Circle().frame(width: 176, height: 176))
                )
                .scaleEffect(scaleOrb)

            if !coreStops.isEmpty {
                Circle()
                    .fill(RadialGradient(
                        colors: [levelColour.opacity(0.42 * heat + 0.1), levelColour.opacity(0)],
                        center: .center, startRadius: 0, endRadius: 91))
                    .frame(width: 268, height: 268)
                    .blur(radius: 6)
                    .scaleEffect(scaleGlow)

                    .opacity(opGlow)
                    .allowsHitTesting(false)

                Circle()
                    .fill(RadialGradient(stops: coreStops,
                                         center: UnitPoint(x: 0.38, y: 0.32),
                                         startRadius: 0, endRadius: 108))
                    .frame(width: 176, height: 176)
                    .shadow(color: levelColour.opacity(0.42), radius: 26, x: 0, y: 18)
                    .opacity(min(1, heat * 1.15))
                    .scaleEffect(scaleOrb)
                    .allowsHitTesting(false)
            }

            Circle()
                .fill(AngularGradient(stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(0.32), location: 0.29),
                    .init(color: .white.opacity(0), location: 0.58),
                    .init(color: .white.opacity(0), location: 1),
                ], center: .center, angle: .degrees(200)))
                .frame(width: 176, height: 176)
                .blendMode(.overlay)

                .rotationEffect(.degrees(reduceMotion ? 0 : pacer.sheenAngle(at: now)))
                .allowsHitTesting(false)

            VStack(spacing: 6) {
                Text(bpm)
                    .noopText(NoopSpecType.Role.heroNumeral)
                    .foregroundStyle(Color(red: 246/255, green: 253/255, blue: 255/255))
                    .shadow(color: Color(red: 4/255, green: 30/255, blue: 48/255).opacity(0.55), radius: 8, y: 2)
                Text(word.uppercased())
                    .noopText(NoopSpecType.Role.breathWord)
                    .foregroundStyle(Color(red: 246/255, green: 253/255, blue: 255/255).opacity(0.72))
            }
            .allowsHitTesting(false)
        }
        .frame(width: 306, height: 318)

        .contentShape(.rect)
        .overlay {
            Circle()
                .fill(.clear)
                .frame(width: 176, height: 176)
                .contentShape(Circle())
                .onTapGesture(perform: onSphere)
                .accessibilityElement()
                .accessibilityLabel("Breathe")
                .accessibilityHint("Opens the breathing player")
                .accessibilityAddTraits(.isButton)
        }
        .background {
            SurroundHitRegion()
                .fill(.clear, style: FillStyle(eoFill: true))
                .contentShape(SurroundHitRegion(), eoFill: true)
                .onTapGesture(perform: onSurround)
                .accessibilityElement()
                .accessibilityLabel("Charge")
                .accessibilityValue("\(Int(charge)) percent")
                .accessibilityHint("Opens where your charge went")
                .accessibilityAddTraits(.isButton)
        }

        .accessibilityElement(children: .contain)
    }

    private var heat: Double { NoopSpecTokens.heat(charge: charge) }
    private var levelColour: Color { NoopSpecTokens.chargeColor(charge: charge) }
    private var coreStops: [Gradient.Stop] { NoopSpecTokens.chargeCoreStops(charge: charge) }
}

public struct SurroundHitRegion: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        p.addEllipse(in: CGRect(x: rect.midX - 88, y: rect.midY - 88, width: 176, height: 176))
        return p
    }
    public var animatableData: EmptyAnimatableData { EmptyAnimatableData() }
}

public enum NoopSheetKind {

    case log

    case panel74

    case panel76

    case add

    var isLog: Bool { self == .log }

    var radius: CGFloat { isLog ? 30 : 28 }
    var hairline: Double { isLog ? 0.10 : 0.09 }
    var handleOpacity: Double { isLog ? 0.20 : 0.16 }
    var horizontalPadding: CGFloat { isLog ? 20 : 18 }
    var scrim: Color {
        isLog
            ? Color(red: 4/255, green: 6/255, blue: 6/255).opacity(0.62)
            : Color(red: 4/255, green: 6/255, blue: 5/255).opacity(0.66)
    }

    var shadow: (radius: CGFloat, y: CGFloat, opacity: Double) {
        isLog ? (25, -20, 0.5) : (22, -14, 0.6)
    }

    var maxHeightFraction: CGFloat? {
        switch self {
        case .log, .add: return nil
        case .panel74: return 0.74
        case .panel76: return 0.76
        }
    }

    var scrollsInside: Bool { maxHeightFraction != nil }

    var scrimFadesIn: Bool { !isLog }
}

public struct NoopSpecSheet<SheetContent: View>: ViewModifier {
    @Binding private var isPresented: Bool
    private let kind: NoopSheetKind
    private let sheetContent: () -> SheetContent
    @State private var height: CGFloat = 0
    @State private var measured = false

    public init(isPresented: Binding<Bool>,
                kind: NoopSheetKind = .log,
                @ViewBuilder content: @escaping () -> SheetContent) {
        self._isPresented = isPresented
        self.kind = kind
        self.sheetContent = content
    }

    public func body(content: Content) -> some View {
        content
            .blur(radius: isPresented ? 3 : 0)
            .animation(NoopSpecMotion.sheet, value: isPresented)
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .bottom) {
                        if isPresented {
                            kind.scrim
                                .contentShape(Rectangle())
                                .onTapGesture { isPresented = false }
                                .transition(.opacity)
                                .animation(kind.scrimFadesIn ? NoopSpecMotion.sheetScrim : nil,
                                           value: isPresented)
                        }
                        sheet(cap: kind.maxHeightFraction.map { geo.size.height * $0 })
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                }
                .ignoresSafeArea()
                .allowsHitTesting(isPresented)

                .accessibilityHidden(!isPresented)
            }
    }

    private func sheet(cap: CGFloat?) -> some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(kind.handleOpacity))
                .frame(width: 38, height: 4)
                .padding(.top, 12)
                .padding(.bottom, 2)

            if kind.scrollsInside {
                ScrollView {
                    sheetContent()
                        .padding(.horizontal, kind.horizontalPadding)
                        .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
            } else {
                sheetContent()
                    .padding(.horizontal, kind.horizontalPadding)
                    .padding(.bottom, 30)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: cap)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: kind.radius,
                                   topTrailingRadius: kind.radius,
                                   style: .continuous)
                .fill(NoopPalette.card)
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(kind.hairline))
                .frame(height: 0.5)
        }
        .shadow(color: .black.opacity(kind.shadow.opacity),
                radius: kind.shadow.radius, x: 0, y: kind.shadow.y)
        .background(
            GeometryReader { g in
                Color.clear
                    .onAppear { height = g.size.height; measured = height > 0 }
                    .onChange(of: g.size.height) { h in height = h; if h > 0 { measured = true } }
            }
        )
        .offset(y: isPresented ? 0 : height * 1.02)
        .opacity(measured ? 1 : 0)
        .animation(NoopSpecMotion.sheet, value: isPresented)
    }
}

public extension View {

    func noopSheet<C: View>(isPresented: Binding<Bool>,
                            kind: NoopSheetKind = .log,
                            @ViewBuilder content: @escaping () -> C) -> some View {
        modifier(NoopSpecSheet(isPresented: isPresented, kind: kind, content: content))
    }
}

public enum NoopConfidence: Equatable {
    case calibrating
    case building
    case solid

    var fill: Double? {
        switch self {
        case .calibrating: return 0.07
        case .building:    return 0.12
        case .solid:       return nil
        }
    }
    var border: Double { self == .calibrating ? 0.22 : 0.30 }
    var dot: Double { self == .calibrating ? 0.42 : 0.75 }
}

public struct NoopSpecConfidenceChip: View {
    private let confidence: NoopConfidence
    private let reason: String
    private let hue: Color
    private let labelColor: Color
    private let compact: Bool
    private let onTap: (() -> Void)?

    public init(_ confidence: NoopConfidence,
                reason: String,
                hue: Color,
                labelColor: Color,
                compact: Bool = false,
                onTap: (() -> Void)? = nil) {
        self.confidence = confidence
        self.reason = reason
        self.hue = hue
        self.labelColor = labelColor
        self.compact = compact
        self.onTap = onTap
    }

    public var body: some View {
        if let fill = confidence.fill {
            let chip = HStack(spacing: 6) {
                Circle()
                    .fill(hue.opacity(confidence.dot))
                    .frame(width: 5, height: 5)
                if !compact {
                    Text(reason)
                        .font(.custom(NoopSpecType.Face.sansSemiBold, size: 10))
                        .tracking(0.5)
                        .monospacedDigit()
                        .foregroundStyle(confidence == .calibrating ? NoopPalette.textTertiary : labelColor)
                }
            }
            .padding(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 9))
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hue.opacity(fill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hue.opacity(confidence.border), lineWidth: 0.5)
            )

            if let onTap {
                Button(action: onTap) { chip }.buttonStyle(.plain)
            } else {
                chip
            }
        }
    }
}

public struct NoopAmbientGlow: View {
    private let hue: Color
    private let opacity: Double
    private let size: CGSize
    private let top: CGFloat
    private let pulses: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var lifted = false

    private var poseStill: Bool { motion.poseStill(reduceMotion) }

    public init(hue: Color, opacity: Double, size: CGSize, top: CGFloat, pulses: Bool = false) {
        self.hue = hue
        self.opacity = opacity
        self.size = size
        self.top = top
        self.pulses = pulses
    }

    public var body: some View {
        Ellipse()
            .fill(RadialGradient(
                colors: [hue.opacity(opacity), hue.opacity(0)],
                center: .center, startRadius: 0, endRadius: size.width * 0.35))
            .frame(width: size.width, height: size.height)
            .blur(radius: 18)
            .opacity(pulses && !poseStill ? (lifted ? 0.9 : 0.55) : 1)
            .offset(y: top)
            .allowsHitTesting(false)
            .onAppear { updatePulse() }
            .onChange(of: poseStill) { _ in updatePulse() }
    }

    private func updatePulse() {
        if poseStill || !pulses {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { lifted = false }
        } else {
            lifted = false
            withAnimation(.easeInOut(duration: NoopSpecMotion.ambientGlowPulse / 2)
                .repeatForever(autoreverses: true)) { lifted = true }
        }
    }
}

public struct NoopAccentCard<Content: View>: View {
    private let hue: Color
    private let radius: CGFloat
    private let angle: Double
    private let stops: (from: Double, to: Double)
    private let border: Double
    private let insets: EdgeInsets
    private let content: Content

    public init(hue: Color,
                radius: CGFloat = 24,
                angle: Double = 158,
                stops: (from: Double, to: Double) = (0.16, 0.03),
                border: Double = 0.30,
                insets: EdgeInsets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                @ViewBuilder content: () -> Content) {
        self.hue = hue
        self.radius = radius
        self.angle = angle
        self.stops = stops
        self.border = border
        self.insets = insets
        self.content = content()
    }

    public static func brief(hue: Color, @ViewBuilder content: () -> Content) -> NoopAccentCard<Content> {
        NoopAccentCard(hue: hue, radius: 26, angle: 160, stops: (0.14, 0.03),
                       insets: EdgeInsets(top: 16, leading: 16, bottom: 15, trailing: 16),
                       content: content)
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content
            .padding(insets)
            .background {
                GeometryReader { proxy in
                    shape.fill(cssGradient(in: proxy.size))
                }
            }
            .overlay(shape.strokeBorder(hue.opacity(border), lineWidth: NoopSpecTokens.hairlineWidth))
    }

    private func cssGradient(in size: CGSize) -> LinearGradient {
        let radians = angle * .pi / 180
        let directionX = CGFloat(sin(radians))
        let directionY = CGFloat(-cos(radians))
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let halfLength = (abs(width * directionX) + abs(height * directionY)) / 2
        let unitX = directionX * halfLength / width
        let unitY = directionY * halfLength / height

        return LinearGradient(
            colors: [hue.opacity(stops.from), hue.opacity(stops.to)],
            startPoint: UnitPoint(x: 0.5 - unitX, y: 0.5 - unitY),
            endPoint: UnitPoint(x: 0.5 + unitX, y: 0.5 + unitY)
        )
    }
}

public enum NoopPulseTone {

    case resting

    case effort

    var beat: [CGFloat] {
        self == .resting ? [1, 1.05, 1.01, 1.035, 1] : [1, 1.045, 1.01, 1.03, 1]
    }

    var glow: [Double] {
        self == .resting ? [0.45, 0.80, 0.55, 0.72, 0.45] : [0.40, 0.78, 0.50, 0.68, 0.40]
    }
    var trough: Double { self == .resting ? NoopSpecMotion.pulseHeldGlowResting : NoopSpecMotion.pulseHeldGlowEffort }
}

public enum NoopHeartbeat {

    public static let stops: [Double] = [0, 0.09, 0.18, 0.27, 0.42, 1]

    public static func value(_ t: Double, over keys: [CGFloat]) -> CGFloat {
        let full = keys + [keys[0]]
        for i in 0..<(stops.count - 1) where t < stops[i + 1] {
            let span = stops[i + 1] - stops[i]
            let f = span <= 0 ? 0 : (t - stops[i]) / span
            let eased = f < 0.5 ? 2 * f * f : 1 - pow(-2 * f + 2, 2) / 2
            return full[i] + (full[i + 1] - full[i]) * CGFloat(eased)
        }
        return keys[0]
    }

    public static func scale(_ t: Double, tone: NoopPulseTone) -> CGFloat { value(t, over: tone.beat) }
}

public enum NoopHeartglow {
    public static func opacity(_ t: Double, tone: NoopPulseTone) -> Double {
        Double(NoopHeartbeat.value(t, over: tone.glow.map { CGFloat($0) }))
    }
}

public struct NoopPulse<Content: View>: View {
    private let period: Double
    private let tone: NoopPulseTone
    private let paused: Bool
    private let glowSize: CGSize?
    private let glowHue: Color
    private let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var pausedAt: Date?
    @State private var accumulatedPause: TimeInterval = 0

    public init(period: Double,
                tone: NoopPulseTone = .resting,
                paused: Bool = false,
                glowSize: CGSize? = nil,
                glowHue: Color = NoopPalette.accent,
                @ViewBuilder content: () -> Content) {
        self.period = period
        self.tone = tone
        self.paused = paused
        self.glowSize = glowSize
        self.glowHue = glowHue
        self.content = content()
    }

    public var body: some View {
        if reduceMotion {
            frame(scale: 1.0, glow: tone.trough)
        } else {
            NoopAnimatedTimeline(minimumInterval: 1.0 / 60.0) { ctx in
                let now = pausedAt ?? ctx.date
                let elapsed = max(0, now.timeIntervalSince(start) - accumulatedPause)
                let cycle = max(period, 0.001)
                let t = elapsed.truncatingRemainder(dividingBy: cycle) / cycle
                frame(scale: NoopHeartbeat.scale(t, tone: tone),
                      glow: NoopHeartglow.opacity(t, tone: tone))
            }
            .onAppear {
                if paused, pausedAt == nil { pausedAt = .now }
            }
            .onChange(of: paused) { isPaused in
                if isPaused {
                    if pausedAt == nil { pausedAt = .now }
                } else if let pauseStarted = pausedAt {
                    accumulatedPause += Date.now.timeIntervalSince(pauseStarted)
                    pausedAt = nil
                }
            }
        }
    }

    private func frame(scale: CGFloat, glow: Double) -> some View {
        content
            .scaleEffect(scale)
            .background(alignment: .center) {
                if let glowSize {
                    Ellipse()
                        .fill(RadialGradient(colors: [glowHue.opacity(0.30), glowHue.opacity(0)],
                                             center: .center, startRadius: 0,
                                             endRadius: glowSize.width * 0.35))
                        .frame(width: glowSize.width, height: glowSize.height)
                        .opacity(glow)
                        .allowsHitTesting(false)
                }
            }
    }
}

public struct NoopLiveSessionGlow<Content: View>: View {
    private let paused: Bool
    private let offTarget: Bool
    private let content: Content

    public init(paused: Bool, offTarget: Bool = false, @ViewBuilder content: () -> Content) {
        self.paused = paused
        self.offTarget = offTarget
        self.content = content()
    }

    public var body: some View {
        NoopPulse(period: NoopSpecMotion.pulseLive,
                  tone: .effort,
                  paused: paused,
                  glowSize: CGSize(width: 210, height: 150),
                  glowHue: offTarget ? NoopPalette.effort : NoopPalette.accent) {
            content
        }
    }
}
