import SwiftUI
import Charts
import StrandAnalytics
import StrandFitness
import StrandTraining
import WhoopStore

struct NoopActivityBackdrop: View {
    let tint: Color

    var center: UnitPoint = UnitPoint(x: 0.12, y: 0.1)

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas
            RadialGradient(colors: [tint.opacity(0.30), tint.opacity(0.10), .clear], center: center,
                           startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}

struct NoopSessionHero: View {
    let symbol: String
    let kind: String
    let title: String
    let when: String
    var source: String = "Rhino"
    var badge: String? = nil
    var tint: Color = NoopHTMLColor.volt

    var ink: Color = NoopHTMLColor.voltInk

    var celebrate = false

    var share: NoopShareContent? = nil

    var weather: (symbol: String, text: String)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
            ZStack {
                Circle().fill(RadialGradient(colors: [tint.opacity(0.42), tint.opacity(0)], center: .center,
                                             startRadius: 20, endRadius: 50))
                    .frame(width: 100, height: 100)
                Circle()
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: tint.opacity(0.35), radius: 10, y: 4)
                    .frame(width: 72, height: 72)
                Image(systemName: symbol).font(.system(size: 31, weight: .semibold))
                    .foregroundStyle(ink)
                    .symbolEffect(.bounce, value: celebrate)
                if celebrate { NoopCelebrationRing(tint: tint) }
            }
            .frame(width: 100, height: 100)
            .padding(.leading, -14)
            .padding(.top, 6)
            Spacer()
            if let share { NoopShareButton(content: share).padding(.top, 14) }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { kindLabel; badgeLabel }
                VStack(alignment: .leading, spacing: 6) { kindLabel; badgeLabel }
            }
            Text(title.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title1, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(2).minimumScaleFactor(0.75)
            VStack(alignment: .leading, spacing: 6) {
                Label(when, systemImage: "calendar").labelStyle(NoopSessionMetaLabel())
                Label(source, systemImage: "dot.radiowaves.left.and.right").labelStyle(NoopSessionMetaLabel())
                if let weather {
                    Label(weather.text, systemImage: weather.symbol).labelStyle(NoopSessionMetaLabel())
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var kindLabel: some View {
        Text(kind.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(tint)
    }

    @ViewBuilder private var badgeLabel: some View {
        if let badge {
            Text(badge.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(tint)
                .padding(.horizontal, 7).frame(minHeight: 18).background(tint.opacity(0.13), in: Capsule())
        }
    }
}

private struct NoopSessionMetaLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: 13)).foregroundStyle(NoopHTMLColor.faint).frame(width: 18)
            configuration.title.font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
        }
    }
}

struct NoopSessionHeading<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                if let subtitle {
                    Text(subtitle.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            Spacer()
            trailing
        }
        .padding(.top, 10)
    }
}

extension NoopSessionHeading where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct NoopSessionCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

struct NoopSessionCardTitle: View {
    let symbol: String
    let title: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
        }
    }
}

struct NoopSessionFigures: View {
    struct Item: Hashable {
        let label: String
        let value: String
        var unit: String? = nil
    }
    let items: [Item]

    var body: some View {
        NoopSessionCard {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 20) {
                ForEach(items, id: \.self) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.label.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(item.value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            if let unit = item.unit {
                                Text(unit.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct NoopSessionRingRow: View {
    let value: String
    let fraction: Double
    let title: String
    let line: String
    var colors: [Color] = [NoopHTMLColor.volt, Color(hex: 0xF2B45C), Color(hex: 0xEF7A5A)]
    var chevron = false

    var body: some View {
        NoopSessionCard {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.07), lineWidth: 6)
                    Circle().trim(from: 0, to: max(0.02, min(1, fraction)))
                        .stroke(AngularGradient(colors: colors, center: .center, startAngle: .degrees(0),
                                                endAngle: .degrees(360 * max(0.02, min(1, fraction)))),
                                style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3, weight: .semibold)).foregroundStyle(colors.last ?? NoopHTMLColor.ink)
                        .monospacedDigit().minimumScaleFactor(0.6)
                }
                .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(line.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if chevron { NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim) }
            }
        }
    }
}

struct NoopSessionHeart: View {
    let start: Int
    let end: Int
    var source: String = ""

