import SwiftUI

public enum DayPart: String, CaseIterable, Sendable {
    case dawn, day, dusk, night

    public static func current(hour: Int) -> DayPart {
        let h = ((hour % 24) + 24) % 24
        switch h {
        case 5..<8:   return .dawn
        case 8..<17:  return .day
        case 17..<20: return .dusk
        default:      return .night
        }
    }

    public static var current: DayPart {
        current(hour: Calendar.current.component(.hour, from: Date()))
    }
}

public struct TimeOfDayBackground: View {
    private let dayPart: DayPart
    private let animated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @ObservedObject private var motion = NoopMotionState.shared

    public init(dayPart: DayPart, animated: Bool = true) {
        self.dayPart = dayPart
        self.animated = animated
    }

    private var drift: Bool { animated && !motion.poseStill(reduceMotion) }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {

                base

                AtmosphereWash(dayPart: dayPart, isLight: colorScheme == .light)

                FloatingLayer(dayPart: dayPart,
                              isLight: colorScheme == .light,
                              size: size,
                              drift: drift)
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var base: some View {
        switch dayPart {
        case .night:
            StrandPalette.surfaceBase
                .overlay(Color(light: "#ECE7DC", dark: "#0D1014").opacity(colorScheme == .light ? 0.0 : 0.55))
        default:
            StrandPalette.surfaceBase
        }
    }
}

private struct AtmosphereWash: View {
    let dayPart: DayPart
    let isLight: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                switch dayPart {
                case .dawn:  dawn(w: w, h: h)
                case .day:   day(w: w, h: h)
                case .dusk:  dusk(w: w, h: h)
                case .night: night(w: w, h: h)
                }
            }
        }
    }

    private func cap(_ dark: Double, _ light: Double) -> Double { isLight ? light : dark }

    @ViewBuilder private func dawn(w: CGFloat, h: CGFloat) -> some View {

        LinearGradient(
            colors: [Color(light: "#A9B2D6", dark: "#3A4470").opacity(cap(0.14, 0.06)), .clear],
            startPoint: .top, endPoint: .center
        )

        RadialGradient(
            colors: [Color(light: "#F3C9A4", dark: "#E8A56A").opacity(cap(0.12, 0.05)), .clear],
            center: UnitPoint(x: 0.5, y: 1.02),
            startRadius: 0, endRadius: max(w, h) * 0.75
        )

        Circle()
            .fill(Color(light: "#F4C98E", dark: "#F0B968"))
            .frame(width: min(w, h) * 0.22, height: min(w, h) * 0.22)
            .opacity(cap(0.10, 0.05))
            .position(x: w * 0.32, y: h * 0.84)
    }

    @ViewBuilder private func day(w: CGFloat, h: CGFloat) -> some View {
        LinearGradient(
            colors: [Color(light: "#BFD0E2", dark: "#4C5E78").opacity(cap(0.08, 0.04)), .clear],
            startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55)
        )
    }

    @ViewBuilder private func dusk(w: CGFloat, h: CGFloat) -> some View {
        LinearGradient(
            colors: [Color(light: "#B6A6CE", dark: "#4A3E66").opacity(cap(0.14, 0.06)), .clear],
            startPoint: .top, endPoint: .center
        )
        RadialGradient(
            colors: [Color(light: "#EBB084", dark: "#E0913E").opacity(cap(0.13, 0.05)), .clear],
            center: UnitPoint(x: 0.5, y: 1.04),
            startRadius: 0, endRadius: max(w, h) * 0.8
        )
    }

    @ViewBuilder private func night(w: CGFloat, h: CGFloat) -> some View {

        LinearGradient(
            colors: [Color(light: "#9FA8C8", dark: "#2C3458").opacity(cap(0.10, 0.05)), .clear],
            startPoint: .top, endPoint: .center
        )

        if !isLight {
            ForEach(Self.stars.indices, id: \.self) { i in
                let s = Self.stars[i]
                Circle()
                    .fill(StrandPalette.scenicStar)
                    .frame(width: s.r * 2, height: s.r * 2)
                    .opacity(s.o)
                    .position(x: w * s.x, y: h * s.y)
            }
        }

        CrescentMoon()
            .fill(Color(light: "#C9CEDC", dark: "#C8CFD8"), style: FillStyle(eoFill: true))
            .frame(width: min(w, h) * 0.13, height: min(w, h) * 0.13)
            .opacity(cap(0.12, 0.05))
            .position(x: w * 0.78, y: h * 0.18)
    }

    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat, o: Double)] = [
        (0.14, 0.12, 0.9, 0.10),
        (0.27, 0.30, 0.7, 0.07),
        (0.46, 0.09, 1.0, 0.12),
        (0.61, 0.24, 0.8, 0.09),
        (0.83, 0.34, 0.7, 0.06),
        (0.36, 0.46, 0.8, 0.08),
        (0.90, 0.10, 0.9, 0.11),
    ]
}

