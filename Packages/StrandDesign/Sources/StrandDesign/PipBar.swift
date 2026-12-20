import SwiftUI

public struct PipBar: View {

    public var value: Double

    public var range: ClosedRange<Double>

    public var segments: Int

    public var tint: Color

    public var height: CGFloat

    public init(
        value: Double,
        range: ClosedRange<Double> = 0...100,
        segments: Int = 24,
        tint: Color,
        height: CGFloat = 10
    ) {
        self.value = value
        self.range = range
        self.segments = segments
        self.tint = tint
        self.height = height
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject private var motion = NoopMotionState.shared
    private var poseStill: Bool { motion.poseStill(reduceMotion) }

    @State private var animatedFraction: Double = 0

    private var countUp: Animation? {
        poseStill ? nil : .easeOut(duration: 0.6)
    }

    private var targetFraction: Double {
        let lo = range.lowerBound
        let hi = range.upperBound
        guard hi > lo else { return 0 }
        return min(max((value - lo) / (hi - lo), 0), 1)
    }

    private var pipCount: Int { max(1, segments) }

    public var body: some View {

        let gap: CGFloat = max(2, height * 0.28)
        let corner: CGFloat = 2.5

        let track = StrandPalette.surfaceInset
        let leadBase = brighten(tint)

        HStack(spacing: gap) {
            ForEach(0..<pipCount, id: \.self) { index in
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(fillStyle(for: index, track: track, leadBase: leadBase))
            }
        }
        .frame(height: height)
        .onAppear {

            withAnimation(countUp) { animatedFraction = targetFraction }
        }
        .onChangeCompat(of: value) { _ in

            withAnimation(countUp) { animatedFraction = targetFraction }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(axValue))
    }

    private func fillStyle(for index: Int, track: Color, leadBase: Color) -> Color {
        let n = Double(pipCount)
        let segStart = Double(index) / n
        let segEnd = Double(index + 1) / n
        let f = animatedFraction

        let local: Double
        if f >= segEnd {
            local = 1
        } else if f <= segStart {
            local = 0
        } else {
            local = (f - segStart) / (segEnd - segStart)
        }

        if local <= 0 { return track }

        let isLeadEdge = targetFraction > segStart && targetFraction <= segEnd
        let base = isLeadEdge ? leadBase : tint

        return local >= 1 ? base : StrandPalette.interpolate(track, base, local)
    }

    private static let white = Color(hex: "#FFFFFF")

    private func brighten(_ color: Color) -> Color {
        StrandPalette.interpolate(color, Self.white, 0.22)
    }

    private var axValue: String {

        let v = (value * 10).rounded() / 10
        let shown = v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v)
        return shown
    }
}

public struct PipBarRow: View {

    public var label: LocalizedStringKey

    public var value: Double

    public var range: ClosedRange<Double>

    public var tint: Color

    public var valueText: String

    public var unit: String?

    public var segments: Int

    public init(
        label: LocalizedStringKey,
        value: Double,
        range: ClosedRange<Double> = 0...100,
        tint: Color,
        valueText: String,
        unit: String? = nil,
        segments: Int = 24
    ) {
        self.label = label
        self.value = value
        self.range = range
        self.tint = tint
        self.valueText = valueText
        self.unit = unit
        self.segments = segments
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {

            Text(label)
                .font(StrandFont.overline)
                .tracking(StrandFont.overlineTracking)
                .textCase(.uppercase)
                .foregroundStyle(StrandPalette.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(valueText)
                    .font(StrandFont.number(30, weight: .bold))
                    .foregroundStyle(StrandPalette.textPrimary)
                if let unit {
                    Text(unit)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }

            PipBar(value: value, range: range, segments: segments, tint: tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(unit.map { "\(valueText) \($0)" } ?? valueText))
    }
}

#if DEBUG
#Preview("PipBar") {
    ScrollView {
        VStack(alignment: .leading, spacing: 24) {
            Group {
                Text("Values").strandOverline()
                labelled("0%",   PipBar(value: 0,   tint: StrandPalette.chargeColor))
                labelled("25%",  PipBar(value: 25,  tint: StrandPalette.chargeColor))
                labelled("62%",  PipBar(value: 62,  tint: StrandPalette.effortColor))
                labelled("88%",  PipBar(value: 88,  tint: StrandPalette.restColor))
                labelled("100%", PipBar(value: 100, tint: StrandPalette.statusPositive))
            }

            Group {
                Text("Segment counts & heights").strandOverline().padding(.top, 8)
                labelled("12 seg", PipBar(value: 70, segments: 12, tint: StrandPalette.effortColor))
                labelled("36 seg", PipBar(value: 70, segments: 36, tint: StrandPalette.effortColor))
                labelled("tall",   PipBar(value: 45, tint: StrandPalette.statusWarning, height: 14))
            }

            Text("In a card").strandOverline().padding(.top, 8)
            StrandCard(tint: StrandPalette.chargeColor) {
                VStack(alignment: .leading, spacing: 18) {
                    PipBarRow(label: "Charge", value: 74, tint: StrandPalette.chargeColor,
                              valueText: "74", unit: "%")
                    PipBarRow(label: "Effort", value: 9.0, range: 0...21, tint: StrandPalette.effortColor,
                              valueText: "9.0")
                    PipBarRow(label: "Rest", value: 87, tint: StrandPalette.restColor,
                              valueText: "87", unit: "%")
                }
            }

            Text("Reduce Motion renders static at the final frame.")
                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: 460, height: 720)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}

@ViewBuilder
private func labelled(_ name: String, _ bar: PipBar) -> some View {
    HStack(spacing: 14) {
        Text(name)
            .font(StrandFont.captionNumber)
            .foregroundStyle(StrandPalette.textTertiary)
            .frame(width: 52, alignment: .leading)
        bar
    }
}
#endif
