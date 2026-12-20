#if os(iOS)
import SwiftUI
import Charts
import UIKit
import StrandAnalytics
import WhoopStore

struct NoopInstrumentCompareScreen: View {
    var navigation: NoopNavigation
    @Binding var range: NoopInstrumentRange
    let data: NoopInstrumentData
    @Environment(\.noopAccent) private var accent
    @Environment(Repository.self) private var repo
    @State private var findings: [PersonalInsight] = []

    private var model: NoopInstrumentComparisonModel {
        data.comparison(
            firstKey: navigation.instrumentCompareAKey,
            secondKey: navigation.instrumentCompareBKey,
            shift: navigation.instrumentCompareShift,
            range: range
        )
    }

    var body: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 0) {
                NoopInstrumentBackHeader(label: "Trends") {
                    navigation.back(or: .trends)
                }

                VStack(alignment: .leading, spacing: 6) {

                    Text(data.isPrototype
                         ? "Two signals over the same days, each on its own scale. The shift control asks whether one of them arrives a day late."
                         : "Two signals over the same days, each on its own scale. The shift control compares readings on the same day and up to two days apart.")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: NoopSpace.l) {
                    HStack(spacing: 8) {
                        NoopInstrumentCompareSlotButton(tag: "A", signal: model.first, color: NoopCompareColors.a) {
                            navigation.show(.instrumentSignalPickerA)
                        }
                        NoopInstrumentCompareSlotButton(tag: "B", signal: model.second, color: NoopCompareColors.b) {
                            navigation.show(.instrumentSignalPickerB)
                        }
                    }

                    NoopInstrumentRangeControl(
                        range: $range,
                        worn: model.worn,
                        availableDays: data.historyCount
                    )

                    movesCard

                    comparisonChartCard
                    comparisonFitCard
                    comparisonShiftCard

                    Text("Two lines that move together is not one causing the other. The fit is only drawn when it clears the bar, and it is left off when it does not.")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .lineSpacing(3.9)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                }
                .padding(.top, 14)
            }
        }
    }

    @ViewBuilder private var movesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WHAT MOVES YOUR NUMBERS").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.3)
                .foregroundStyle(NoopHTMLColor.copy)
            if findings.isEmpty {
                Text("Log habits like caffeine, a late meal or water, and once there are 10 days with and 10 without, this shows what lines up with your numbers.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(findings.prefix(6).enumerated()), id: \.offset) { _, f in
                let color = f.isGood ? NoopHTMLColor.green : NoopHTMLColor.blush
                HStack(alignment: .top, spacing: 12) {
                    Text((f.delta < 0 ? "−" : "+") + PersonalInsight.format(abs(f.delta), unit: f.unit))
                        .font(NoopHTMLFont.outfit(NoopType.body, weight: .medium)).monospacedDigit()
                        .foregroundStyle(color)
                        .frame(width: 64, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.input.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text(f.outcome.noopLocalized + " · " + NoopMetricSheet.patternLine(f))
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.03)))
                .accessibilityElement(children: .combine)
            }
            if !findings.isEmpty {
                Text("From your own days. A link, not proof of cause.")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
        .modifier(NoopMetricSection(flat: true))
        .task(id: repo.refreshSeq) { findings = await repo.personalInsights() }
    }

    private var comparisonChartCard: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            if let headline = model.headline {
                Text(headline.noopLocalized)
                    .font(NoopHTMLFont.outfit(NoopType.body + 2, weight: .light))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            NoopCompareChart(model: model)
            HStack(spacing: 16) {
                comparisonLegend(color: NoopCompareColors.a, label: model.first.name, scale: "left scale")
                comparisonLegend(color: NoopCompareColors.b, label: model.secondLegend, scale: "right scale")
            }
            Text("Lines are 7-day averages; dots are single days. Press and drag to read any day.")
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
        }
        .modifier(NoopMetricSection(flat: true))
    }

    private func comparisonLegend(color: Color, label: String, scale: String) -> some View {
        HStack(spacing: 7) {
            Capsule().fill(color).frame(width: 16, height: 4)
            VStack(alignment: .leading, spacing: 0) {
                Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .lineLimit(1)
                Text(scale).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
    }

    private var comparisonFitCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(model.clears ? "The fit" : "No fit drawn")
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text("\(model.fitCount) nights with both")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .monospacedDigit()
            }
            Text(model.fitCoefficient.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                .tracking(-0.6)
                .monospacedDigit()
                .foregroundStyle(NoopHTMLColor.ink)
            Text("Each signal uses its own value scale; line height compares patterns, not equal units. " + model.fitRead)
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .modifier(NoopMetricSection(flat: true))
    }

    private var comparisonShiftCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Shift by a day")
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text(model.bestLabel.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
            }

            HStack(spacing: 5) {
                ForEach(model.shifts) { option in
                    Button {
                        noopWithAnimation(NoopMotion.swap) {
                            navigation.instrumentCompareShift = option.lag
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(option.label.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(option.selected ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Text(option.coefficient.noopLocalized)
                                .font(NoopHTMLFont.outfit(NoopType.body))
                                .monospacedDigit()
                                .foregroundStyle(option.selected ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(option.selected ? accent.fill.opacity(0.20) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).stroke(option.selected ? accent.fill.opacity(0.45) : Color.white.opacity(0.06), lineWidth: 0.5))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
            }

            Text(model.shiftRead.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.copy)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .modifier(NoopMetricSection(flat: true))
    }
}

struct NoopInstrumentCompareSlotButton: View {
    let tag: String
    let signal: NoopInstrumentSignal
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(tag.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x0B0E1A))
                    .frame(width: 22, height: 22)
                    .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(signal.name.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1)
                    Text(signal.behavior ? "days a week" : signal.unit)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

enum NoopCompareColors {
    static let a = Color(hex: 0x9AA7E0)
    static let b = Color(hex: 0x3CD7C9)
}

struct NoopCompareChart: View {
    let model: NoopInstrumentComparisonModel
    @State private var reveal: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Point: Identifiable {
        let date: Date, series: String, value: Double, shown: Double
        var id: String { series + date.description }
    }

    private static func rolling(_ values: [Double?]) -> [Double?] {
        values.indices.map { i in
            let w = values[max(0, i - 6)...i].compactMap { $0 }
            return w.count >= 3 ? w.reduce(0, +) / Double(w.count) : nil
        }
    }

    var body: some View {
        let days = model.days
        let a = model.firstValues, b = model.secondValues
        let aVals = a.compactMap { $0 }, bVals = b.compactMap { $0 }
        if days.count == a.count, days.count == b.count, aVals.count >= 2, bVals.count >= 2,
           let aLo0 = aVals.min(), let aHi0 = aVals.max(), let bLo = bVals.min(), let bHi = bVals.max() {
            let pad = max((aHi0 - aLo0) * 0.12, 1e-6)
            let aLo = aLo0 - pad, aHi = aHi0 + pad
            let bSpan = max(bHi - bLo, 1e-6)

            let toA = { (v: Double) in aLo0 + (v - bLo) / bSpan * (aHi0 - aLo0 == 0 ? 1 : aHi0 - aLo0) }
            let fromA = { (v: Double) in bLo + (v - aLo0) / (aHi0 - aLo0 == 0 ? 1 : aHi0 - aLo0) * bSpan }
            let ra = Self.rolling(a), rb = Self.rolling(b)
            let ticks = NoopChartAxis.yValues(aLo...aHi, count: 3)
            Chart {
                ForEach(days.indices, id: \.self) { i in
                    if let v = a[i] {
                        PointMark(x: .value("Day", days[i]), y: .value("A", v))
                            .symbolSize(14).foregroundStyle(NoopCompareColors.a.opacity(0.28))
                    }
                    if let v = b[i] {
                        PointMark(x: .value("Day", days[i]), y: .value("B", toA(v)))
                            .symbolSize(14).foregroundStyle(NoopCompareColors.b.opacity(0.28))
                    }
                }
                ForEach(days.indices, id: \.self) { i in
                    if let v = ra[i] {
                        AreaMark(x: .value("Day", days[i]), yStart: .value("Base", aLo), yEnd: .value("A", v), series: .value("S", "A area"))
                            .foregroundStyle(LinearGradient(colors: [NoopCompareColors.a.opacity(0.22), NoopCompareColors.a.opacity(0)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Day", days[i]), y: .value("A", v), series: .value("S", "A"))
                            .foregroundStyle(NoopCompareColors.a)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                    if let v = rb[i] {
                        LineMark(x: .value("Day", days[i]), y: .value("B", toA(v)), series: .value("S", "B"))
                            .foregroundStyle(NoopCompareColors.b)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                }
            }
            .chartYScale(domain: aLo...aHi)
            .chartYAxis {
                AxisMarks(position: .leading, values: ticks) { v in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.05))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(model.format(model.first, d)) } }
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopCompareColors.a.opacity(0.85))
                }
                AxisMarks(position: .trailing, values: ticks) { v in
                    AxisValueLabel { if let d = v.as(Double.self) { Text(model.format(model.second, fromA(d))) } }
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopCompareColors.b.opacity(0.85))
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                }
            }
            .frame(height: 240)
            .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) } }
            .noopChart(x: Date.self, snap: days) { date in
                guard let i = days.indices.min(by: { abs(days[$0].timeIntervalSince(date)) < abs(days[$1].timeIntervalSince(date)) }) else { return nil }
                let av = a[i].map { model.format(model.first, $0) } ?? "\u{2014}"
                let bv = b[i].map { model.format(model.second, $0) } ?? "\u{2014}"
                return NoopChartReadout(value: "\(av) \u{00B7} \(bv)",
                                        detail: "\(days[i].formatted(.dateTime.day().month(.abbreviated))) \u{00B7} \(model.first.name) \u{00B7} \(model.second.name)",
                                        y: a[i], tint: NoopCompareColors.a)
            }
            .onAppear {
                if reduceMotion { reveal = 1 } else { withAnimation(.easeOut(duration: 1.0).delay(0.15)) { reveal = 1 } }
            }
            .accessibilityLabel("\(model.first.name) and \(model.second.name) over \(days.count) days")
        } else {
            Text("Not enough paired readings in this window yet.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .frame(maxWidth: .infinity, minHeight: 160)
        }
    }
}

enum NoopInstrumentSignalSlot {
    case first
    case second
}

struct NoopInstrumentSignalPickerSheet: View {
    var navigation: NoopNavigation
    let slot: NoopInstrumentSignalSlot

    @AppStorage("noop.schedule.kind") private var scheduleKind = "mostly-nights"
    private var data: NoopInstrumentData {
        NoopInstrumentData.prototype.adjustedForSchedule(
            isNightWorker: NoopScheduleInference.isNightWorker(kind: scheduleKind)
        )
    }
    private var selectedKey: String {
        slot == .first ? navigation.instrumentCompareAKey : navigation.instrumentCompareBKey
    }

    var body: some View {
        GeometryReader { proxy in
            let viewportWidth = min(proxy.size.width, UIScreen.main.bounds.width)
            ZStack(alignment: .bottom) {
                NoopBackdropBlur(style: .regular, intensity: 0.18)
                Color(hex: 0x040605, alpha: 0.66)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: navigation.dismissOverlay)

                VStack(spacing: 0) {
                    VStack(spacing: 11) {
                        NoopSheetGrabber()

                        HStack(alignment: .bottom, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(slot == .first ? "First signal" : "Second signal")
                                    .font(NoopHTMLFont.sheetTitle)
                                    .tracking(-0.525)
                                    .foregroundStyle(NoopHTMLColor.ink)
                                Text("Any signal Noop keeps, including the things you log")
                                    .font(NoopHTMLFont.sans(11.5))
                                    .foregroundStyle(Color(hex: 0x7F8A85))
                            }
                            Spacer(minLength: 0)
                            Button(action: navigation.dismissOverlay) {
                                NoopCanonicalGlyph(name: .x, size: 14, color: NoopHTMLColor.inkSoft)
                                    .frame(width: 32, height: 32)
                                    .background(Color.white.opacity(0.07), in: Circle())
                            }
                            .buttonStyle(NoopHTMLPressStyle())
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 10)

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(data.signals.enumerated()), id: \.element.id) { index, signal in
                                if index > 0 {
                                    Divider().overlay(Color.white.opacity(0.055)).frame(height: 0.5)
                                }
                                Button {
                                    if slot == .first {
                                        navigation.instrumentCompareAKey = signal.key
                                    } else {
                                        navigation.instrumentCompareBKey = signal.key
                                    }
                                    navigation.dismissOverlay()
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(signal.name.noopLocalized)
                                                .font(NoopHTMLFont.sans(13.5, weight: signal.key == selectedKey ? .semibold : .regular))
                                                .foregroundStyle(signal.key == selectedKey ? Color(hex: 0xC6CEE8) : NoopHTMLColor.ink)
                                            Text(signal.group == .logged ? "what you log" : "\(signal.group.rawValue.lowercased()) · \(signal.unit)")
                                                .font(NoopHTMLFont.sans(10.5))
                                                .foregroundStyle(Color(hex: 0x7F8A85))
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                        if signal.key == selectedKey {
                                            Circle()
                                                .fill(NoopHTMLColor.night)
                                                .frame(width: 9, height: 9)
                                                .shadow(color: NoopHTMLColor.night.opacity(0.6), radius: 5)
                                        } else {
                                            Circle()
                                                .stroke(Color.white.opacity(0.16), lineWidth: 1.2)
                                                .frame(width: 9, height: 9)
                                        }
                                    }
                                    .frame(minHeight: 54)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(NoopHTMLPressStyle())
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 28)
                    }
                    .scrollIndicators(.hidden)
                }
                .frame(width: viewportWidth)
                .frame(maxHeight: proxy.size.height * 0.76)
                .background(NoopHTMLColor.card, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
                        .stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.6), radius: 22, y: -14)
                .noopDragToDismiss(navigation.dismissOverlay)
            }
            .frame(width: viewportWidth, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
#endif
