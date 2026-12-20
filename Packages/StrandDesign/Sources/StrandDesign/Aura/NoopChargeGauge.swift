import SwiftUI

public struct NoopDrain: Identifiable, Hashable {
    public let id: UUID
    public let label: String
    public let subtitle: String
    public let startedAt: Date
    public let cost: Int

    public init(id: UUID = UUID(), label: String, subtitle: String, startedAt: Date, cost: Int) {
        self.id = id; self.label = label; self.subtitle = subtitle
        self.startedAt = startedAt; self.cost = cost
    }
}

public struct NoopCharge {

    public let wake: Double

    public let wakeTime: Date

    public let charge: Double

    public let drains: [NoopDrain]

    public init(wake: Double, wakeTime: Date, charge: Double, drains: [NoopDrain]) {
        self.wake = wake; self.wakeTime = wakeTime
        self.charge = charge; self.drains = drains
    }

    public func visibleDrains(at now: Date = .now) -> [NoopDrain] {
        drains.filter { $0.startedAt <= now && $0.cost > 0 }.sorted { $0.startedAt < $1.startedAt }
    }
}

#if DEBUG
public extension NoopCharge {

    static var isDemoSeeded: Bool {
        ProcessInfo.processInfo.arguments.contains("--demo-seed")
    }

    static func demoSeed(wake: Double,
                         wakeTime: Date,
                         drains: [NoopDrain],
                         at now: Date = .now) -> NoopCharge? {
        guard isDemoSeeded else { return nil }
        let spent = drains
            .filter { $0.startedAt <= now && $0.cost > 0 }
            .reduce(0) { $0 + Double($1.cost) }
        return NoopCharge(wake: wake,
                          wakeTime: wakeTime,
                          charge: min(max(wake - spent, 4), 100),
                          drains: drains)
    }
}
#endif

public struct NoopChargeGauge: View {
    private let charge: Double
    private let wake: Double
    private let animated: Bool

    public init(charge: Double, wake: Double, animated: Bool = false) {
        self.charge = charge; self.wake = wake; self.animated = animated
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    @State private var latestCharge: Double = 0
    @State private var arrived = false

    private static let count = 41
    private static let span: Double = 250
    private static let start: Double = -125
    private static let radius: CGFloat = 142
    private static let markerRadius: CGFloat = 131

    private static func clamped(_ v: Double) -> Double { min(max(v, 0), 100) }

    public var body: some View {
        let level = Self.clamped(shown)
        let lit = Int((level / 100 * 40).rounded())
        let ghost = Int((Self.clamped(wake) / 100 * 40).rounded())
        let colour = NoopSpecTokens.chargeColor(charge: level)

        ZStack {
            ForEach(0..<Self.count, id: \.self) { i in
                tick(i, lit: lit, ghost: ghost, colour: colour)
            }
            marker(lit: lit)
        }
        .frame(width: 306, height: 306)
        .frame(height: 318)
        .onAppear {
            latestCharge = charge
            shown = animated ? wake : charge
            guard animated else { arrived = true; return }
            if reduceMotion {
                shown = charge
                arrived = true
            } else {
                withAnimation(NoopSpecMotion.chargeDrain) { shown = charge }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
                    arrived = true
                    guard shown != latestCharge else { return }
                    withAnimation(NoopSpecMotion.chargeBar) { shown = latestCharge }
                }
            }
        }

        .onChange(of: charge) { new in
            latestCharge = new
            guard arrived else { return }
            if reduceMotion {
                shown = new
            } else {
                withAnimation(NoopSpecMotion.chargeBar) { shown = new }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Charge")
        .accessibilityValue("\(Int(Self.clamped(charge))) of \(Int(Self.clamped(wake)))")
    }

    private func angle(_ i: Int) -> Double {
        Self.start + Self.span * Double(i) / Double(Self.count - 1)
    }

    @ViewBuilder
    private func tick(_ i: Int, lit: Int, ghost: Int, colour: Color) -> some View {

        let tall = i % 5 == 0
        let isLit = i <= lit
        let isGhost = !isLit && i <= ghost

        let litOpacity = lit > 0 ? 0.32 + 0.68 * (Double(i) / Double(max(lit, 1))) : 0.32

        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(isLit ? colour.opacity(min(litOpacity, 1))
                  : isGhost ? NoopSpecTokens.auraPale.opacity(0.28)
                  : Color.white.opacity(0.13))
            .frame(width: 2, height: tall ? 15 : 9)
            .offset(y: -Self.radius)
            .rotationEffect(.degrees(angle(i)))
            .animation(NoopSpecMotion.gaugeTick, value: isLit)
    }

    private func marker(lit: Int) -> some View {
        Triangle()
            .fill(NoopPalette.textPrimary)
            .frame(width: 12, height: 9)
            .shadow(color: .black.opacity(0.5), radius: 6)
            .offset(y: -Self.markerRadius)
            .rotationEffect(.degrees(angle(lit)))
    }
}

public struct Triangle: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.closeSubpath()
        }
    }
}

