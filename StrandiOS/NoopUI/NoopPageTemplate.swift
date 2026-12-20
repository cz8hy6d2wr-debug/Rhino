import SwiftUI

enum NoopPageHeroMetrics {

    static let heroSide: CGFloat = 264

    static let gap: CGFloat = 14
}

struct NoopScorePageTitle: View {
    let theme: NoopPageTheme
    let title: String
    @Binding var dayOffset: Int
    var maxBack = 365

    var jumpOffset: Binding<Int>? = nil

    var share: AuraShareOrigin? = nil

    let ring: (Date) -> NoopDayRing?

    var back: (() -> Void)? = nil

    @State private var calendarOpen = false
    @Environment(\.noopPageFamily) private var pageFamily
    private var family: NoopHeroFamily { pageFamily ?? NoopHeroFamily.current }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Text(title.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                if let back {
                HStack {
                    NoopBackButton(action: back)
                    Spacer()
                }
                }
                if let share, dayOffset == 0 {
                    HStack {
                        Spacer()
                        AuraShareIconButton(origin: share)
                    }
                    .transition(.opacity)
                }
            }
            NoopDayPill(offset: $dayOffset, maxBack: maxBack) { calendarOpen = true }
        }
        .padding(.bottom, NoopPageHeroMetrics.gap)
        .background(alignment: .top) {
            Group {
                if family == .dials {
                    LinearGradient(colors: [Color(hex: 0x283038), Color(hex: 0x1A1F24).opacity(0.6), .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 560)
                        .noopStretchesOnPull(height: 560)
                } else {
                    NoopPageBackdrop(theme: theme)
                }
            }
            .frame(width: UIScreen.main.bounds.width)
            .offset(y: -140)
            .allowsHitTesting(false)
        }
        .sheet(isPresented: $calendarOpen) {
            NoopDayCalendarSheet(offset: jumpOffset ?? $dayOffset, maxBack: maxBack, ring: ring)
                .noopFloatingSheet(height: NoopDayCalendarSheet.height)
        }
    }
}

struct NoopScoreHero<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(width: NoopPageHeroMetrics.heroSide, height: NoopPageHeroMetrics.heroSide)
            .frame(maxWidth: .infinity)
            .padding(.bottom, NoopPageHeroMetrics.gap)
    }
}

struct NoopStatTiles: View {
    let tiles: [(label: String, value: String)]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                VStack(alignment: .leading, spacing: 4) {
                    Text(tile.label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    Text(tile.value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.ink).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .noopRaisedCard(radius: 18)
            }
        }
    }
}

extension View {

    func noopRaisedCard(radius: CGFloat = 20) -> some View {
        self
            .background(Color(hex: 0x1C1F26), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.02)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }
}

struct NoopPageAbout: View {
    struct Line {

        let section: String
        let title: String
        let text: String
    }

    let title: String
    let summary: String
    let lines: [Line]

    let shown: [String]

    var gapAbove = true
    @State private var open = false
    @State private var linesHeight: CGFloat = 0

    private var present: [Line] {
        lines.filter { line in shown.contains { $0 == line.section || $0.hasPrefix(line.section + "-") } }
    }

    var body: some View {
        NoopMetricCard(title: title, flat: true) {
            Text(summary.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if !present.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(NoopMotion.swap) { open.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text("How to read this page")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(NoopHTMLColor.copy)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityValue(open ? Text("Open") : Text("Closed"))

                Color.clear
                    .frame(height: open ? linesHeight : 0)
                    .overlay(alignment: .topLeading) {
                        linesList
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { linesHeight = $0 }
                            .opacity(open ? 1 : 0)
                    }
                    .clipped()
                    .accessibilityHidden(!open)
                }
            }
        }

        .minimumScaleFactor(1)
        .padding(.top, gapAbove ? NoopSpace.sectionGap : 0)
        .padding(.bottom, NoopSpace.sectionGap)
    }