    var sourceAvgHr: Int? = nil
    var sourcePeakHr: Int? = nil

    var chartOnly = false
    var chartHeight: CGFloat = 190

    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @State private var curve: [HRBucket] = []
    @State private var minutes: [Double] = []
    @State private var loaded = false
    @State private var recovery: HeartRateRecovery.Result?

    @Environment(\.dynamicTypeSize) private var typeSize
    private var stacked: Bool { typeSize > .large }
    private var axLabels: Bool { typeSize.isAccessibilitySize }

    static let zoneColors: [Color] = [Color(hex: 0x7C8C96), Color(hex: 0x4FB8E8), Color(hex: 0x6FCFB4),
                                      NoopHTMLColor.volt, Color(hex: 0xF2B45C), Color(hex: 0xEF7A5A)]

    private var zoneSet: HRZoneSet { profile.hrZoneSet }

    private var imported: Bool { [.apple, .lifting, .activityFile].contains(WorkoutSource.classify(source)) }

    private var strapCovers: Bool {
        let bucket = Double(Repository.workoutHrBucketSeconds(span: end - start))
        return Double(curve.count) / max(1, (Double(end - start) / bucket).rounded(.up)) >= WorkoutHeartRate.minCoverage
    }
    private var sourceName: String {
        switch WorkoutSource.classify(source) {
        case .apple: return String(localized: "Apple Health")
        case .activityFile: return source == WorkoutSource.stravaSource ? "Strava" : String(localized: "the activity file")
        default: return String(localized: "the app it came from")
        }
    }

    private func provenance(_ text: String) -> some View {
        Text(text)
            .font(NoopHTMLFont.sans(NoopType.caption))
            .foregroundStyle(NoopHTMLColor.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if imported, !strapCovers, loaded, sourceAvgHr != nil {
                sourceCard
            } else if curve.count >= 2, chartOnly {
                rateCard
            } else if curve.count >= 2 {
                NoopSessionHeading(title: "Heart")
                rateCard
                if !minutes.isEmpty { zonesCard.id("zones"); focusCard.id("focus") }
                recoveryCard
            } else if loaded, !chartOnly {
                NoopSessionHeading(title: "Heart")
                Text("No heart rate was recorded during this session.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            } else if !loaded {

                VStack(alignment: .leading, spacing: 12) {
                    if !chartOnly { NoopSkeletonBlock(width: 70, height: 16) }
                    NoopSkeletonBlock(height: 170, radius: NoopRadius.card)
                    if !chartOnly { NoopSkeletonBlock(height: 120, radius: NoopRadius.card) }
                }
                .noopSkeleton()
                .transition(.opacity)
            }
        }
        .animation(NoopMotion.reveal, value: loaded)
        .task(id: "\(start):\(end)") { await load() }
    }

    @ViewBuilder private var sourceCard: some View {
        if !chartOnly { NoopSessionHeading(title: "Heart") }
        NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                NoopSessionCardTitle(symbol: "heart.fill", title: "Heart rate")
                HStack(spacing: 0) {
                    if let avg = sourceAvgHr { figure("Avg", Double(avg)) }
                    if let peak = sourcePeakHr { figure("Max", Double(peak)) }
                }
                provenance(String(localized: "Heart rate from \(sourceName). Your strap has no full trace of this session, so there are no zones."))
            }
        }
    }

