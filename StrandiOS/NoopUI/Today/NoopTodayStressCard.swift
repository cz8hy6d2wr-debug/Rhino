#if os(iOS)
import StrandAnalytics
import SwiftUI

struct NoopTodayStressCard: View {
    @Environment(\.noopSkyBehind) private var skyBehind
    let timeline: [(time: Date, level: Double?, masked: Bool)]
    let open: () -> Void

    private var current: Double? { timeline.last(where: { $0.level != nil })?.level }
    private var highMinutes: Int { timeline.filter { ($0.level ?? 0) >= DaytimeStress.highBandFloor }.count * 30 }
    private var tone: Color { current.map(NoopStressPalette.color) ?? NoopStressPalette.low }

    var body: some View {
        Button {
            NoopHaptics.play(.tick)
            open()
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "gauge.with.dots.needle.50percent").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tone)
                        .frame(width: 28, height: 28).background(tone.opacity(0.16), in: Circle())
                    Text("Stress").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                if let current {
                    reading(current)
                    bars
                } else {
                    Text("Stress reads once the strap has about an hour of heart rate while you're still.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [tone.opacity(0.16), NoopHTMLColor.card(sky: skyBehind)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(tone.opacity(0.25), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(current.map { String(localized: "Stress \(NoopStressPalette.name($0)) now") } ?? String(localized: "Stress"))
    }

    private func reading(_ level: Double) -> some View {
        let shown: String = NoopStressPalette.shown(level).formatted(.number.precision(.fractionLength(1)))
        let high: String = highMinutes > 0 ? String(localized: "\(NoopStressSheet.clock(highMinutes)) high so far")
                                           : String(localized: "Nothing high yet")
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(shown)
                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.ink)
            Text(NoopStressPalette.name(level).noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(tone)
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(NoopStressPalette.high).frame(width: 6, height: 6)
                Text(high).font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit().foregroundStyle(NoopHTMLColor.copy)
            }
        }
    }

    private var bars: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(timeline.enumerated()), id: \.offset) { _, p in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(p.level.map(NoopStressPalette.color) ?? Color.white.opacity(p.masked ? 0.14 : 0.07))
                    .frame(height: p.level.map { 6 + CGFloat(min(3, $0) / 3) * 34 } ?? 4)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 40, alignment: .bottom)
    }
}
#endif