    private var linesList: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            ForEach(present, id: \.section) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(line.text.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, NoopSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension NoopPageAbout {
    private static let trendsLine = Line(
        section: "trends", title: "Trends",
        text: "Each row is one measure: its latest value, where it stands, and the last month as a line. The soft band behind the line is your normal range.")

    static func recovery(shown: [String]) -> NoopPageAbout {
        NoopPageAbout(
            title: "About recovery",
            summary: "How ready your body is for strain today, from last night's HRV, resting heart rate and sleep, each against your own normal. Alcohol, a late meal, illness or a hard day before pull it down.",
            lines: [
                Line(section: "hero", title: "Header",
                     text: "Fills to your score. Green is 67 or more, yellow 34 to 66, red under 34."),
                Line(section: "tiles", title: "HRV and resting heart rate",
                     text: "Last night's two main inputs. HRV above your normal and resting heart rate below it raise recovery."),
                Line(section: "timeline", title: "Recovery timeline",
                     text: "What you logged that can shape last night, like alcohol, a late meal or a supplement."),
                trendsLine
            ],
            shown: shown)
    }

    static func strain(shown: [String]) -> NoopPageAbout {
        NoopPageAbout(
            title: "About strain",
            summary: "How hard your heart worked today. The higher and longer your heart rate climbs above resting, the more strain. Push on green recovery days, go easy on red ones.",
            lines: [
                Line(section: "hero", title: "Header",
                     text: "Fills to today's strain. The marked band is today's target, set from your recovery: lower after a poor night, higher after a good one."),
                Line(section: "tiles", title: "Exercise and energy",
                     text: "Today, time in workouts and all the energy you burned so far. On past days, steps and active energy."),
                Line(section: "timeline", title: "Strain timeline",
                     text: "What you logged that helps you carry or recover from strain, like a sauna, an ice bath or stretching."),
                trendsLine
            ],
            shown: shown)
    }

    static func sleep(shown: [String]) -> NoopPageAbout {
        NoopPageAbout(
            title: "About sleep",
            summary: "How well last night met your sleep need. Half of the score is time asleep against that need; the rest is how much of your time in bed was sleep, your deep and REM share, and how regular your timing is.",
            lines: [
                Line(section: "night", title: "Your sleep",
                     text: "The night against your sleep need. The ring closes when you reach it."),
                Line(section: "inbed", title: "In bed and asleep",
                     text: "The whole bar is your time in bed; the lit part is sleep. The dim ends are time awake before you fell asleep and after you woke."),
                Line(section: "seven", title: "Your last seven",
                     text: "One bar per night, in hours. The dashed line is your sleep need. Tap a bar to see that night."),
                Line(section: "shape", title: "Stages",
                     text: "The night from left to right, cut into awake, light, REM and deep, with your heart rate as a line where it is shown."),
                Line(section: "timeline", title: "Sleep timeline",
                     text: "What you logged that evening that can change a night, like caffeine, alcohol or a late meal."),
                trendsLine
            ],
            shown: shown, gapAbove: false)
    }
}

struct NoopTrendsList: View {
    var navigation: NoopNavigation
    var title = "Trends"
    let ids: [String]

    @Environment(Repository.self) private var repo
    @StateObject private var store = NoopMarkerStore()

    private var shown: [String] {
        ids.filter { NoopMarkers.descriptor($0) != nil && (!store.loaded || store.readings[$0]?.latest != nil) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3)).tracking(-0.4)
                .foregroundStyle(NoopHTMLColor.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 2)
            ForEach(shown, id: \.self) { id in
                if let d = NoopMarkers.descriptor(id) {
                    Button {
                        navigation.metricSheet = NoopMetricSheetRequest(metricID: id, group: "marker", peers: shown)
                    } label: {
                        NoopScoreTrendRow(descriptor: d, reading: store.readings[id], loaded: store.loaded)
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
            }
        }
        .task(id: "\(repo.refreshSeq)|\(ids.joined(separator: ","))") {
            await store.load(ids: ids.filter { NoopMarkers.descriptor($0) != nil }, repo: repo)
        }
    }
}

struct NoopPageTheme {
    let sky: Color
    let ridge: Color
    var stars = false

    var scene: Float = 0

    static let sleep = NoopPageTheme(sky: Color(hex: 0x7B6BE0), ridge: Color(hex: 0x3B2F7A), stars: true, scene: 0)
    static let recovery = NoopPageTheme(sky: Color(hex: 0x3FC9A0), ridge: Color(hex: 0x1C4F49), scene: 1)
    static let strain = NoopPageTheme(sky: Color(hex: 0xF0A04B), ridge: Color(hex: 0x5A3418), scene: 2)
    static let trends = NoopPageTheme(sky: Color(hex: 0x00E59A), ridge: Color(hex: 0x15403A), scene: 3)
}

struct NoopPageBackdrop: View {
    let theme: NoopPageTheme
    var height: CGFloat = 520

    @Environment(\.noopPageFamily) private var pageFamily
    private var painted: Bool { (pageFamily ?? NoopHeroFamily.current) == .donut }

    var body: some View {

        NoopSlotClock(frameInterval: painted ? 1.0 / 30.0 : 1.0 / 10.0) { t, reveal in
            GeometryReader { g in
                if painted {
                    Rectangle().colorEffect(ShaderLibrary.noopScene(.float2(g.size), .float(Float(t)), .float(theme.scene)))
                        .opacity(reveal)
                } else {
                    Rectangle().colorEffect(ShaderLibrary.noopBackdrop(
                        .float2(g.size), .float(Float(t)), .color(theme.sky), .color(theme.ridge), .float(theme.stars ? 1 : 0)))
                        .opacity(reveal)
                }
            }
        }
        .frame(height: painted ? height + 80 : height)
        .frame(maxWidth: .infinity)
        .noopStretchesOnPull(height: painted ? height + 80 : height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
