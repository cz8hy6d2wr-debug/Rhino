import WidgetKit
import SwiftUI
import StrandDesign

struct NOOPEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct NOOPProvider: TimelineProvider {
    func placeholder(in context: Context) -> NOOPEntry {
        NOOPEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (NOOPEntry) -> Void) {
        let fallback: WidgetSnapshot = context.isPreview ? .placeholder : .unavailable
        completion(NOOPEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? fallback))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NOOPEntry>) -> Void) {

        let snap = WidgetSnapshot.load() ?? .unavailable

        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [NOOPEntry(date: Date(), snapshot: snap)], policy: .after(next)))
    }
}

struct NOOPWidgetView: View {
    @Environment(\.widgetFamily) private var family

    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: NOOPEntry

    private var snap: WidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .accessoryCircular:
            recoveryGauge
        case .accessoryInline:
            Text(inlineText)
        case .accessoryRectangular:
            rectangular
        case .systemLarge:
            large
        case .systemMedium:
            medium
        default:

            small
        }
    }

    private var chargeColor: Color {
        snap.recovery != nil ? StrandPalette.chargeColor : StrandPalette.textTertiary
    }

    private var effortColor: Color {
        snap.effort != nil ? StrandPalette.effortColor : StrandPalette.textTertiary
    }

    private var restColor: Color {
        snap.rest != nil ? StrandPalette.restColor : StrandPalette.textTertiary
    }

    private var effortText: String? {
        snap.effortDisplay ?? snap.effort.map(String.init)
    }

    private var inlineText: String {
        var parts: [String] = []
        if let b = liveBpm { parts.append("\u{2665}\u{FE0E} \(b) bpm") }
        if let r = snap.rest { parts.append(String(localized: "Rest \(r)%")) }
        if parts.count < 2, let e = effortText { parts.append(String(localized: "Strain \(e)")) }
        return parts.isEmpty ? "Noop Aura" : parts.joined(separator: " · ")
    }

    private var liveBpm: Int? {
        guard let bpm = snap.bpm, entry.date.timeIntervalSince(snap.updated) < 30 * 60 else { return nil }
        return bpm
    }

    @ViewBuilder
    private var recoveryGauge: some View {
        if let bpm = liveBpm {
            VStack(spacing: -1) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(renderingMode == .fullColor
                                     ? AnyShapeStyle(Color(red: 1, green: 69 / 255, blue: 86 / 255))
                                     : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                Text("\(bpm)")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                Text("bpm")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .widgetAccentable()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Heart rate"))
            .accessibilityValue(Text("\(bpm) beats per minute"))
        } else {
            Gauge(value: Double(snap.rest ?? 0), in: 0...100) {
                Image(systemName: "moon.fill")
            } currentValueLabel: {
                Text(snap.rest.map { "\($0)" } ?? "–")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(restColor)
            .accessibilityLabel(Text("Rest"))
        }
    }

    private var rectangular: some View {

        HStack(alignment: .top, spacing: 0) {
            accessoryScore("Heart rate", symbol: "heart.fill",
                           text: liveBpm.map(String.init), tint: Color(red: 1, green: 69 / 255, blue: 86 / 255))
            accessoryScore("Strain", symbol: "figure.strengthtraining.traditional",
                           text: effortText, tint: effortColor)
            accessoryScore("Rest", symbol: "moon.fill",
                           text: snap.rest.map { "\($0)%" }, tint: restColor)
        }
    }

    private func accessoryScore(_ label: String, symbol: String, text: String?, tint: Color) -> some View {
        VStack(spacing: 1) {

            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(renderingMode == .fullColor
                                 ? AnyShapeStyle(StrandPalette.textTertiary)
                                 : AnyShapeStyle(HierarchicalShapeStyle.secondary))
            Text(text ?? "–")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(scoreStyle(hasValue: text != nil, tint: tint))
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)

        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label.noopLocalized))

        .accessibilityValue(Text(text ?? "No data"))
    }

    private func scoreStyle(hasValue: Bool, tint: Color) -> AnyShapeStyle {

        guard renderingMode == .fullColor else {
            return hasValue ? AnyShapeStyle(HierarchicalShapeStyle.primary)
                            : AnyShapeStyle(HierarchicalShapeStyle.secondary)
        }
        return hasValue ? AnyShapeStyle(tint) : AnyShapeStyle(StrandPalette.textTertiary)
    }

    private var small: some View {
        VStack(spacing: 6) {
            headerRow

            scoreRings(diameter: 40, lineWidth: 4, labelFont: .system(size: 9, weight: .medium))
            Spacer(minLength: 0)
            vitalsFooter(compact: true)
        }
        .padding(10)
    }

    private var medium: some View {
        VStack(spacing: 8) {
            headerRow
            scoreRings(diameter: 72, lineWidth: 7, labelFont: .caption2)
            Spacer(minLength: 0)
            vitalsFooter(compact: false)
        }
        .padding(12)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            scoreRings(diameter: 88, lineWidth: 8, labelFont: .caption)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                statCell("HRV", value: snap.hrv.map { "\($0)" }, unit: "ms",
                         name: "Heart rate variability",
                         spoken: snap.hrv.map { String(localized: "\($0) milliseconds") })
                statCell(String(localized: "Rest HR"), value: snap.restingHr.map { "\($0)" }, unit: "bpm",
                         name: "Resting heart rate",
                         spoken: snap.restingHr.map { String(localized: "\($0) beats per minute") })
                statCell("HR", value: snap.bpm.map { "\($0)" }, unit: "bpm",
                         name: "Heart rate",
                         spoken: snap.bpm.map { String(localized: "\($0) beats per minute") })
                statCell("Battery", value: snap.batteryPct.map { "\($0)%" },
                         name: String(localized: "Strap battery"),
                         spoken: snap.batteryPct.map { String(localized: "\($0) percent") })
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private var headerRow: some View {

        HStack {
            Spacer()
            Circle()
                .fill(snap.bonded ? StrandPalette.statusPositive : StrandPalette.statusCritical)
                .frame(width: 8, height: 8)
                .accessibilityLabel(snap.bonded ? Text("Connected") : Text("Disconnected"))
        }
    }

    private func scoreRings(diameter: CGFloat, lineWidth: CGFloat, labelFont: Font) -> some View {
        HStack(alignment: .top, spacing: 0) {
            WidgetScoreRing(
                text: snap.recovery.map(String.init),
                fraction: snap.recovery.map { Double($0) / 100 },
                label: "Recovery",
                color: chargeColor,
                diameter: diameter,
                lineWidth: lineWidth,
                labelFont: labelFont,
                accessibilityOutOf: 100
            )
            WidgetScoreRing(
                text: effortText,

                fraction: snap.effort.map { Double($0) / 100 },
                label: "Strain",
                color: effortColor,
                diameter: diameter,
                lineWidth: lineWidth,
                labelFont: labelFont,
                accessibilityOutOf: (snap.effortWhoop == true) ? 21 : 100
            )
            WidgetScoreRing(
                text: snap.rest.map(String.init),
                fraction: snap.rest.map { Double($0) / 100 },
                label: "Rest",
                color: restColor,
                diameter: diameter,
                lineWidth: lineWidth,
                labelFont: labelFont,
                accessibilityOutOf: 100
            )
        }
        .frame(maxWidth: .infinity)
    }

    private func vitalsFooter(compact: Bool) -> some View {
        HStack {
            vital(symbol: "heart.fill", text: snap.bpm.map(String.init),
                  name: String(localized: "Heart rate"), spoken: snap.bpm.map { String(localized: "\($0) beats per minute") })
            Spacer()
            if !compact, let hrv = snap.hrv {
                vital(symbol: "waveform.path.ecg", text: "\(hrv)",
                      name: String(localized: "Heart rate variability"), spoken: String(localized: "\(hrv) milliseconds"))
                Spacer()
            }
            vital(symbol: "battery.50", text: snap.batteryPct.map { "\($0)%" },
                  name: String(localized: "Strap battery"), spoken: snap.batteryPct.map { String(localized: "\($0) percent") })
        }
        .font(.caption2)
        .foregroundStyle(StrandPalette.textSecondary)
        .labelStyle(.titleAndIcon)
    }

    private func vital(symbol: String, text: String?, name: String, spoken: String?) -> some View {
        Label(text ?? "–", systemImage: symbol)

            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name))
            .accessibilityValue(Text(spoken ?? "No data"))
    }

    private func statCell(_ label: String, value: String?, unit: String? = nil,
                          tint: Color = StrandPalette.textPrimary,
                          name: String? = nil, spoken: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "–")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : tint)
                if let unit, value != nil {
                    Text(unit).font(.caption2).foregroundStyle(StrandPalette.textTertiary)
                }
            }
            Text(label.noopLocalized).font(.caption2).foregroundStyle(StrandPalette.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name ?? label))
        .accessibilityValue(Text(spoken ?? value ?? "No data"))
    }
}