private struct CrescentMoon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: rect)

        let inset = rect.width * 0.26
        let shifted = CGRect(
            x: rect.minX + inset * 1.15,
            y: rect.minY - inset * 0.55,
            width: rect.width,
            height: rect.height
        )
        p.addEllipse(in: shifted)
        return p
    }
}

private struct FloatingLayer: View {
    let dayPart: DayPart
    let isLight: Bool
    let size: CGSize
    let drift: Bool

    var body: some View {

        if drift {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
                shapesLayer(t: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            shapesLayer(t: 0)
        }
    }

    private func shapesLayer(t: TimeInterval) -> some View {
        ZStack {
            ForEach(shapes.indices, id: \.self) { i in
                floater(shapes[i], t: t)
            }
        }
    }

    @ViewBuilder private func floater(_ s: Floater, t: TimeInterval) -> some View {
        let w = size.width
        let h = size.height

        let phase = drift ? (t / s.period + s.offset) : s.offset
        let dx = CGFloat(sin(phase * 2 * .pi)) * w * s.travel
        let dim = max(w, h) * s.scale

        shapeView(s)
            .frame(width: dim, height: dim * (s.isCloud ? 0.62 : 1.0))
            .opacity(s.opacity * (isLight ? 0.55 : 1.0))
            .position(x: w * s.baseX + dx, y: h * s.baseY)

            .blendMode(isLight ? .normal : .plusLighter)
    }

    @ViewBuilder private func shapeView(_ s: Floater) -> some View {
        if s.isCloud {
            Ellipse().fill(s.tint)
        } else {
            Circle().fill(s.tint)
        }
    }

    private var shapes: [Floater] {
        switch dayPart {
        case .day:
            return [
                Floater(isCloud: true,  tint: cloudTint, baseX: 0.30, baseY: 0.30, scale: 1.20, travel: 0.10, period: 64, offset: 0.0,  opacity: 0.05),
                Floater(isCloud: true,  tint: cloudTint, baseX: 0.72, baseY: 0.52, scale: 1.00, travel: 0.08, period: 82, offset: 0.4,  opacity: 0.04),
            ]
        case .dusk:
            return [
                Floater(isCloud: true,  tint: duskCloudTint, baseX: 0.40, baseY: 0.70, scale: 1.35, travel: 0.09, period: 70, offset: 0.1, opacity: 0.06),
                Floater(isCloud: true,  tint: duskCloudTint, baseX: 0.74, baseY: 0.40, scale: 1.05, travel: 0.07, period: 90, offset: 0.5, opacity: 0.04),
            ]
        case .dawn:
            return [
                Floater(isCloud: false, tint: dawnOrbTint, baseX: 0.30, baseY: 0.78, scale: 0.95, travel: 0.07, period: 78, offset: 0.0, opacity: 0.06),
                Floater(isCloud: true,  tint: dawnOrbTint, baseX: 0.66, baseY: 0.38, scale: 1.10, travel: 0.06, period: 96, offset: 0.5, opacity: 0.04),
            ]
        case .night:
            return [
                Floater(isCloud: false, tint: nightOrbTint, baseX: 0.28, baseY: 0.62, scale: 1.05, travel: 0.06, period: 88,  offset: 0.0, opacity: 0.05),
                Floater(isCloud: false, tint: nightOrbTint, baseX: 0.70, baseY: 0.36, scale: 0.85, travel: 0.05, period: 108, offset: 0.45, opacity: 0.04),
                Floater(isCloud: false, tint: nightOrbTint, baseX: 0.52, baseY: 0.86, scale: 0.70, travel: 0.05, period: 124, offset: 0.8, opacity: 0.03),
            ]
        }
    }

    private var cloudTint: Color     { Color(light: "#C9D4E2", dark: "#7C8AA8") }
    private var duskCloudTint: Color { Color(light: "#D6BEA8", dark: "#8A6E78") }
    private var dawnOrbTint: Color   { Color(light: "#E8C9A4", dark: "#6E7AA0") }
    private var nightOrbTint: Color  { Color(light: "#B6C0D6", dark: "#3E4A74") }
}

private struct Floater {
    let isCloud: Bool
    let tint: Color
    let baseX: CGFloat
    let baseY: CGFloat
    let scale: CGFloat
    let travel: CGFloat
    let period: Double
    let offset: Double
    let opacity: Double
}

public extension View {

    func timeOfDayBackground(_ dayPart: DayPart = .current, animated: Bool = true) -> some View {
        background(TimeOfDayBackground(dayPart: dayPart, animated: animated))
    }
}

#if DEBUG
#Preview("Time of Day — all four parts") {
    VStack(spacing: 0) {
        ForEach(DayPart.allCases, id: \.self) { part in
            ZStack {
                TimeOfDayBackground(dayPart: part)
                VStack(spacing: 4) {
                    Text(part.rawValue.uppercased())
                        .font(StrandFont.overline)
                        .tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("88")
                        .font(StrandFont.display(44))
                        .foregroundStyle(StrandPalette.textPrimary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    .frame(width: 360, height: 720)
    .preferredColorScheme(.dark)
}
#endif
