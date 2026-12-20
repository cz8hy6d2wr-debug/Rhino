import Foundation
import SwiftUI
import StrandDesign

struct NoopAct1Screens: View {
    var navigation: NoopNavigation

    let rest: NoopRestRecord

    var battery: Int? = nil
    @EnvironmentObject private var behavior: BehaviorStore
    @Environment(AppModel.self) private var model

    @AppStorage(PuffinExperiment.defaultsKey) private var strapAlarm5Allowed = false

    @AppStorage("noop.schedule.kind") private var scheduleKind = "mostly-nights"

    @State private var nightHeart: [(time: Date, bpm: Double)] = []
    @State private var selectedStage: Int?
    @State private var editingNight: NoopRestRecord.EditTarget?
    @StateObject private var restLayout = NoopPageLayout(page: "rest", catalog: NoopAct1Screens.restSections)
    @State private var restEditing = NoopPageEditing()
    @SceneStorage("noop.act1.selected-bedtime") private var selectedBedtime = 2
    @SceneStorage("noop.act1.bedtime-committed") private var bedtimeCommitted = false

    @State private var editingAlarm: NoopAlarmTarget?

    @AppStorage("alarm.extraSchedules") private var alarmExtrasRaw: Data = Data()
    @AppStorage("alarm.oneOff") private var alarmOneOffRaw: Double = 0
    @AppStorage("alarm.skippedWake") private var alarmSkippedRaw: Double = 0

    var sheetRoute: NoopRoute? = nil
    @Environment(\.noopPageInSheet) private var inSheet

    var body: some View {
        let _ = (alarmExtrasRaw, alarmOneOffRaw, alarmSkippedRaw)
        switch sheetRoute ?? navigation.route {
        case .rest:
            restScreen
        case .tonight:
            alarmScreen
        case .alarm:
            alarmScreen
        default:
            restScreen
        }
    }

    private var restSectionsShown: [String] { restEditing.active ? restEditing.draft : restLayout.order }
    private var restFamily: NoopHeroFamily { NoopHeroFamily.forPage(restSectionsShown) }

    private var restHasOwnHeader: Bool { restSectionsShown.contains { $0.hasPrefix("hero") } }

    #if DEBUG

    @MainActor private static var debugMarked = false
    #endif

    private var restScreen: some View {
        NoopScreen(topInset: 58) {
            VStack(spacing: 0) {

                NoopScorePageTitle(theme: .sleep, title: "Sleep", dayOffset: restDayStep, maxBack: NoopRestRecord.olderDays, share: .sleep,
                                   ring: { date in

                    let key = Repository.localDayKey(date)
                    guard rest.needMin > 0,
                          let n = rest.slots.lazy.compactMap({ $0 }).first(where: { $0.dayKey == key })
                    else { return nil }
                    let fill = n.score.map { $0 / 100 } ?? n.asleepMin / rest.needMin(of: n)
                    return (min(1, fill), restFamily.dayColor(.sleep, n.asleepMin))
                },

                                   back: navigation.isTabRoot ? nil : { navigation.back(or: .today) })

                NoopEditableSections(layout: restLayout, editing: $restEditing) { id in restSection(id) }
            }
        }
        .noopEditBar($restEditing, layout: restLayout) { navigation.push(.settingsSleep) }
        .environment(\.noopPageFamily, restFamily)
        .sheet(item: $editingNight) { edit in
            NoopSleepEditSheet(edit: edit).noopSheet()
        }
        #if DEBUG

        .task(id: restNight?.dayKey) {
            guard let edit = restNight?.edit else { return }
            let args = CommandLine.arguments
            if args.contains("--noop-open-sleep-edit") { editingNight = edit }
            if args.contains("--noop-mark-not-sleep"), !Self.debugMarked {
                Self.debugMarked = true
                await model.repo.markNotSleep(start: edit.detectedStartTs, end: edit.wakeTs, source: "debug")
                await model.intelligence.analyzeRecent()
                await model.repo.refresh()
            }
        }
        #endif
    }

    static let restSections: [NoopPageSection] = [
        NoopPageSection(id: "night", title: "Your sleep", detail: "Last night against your need"),
        NoopPageSection(id: "inbed", title: "In bed and asleep", detail: "Time in bed, asleep and awake, lights out to up"),
        NoopPageSection(id: "hero-dials", title: "Header · Dials", detail: "One plain ring with a heavy figure, as Today's Dials", onByDefault: false),
        NoopPageSection(id: "hero-donut", title: "Header · Donut", detail: "One thick ring, as Today's Donuts", onByDefault: false),
        NoopPageSection(id: "hero-aurora", title: "Header · Aurora", detail: "The night's lights in a dark disc", onByDefault: false),
        NoopPageSection(id: "hero-glass", title: "Header · Glass", detail: "The night's stages settled in a glass", onByDefault: false),
        NoopPageSection(id: "hero-ring", title: "Header · Ring", detail: "The night's stages in a ring that closes at your need", onByDefault: false),
        NoopPageSection(id: "night-glass", title: "Sleep · Glass", detail: "The night as layered liquid, filled toward your need", onByDefault: false),
        NoopPageSection(id: "night-aurora", title: "Sleep · Aurora", detail: "The night as curtains of light, as tall as the sleep was deep", onByDefault: false),
        NoopPageSection(id: "night-dial", title: "Sleep · Dial", detail: "The night on a clock face, cut into its stages", onByDefault: false),
        NoopPageSection(id: "night-performance", title: "Sleep · Performance", detail: "One gauge of sleep against need, with stage rows", onByDefault: false),
        NoopPageSection(id: "night-ledger", title: "Sleep · Ledger", detail: "The night as plain figures over a stage strip", onByDefault: false),
        NoopPageSection(id: "seven", title: "Your last seven", detail: "Seven nights against your need"),
        NoopPageSection(id: "shape", title: "The shape of it", detail: "The night's stages on one timeline", onByDefault: false),
        NoopPageSection(id: "shape-lanes", title: "Stages in lanes", detail: "Heart rate over one lane per stage"),
        NoopPageSection(id: "sleep-period", title: "Sleep period", detail: "In bed and asleep, with six reads of the night rated", onByDefault: false),
        NoopPageSection(id: "sleep-stages", title: "Sleep stages", detail: "The night's stages to scrub, against your usual range", onByDefault: false),
        NoopPageSection(id: "fall-asleep", title: "Time to fall asleep", detail: "Lying down to asleep, fast to late", onByDefault: false),
        NoopPageSection(id: "sleep-vitals", title: "Sleeping vitals", detail: "Heart rate, HRV, breathing and oxygen through the night", onByDefault: false),
        NoopPageSection(id: "sleep-needed", title: "Sleep needed", detail: "What the night asked of you, and why", onByDefault: false),
        NoopPageSection(id: "overtime", title: "Over time", detail: "Sleep debt, consistency and history"),
        NoopPageSection(id: "next", title: "Your next sleep", detail: "Evening journal and tonight"),
        NoopPageSection(id: "timeline", title: "Timeline", detail: "What shaped this night"),
        NoopPageSection(id: "trends", title: "Trends", detail: "Consistency, sleep score and each measure as a chart"),
        NoopPageSection(id: "about", title: "About this page", detail: "What the sleep score is and how to read this page")
    ]

