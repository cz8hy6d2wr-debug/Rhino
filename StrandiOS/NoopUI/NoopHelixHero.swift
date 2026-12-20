#if os(iOS)
import StrandDesign
import SwiftUI

struct NoopHelixMarker: Identifiable {
    let id: String
    let outOfBand: Bool

    var missing = false
}

struct NoopHelixHero: View {

    let markers: [NoopHelixMarker]

    var secondsPerTurn: Double = 9
    var columns: Int = 58
    var turns: Double = 2.4
    var amplitude: CGFloat = 36
    var height: CGFloat = 210

    var burstStart: Date? = nil

    private let waveCycle: Double = 3.6
    private let waveLead: Double = 2.9
    private let swayCycle: Double = 17
    private let glowCycle: Double = 9

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var motion = NoopMotionState.shared

    private var anyOut: Bool { markers.contains(where: \.outOfBand) }

    private var paused: Bool {
        motion.heroStill(reduceMotion) || scenePhase != .active
    }

    private var lean: Bool { motion.isHot }

    var body: some View {
        NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0, paused: paused, hero: true) { timeline in

            let t = paused
                ? secondsPerTurn * 0.25
                : timeline.date.timeIntervalSinceReferenceDate

            ZStack {
                glow(t: t)
                Canvas(opaque: false, rendersAsynchronously: true) { context, size in
                    draw(context: &context, size: size, t: t)
                }
            }
        }
        .frame(height: height)