    private var rateCard: some View {
        let values = curve.map(\.bpm)
        let lowest = curve.map(\.minBpm).filter { $0 > 0 }.min() ?? values.min() ?? 0
        let highest = curve.map(\.maxBpm).max() ?? values.max() ?? 0
        let average = values.reduce(0, +) / Double(max(1, values.count))

        let lo = max(40, lowest - 6)
        let nextFloor = zoneSet.zones.map(\.lower).first { $0 > highest }
        let hi = max(highest + 6, (nextFloor ?? highest) + 4)
        let shown = zoneSet.zones.map(\.lower).enumerated().filter { $0.element >= lo && $0.element <= hi }
        let floors = shown.map(\.element)
        return NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                NoopSessionCardTitle(symbol: "heart.fill", title: "Heart rate")
                if imported {
                    provenance(strapCovers ? String(localized: "Heart rate from your strap")
                                           : String(localized: "Your strap was on for part of this session."))
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        figure("Avg", average)
                        figure("Min", lowest)
                        figure("Max", highest)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        figure("Avg", average)
                        figure("Min", lowest)
                        figure("Max", highest)
                    }
                }
                NoopChartZoomReader { zoom in Chart {
                    ForEach(shown, id: \.offset) { i, low in
                        RuleMark(y: .value("Zone \(i + 1)", low))
                            .foregroundStyle(Self.zoneColors[min(i + 1, 5)].opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    }

                    NoopGapAwareLine(points: curve.map { (date($0.ts), $0.bpm) }, tint: Color(hex: 0x6FCFB4), floor: lo,
                                     minimumGap: 120,
                                     lineStyle: AnyShapeStyle(gradient(lo: lo, hi: hi)),
                                     areaStyle: AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x6FCFB4).opacity(0.16), .clear],
                                                                             startPoint: .top, endPoint: .bottom)))
                }
                .chartYScale(domain: lo...hi)
                .chartXScale(domain: date(start)...date(end))
                .chartPlotStyle { $0.clipped() }
                .chartYAxis {

                    AxisMarks(position: .trailing, values: axLabels ? Array(Set([floors.first, floors.last].compactMap { $0 })) : floors) { _ in
                        AxisValueLabel().font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .chartXAxis {

                    AxisMarks(values: axLabels ? [] : Self.axisDates(start, end, count: NoopChartAxis.ticks(3, zoom))) { value in
                        AxisValueLabel(anchor: value.index == 0 ? .topLeading
                                       : value.index == value.count - 1 ? .topTrailing : .top,
                                       collisionResolution: .disabled) {
                            if let d = value.as(Date.self) {
                                Text(end - start < 20 * 60
                                     ? Self.elapsed(Int(d.timeIntervalSince1970) - start)
                                     : AppClock.hourMinuteFormatter().string(from: d))
                            }
                        }
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }

                .noopChart(x: Date.self, snap: curve.map { date($0.ts) }, zoom: false) { x in
                    curve.first { date($0.ts) == x }.map { p in
                        NoopChartReadout(value: "\(Int(p.bpm.rounded())) bpm",
                                         detail: AppClock.hourMinuteFormatter().string(from: date(p.ts)), y: p.bpm, tint: NoopHTMLColor.ink)
                    }
                }
                }

                .noopChartZoom()
                .frame(height: axLabels ? chartHeight * 1.3 : chartHeight)
                .id("heart-chart")
                if axLabels {
                    Text(end - start < 20 * 60
                         ? String(localized: "\(Self.elapsed(0)) to \(Self.elapsed(end - start))")
                         : String(localized: "\(AppClock.hourMinuteFormatter().string(from: date(start))) to \(AppClock.hourMinuteFormatter().string(from: date(end)))"))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                        .id("heart-times")
                }
            }
        }
    }

    static func elapsed(_ s: Int) -> String {
        s <= 0 ? "0:00" : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func axisDates(_ start: Int, _ end: Int, count: Int) -> [Date] {
        guard end > start, count > 1 else { return [Date(timeIntervalSince1970: TimeInterval(start))] }
        return (0..<count).map { Date(timeIntervalSince1970: TimeInterval(start) + Double(end - start) * Double($0) / Double(count - 1)) }
    }

    private func figure(_ label: String, _ bpm: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(bpm.rounded()))").font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                Text("bpm").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func gradient(lo: Double, hi: Double) -> LinearGradient {
        func at(_ bpm: Double) -> CGFloat { CGFloat(1 - min(1, max(0, (bpm - lo) / (hi - lo)))) }
        var stops: [Gradient.Stop] = [.init(color: Self.zoneColors[0], location: 1)]
        for (i, low) in zoneSet.zones.map(\.lower).enumerated() {
            stops.append(.init(color: Self.zoneColors[min(i, 5)], location: at(low)))
            stops.append(.init(color: Self.zoneColors[min(i + 1, 5)], location: at(low)))
        }
        stops.append(.init(color: Self.zoneColors[5], location: 0))
        return LinearGradient(stops: stops.sorted { $0.location < $1.location }, startPoint: .top, endPoint: .bottom)
    }

    private var zonesCard: some View {
        let total = max(1, minutes.reduce(0, +))
        let zones = zoneSet.zones
        return NoopSessionCard {
            VStack(alignment: .leading, spacing: 0) {
                NoopSessionCardTitle(symbol: "list.bullet.clipboard", title: "Heart rate zones").padding(.bottom, 12)
                if !stacked {
                HStack {
                    Text("Zone").frame(width: 40, alignment: .leading)
                    Spacer()
                    Text("%").frame(width: 46, alignment: .trailing)
                    Text("Time").frame(width: 56, alignment: .trailing)
                    Text("bpm").frame(width: 72, alignment: .trailing)
                }
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint).padding(.bottom, 6)
                }
                ForEach((0..<minutes.count).reversed(), id: \.self) { i in
                    let m = minutes[i]
                    let range: String = i == 0
                        ? "<\(Int(zones.first?.lower ?? 0))"
                        : i == zones.count ? ">\(Int(zones[i - 1].lower))"
                        : "\(Int(zones[i - 1].lower))–\(Int(zones[i - 1].upper))"
                    let percent = "\(Int((m / total * 100).rounded()))%"
                    if stacked {
                        stackedRow(title: String(localized: "Zone \(i)"), detail: String(localized: "\(percent) · \(clock(m)) · \(range) bpm"),
                                   share: m / total, color: Self.zoneColors[min(i, 5)], on: m > 0)
                    } else {
                    HStack(spacing: 10) {
                        Text("\(i)").font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                            .foregroundStyle(m > 0 ? NoopHTMLColor.ink : NoopHTMLColor.faint).frame(width: 20, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(Self.zoneColors[min(i, 5)])
                                    .frame(width: m > 0 ? max(8, geo.size.width * m / total) : 0)
                            }
                        }
                        .frame(height: 8)
                        Text(percent.noopLocalized).frame(width: 46, alignment: .trailing)
                        Text(clock(m)).frame(width: 56, alignment: .trailing)
                        Text(range.noopLocalized).foregroundStyle(NoopHTMLColor.faint).frame(width: 72, alignment: .trailing)
                    }
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
                    .foregroundStyle(m > 0 ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                    .frame(height: 46)
                    }
                    if i > 0 { Divider().overlay(NoopHTMLColor.border) }
                }
            }
        }
    }

    private var focusCard: some View {
        let split = CardioFocus.breakdown(secondsInZones: minutes.dropFirst().map { $0 * 60 })
        let colors: [CardioFocus.Band: Color] = [.lowAerobic: Self.zoneColors[2], .highAerobic: Self.zoneColors[3],
                                                 .anaerobic: Self.zoneColors[5]]
        let bands = CardioFocus.Band.allCases.reversed()
        return NoopSessionCard {
            VStack(alignment: .leading, spacing: 0) {
                NoopSessionCardTitle(symbol: "scope", title: "Cardio focus").padding(.bottom, 12)
                ForEach(Array(bands.enumerated()), id: \.offset) { i, band in
                    let share = split.shares[band] ?? 0
                    if stacked {
                        stackedRow(title: band.title,
                                   detail: "\(Int((share * 100).rounded()))% · \(clock(share * split.trainingSeconds / 60))",
                                   share: share, color: colors[band] ?? NoopHTMLColor.ink, on: share > 0)
                    } else {
                    HStack(spacing: 10) {
                        Text(band.title.noopLocalized).frame(width: 104, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(colors[band] ?? NoopHTMLColor.ink)
                                    .frame(width: share > 0 ? max(8, geo.size.width * share) : 0)
                            }
                        }
                        .frame(height: 8)
                        Text("\(Int((share * 100).rounded()))%").frame(width: 46, alignment: .trailing)
                        Text(clock(share * split.trainingSeconds / 60)).frame(width: 56, alignment: .trailing)
                    }
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
                    .foregroundStyle(share > 0 ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                    .frame(height: 46)
                    }
                    if i < bands.count - 1 { Divider().overlay(NoopHTMLColor.border) }
                }
                Text(split.dominant.map { "Mostly \($0.title.lowercased()) work." }
                     ?? "No time at Zone 2 or above, so none of it counts as aerobic training.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            }
        }
    }

    private var recoveryCard: some View {
        let drop1 = recovery.flatMap { r in r.after1Minute.map { r.endHR - $0 } }
        let bands: [(String, Int)] = [("Poor", 0), ("Fair", 12), ("Good", 20), ("Great", 30), ("Superior", 40)]
        return NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                NoopSessionCardTitle(symbol: "arrow.down.heart.fill", title: "Heart rate recovery")
                if let r = recovery, r.hasMeasurement {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(drop1.map { "−\($0)" } ?? "—").font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                        Text("bpm in the first minute").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    }
                    HStack(spacing: 18) {
                        step("End", r.endHR)
                        if let v = r.after1Minute { step("1 min", v) }
                        if let v = r.after2Minutes { step("2 min", v) }
                        if let v = r.after5Minutes { step("5 min", v) }
                    }
                } else {
                    Text("Shown when a session ends at Zone 3 or above and the strap stays on for a few minutes after.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if drop1 != nil {
                    VStack(spacing: 6) {
                        HStack(spacing: 3) {
                            ForEach(Array(bands.enumerated()), id: \.offset) { i, b in
                                let next = i + 1 < bands.count ? bands[i + 1].1 : Int.max
                                let here = drop1.map { $0 >= b.1 && $0 < next } ?? false
                                Capsule().fill(here ? Self.zoneColors[min(i + 1, 5)] : Color.white.opacity(0.07)).frame(height: 7)
                            }
                        }
                        HStack(spacing: 3) {
                            ForEach(bands, id: \.0) { b in
                                Text(b.0).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }

    private func stackedRow(title: String, detail: String, share: Double, color: Color, on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule().fill(color).frame(width: share > 0 ? max(8, geo.size.width * share) : 0)
                }
            }
            .frame(height: 8)
            Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.faint)
        .padding(.vertical, 12)
    }

    private func step(_ label: String, _ bpm: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            Text("\(bpm)").font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
        }
    }

    private func clock(_ minutes: Double) -> String {
        let s = Int((minutes * 60).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func date(_ ts: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(ts)) }

    private func load() async {
        guard end > start else { return }

        curve = await repo.workoutHrBuckets(from: start, to: end, source: source).map {
            HRBucket(ts: min(end, max(start, $0.ts)), bpm: $0.bpm, minBpm: $0.minBpm, maxBpm: $0.maxBpm, conf: $0.conf)
        }

        if let zones = await repo.workoutZoneMinutes(from: start, to: end, zoneSet: zoneSet, source: source) {
            let counted = zones.reduce(0, +)
            minutes = [max(0, Double(end - start) / 60 - counted)] + zones
        } else if !curve.isEmpty {

            minutes = [Double(end - start) / 60] + Array(repeating: 0, count: zoneSet.zones.count)
        } else {
            minutes = []
        }
        recovery = await repo.workoutHeartRateRecovery(from: start, to: end, maxHR: zoneSet.maxHR, source: source)
        #if DEBUG

        if curve.isEmpty, ProcessInfo.processInfo.arguments.contains("--noop-sample-heart") {
            curve = stride(from: start, to: end, by: 60).enumerated().map { i, ts in
                let bpm = 120 + 35 * sin(Double(i) / 6)
                return HRBucket(ts: ts, bpm: bpm, minBpm: bpm - 4, maxBpm: bpm + 4, conf: 1)
            }
            minutes = [1.5, 3.25, 6.5, 9.75, 5.0, 2.5]
        }
        #endif
        loaded = true
    }
}

extension NoopFitnessExerciseChoice {

    static func named(_ name: String, primary: LiftMuscle?, secondaries: [LiftMuscle]) -> NoopFitnessExerciseChoice {
        lookup(name) ?? .init(name: name, primary: primary, secondaries: secondaries, equipment: nil, isYours: true)
    }

    static func guessedMuscles(_ name: String) -> (primary: LiftMuscle?, secondaries: [LiftMuscle])? {

        let words = name.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { Self.catalogueWords.contains(ExerciseSearch.Name($0).joined) }
        guard !words.isEmpty else { return nil }

        var tries = [words]
        if words.count > 2 { tries += words.indices.map { i in words.enumerated().filter { $0.offset != i }.map(\.element) } }
        tries += stride(from: words.count - 1, through: 1, by: -1).map { Array(words.prefix($0)) }
        for attempt in tries {
            guard let q = ExerciseSearch.query(attempt.joined(separator: " ")) else { continue }
            var best: (TrainingExercise, Int)?
            for e in TrainingExerciseLibrary.all {
                guard let r = ExerciseSearch.rank(e, [ExerciseSearch.Name(e.title)], q), r < 1_200 else { continue }
                if best == nil || r < best!.1 { best = (e, r) }
            }
            if let match = best?.0 {
                let c = choice(match)
                return c.primary == nil ? nil : (c.primary, c.secondaries)
            }
        }
        return nil
    }

    private static let catalogueWords: Set<String> = Set(TrainingExerciseLibrary.all.flatMap { ExerciseSearch.Name($0.title).tokens })

    static func lookup(_ name: String) -> NoopFitnessExerciseChoice? {
        let key = NoopFitnessExercisePicker.fold(name)
        guard let known = TrainingExerciseLibrary.all
            .first(where: { NoopFitnessExercisePicker.fold($0.title) == key }) else { return nil }
        return .choice(known)
    }
}

enum NoopSessionEffort {
    static func describe(_ stored: Double) -> (value: String, fraction: Double, line: String) {
        let scale = UnitPrefs.resolveEffortScale(UserDefaults.standard.string(forKey: UnitPrefs.effortScaleKey) ?? "")
        let shown = UnitFormatter.effortDisplay(stored, scale: scale)
        let line = stored < 25 ? "Light load from this session"
            : stored < 50 ? "Moderate load from this session"
            : stored < 75 ? "High load from this session"
            : "Very high load from this session"
        return (shown, stored / 100, line)
    }
}

struct NoopSessionMuscles<Footer: View>: View {
    let shares: [(muscle: LiftMuscle, share: Double)]
    var note: String? = nil
    @ViewBuilder var footer: Footer

    @Environment(\.dynamicTypeSize) private var typeSize

    static var muscleColors: [Color] {
        [Color(hex: 0x4FB8E8), Color(hex: 0x6FCFB4), NoopHTMLColor.volt,
         Color(hex: 0xB69CFF), Color(hex: 0xF2B45C), Color(hex: 0xEF7A9A)]
    }

    var body: some View {
        let top = shares[0]
        return NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                let ax = typeSize.isAccessibilitySize
                (ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top))) {
                    VStack(alignment: .leading, spacing: 6) {
                        NoopSessionCardTitle(symbol: "chart.pie.fill", title: "Muscle breakdown")
                        Text(top.muscle.displayName.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title2, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text("\(Int((top.share * 100).rounded()))% of the work").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        if let note {
                            Text(note.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        }
                    }
                    if !ax { Spacer() }
                    ZStack {
                        ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                            let before = shares.prefix(i).map(\.share).reduce(0, +)
                            Circle().trim(from: before + 0.012, to: max(before + 0.013, before + s.share - 0.012))
                                .stroke(Self.muscleColors[i % 6], style: StrokeStyle(lineWidth: 9, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                    }
                    .frame(width: 78, height: 78)
                }
                ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 12) {
                        Group {
                            if let group = FitnessMuscleGroup.forMuscleId(s.muscle.rawValue) {
                                NoopFitnessMuscleThumb(group: group, tint: Self.muscleColors[i % 6]).padding(.vertical, 3)
                            } else {
                                Circle().fill(Self.muscleColors[i % 6]).frame(width: 10, height: 10)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(Color.white.opacity(0.05), in: Circle())
                        if ax {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(s.muscle.displayName.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.06))
                                        Capsule().fill(Self.muscleColors[i % 6]).frame(width: max(8, g.size.width * s.share / top.share))
                                    }
                                }
                                .frame(height: 9)
                                Text("\(Int((s.share * 100).rounded()))%").font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.copy)
                                    .monospacedDigit()
                            }
                        } else {
                        Text(s.muscle.displayName.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                            .frame(width: 108, alignment: .leading).lineLimit(1)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(Self.muscleColors[i % 6]).frame(width: max(8, g.size.width * s.share / top.share))
                            }
                        }
                        .frame(height: 9)
                        Text("\(Int((s.share * 100).rounded()))%").font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.copy)
                            .monospacedDigit().frame(width: 42, alignment: .trailing)
                        }
                    }
                    if i < shares.count - 1 { Divider().overlay(NoopHTMLColor.border) }
                }
                footer
            }
        }
    }
}

