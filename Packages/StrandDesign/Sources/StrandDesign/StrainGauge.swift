#if !os(watchOS)

import SwiftUI

public struct StrainGauge: View {

    public var strain: Double

    public var outOf: Double

    public var supporting: String?
    public var diameter: CGFloat
    public var lineWidth: CGFloat
    public var showsLabel: Bool

    public var showsHover: Bool

    public var valueFormat: (Double) -> String

    public init(
        strain: Double,
        outOf: Double = 21,
        supporting: String? = nil,
        diameter: CGFloat = 200,
        lineWidth: CGFloat = 14,
        showsLabel: Bool = true,
        showsHover: Bool = true,
        valueFormat: @escaping (Double) -> String = { String(format: "Strain %.1f", $0) }
    ) {
        self.strain = strain
        self.outOf = outOf
        self.supporting = supporting
        self.diameter = diameter
        self.lineWidth = lineWidth
        self.showsLabel = showsLabel
        self.showsHover = showsHover
        self.valueFormat = valueFormat
    }

    @State private var hoverPoint: CGPoint? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public static func stateLabel(forFraction fraction: Double) -> String {
        switch min(max(fraction, 0), 1) {
        case ..<(6.0 / 21):   return String(localized: "LIGHT", bundle: .module)
        case ..<(10.0 / 21):  return String(localized: "MODERATE", bundle: .module)
        case ..<(14.0 / 21):  return String(localized: "STRENUOUS", bundle: .module)
        case ..<(18.0 / 21):  return String(localized: "HIGH", bundle: .module)
        default:              return String(localized: "ALL-OUT", bundle: .module)
        }
    }
    private var strainWord: String { Self.stateLabel(forFraction: fraction) }

    @State private var animatedFraction: Double = 0
    @State private var bloomPulse = false

    private var fraction: Double { min(max(strain / outOf, 0), 1) }

    private var tipColor: Color { StrandPalette.effortTint(fraction: fraction) }

    public var body: some View {
        ZStack {
            LayeredGauge(
                fraction: fraction,
                stops: StrandPalette.strainStops,
                tipColor: tipColor,
                numberText: strainString,
                captionText: showsLabel ? "of \(Int(outOf.rounded()))" : nil,
                stateText: showsLabel ? strainWord : nil,
                supporting: supporting,
                diameter: diameter,
                lineWidth: lineWidth,
                showsLabel: showsLabel,
                animatedFraction: animatedFraction,
                bloomActive: bloomPulse
            )
            if showsHover, let pt = hoverPoint {
                PositionedTooltip(
                    anchor: pt,
                    container: CGSize(width: diameter, height: diameter),
                    tooltip: ChartTooltip(
                        value: valueFormat(strain),
                        label: strainWord,
                        accent: tipColor
                    )
                )
                .animation(StrandMotion.fade, value: hoverPoint == nil)
            }
        }
        .frame(width: diameter, height: diameter)

        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(valueFormat(strain)))
        .accessibilityValue(Text(strainWord))
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            guard showsHover else { return }
            switch phase {
            case .active(let location): hoverPoint = location
            case .ended: hoverPoint = nil
            }
        }
        .onAppear {
            withAnimation(StrandMotion.drawIn(reduced: reduceMotion)) { animatedFraction = fraction }

            if !reduceMotion { bloomPulse = true }
        }
        .onChangeCompat(of: strain) { _ in
            withAnimation(StrandMotion.drawIn(reduced: reduceMotion)) { animatedFraction = fraction }
        }
    }

    private var strainString: String {
        String(format: "%.1f", strain)
    }
}

#if DEBUG
#Preview("StrainGauge") {
    VStack(spacing: 16) {
        HStack(spacing: 28) {
            StrainGauge(strain: 4.2, supporting: "light day", diameter: 190)
            StrainGauge(strain: 11.5, supporting: "moderate load", diameter: 190)
            StrainGauge(strain: 18.7, supporting: "all-out effort", diameter: 190)
        }
        Text("Hover a gauge for a strain + load-word tooltip.")
            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
    }
    .padding(40)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
#endif