public struct NoopChargeBar: View {
    private let charge: Double
    private let wake: Double
    private let height: CGFloat

    public init(charge: Double, wake: Double, height: CGFloat = 12) {
        self.charge = charge; self.wake = wake; self.height = height
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width

            let ghost = min(max(wake, 0), 100) / 100
            let live = min(max(charge, 0), 100) / 100
            ZStack(alignment: .leading) {
                Capsule(style: .continuous).fill(Color.white.opacity(0.06))
                Capsule(style: .continuous)
                    .fill(NoopSpecTokens.auraPale.opacity(0.16))
                    .frame(width: w * ghost)
                Capsule(style: .continuous)
                    .fill(NoopSpecTokens.chargeColor(charge: min(max(charge, 0), 100)))
                    .frame(width: w * live)
                    .animation(NoopSpecMotion.chargeBar, value: charge)
            }
        }
        .frame(height: height)
    }
}

public struct NoopStrapBatteryChip: View {

    private let level: Double?
    private let action: () -> Void

    public init(level: Double?, action: @escaping () -> Void) {
        self.level = level; self.action = action
    }

    private var pct: Double? {
        guard let level, level >= 0 else { return nil }
        return min(level, 1)
    }

    private var hue: Color? {
        guard let pct else { return nil }
        if pct <= 0.10 { return NoopSpecTokens.hot }
        if pct <= 0.20 { return NoopPalette.effort }
        return nil
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                HStack(spacing: 1) {
                    RoundedRectangle(cornerRadius: 3.4, style: .continuous)
                        .strokeBorder(hue ?? Color(hex: "#EDF1EF").opacity(0.4),
                                      lineWidth: NoopSpecTokens.glyphStrokeWidth)
                        .frame(width: 21, height: 11)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                .fill(hue ?? NoopSpecTokens.auraLight)
                                .frame(width: (21 - 2.4) * (pct ?? 0), height: 11 - 2.4)
                                .padding(.leading, 1.2)
                        }
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0, bottomLeadingRadius: 0,
                        bottomTrailingRadius: 1.5, topTrailingRadius: 1.5, style: .continuous
                    )
                    .fill(hue ?? Color(hex: "#EDF1EF").opacity(0.4))
                    .frame(width: 1.6, height: 4.4)
                }
                Text(pct.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                    .noopText(NoopSpecType.Role.chipValue)
                    .foregroundStyle(pct == nil ? NoopPalette.textQuiet : (hue ?? NoopSpecTokens.textBody))
            }
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
                Capsule(style: .continuous)
                    .fill(hue.map { $0.opacity(0.12) } ?? NoopPalette.controlFill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(hue.map { $0.opacity(0.34) } ?? NoopSpecTokens.controlBorderStrong,
                                  lineWidth: NoopSpecTokens.hairlineWidth)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Strap battery")
        .accessibilityValue(pct.map { "\(Int(($0 * 100).rounded())) percent" } ?? "Unavailable")
    }
}