extension NoopSessionMuscles where Footer == EmptyView {
    init(shares: [(muscle: LiftMuscle, share: Double)], note: String? = nil) {
        self.init(shares: shares, note: note) { EmptyView() }
    }
}

enum NoopCardioMuscles {
    static func shares(for sport: String) -> [(muscle: LiftMuscle, share: Double)]? {
        var byMuscle: [LiftMuscle: Double] = [:]
        for (id, w) in SportMuscles.share(forSport: sport) ?? MuscularLoad.cardioMuscleShare(NoopFitnessModel.kind(sport)) {
            if let m = NoopFitnessExerciseChoice.liftMuscle(id) { byMuscle[m, default: 0] += w }
        }
        let total = byMuscle.values.reduce(0, +)
        guard total > 0, byMuscle.count >= 2 else { return nil }

        return byMuscle.map { (muscle: $0.key, share: $0.value / total) }.sorted {
            $0.share != $1.share ? $0.share > $1.share
                : (LiftMuscle.allCases.firstIndex(of: $0.muscle) ?? 0) < (LiftMuscle.allCases.firstIndex(of: $1.muscle) ?? 0)
        }
    }
}

struct NoopSessionLoad: View {
    let row: WorkoutRow

    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @StateObject private var fitness = NoopFitnessModel()

    var body: some View {

        VStack(alignment: .leading, spacing: 0) {
            if let history = fitness.snapshot?.history {
                let day = Date(timeIntervalSince1970: TimeInterval(row.startTs))
                let workout = history.workouts.first { $0.startTs == row.startTs }
                let trimp = workout?.trimp ?? 0
                let muscular = MuscularLoad.cardioMuscleLoad(trimp: trimp, sport: row.sport, kind: NoopFitnessModel.kind(row.sport))
                    .values.reduce(0, +)
                VStack(alignment: .leading, spacing: 12) {
                    NoopSessionHeading(title: "Training load")

                    let cardio = NoopFitnessLoadCard(title: "Cardio load", reading: history.load(.cardio, asOf: day), decimals: 1)
                    let muscle = NoopFitnessLoadCard(title: "Muscular load", reading: history.load(.muscular, asOf: day), decimals: 0)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { cardio; muscle }
                        VStack(spacing: 12) { cardio; muscle }
                    }
                    if trimp > 0 {
                        Text("This session added \(String(format: "%.1f", locale: AppLanguage.activeLocale, trimp)) to cardio load and \(Int(muscular.rounded())) to muscular load.")
                            .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .task { await fitness.load(repo: repo, profile: profile) }
    }
}