private struct WidgetScoreRing: View {

    let text: String?

    let fraction: Double?
    let label: String
    let color: Color
    let diameter: CGFloat
    let lineWidth: CGFloat
    let labelFont: Font
    let accessibilityOutOf: Int

    private var clampedFraction: CGFloat {
        guard let fraction else { return 0 }
        return CGFloat(min(max(fraction, 0), 1))
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(StrandPalette.textPrimary.opacity(0.10),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                if fraction != nil {
                    Circle()

                        .trim(from: 0, to: max(0.0001, clampedFraction))
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(text ?? "–")
                    .font(StrandFont.rounded(diameter * 0.34, weight: .bold))
                    .foregroundStyle(text == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, lineWidth + 2)
            }
            .frame(width: diameter, height: diameter)
            Text(label)
                .font(labelFont)
                .foregroundStyle(StrandPalette.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(text.map { String(localized: "\($0) out of \(accessibilityOutOf)") } ?? String(localized: "unavailable")))
    }
}

struct NOOPWidget: Widget {
    static let kind = NoopWidgetFamilyRegistry.family(.glanceable).configurationKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: NOOPProvider()) { entry in
            if #available(iOS 17.0, *) {
                NOOPWidgetView(entry: entry).widgetURL(WidgetLink.recovery.url).noopStorageGate()
                    .containerBackground(StrandPalette.surfaceBase, for: .widget)
            } else {
                NOOPWidgetView(entry: entry).widgetURL(WidgetLink.recovery.url)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName(NoopWidgetFamilyRegistry.family(.glanceable).title)
        .description("Recovery, Strain and Rest as score rings, plus live HR and strap battery at a glance.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryInline, .accessoryRectangular
        ])
    }
}
