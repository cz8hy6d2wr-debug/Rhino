import SwiftUI

public struct BrandMark: View {

    public var size: CGFloat

    public init(size: CGFloat = 120) {
        self.size = size
    }

    private let openFraction: Double = 0.80
    private var startAngle: Angle { .degrees(-90) }

    private var ringInset: CGFloat { size * 0.20 }
    private var ringWidth: CGFloat { size * 0.13 }
    private var ringDiameter: CGFloat { size - ringInset * 2 }
    private var coreDiameter: CGFloat { size * 0.18 }
    private var rimWidth: CGFloat { max(1, size * 0.008) }

    public var body: some View {
        ZStack {
            navyTile
            goldRing
            coreDot
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("NOOP"))
        .accessibilityAddTraits(.isImage)
    }

    private var navyTile: some View {
        Circle()
            .fill(
                LinearGradient(
                    colors: [Color(hex: "#1A1E24"), Color(hex: "#0E1116")],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            .overlay(
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#2A2F37").opacity(0.5), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                    .opacity(0.6)
            )

            .overlay(
                Circle().strokeBorder(StrandPalette.hairline, lineWidth: rimWidth)
            )
    }

    private var goldRing: some View {
        RecoveryArc(
            startAngle: startAngle,
            spanDegrees: 360 * openFraction,
            fraction: 1,
            lineWidth: ringWidth
        )
        .stroke(
            StrandPalette.chargeColor,
            style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
        )
        .frame(width: ringDiameter, height: ringDiameter)
    }

    private var coreDot: some View {
        Circle()
            .fill(Color.white)
            .frame(width: coreDiameter, height: coreDiameter)
    }
}

#if DEBUG
#Preview("BrandMark — sizes") {
    VStack(spacing: 40) {
        BrandMark(size: 120)
        HStack(spacing: 28) {
            BrandMark(size: 72)
            BrandMark(size: 44)
            BrandMark(size: 28)
        }
    }
    .padding(48)
    .frame(width: 420, height: 460)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