        .accessibilityHidden(true)
    }

    private func glow(t: Double) -> some View {
        let hue = anyOut ? NoopHTMLColor.warm : NoopHTMLColor.green
        let breath = paused
            ? 0.85
            : 0.65 + 0.35 * (1 - cos(2 * Double.pi * t / glowCycle)) / 2
        return RadialGradient(
            stops: [
                .init(color: hue.opacity(0.17), location: 0),
                .init(color: hue.opacity(0), location: 0.65)
            ],
            center: .center,
            startRadius: 0,
            endRadius: 170
        )
        .frame(width: 340, height: 210)
        .blur(radius: 24)
        .opacity(breath)
        .allowsHitTesting(false)
    }

    private func draw(context: inout GraphicsContext, size: CGSize, t: Double) {
        let omega = 2 * Double.pi / secondsPerTurn

        let sway = paused ? 0 : 7 * sin(2 * Double.pi * t / swayCycle)
        let midY = size.height / 2
        let inset: CGFloat = 20
        let usableWidth = size.width - inset * 2
        let originX = inset + CGFloat(sway)

        drawDust(context: &context, size: size, t: t)

        for (index, marker) in markers.enumerated() {
            let f = fraction(for: index)
            let phase = omega * t + f * turns * 2 * .pi
            let x = originX + usableWidth * CGFloat(f)
            let hue = marker.outOfBand ? NoopHTMLColor.warm : NoopHTMLColor.green
            let flash = marker.missing ? 0 : wave(f: f, t: t)

            let extent = max(0.03, abs(sin(phase)))
            let dy = amplitude * CGFloat(extent)
            let presence = (0.2 + 0.75 * extent) * (marker.missing ? 0.3 : 1)

            let top = CGPoint(x: x, y: midY - dy)
            let bottom = CGPoint(x: x, y: midY + dy)
            var line = Path()
            line.move(to: top)
            line.addLine(to: bottom)

            let edge = marker.outOfBand ? 0.12 : 0.06
            let peak = marker.outOfBand ? 0.95 : 0.50
            context.stroke(
                line,
                with: .linearGradient(
                    Gradient(colors: [
                        hue.opacity(edge * presence),
                        hue.opacity((peak + 0.05 * flash) * presence),
                        hue.opacity(edge * presence)
                    ]),
                    startPoint: top,
                    endPoint: bottom
                ),
                lineWidth: marker.outOfBand ? 2.4 : marker.missing ? 0.8 : 1.4
            )

            if flash > 0.01, !lean {
                var flashContext = context
                flashContext.addFilter(.blur(radius: marker.outOfBand ? 5 : 3.5))
                flashContext.stroke(
                    line,
                    with: .color(hue.opacity(0.9 * flash * presence)),
                    lineWidth: marker.outOfBand ? 3.2 : 2
                )
            }
        }

        for column in 0..<columns {
            let f = Double(column) / Double(columns - 1)
            let x = originX + usableWidth * CGFloat(f)
            let base = omega * t + f * turns * 2 * .pi
            let diameter = 2.2 + CGFloat(hash(column)) * 1.4
            let flash = wave(f: f, t: t)

            for strand in 0..<2 {
                let phase = base + Double(strand) * .pi
                for ghost in stride(from: 2, through: 1, by: -1) where !lean {
                    node(
                        &context,
                        x: x,
                        midY: midY,
                        phase: phase - Double(ghost) * 0.045 * 2 * .pi,
                        diameter: diameter * (1 - 0.22 * CGFloat(ghost)),
                        color: Self.ghost.opacity(0.30 - 0.09 * Double(ghost)),
                        halo: nil
                    )
                }
                node(
                    &context,
                    x: x,
                    midY: midY,
                    phase: phase,
                    diameter: diameter,
                    color: Self.nodeFill.opacity(0.90 + 0.10 * flash),
                    halo: lean ? nil : (NoopHTMLColor.green.opacity(0.70), flash)
                )
            }
        }

        for (index, marker) in markers.enumerated() {
            let f = fraction(for: index)
            let x = originX + usableWidth * CGFloat(f)
            let base = omega * t + f * turns * 2 * .pi
            let flash = marker.missing ? 0 : wave(f: f, t: t)
            let fill = marker.outOfBand ? Self.warmLight : Self.greenLight
            let hue = marker.outOfBand ? NoopHTMLColor.warm : NoopHTMLColor.green
            for strand in 0..<2 {
                node(
                    &context,
                    x: x,
                    midY: midY,
                    phase: base + Double(strand) * .pi,
                    diameter: marker.outOfBand ? 6.6 : marker.missing ? 3.6 : 5.4,
                    color: marker.missing ? Self.nodeFill.opacity(0.35) : fill,
                    halo: marker.missing ? nil : (hue.opacity(0.85), flash)
                )
            }
        }
    }

    private func fraction(for index: Int) -> Double {
        guard markers.count != 7 else { return 0.06 + Double(index) * 0.147 }
        guard markers.count > 1 else { return 0.5 }
        return 0.06 + Double(index) * (0.88 / Double(markers.count - 1))
    }

    private func node(
        _ context: inout GraphicsContext,
        x: CGFloat,
        midY: CGFloat,
        phase: Double,
        diameter: CGFloat,
        color: Color,
        halo: (Color, Double)?
    ) {
        let y = midY + amplitude * CGFloat(sin(phase))
        let depth = cos(phase)
        let scale = 0.89 + 0.31 * CGFloat(depth)
        let alpha = 0.64 + 0.36 * depth
        let radius = diameter * scale / 2

        if let (haloColor, flash) = halo {
            let haloRadius = radius * 3.2
            let rect = CGRect(
                x: x - haloRadius,
                y: y - haloRadius,
                width: haloRadius * 2,
                height: haloRadius * 2
            )
            let strength = haloColor.opacity(alpha * (0.55 + 0.45 * flash))
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: strength, location: 0),
                        .init(color: strength.opacity(0), location: 1)
                    ]),
                    center: CGPoint(x: x, y: y),
                    startRadius: radius * 0.6,
                    endRadius: haloRadius
                )
            )
        }

        context.fill(
            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
            with: .color(color.opacity(alpha))
        )
    }

    private func drawDust(context: inout GraphicsContext, size: CGSize, t: Double) {
        for index in 0..<16 {
            let diameter = 1 + CGFloat(hash(index + 77)) * 2
            let x = CGFloat(hash(index + 12)) * size.width
            let period = 8 + hash(index + 5) * 9
            let u = paused
                ? 0.25
                : ((t / period) + hash(index + 2)).truncatingRemainder(dividingBy: 1)
            let y = (0.06 + CGFloat(hash(index + 64)) * 0.88) * size.height
                + 6 * CGFloat(sin(2 * .pi * u))
            let alpha = 0.12 + 0.48 * (0.5 + 0.5 * sin(2 * .pi * u))
            context.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: diameter, height: diameter)),
                with: .color(Self.nodeFill.opacity(alpha * 0.5))
            )
        }
    }

    private func wave(f: Double, t: Double) -> Double {
        guard !paused else { return 0 }
        let u = ((t + f * waveLead) / waveCycle).truncatingRemainder(dividingBy: 1)
        let ramp = max(0, 1 - abs(u - 0.84) / 0.12)
        var burst = 0.0
        if let start = burstStart?.timeIntervalSinceReferenceDate {
            let front = (t - start) / 1.8
            if front > -0.3, front < 1.3 { burst = max(0, 1 - abs(front - f) / 0.22) }
        }
        return max(ramp * ramp, burst * burst)
    }

    private func hash(_ n: Int) -> Double {
        let x = sin(Double(n) * 127.1 + 311.7) * 43_758.5453
        return x - x.rounded(.down)
    }

    private static let greenLight = Color(hex: 0xE8FFF4)
    private static let ghost = Color(hex: 0x8CEFC0)
    private static let nodeFill = Color(hex: 0xCEFFE7)
    private static let warmLight = Color(hex: 0xF6DCB4)
}
#endif
