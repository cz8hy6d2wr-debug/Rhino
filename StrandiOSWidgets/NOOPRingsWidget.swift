import WidgetKit
import SwiftUI
import StrandDesign

private struct RingGauge: View {
    let value: Int?
    let maxValue: Double
    let tint: Color
    let label: String
    var decimals: Int = 0

    private var fraction: Double {
        guard let value else { return 0 }
        return max(0, min(1, Double(value) / maxValue))
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(StrandPalette.hairline, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(value.map(String.init) ?? "–")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 52, height: 52)
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(StrandPalette.textTertiary)
        }
    }
}

struct NOOPRingsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NOOPEntry

    private var snap: WidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .systemMedium:
            HStack(spacing: 0) {
                RingGauge(value: snap.recovery, maxValue: 100, tint: StrandPalette.chargeColor, label: "Recovery")
                    .frame(maxWidth: .infinity)
                RingGauge(value: snap.effort, maxValue: 100, tint: StrandPalette.effortColor, label: "Strain")
                    .frame(maxWidth: .infinity)
                RingGauge(value: snap.rest, maxValue: 100, tint: StrandPalette.restColor, label: "Rest")
                    .frame(maxWidth: .infinity)
            }
            .padding(12)
        default:

            RingGauge(value: snap.recovery, maxValue: 100, tint: StrandPalette.chargeColor, label: "Recovery")
                .padding(12)
        }
    }
}

struct NOOPRingsWidget: Widget {
    static let kind = NoopWidgetFamilyRegistry.family(.rings).configurationKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NOOPProvider()) { entry in
            if #available(iOS 17.0, *) {
                NOOPRingsWidgetView(entry: entry).widgetURL(WidgetLink.today.url).noopStorageGate()
                    .containerBackground(StrandPalette.surfaceBase, for: .widget)
            } else {
                NOOPRingsWidgetView(entry: entry).widgetURL(WidgetLink.today.url)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName(NoopWidgetFamilyRegistry.family(.rings).title)
        .description("Recovery, Strain and Rest as three rings.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