    @ViewBuilder
    private func restSection(_ id: String) -> some View {
        switch id {
        case "timeline":
            NoopPageTimeline(kind: .sleep, day: restNight?.dayKey ?? Repository.localDayKey(Date()), navigation: navigation)
                .noopSectionGap(stacked: true)
        case "trends":
            NoopTrendsList(navigation: navigation, ids: noopSleepTrendIDs).noopSectionGap(stacked: true)
        case "about":
            NoopPageAbout.sleep(shown: restSectionsShown).noopSectionGap(stacked: true)
        case "hero-ring":

            if let night = restNight {
                let delta = NoopRestRecord.delta(asleepMin: night.asleepMin, needMin: rest.needMin(of: night))
                Act1SleepRing(
                    hours: NoopRestRecord.duration(night.asleepMin),
                    delta: delta.text,
                    progress: min(1, night.asleepMin / max(1, rest.needMin(of: night))),
                    selectedStage: selectedStage,
                    slices: night.slices,
                    needCaption: String(localized: "the ring closes at this night's need \u{00B7} \(NoopRestRecord.duration(rest.needMin(of: night)))"),
                    closes: delta.closes,
                    measured: true
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        case "hero-dials", "hero-donut":
            if let night = restNight {
                let rated = min(1, night.score.map { $0 / 100 } ?? night.asleepMin / max(1, rest.needMin(of: night)))
                let score = NoopHeroScore(kind: .sleep, fill: rated, text: "\(Int((rated * 100).rounded()))")
                Group {
                    if id == "hero-dials" { NoopDialsHero(score: score) } else { NoopDonutHero(score: score) }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        case "hero-aurora", "hero-glass":
            if let night = restNight {
                Group {
                    if id == "hero-aurora" {
                        NoopSleepAuroraHero(night: night, needMin: rest.needMin(of: night), side: NoopPageHeroMetrics.heroSide)
                    } else {
                        NoopSleepGlassHero(night: night, needMin: rest.needMin(of: night))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        case "night-aurora", "night-dial", "night-performance", "night-ledger", "night-glass":
            if let night = restNight {
                switch id {
                case "night-aurora": NoopSleepAuroraSection(night: night, needMin: rest.needMin(of: night))
                case "night-glass": NoopSleepGlassSection(night: night, needMin: rest.needMin(of: night))
                case "night-dial": NoopSleepDialSection(night: night, needMin: rest.needMin(of: night))
                case "night-performance": NoopSleepPerformanceSection(night: night, needMin: rest.needMin(of: night))
                default: NoopSleepLedgerSection(night: night, needMin: rest.needMin(of: night))
                }
            }
        case "night":
            VStack(spacing: NoopSpace.cardGap) {
                if rest.phase != .ready || restDayIsEmpty {
                    restAbsentCard(rest.phase)
                } else {
                Button {  } label: {
                    VStack(spacing: 2) {

                        if restHasOwnHeader {
                            EmptyView()
                        } else if let night = restNight {
                            let delta = NoopRestRecord.delta(asleepMin: night.asleepMin, needMin: rest.needMin(of: night))

                            let performance = min(1, night.asleepMin / max(1, rest.needMin(of: night)))

                            let rated = min(1, night.score.map { $0 / 100 } ?? performance)
                            let score = NoopHeroScore(kind: .sleep, fill: rated, text: "\(Int((rated * 100).rounded()))")
                            switch NoopHeroFamily.current {
                            case .dials:
                                NoopDialsHero(score: score).frame(maxWidth: .infinity).padding(.vertical, 8)
                            case .donut:
                                NoopDonutHero(score: score).frame(maxWidth: .infinity).padding(.vertical, 8)
                            case .noop:
                                Act1SleepRing(
                                    hours: NoopRestRecord.duration(night.asleepMin),
                                    delta: delta.text,
                                    progress: performance,
                                    selectedStage: selectedStage,
                                    slices: night.slices,
                                    needCaption: String(localized: "the ring closes at this night's need \u{00B7} \(NoopRestRecord.duration(rest.needMin(of: night)))"),
                                    closes: delta.closes,
                                    measured: true
                                )
                            }
                        } else {
                        Act1SleepRing(
                            hours: selectedNight.hours,
                            delta: selectedNight.delta,
                            progress: min(1, selectedNight.value / 7.083),
                            selectedStage: selectedStage
                        )
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(restNight.map { restNightDate($0) + String(localized: "Asleep \($0.asleepWindow)")
                                    + ($0.source.map { " · " + $0 } ?? "") } ?? selectedNight.window)
                                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                                    .foregroundStyle(NoopHTMLColor.faint)
                                    .monospacedDigit()
                                Text(restRingRead.noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.subhead))
                                    .foregroundStyle(NoopHTMLColor.inkSoft)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, NoopSpace.cardPadding)
                        .padding(.vertical, 14)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                        .padding(.top, 6)
                    }
                }
                .buttonStyle(NoopHTMLPressStyle())
                .modifier(NoopDaySwipe(offset: restDayStep, maxBack: NoopRestRecord.olderDays))
                if let edit = restNight?.edit {
                    NoopActionButton(title: edit.userEdited ? "Edit sleep times (edited)" : "Edit sleep times",
                                     systemImage: "pencil", variant: .secondary, size: .medium) {
                        editingNight = edit
                    }
                }
                }
            }
        case "sleep-period":
            if let night = restNight { NoopSleepPeriodSection(night: night, needMin: rest.needMin(of: night)) }
        case "sleep-stages":
            if let night = restNight { NoopSleepStagesSection(night: night, history: rest.slots.compactMap { $0 }) }
        case "fall-asleep":
            if let night = restNight { NoopFallAsleepSection(night: night) }
        case "sleep-vitals":
            if let night = restNight, night.span != nil { NoopSleepVitalsSection(night: night) }
        case "sleep-needed":
            if let night = restNight { NoopSleepNeededSection(night: night, rest: rest, isLatest: restIsLatest) }
        case "inbed":
            if let bed = restNight?.bed {
                inBedCard(bed)
            }
        case "seven":
            VStack(spacing: NoopSpace.cardGap) {
                sevenNightsCard
                    .opacity(restAbsent ? 0.38 : 1)
                    .allowsHitTesting(!restAbsent)
            }
        case "shape-lanes":
            if let night = restNight, let runs = night.runs, let span = night.span, !runs.isEmpty {
                sleepLanesCard(night, runs: runs, span: span)
                    .opacity(restAbsent ? 0.38 : 1)
                    .allowsHitTesting(!restAbsent)
            }
        case "shape":
            VStack(spacing: NoopSpace.cardGap) {
                sleepShapeCard
                    .opacity(restAbsent ? 0.38 : 1)
                    .allowsHitTesting(!restAbsent)

            }
        case "overtime":
            NoopLabeledSection(title: "Over time", color: NoopHTMLColor.nightLight,
                               topGap: NoopSpace.sectionGap - NoopSpace.cardGap) {
            VStack(spacing: NoopSpace.cardGap) {

                Act1LinkRow(
                    title: "Sleep rhythm",
                    detail: "Regularity, timing and your sleep need",
                    glyph: .clock
                ) { navigation.push(.rhythm) }
                .opacity(restAbsent ? 0.38 : 1)
                .allowsHitTesting(!restAbsent)

                Act1LinkRow(title: "Sleep history", detail: "Daily values, periods and recorded nights", glyph: .read) {
                    navigation.metricSheet = NoopMetricSheetRequest(metricID: NoopMetric.asleep.id, group: "sleep")
                }
            }
            }
        case "next":
            NoopLabeledSection(title: "Your next sleep", color: NoopHTMLColor.nightLight,
                               topGap: NoopSpace.sectionGap - NoopSpace.cardGap) {
            VStack(spacing: NoopSpace.cardGap) {
                Act1LinkRow(title: "Evening journal",
                            detail: navigation.journalAnsweredToday > 0
                                ? String(localized: "\(navigation.journalAnsweredToday) logged today")
                                : String(localized: "Add context before your next sleep"),
                            glyph: .read) {
                    navigation.journalOpensOnAnswers = true
                    navigation.push(.journal)
                }

                Button { navigation.push(.tonight) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            NoopSectionLabel(isNightWorker ? String(localized: "Before you sleep") : String(localized: "Tonight"), color: NoopHTMLColor.blue)
                            if !activeBedtimes.isEmpty {
                                let pick = activeBedtimes[min(selectedBedtime, activeBedtimes.count - 1)]
                                Text("Lights out by \(pick.time.noopClock)")
                                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .light))
                                    .foregroundStyle(NoopHTMLColor.ink)
                                Text("\(pick.length) before your \(alarmTime.noopClock) alarm.")
                                    .font(NoopHTMLFont.sans(NoopType.caption))
                                    .foregroundStyle(Color(hex: 0xB7C3C9))
                                    .lineLimit(1)
                            } else if model.wakeAlarmActive {
                                Text("Wake by \(alarmSetText.noopClock)")
                                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .light))
                                    .foregroundStyle(NoopHTMLColor.ink)
                                Text("Armed on the strap.")
                                    .font(NoopHTMLFont.sans(NoopType.caption))
                                    .foregroundStyle(Color(hex: 0xB7C3C9))
                            } else {
                                Text(alarmTonightTitle)
                                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .light))
                                    .foregroundStyle(NoopHTMLColor.ink)
                            }
                        }
                        Spacer(minLength: 4)
                        NoopA4CSSChevron(direction: .right, color: NoopHTMLColor.blue)
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .padding(.vertical, 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        NoopCSSLinearGradient(
                            colors: [NoopHTMLColor.blue.opacity(0.17), NoopHTMLColor.blue.opacity(0.03)]
                        )
                        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                    }
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.blue.opacity(0.3), lineWidth: 0.5))
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
            }
        default:
            EmptyView()
        }
    }

    private var sevenNightsCard: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                NoopSectionLabel(restStripBase > 0 ? (isNightWorker ? String(localized: "That week's sleeps") : String(localized: "That week"))
                                 : isNightWorker ? "Your last seven sleeps" : "Your last seven")
                Spacer()
                HStack(spacing: 8) {

                    if rest.phase == .ready {
                        Text("dashes \u{2014} your baseline need, \(NoopRestRecord.duration(rest.needMin))")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow))
                            .foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .multilineTextAlignment(.trailing)
            }

            GeometryReader { proxy in
                ZStack(alignment: .bottom) {
                    Canvas { context, size in
                        var need = Path()
                        let y = size.height - (23.5 + 96 * min(8.4, restNeedHours) / 8.4)
                        need.move(to: CGPoint(x: 0, y: y))
                        need.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(need, with: .color(NoopHTMLColor.night.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    }
                    .allowsHitTesting(false)

                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(Array(restBars.enumerated()), id: \.offset) { index, night in
                            let selected = index == (restStripSelectedIndex ?? -1) && night.value > 0
                            Button {
                                withAnimation(NoopMotion.quick) {
                                    navigation.selectedRestDay = restStripBase + restBars.count - 1 - index
                                    selectedStage = nil
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Text(selected ? String(format: "%.1fh".noopLocalized, locale: AppLanguage.activeLocale, night.value) : "")
                                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                                        .foregroundStyle(NoopHTMLColor.ink)
                                        .monospacedDigit()
                                        .frame(minHeight: 18)
                                        .padding(.horizontal, selected ? 7 : 0)
                                        .background(selected ? Color(hex: 0x6E7DB8).opacity(0.9) : .clear, in: Capsule())
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(
                                            selected
                                                ? LinearGradient(colors: [Color(hex: 0xA9B6E8), Color(hex: 0x6E7DB8)], startPoint: .top, endPoint: .bottom)
                                                : LinearGradient(colors: [Color.white.opacity(0.08), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                                        )
                                        .frame(height: max(night.value > 0 ? 4 : 0, 96 * min(8.4, night.value) / 8.4))
                                        .overlay(alignment: .top) {
                                            if !selected, night.value >= 1.5 {
                                                Text(String(format: "%.1f", locale: AppLanguage.activeLocale, night.value))
                                                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).monospacedDigit()
                                                    .foregroundStyle(NoopHTMLColor.copy)
                                                    .padding(.top, 7)
                                            }
                                        }
                                        .shadow(color: selected ? Color(hex: 0x6E7DB8).opacity(0.35) : .clear, radius: 9, y: 5)
                                    Text(night.day.noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.caption, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(NoopPlainHitStyle())
                            .disabled(night.value <= 0)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: 148, alignment: .bottom)
            }
            .frame(height: 148)

            .dynamicTypeSize(.large)
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.top, 16)
        .padding(.bottom, 13)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func inBedCard(_ bed: NoopRestRecord.Bed) -> some View {
        let clock = AppClock.hourMinuteFormatter()
        let span = max(1, bed.outOfBed.timeIntervalSince(bed.inBed))
        func x(_ d: Date) -> CGFloat { CGFloat(d.timeIntervalSince(bed.inBed) / span) }
        let awakeTint = Color.white.opacity(0.16)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                NoopSectionLabel("In bed and asleep")
                Spacer()
                Text("\(Int((bed.efficiency * 100).rounded()))% of it asleep")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                    .foregroundStyle(NoopHTMLColor.faint)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }

            HStack(alignment: .top, spacing: 0) {
                inBedFigure("Asleep", NoopRestRecord.duration(bed.asleepMin), color: NoopHTMLColor.nightLight)
                inBedFigure("In bed", NoopRestRecord.duration(bed.inBedMin), color: NoopHTMLColor.ink)
                inBedFigure("Awake in bed", NoopRestRecord.duration(bed.awakeMin), color: NoopHTMLColor.muted)
            }

            VStack(spacing: 7) {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(awakeTint)
                        Capsule()
                            .fill(LinearGradient(colors: [Color(hex: 0xA9B6E8), Color(hex: 0x6E7DB8)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, w * (x(bed.finalWake) - x(bed.fellAsleep))))
                            .offset(x: w * x(bed.fellAsleep))
                    }
                }
                .frame(height: 10)
                HStack(alignment: .top) {
                    inBedMoment("In bed", clock.string(from: bed.inBed), alignment: .leading)
                    Spacer(minLength: 4)
                    inBedMoment("Asleep", clock.string(from: bed.fellAsleep), alignment: .leading)
                    Spacer(minLength: 4)
                    inBedMoment("Woke", clock.string(from: bed.finalWake), alignment: .trailing)
                    Spacer(minLength: 4)
                    inBedMoment("Up", clock.string(from: bed.outOfBed), alignment: .trailing)
                }
            }

            Text(inBedRead(bed))
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.top, 16)
        .padding(.bottom, 15)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
        .contentShape(Rectangle())

        .noopPressableCard { navigation.metricSheet = NoopMetricSheetRequest(metricID: "asleep", group: "sleep") }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your sleep over time")
    }

    private func inBedFigure(_ label: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.eyebrow))
                .foregroundStyle(NoopHTMLColor.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inBedMoment(_ label: String, _ time: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(time.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit()
            Text(label.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.eyebrow))
                .foregroundStyle(NoopHTMLColor.faint)
        }
    }

    private func inBedRead(_ bed: NoopRestRecord.Bed) -> String {
        var parts: [String] = []
        if bed.latencyMin >= 1 { parts.append(String(localized: "\(NoopRestRecord.duration(bed.latencyMin)) to fall asleep")) }
        if bed.interruptionsMin >= 1 { parts.append(String(localized: "\(NoopRestRecord.duration(bed.interruptionsMin)) awake in the night")) }
        if bed.afterWakeMin >= 1 { parts.append(String(localized: "\(NoopRestRecord.duration(bed.afterWakeMin)) in bed after waking")) }
        guard !parts.isEmpty else { return String(localized: "Asleep from lights out to getting up.") }
        let list = parts.formatted(.list(type: .and).locale(AppLanguage.activeLocale))
        let capped = list.prefix(1).uppercased() + list.dropFirst()
        return String(localized: "\(capped). Only the time asleep counts toward your need.")
    }

    private var sleepShapeCard: some View {
        VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .firstTextBaseline) {
                    NoopSectionLabel("The shape of it")
                    Spacer()
                    Text(restNight?.window ?? (""))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .monospacedDigit()
                }

                if restNight != nil {
                    if restHasTimeline {
                        VStack(spacing: 7) {
                            NoopStageTimeline(slices: restNight?.slices ?? [],
                                              colors: NoopTodayNightCard.stageColors, selected: selectedStage)
                                .frame(height: 96)
                            HStack {
                                Text(restAxis[0]); Spacer()
                                Text(restAxis[1]); Spacer()
                                Text(restAxis[2]); Spacer()
                                Text(restAxis[3])
                            }
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.faint)
                        }
                    } else {
                        Act1StageStrip(selectedStage: selectedStage, minutes: restStageMinutes)
                            .frame(height: 10)
                            .clipShape(Capsule())
                    }
                    stageRows
                    Text(selectedStage == nil
                         ? restStageCaption
                         : String(localized: "Showing \([String(localized: "awake"), String(localized: "light"), String(localized: "REM"), String(localized: "deep")][selectedStage!]) only. Tap again to show all."))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 4)
                }
        }
        .padding(.horizontal, 17)
        .padding(.top, 17)
        .padding(.bottom, 15)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func sleepLanesCard(_ night: NoopRestRecord.Night, runs: [NoopRestRecord.StageRun], span: ClosedRange<Date>) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                NoopSectionLabel("Stages in lanes")
                Spacer()
                Text(night.window.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .monospacedDigit()
            }
            VStack(spacing: 7) {
                NoopSleepLanes(runs: runs, span: span, minutes: night.stages, heart: nightHeart,
                               selected: $selectedStage)
                HStack {
                    Text(restAxis[0]); Spacer()
                    Text(restAxis[1]); Spacer()
                    Text(restAxis[2]); Spacer()
                    Text(restAxis[3])
                }
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.faint)
                .padding(.horizontal, 12)
            }
            .task(id: night.dayKey) { await loadNightHeart(span) }
        }
        .padding(.horizontal, 17)
        .padding(.top, 17)
        .padding(.bottom, 15)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func loadNightHeart(_ span: ClosedRange<Date>) async {
        let series = await model.repo.timelineSeries(metric: .hr, from: Int(span.lowerBound.timeIntervalSince1970),
                                                     to: Int(span.upperBound.timeIntervalSince1970), targetPoints: 320)
        nightHeart = series.points.map { (time: $0.date, bpm: $0.value) }
    }

    private var stageRows: some View {
        let rows: [(String, String, Double, Int, Color)]
        if let m = restStageMinutes {

            let longest = max(1, m.deep, m.rem, m.light, m.awake)
            func w(_ v: Double) -> Double { 0.88 * v / longest }
            rows = [
                ("Deep", NoopRestRecord.duration(m.deep), w(m.deep), 3, Color(hex: 0x5D6BC4)),
                ("REM", NoopRestRecord.duration(m.rem), w(m.rem), 2, Color(hex: 0x4FB8E8)),
                ("Light", NoopRestRecord.duration(m.light), w(m.light), 1, NoopHTMLColor.nightLight),
                ("Awake", NoopRestRecord.duration(m.awake), w(m.awake), 0, Color.white.opacity(0.22))
            ]
        } else {
            rows = [
                ("Deep", "1h 34m", 0.61, 3, Color(hex: 0x5D6BC4)),
                ("REM", "1h 48m", 0.70, 2, Color(hex: 0x4FB8E8)),
                ("Light", "3h 42m", 0.88, 1, NoopHTMLColor.nightLight),
                ("Awake", "8m", 0.07, 0, Color.white.opacity(0.22))
            ]
        }
        return VStack(spacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                let selected = selectedStage == row.3
                let dimmed = selectedStage != nil && !selected
                Button {
                    withAnimation(NoopMotion.quick) {
                        selectedStage = selected ? nil : row.3
                    }
                } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(row.4).frame(width: 10, height: 10)
                        Text(row.0).frame(width: 40, alignment: .leading)
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(row.4).frame(width: proxy.size.width * row.2)
                            }
                        }
                        .frame(height: 6)
                        Text(row.1).frame(width: 54, alignment: .trailing).foregroundStyle(NoopHTMLColor.ink)
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                    .padding(.horizontal, 6)
                    .frame(height: 31)
                    .background(selected ? Color.white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .opacity(dimmed ? 0.45 : 1)
                }
                .buttonStyle(NoopPlainHitStyle())
            }
        }
    }

    private var lightsOutSection: some View {
        VStack(spacing: 0) {
                if !activeBedtimes.isEmpty {
                    VStack(spacing: 9) {
                        Text("LIGHTS OUT BY")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .noopCapsTracking(1.25)
                            .foregroundStyle(NoopHTMLColor.muted)
                        Text(activeBedtimes[selectedBedtime].time.noopClock)
                            .font(NoopHTMLFont.act1Outfit200(82))
                            .tracking(-3.69)
                            .monospacedDigit()
                            .frame(minHeight: 77.08, alignment: .top)
                            .offset(y: -13)
                        Text("\(activeBedtimes[selectedBedtime].length) before your \(alarmTime.noopClock) alarm")
                            .font(NoopHTMLFont.sans(NoopType.subhead))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .monospacedDigit()
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 26)
                }

                VStack(spacing: 10) {
                    if !activeBedtimes.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Array(activeBedtimes.enumerated()), id: \.offset) { index, stop in
                                let selected = index == selectedBedtime
                                Button {
                                    selectedBedtime = index
                                    bedtimeCommitted = false
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(stop.time.noopClock.noopLocalized)
                                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                            .foregroundStyle(selected ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                                        Text(stop.length.noopLocalized)
                                            .font(NoopHTMLFont.sans(NoopType.eyebrow))
                                            .foregroundStyle(selected ? NoopHTMLColor.blue : NoopHTMLColor.faint)
                                    }
                                    .padding(.horizontal, 4)
                                    .padding(.top, 11)
                                    .padding(.bottom, 10)
                                    .frame(maxWidth: .infinity)
                                    .background(selected ? NoopHTMLColor.blue.opacity(0.16) : Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(selected ? NoopHTMLColor.blue.opacity(0.55) : NoopHTMLColor.border, lineWidth: 0.5))
                                }
                                .buttonStyle(NoopPlainHitStyle())
                            }
                        }

                        if !activeBedtimes[selectedBedtime].note.isEmpty {
                        Text(activeBedtimes[selectedBedtime].note)
                            .font(NoopHTMLFont.serif(16.5))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .noopAct1LineBox(fontSize: 16.5, ratio: 1.45)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 2)
                            .padding(.top, 2)
                            .padding(.bottom, 6)
                        }

                        VStack(spacing: 0) {

                        tonightReason(String(localized: "Your baseline \u{00B7} \(NoopRestRecord.duration(rest.needMin))"), note: "", value: "")
                        Divider().overlay(NoopHTMLColor.border).frame(height: 0.5)
                        if let latency = rest.latencyMin {
                            tonightReason(String(localized: "Falling asleep \u{00B7} \(NoopRestRecord.duration(latency))"), note: "", value: "")
                        }

                        }
                        .padding(.horizontal, NoopSpace.cardPadding)
                        .padding(.vertical, 6)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                    }
                }
        }
    }

    private func tonightReason(_ title: String, note: String, value: String, blue: Bool = false) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                if !note.isEmpty {
                Text(note.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .noopAct1LineBox(fontSize: 12, ratio: 1.5)
                }
            }
            Spacer(minLength: 6)
            Text(value.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.body))
                .foregroundStyle(blue ? NoopHTMLColor.blue : NoopHTMLColor.faint)
        }
        .frame(minHeight: 68)
    }

    private var selectedNightOffset: Int {
        min(max(navigation.selectedRestDay, 0), Self.nights.count - 1)
    }

    private var selectedNightIndex: Int {
        Self.nights.count - 1 - selectedNightOffset
    }

    private var selectedNight: Act1Night {
        let base = Self.nights[selectedNightIndex]
        guard isNightWorker else { return base }
        let latest = selectedNightOffset == 0
        return Act1Night(
            day: base.day,
            date: base.date,
            shortDate: latest ? "that sleep" : base.shortDate,
            value: base.value,
            hours: base.hours,
            window: Self.nightWindows[selectedNightIndex],
            verdict: base.verdict,
            delta: base.delta,
            reason: latest
                ? "Asleep 22 minutes faster than usual — that's most of it. The room warmed up after 1pm."
                : base.reason,
            whyHeadline: latest ? "You slept well, for a day sleep." : base.whyHeadline,
            whyParagraphOne: latest
                ? "You were asleep by 08:10 — twenty-two minutes faster than you usually manage after a shift — and your deep sleep arrived in the first ninety minutes instead of after two hours."
                : base.whyParagraphOne,
            whyParagraphTwo: latest
                ? "One thing cost you: from about 1pm your skin ran 0.4°C warmer than a normal sleep and you surfaced twice, briefly. On past day sleeps that pattern has been the afternoon getting into the room, not you."
                : base.whyParagraphTwo,
            axis: ["08:10", "10:30", "13:00", "15:22"],
            warmestLabel: "13:00 — warmest",
            causes: Self.nightShiftCauses
        )
    }

    private var restAbsent: Bool { rest.phase != .ready }

    private var restDayStep: Binding<Int> {
        Binding(get: { navigation.selectedRestDay }, set: { new in
            let old = navigation.selectedRestDay
            guard abs(new - old) == 1,
                  rest.slots.last.map({ $0 == nil }) == true, let newest = rest.newestIndex else {
                navigation.selectedRestDay = new
                return
            }
            let shownByToday = rest.slots.count - 1 - newest
            if old == 0, new == 1 { navigation.selectedRestDay = min(6, shownByToday + 1) }
            else if new == shownByToday { navigation.selectedRestDay = 0 }
            else { navigation.selectedRestDay = new }
        })
    }

    private var olderNightRequested: Bool { navigation.selectedRestDay >= rest.slots.count }

    private var olderNight: NoopRestRecord.Night? {
        guard let day = Calendar.current.date(byAdding: .day, value: -navigation.selectedRestDay,
                                              to: Calendar.current.startOfDay(for: Date())) else { return nil }
        return rest.older[Repository.localDayKey(day)]
    }

    private var restSelectedIndex: Int? {
        if olderNightRequested { return nil }
        let requested = rest.slots.count - 1 - max(0, navigation.selectedRestDay)
        if rest.slots.indices.contains(requested), rest.slots[requested] != nil { return requested }
        return rest.newestIndex
    }

    private var restDayIsEmpty: Bool {
        guard navigation.selectedRestDay > 0 else { return false }
        if olderNightRequested { return olderNight == nil }
        let requested = rest.slots.count - 1 - navigation.selectedRestDay
        return !rest.slots.indices.contains(requested) || rest.slots[requested] == nil
    }

    private var restNight: NoopRestRecord.Night? {
        if restDayIsEmpty { return nil }
        if olderNightRequested { return olderNight }
        if let index = restSelectedIndex { return rest.slots[index] }
        return rest.latest
    }

    private func restNightDate(_ night: NoopRestRecord.Night) -> String {
        guard night.dayKey != Repository.localDayKey(Date()) else { return "" }
        guard let date = Repository.dayKeyDate(night.dayKey) else { return "" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + " · "
    }

    private var restIsLatest: Bool {
        return restNight?.dayKey == rest.latest?.dayKey
    }

    private var restStripBase: Int {
        navigation.selectedRestDay >= rest.slots.count ? navigation.selectedRestDay / rest.slots.count * rest.slots.count : 0
    }

    private var restStripSelectedIndex: Int? {
        guard olderNightRequested else { return restSelectedIndex }
        return olderNight == nil ? nil : rest.slots.count - 1 - (navigation.selectedRestDay - restStripBase)
    }

    private var restBars: [(day: String, value: Double)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let count = rest.slots.count
        return (0..<count).map { index in
            let back = restStripBase + count - 1 - index
            let date = calendar.date(byAdding: .day, value: -back, to: today) ?? today
            let night = restStripBase == 0 ? rest.slots[index] : rest.older[Repository.localDayKey(date)]
            let letter = calendar.veryShortWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
            return (night?.weekdayLetter ?? letter, (night?.asleepMin ?? 0) / 60)
        }
    }

    private var restNeedHours: Double { rest.needMin / 60 }

    private var restStageMinutes: NoopRestRecord.StageMinutes? { restNight?.stages }

    private var restStageCaption: String {
        guard let m = restStageMinutes else { return "Deep 1h 34m · REM 1h 48m · Light 3h 42m" }
        return String(localized: "Deep \(NoopRestRecord.duration(m.deep)) \u{00B7} REM \(NoopRestRecord.duration(m.rem)) \u{00B7} Light \(NoopRestRecord.duration(m.light))")
    }

    private var restHasTimeline: Bool { restNight?.slices != nil }

    private var restAxis: [String] { restNight?.axis ?? selectedNight.axis }

    private var restRingRead: String {
        guard let night = restNight else { return ringRead }
        let short = (rest.needMin(of: night) - night.asleepMin) / 60

        if short > 0.12 { return String(localized: "The ring stops short by \(NoopRestRecord.duration(short * 60))") }
        return "A closed ring: the night met its need"
    }

    private func restAbsentCard(_ phase: NoopRestRecord.Phase) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NoopSectionLabel("Against your need", color: Color(hex: 0x8B958F))
            if phase == .loading {
                Capsule()
                    .fill(Color.white.opacity(0.04))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    .frame(width: 132, height: 40)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            } else {
                Text("No night recorded. The strap needs to be worn while you sleep.")
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .noopAct1LineBox(fontSize: 13.5, ratio: 1.5)
            }
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private var ringRead: String {
        let short = 7.083 - selectedNight.value
        if short > 0.12 {
            return isNightWorker
                ? String(localized: "The ring stops short by \(NoopRestRecord.duration(short * 60)) — see why that sleep went that way")
                : String(localized: "The ring stops short by \(NoopRestRecord.duration(short * 60)) — see why last night went that way")
        }
        return "A closed ring. See what the night was made of"
    }

    private var activeBedtimes: [Act1Bedtime] {
        return liveBedtimes(rest)
    }
    private var alarmTime: String { alarmSetText}

    private func liveBedtimes(_ rest: NoopRestRecord) -> [Act1Bedtime] {
        guard model.wakeAlarmActive, let latency = rest.latencyMin, rest.needMin > 0 else { return [] }
        let alarm = alarmSetMinutes
        let raw = Double(alarm) - rest.needMin - latency
        let anchor = Int((raw / 10).rounded()) * 10
        return [-40, -20, 0, 20, 40].map { offset in
            let stop = anchor + offset
            let inBed = ((alarm - stop) % 1440 + 1440) % 1440
            return Act1Bedtime(time: alarmClock(stop), length: NoopRestRecord.duration(Double(inBed)), note: "")
        }
    }

    private var alarmSetMinutes: Int {
        model.nextWakeAlarm.map(NoopAlarmText.minutes(of:)) ?? behavior.smartAlarmMinutes
    }

    private var alarmFirstMinutes: Int {
        model.nextWakeAlarm.map { NoopAlarmText.minutes(of: model.wakeTargets($0).first) } ?? alarmSetMinutes
    }

    private var alarmTonightTitle: String {
        guard let next = model.nextWakeAlarm, alarmArmed else { return String(localized: "Set an alarm") }
        let day = NoopAlarmText.day(next)
        return day == String(localized: "Tomorrow") || day == String(localized: "Today")
            ? String(localized: "Wake me by \(alarmSetText.noopClock)")
            : String(localized: "Wake me by \(alarmSetText.noopClock) on \(day)")
    }

    private static let alarmWindows = [0, 15, 30, 45]

    private var alarmWindowMinutes: Int { behavior.wakeWindowEnabled ? behavior.wakeWindowMinutes : 0 }

    private func alarmClock(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    private var alarmSetText: String { alarmClock(alarmSetMinutes) }
    private var alarmScreen: some View {
        NoopScreen(bottomInset: inSheet ? 32 : 116, topInset: 56) {
            VStack(alignment: .leading, spacing: 0) {
                if !inSheet {
                    NoopBackHeader(label: "Smart alarm") { navigation.back(or: .rest) }
                        .padding(.horizontal, -2)
                }

                VStack(alignment: .leading, spacing: NoopSpace.xl) {
                    if !activeBedtimes.isEmpty { lightsOutSection }
                    NoopAlarmHero { editingAlarm = $0 }
                    NoopAlarmList { editingAlarm = $0 }

                    NoopTimerCard()
                    NoopAlarmWakeSettings(strapBuzzes: alarmStrapBuzzes,
                                          fitbitBuzzes: FitbitAlarm.buzzes(strapBuzzes: alarmStrapBuzzes))
                    VStack(alignment: .leading, spacing: 11) {
                        alarmWindowPicker
                        if !behavior.wakeWindowEnabled {
                            Text("Exact means exact — the strap wakes you at the alarm time, whatever stage you are in.")
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(Color(hex: 0x7F8A85))
                                .lineSpacing(NoopSpecType.lineSpacing(size: 11.5, cssLineHeight: 1.55, face: NoopSpecType.Face.sansRegular))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 2)
                        }
                    }
                    VStack(spacing: 10) {
                        alarmStrapCard
                        alarmFailureCard
                    }
                }
                .padding(.top, 10)
            }
        }
        .sheet(item: $editingAlarm) { target in
            NoopAlarmEditor(target: target)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var alarmStrapBuzzes: Bool { strapPaired && !strapAlarmHeld }

    private var alarmWindowPicker: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("How early it may wake you")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                .noopCapsTracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(Color(hex: 0x6C7570))
                .padding(.horizontal, 2)
            HStack(spacing: 0) {
                ForEach(Array(Self.alarmWindows.enumerated()), id: \.offset) { index, window in
                    let on = window == 0 ? !behavior.wakeWindowEnabled
                        : behavior.wakeWindowEnabled && behavior.wakeWindowMinutes == window
                    Button {
                        behavior.wakeWindowEnabled = window > 0
                        if window > 0 { behavior.wakeWindowMinutes = window }
                        model.applySmartAlarm()
                    } label: {
                        VStack(spacing: 2) {
                            Text(window == 0 ? String(localized: "Exact") : String(localized: "\(window) min"))
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(on ? Color(hex: 0xC9CEE8) : NoopHTMLColor.muted)
                            Text(window == 0 ? alarmSetText.noopClock : String(localized: "from \(alarmClock(alarmFirstMinutes - window).noopClock)"))
                                .font(NoopHTMLFont.sans(NoopType.eyebrow))
                                .monospacedDigit()
                                .foregroundStyle(NoopHTMLColor.faint)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                                .fill(on ? NoopHTMLColor.night.opacity(0.2) : .clear)
                        )
                    }
                    .buttonStyle(NoopPlainHitStyle())
                    .accessibilityValue(on ? "selected" : "")
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: NoopRadius.control + 3, style: .continuous).fill(NoopHTMLColor.card)
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.control + 3, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
            )
            if behavior.wakeWindowEnabled {

                Text("Noop watches your heart rate for a lighter moment and buzzes gently. If none comes, your alarm still goes off at \(alarmSetText.noopClock).")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
    }

    private var alarmStrapCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Strap first, phone as the backup")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(Color(hex: 0xEDF1EF))
            Text(alarmStrapCopy.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(Color(hex: 0xC9CEE8))
                .lineSpacing(NoopSpecType.lineSpacing(size: 12.5, cssLineHeight: 1.6, face: NoopSpecType.Face.sansRegular))
                .fixedSize(horizontal: false, vertical: true)
            if model.whoop5Detected {
                Divider().overlay(NoopHTMLColor.night.opacity(0.22)).frame(height: 0.5).padding(.vertical, 3)
                Toggle(isOn: Binding(
                    get: { strapAlarm5Allowed },
                    set: { strapAlarm5Allowed = $0; model.applySmartAlarm() }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Let the 5.0 try")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xEDF1EF))
                        Text("Experimental. Keep a phone alarm for anything you cannot miss.")
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy)
                    }
                }
                .tint(NoopHTMLColor.night)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                .fill(NoopHTMLColor.night.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                    .strokeBorder(NoopHTMLColor.night.opacity(0.22), lineWidth: 0.5))
        )
    }

    private var strapAlarmHeld: Bool {
        model.whoop5Detected && !strapAlarm5Allowed
    }

    private var alarmStrapCopy: String {
        guard model.whoop5Detected else {
            return String(localized: "Aura hands the wake time to the band, so it buzzes your wrist even with your phone off or in another room. If you sleep through it, the phone rings, even on silent.")
        }
        return strapAlarm5Allowed
            ? String(localized: "Your 5.0 is armed with its experimental alarm. Noop has seen a 5.0 accept it, but a wake from the strap is not yet confirmed on one, so the phone’s backup still sounds.")
            : String(localized: "On a 5.0 the strap’s own alarm is still experimental, so it is not armed. Your wake time is saved and the phone’s backup will sound. Allow the strap below to let it buzz too.")
    }

    private var alarmFailureCard: some View {

        let failures = [
            String(localized: "The band is not on your wrist when you fall asleep. It cannot buzz an empty strap; the phone still rings."),
            String(localized: "The band runs flat overnight. A strap with no charge cannot buzz; the phone still rings."),
            String(localized: "Alarms are off for Aura in iPhone Settings. Then the phone cannot ring, and only a quiet notification backs up the strap."),
            String(localized: "Aura has not run since the last alarm. The strap holds one alarm at a time, and Aura sets the next one when it opens or the strap reconnects. The phone’s alarm is set ahead and does not need Aura to run.")
        ]
        return VStack(alignment: .leading, spacing: 10) {
            Text("When it will not fire")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(Color(hex: 0xEDF1EF))
            ForEach(Array(failures.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    Circle().fill(Color(hex: 0xC8934B)).frame(width: 5, height: 5)
                    Text(line.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineSpacing(NoopSpecType.lineSpacing(size: 12.5, cssLineHeight: 1.55, face: NoopSpecType.Face.sansRegular))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 8)
                if index < failures.count - 1 {
                    Divider().overlay(NoopHTMLColor.border).frame(height: 0.5)
                }
            }
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).fill(NoopHTMLColor.card)
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
        )
    }

    private var alarmArmed: Bool { model.wakeAlarmActive }

    private var strapPaired: Bool {
        !NoopStraps.paired(model.deviceRegistry?.devices ?? []).isEmpty
    }

    private var isNightWorker: Bool { NoopScheduleInference.isNightWorker(kind: scheduleKind) }

    private func debtLabel(_ label: String) -> String {
        isNightWorker && label == "Last night" ? "Last sleep" : label
    }
}

private extension NoopAct1Screens {
    static let defaultCauses = [
        Act1Cause(
            title: "In bed at 23:14",
            meta: "26 minutes earlier than your usual",
            effect: "most of it",
            good: true,
            detail: "Across ninety nights, your bedtime explains more of your sleep than anything else you do — more than training, more than caffeine. Twenty-six minutes early bought you roughly forty minutes of sleep, because you also fell asleep faster."
        ),
        Act1Cause(
            title: "The room ran warm",
            meta: "Skin temp +0.4°C after 3am, two brief wakes",
            effect: "cost ~18m deep",
            good: false,
            detail: "Your skin held warmer than a normal night from about 3am, and both wakes sit inside that window. The pattern looks like the room rather than you — nothing else in the night moved.",
            hasTemperatureChart: true
        ),
        Act1Cause(
            title: "No alcohol",
            meta: "Nothing logged yesterday",
            effect: "nothing to account for",
            good: true,
            detail: "On nights you drink, you lose about fifty minutes and most of it comes out of deep sleep in the first half. None of that is in this night."
        ),
        Act1Cause(
            title: "Last coffee 11:40",
            meta: "Eleven hours before lights out",
            effect: "clear",
            good: true,
            detail: "Caffeine only shows up in your nights when it lands after \("14:00".noopClock). This was long clear of that."
        )
    ]

    static let nightShiftCauses = [
        Act1Cause(
            title: "Asleep by 08:10",
            meta: "22 minutes faster than your usual",
            effect: "most of it",
            good: true,
            detail: "Across ninety sleeps, how fast you get to bed after a shift explains more of your sleep than anything else you do. Twenty-two minutes bought you roughly forty minutes of sleep, because you also fell asleep quicker."
        ),
        Act1Cause(
            title: "The room warmed up",
            meta: "Skin temp +0.4°C after 13:00, two brief wakes",
            effect: "cost ~18m deep",
            good: false,
            detail: "Your skin held warmer from about 1pm, and both wakes sit inside that window. Blackout curtains fix the light; they do not fix the heat.",
            hasTemperatureChart: true
        ),
        Act1Cause(
            title: "No alcohol",
            meta: "Nothing logged after the shift",
            effect: "nothing to account for",
            good: true,
            detail: "On sleeps after a drink you lose about fifty minutes, and most of it comes out of deep sleep in the first half. None of that is in this one."
        ),
        Act1Cause(
            title: "Last coffee 04:40",
            meta: "Three and a half hours before bed",
            effect: "borderline",
            good: false,
            detail: "This one is close. Caffeine inside four hours of your bed time shows up in your sleeps as a shallower first block — worth pulling earlier in the shift."
        )
    ]

    static let nightWindows = ["09:52 – 15:22", "07:40 – 15:00", "09:52 – 15:22", "09:16 – 15:22", "08:22 – 15:22", "08:46 – 15:22", "08:10 – 15:22"]

    static let nights: [Act1Night] = [
        Act1Night(day: "S", date: "Sunday 16 August", shortDate: "Sunday", value: 5.5, hours: "5h 30m", window: "01:12 – 06:42", verdict: "Late night. Short, but you slept through it.", delta: "1h 35m short", reason: "A late bedtime did most of it. Once asleep, the night held together.", whyHeadline: "The night was short because it started late.", whyParagraphOne: "You got into bed at 01:12, well after your own usual window. That explains almost all of the missing hour and a half.", whyParagraphTwo: "Once asleep, you held the night together. There is no second problem hiding in the stages.", axis: ["01:12", "03:00", "05:00", "06:42"], warmestLabel: "04:10 — warmest", causes: defaultCauses),
        Act1Night(day: "M", date: "Monday 17 August", shortDate: "Monday", value: 7.3, hours: "7h 18m", window: "23:02 – 06:20", verdict: "The best night of the week — and the earliest bedtime.", delta: "13m over", reason: "Your earliest bedtime of the week gave you the fullest night.", whyHeadline: "The earliest bedtime made the best night.", whyParagraphOne: "You were in bed at 23:02 and asleep quickly. Deep sleep arrived in the first block, exactly where it usually does on your clearest nights.", whyParagraphTwo: "Nothing else asked for an explanation. This one was timing, not a trick.", axis: ["23:02", "01:20", "04:00", "06:20"], warmestLabel: "03:20 — warmest", causes: defaultCauses),
        Act1Night(day: "T", date: "Tuesday 18 August", shortDate: "Tuesday", value: 5.5, hours: "5h 30m", window: "23:48 – 05:18", verdict: "Woke twice after midnight and gave up early.", delta: "1h 35m short", reason: "Two wakes after midnight shortened the final block.", whyHeadline: "Two wakes broke the back half of the night.", whyParagraphOne: "The first half looked ordinary. After midnight you surfaced twice and the second wake became the end of the night.", whyParagraphTwo: "The room was warmer through that window. Treat that as a good guess, not a thermometer reading.", axis: ["23:48", "01:20", "03:20", "05:18"], warmestLabel: "03:20 — warmest", causes: defaultCauses),
        Act1Night(day: "W", date: "Wednesday 19 August", shortDate: "Wednesday", value: 6.1, hours: "6h 06m", window: "23:36 – 05:42", verdict: "Fine. A little short, nothing more to say.", delta: "59m short", reason: "A slightly late start and early wake. Nothing unusual inside it.", whyHeadline: "A little short, and otherwise ordinary.", whyParagraphOne: "You started later than your own middle and woke before the final light block had finished.", whyParagraphTwo: "The stages, temperature and pulse all stayed inside your normal shape. There is nothing else to solve.", axis: ["23:36", "01:30", "03:50", "05:42"], warmestLabel: "03:30 — warmest", causes: defaultCauses),
        Act1Night(day: "T", date: "Thursday 20 August", shortDate: "Thursday", value: 7.0, hours: "7h 00m", window: "23:20 – 06:20", verdict: "Solid and unbroken.", delta: "5m short — even", reason: "A steady night sitting almost exactly on your own need.", whyHeadline: "Nothing got in the way.", whyParagraphOne: "You went down close to your usual time and stayed asleep through the final block.", whyParagraphTwo: "Five minutes below your measured need is noise. This was an even night.", axis: ["23:20", "01:40", "04:00", "06:20"], warmestLabel: "03:20 — warmest", causes: defaultCauses),
        Act1Night(day: "F", date: "Friday 21 August", shortDate: "Friday", value: 6.6, hours: "6h 36m", window: "00:04 – 06:40", verdict: "Late to bed, then slept the whole way through.", delta: "29m short", reason: "The late start cost half an hour; the sleep itself stayed intact.", whyHeadline: "The night was good once it started.", whyParagraphOne: "You were twenty-nine minutes late against your own need, and the final number follows that almost exactly.", whyParagraphTwo: "No wake, temperature or pulse pattern added a second cost.", axis: ["00:04", "02:10", "04:30", "06:40"], warmestLabel: "03:40 — warmest", causes: defaultCauses),
        Act1Night(day: "S", date: "Saturday 22 August", shortDate: "last night", value: 7.2, hours: "7h 12m", window: "23:14 – 06:41", verdict: "Full night, and deep sleep came early.", delta: "7m over", reason: "You were in bed 26 minutes early — that's most of it. The room ran warm after 3am.", whyHeadline: "You slept well, and you nearly slept better.", whyParagraphOne: "Getting into bed at 23:14 did most of the work — that's 26 minutes earlier than your usual, and your deep sleep arrived in the first ninety minutes instead of after two hours.", whyParagraphTwo: "One thing cost you: after 3am your skin ran 0.4°C warmer than a normal night and you surfaced twice, briefly. On past nights that pattern has been the room, not you.", axis: ["23:14", "01:30", "04:00", "06:41"], warmestLabel: "03:20 — warmest", causes: defaultCauses)
    ]

    static let correlates: [(String, String, String, Bool)] = [
        ("Nights you drink", "9 nights logged", "−52 min", true),
        ("Screens in bed", "17 nights logged", "−21 min", true),
        ("After a hard session", "21 nights", "+14 min", false),
        ("Weekends", "8 nights", "+34 min", false)
    ]

}
