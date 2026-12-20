#if !os(watchOS)

import SwiftUI

public struct ChartTooltip: View {

    public var value: String

    public var label: String?

    public var accent: Color?

    public init(value: String, label: String? = nil, accent: Color? = nil) {
        self.value = value
        self.label = label
        self.accent = accent
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let accent {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                    .shadow(color: accent.opacity(0.8), radius: 3)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(StrandFont.captionNumber)
                    .fontWeight(.semibold)
                    .foregroundStyle(StrandPalette.textPrimary)
                if let label {
                    Text(label)
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(NoopPanelSurface(cornerRadius: 8, elevated: true))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label != nil ? "\(value), \(label!)" : value)
    }
}

public struct ChartTooltipPlacement {

    public static func position(
        anchor: CGPoint,
        tooltipSize: CGSize,
        in container: CGSize,
        gap: CGFloat = 12
    ) -> CGPoint {
        let halfW = tooltipSize.width / 2
        let halfH = tooltipSize.height / 2

        var y = anchor.y - gap - halfH
        if y - halfH < 0 {

            y = anchor.y + gap + halfH
        }
        y = min(max(y, halfH), max(halfH, container.height - halfH))

        var x = anchor.x
        x = min(max(x, halfW), max(halfW, container.width - halfW))

        return CGPoint(x: x, y: y)
    }
}

public enum ChartHoverMath {

    public static func nearestIndex(toX x: CGFloat, count: Int, width: CGFloat) -> Int? {
        guard count > 0 else { return nil }
        guard count > 1, width > 0 else { return 0 }
        let step = width / CGFloat(count - 1)
        let raw = Int((x / step).rounded())
        return min(max(raw, 0), count - 1)
    }

    public static func nearestIndex(toX x: CGFloat, xs: [CGFloat]) -> Int? {
        guard !xs.isEmpty else { return nil }
        var best = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (i, px) in xs.enumerated() {
            let d = abs(px - x)
            if d < bestDist { bestDist = d; best = i }
        }
        return best
    }
}

public struct CrosshairRule: View {
    public var x: CGFloat
    public var height: CGFloat
    public var color: Color

    public init(x: CGFloat, height: CGFloat, color: Color = StrandPalette.hairlineStrong) {
        self.x = x
        self.height = height
        self.color = color
    }

    public var body: some View {
        Path { p in
            p.move(to: CGPoint(x: x, y: 0))
            p.addLine(to: CGPoint(x: x, y: height))
        }
        .stroke(
            color,
            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
        )
        .allowsHitTesting(false)
    }
}

public struct HighlightDot: View {
    public var color: Color
    public var diameter: CGFloat

    public init(color: Color, diameter: CGFloat = 9) {
        self.color = color
        self.diameter = diameter
    }

    public var body: some View {

        ZStack {
            Circle()
                .fill(StrandPalette.surfaceBase)
                .frame(width: diameter + 3, height: diameter + 3)
            Circle()
                .fill(color)
                .frame(width: diameter, height: diameter)
        }
        .allowsHitTesting(false)
    }
}

struct NowCapDot: View {
    var color: Color

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.30)).frame(width: 18, height: 18)
            Circle().fill(color.opacity(0.65)).frame(width: 11, height: 11)
            Circle().fill(StrandPalette.tipCore).frame(width: 5, height: 5)
        }
        .allowsHitTesting(false)
    }
}

public struct PositionedTooltip: View {
    public var anchor: CGPoint
    public var container: CGSize
    public var tooltip: ChartTooltip

    @State private var measured: CGSize = .zero

    public init(anchor: CGPoint, container: CGSize, tooltip: ChartTooltip) {
        self.anchor = anchor
        self.container = container
        self.tooltip = tooltip
    }

    public var body: some View {
        tooltip
            .background(
                GeometryReader { g in
                    Color.clear
                        .onAppear { measured = g.size }
                        .onChangeCompat(of: g.size) { measured = $0 }
                }
            )
            .position(
                ChartTooltipPlacement.position(
                    anchor: anchor,
                    tooltipSize: measured == .zero ? CGSize(width: 90, height: 40) : measured,
                    in: container
                )
            )
            .transition(.opacity)
            .allowsHitTesting(false)
    }
}

#if DEBUG
#Preview("ChartTooltip") {
    VStack(spacing: 24) {
        ChartTooltip(value: "Recovery 88", label: "Tue 3 Jun", accent: StrandPalette.recoveryColor(88))
        ChartTooltip(value: "62 ms", label: "HRV · sample 14")
        ChartTooltip(value: "18.7", label: "STRAIN · all-out", accent: StrandPalette.strainColor(18.7))
    }
    .padding(40)
    .frame(width: 320, height: 240)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
#endif
