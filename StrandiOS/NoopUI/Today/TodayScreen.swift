import Combine
import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore
import SwiftUI

struct NoopAct2Screens: View {
    @Bindable var navigation: NoopNavigation

    @State private var ringsFrame = NoopPushOriginBox()

    @State private var stackFrame = NoopPushOriginBox()

    @AppStorage(DaySky.enabledKey) private var skyOn = true
    #if DEBUG
    @State private var debugFastHistory = false
    #endif

    let day: NoopDayRecord

    var battery: Int? = nil

    var charging = false

    var displayName: String? = nil

    var heartSheet = false
    @EnvironmentObject private var updateStore: UpdateStore
    @EnvironmentObject private var coach: AICoachEngine
    @State private var askingLook = NoopDefaults.lookChoicePendingAtLaunch && NoopDefaults.needsLookChoice
    @State private var offeringBedtime = false

    @State private var nudges = NoopMaintenanceNudges()

    @State private var fast: FastLog.State?
    @ObservedObject private var jetLag = NoopJetLagModel.shared

    @State private var skyDepth: CGFloat = 400

    private static let pageTop: CGFloat = 58
    private static let pageSpace = "todayPage"

    @State private var planCheck: NoopPlanCheckIn.Card?
    @State private var offeringBackupPlace = false
    @ObservedObject private var updates = NoopUpdateCenter.shared
    @State private var releaseCardHidden = false

    @State private var lastNightAsked: NoopRestRecord.Night?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.noopVisits) private var visits
    @Environment(\.noopPageHidden) private var pageHidden

    @State private var toReviewCount = (NoopAct2Screens.debugQuickRows ?? NoopAct2Screens.knownToReview).count

    @State private var toReviewRows: [WorkoutRow] = NoopAct2Screens.debugQuickRows ?? NoopAct2Screens.knownToReview

    @State private var longNightDone = false
    @State private var cycleCardDone = !NoopCycleDayCard.isDue
    @AppStorage("noop.toReview.laterCount") private var toReviewLaterCount = 0

    @State private var strapPaired = true

    @State private var fitbitOnly = false
    @ObservedObject private var google = GoogleHealthLink.shared
    @State private var pairDeferred = NoopPairStrapCard.deferredThisLaunch
    @State private var askingWeatherPlace = NoopWeatherPlaceCard.isDue
    @State private var weatherPlaceOpen = false
    @Environment(AppModel.self) private var model
    @State private var zonesOpen = false
    @Environment(ProfileStore.self) private var profile
    @Environment(Repository.self) private var repo
    @EnvironmentObject private var glance: NoopLiveGlance
    @ObservedObject private var planStore = CoachPlanStore.shared
    @ObservedObject private var sveaToday = SveaTodayNotes.shared

    @State private var skyNow: DaySky.Now? = DaySky.now
    @ObservedObject private var support = NoopSupportPrompt.shared

    @AppStorage("noop.schedule.kind") private var scheduleKind = "mostly-nights"
    @State private var todayPulseAnchor = Date()
    @State private var heartPulseAnchor = Date()
    @State private var showReleaseNotes = false
    @StateObject private var todayLayout = NoopPageLayout(page: "today", catalog: NoopAct2Screens.todaySections)
    @State private var todayEditing = NoopPageEditing()
    @State private var activityStatus = NoopActivityStatusState.load()
    @Environment(\.scenePhase) private var scenePhase
    @State private var activityStatusOpen = false
    @State private var todayCalendarOpen = false
    @State private var sharingToday = false

    @State private var sharingWeek = false

    @State private var pulledSyncSince: TimeInterval?
    @State private var pullSyncResult: String?
    var body: some View {
        Group {
            switch heartSheet ? .heart : navigation.route {
            case .today, .inbox:
                todayScreen
            case .journal:
                NoopJournalScreen(navigation: navigation)
            case .vitals:
                vitalsScreen
            case .heart:
                heartScreen
            case .recovery:
                NoopRecoveryPage(navigation: navigation, day: day)
            case .strain:
                NoopStrainPage(navigation: navigation, day: day)
            case .breathe, .bcatalog, .bplayer, .bsweep, .bfound:
                NoopBreatheScreens(navigation: navigation)
            default:
                todayScreen
            }
        }

        .onChange(of: glance.syncing) { was, now in if was && !now { pulledSyncEnded() } }
        .onReceive(model.deviceRegistryPublisher.compactMap { $0 }.map(\.$devices).switchToLatest()) { devices in
            let paired = !NoopStraps.paired(devices).isEmpty
            if paired != strapPaired { withAnimation(NoopMotion.reveal) { strapPaired = paired } }
            let fitbit = NoopStraps.fitbitOnly(devices)
            if fitbit != fitbitOnly { withAnimation(NoopMotion.reveal) { fitbitOnly = fitbit } }
        }
        .sheet(isPresented: $showReleaseNotes) {
            WhatsNewView(presentation: .bell, onClose: { showReleaseNotes = false }, onFind: { route in
                showReleaseNotes = false
                Task { try? await Task.sleep(for: .seconds(0.35)); navigation.push(route) }
            })
            .noopSheet()
        }
    }

    private var pastDay: Bool { navigation.todayDayOffset > 0 }
    private static let liveOnlySections: Set<String> = [
        "status", "coach", "alarm", "timer", NoopAgesPlanTodayCard.sectionID, "tile-heart", "heart-big", "heart-zones", "tile-stress", "tile-bedtime", "tile-debt",
        "tile-workout", "tile-weight", "tile-cycle", "tile-breathe", "tile-stacks",
        "water-glass", "water-pill", "water-line", "water-tide", "fasting", "detox"
    ]

    private var todayInitialScrollID: String? {
        #if DEBUG
        CommandLine.arguments.contains("--noop-scroll-session-card") ? "noop-today-session" : nil
        #else
        nil
        #endif
    }

    private static var weekMomentForced: Bool {
        #if DEBUG
        CommandLine.arguments.contains("--aura-week-moment")
        #else
        false
        #endif
    }

    static var debugQuickRows: [WorkoutRow]? {
        #if DEBUG
        guard CommandLine.arguments.contains("--noop-quick-activity") else { return nil }
        let start = Int(Date().timeIntervalSince1970) - 3_600
        return [WorkoutRow(startTs: start, endTs: start + 2_100, sport: "Walking", source: "detected", durationS: 2_100,
                           energyKcal: nil, avgHr: 104, maxHr: 121, strain: nil, distanceM: nil, zonesJSON: nil,
                           notes: nil, steps: nil)]
        #else
        return nil
        #endif
    }

    static var knownToReview: [WorkoutRow] = []

    private func askAboutLastNight() async {
        guard lastNightAsked == nil, let night = day.rest.latest, NoopLastNightSheet.isDue(night) else { return }
        try? await Task.sleep(for: .seconds(0.8))
        guard !Task.isCancelled, lastNightAsked == nil, !pastDay, !todayEditing.active, !showReleaseNotes,
              !activityStatusOpen, !todayCalendarOpen, scenePhase == .active,
              NoopLastNightSheet.isDue(night) else { return }
        lastNightAsked = night
    }

    private func reloadNudges() async {
        guard !pastDay else { return }
        let next = await NoopMaintenanceNudges.load(repo: repo, profile: profile, wokeAt: day.rest.latest?.endDate)
        if next != nudges { withAnimation(NoopMotion.reveal) { nudges = next } }
        let check = NoopPlanCheckIn.due(now: Date(), wokeAt: day.rest.latest?.endDate,
                                      bedtimeMinute: await repo.usualRoutine().bedtime)
        if check != planCheck { withAnimation(NoopMotion.reveal) { planCheck = check } }
        await reloadFast()
        await jetLag.reload(repo: repo)
        offerNutritionCards()
    }

    private func offerNutritionCards() {
        guard NoopFourthTab.current != .nutrition, !pastDay else { return }
        let key = "noop.today.nutritionOfferDay"
        let today = Repository.localDayKey(Date())
        let defaults = UserDefaults.standard
        guard let next = ["fasting", "detox"].first(where: { !defaults.bool(forKey: "noop.layout.today.offered.\($0)") }) else { return }

        if todayLayout.suggestions.contains(next) { return }
        guard defaults.string(forKey: key) != today else { return }
        defaults.set(today, forKey: key)
        todayLayout.offer(next)
    }

    private func reloadFast() async {
        let next = await repo.currentFast(rule: NutritionGoals.load().fastRule)
        if next != fast { withAnimation(NoopMotion.reveal) { fast = next } }
        FastLiveActivityController.shared.update(fast: next, goalHours: NutritionGoals.load().fastGoalHours)
    }

    private func reloadToReview() async {
        var rows = await NoopToReview.rows(repo)
        if let debug = Self.debugQuickRows { rows = debug; toReviewLaterCount = 0 }
        Self.knownToReview = rows
        if rows.count < toReviewLaterCount { toReviewLaterCount = rows.count }
        withAnimation(NoopMotion.reveal) {
            toReviewRows = rows
            toReviewCount = rows.count
        }
    }

    private var googlePullSync: NoopPullSync {
        NoopPullSync(state: google.isBusy ? .syncing : .ready, result: pullSyncResult) {
            guard !google.isBusy else { return }
            Task { await google.sync(repo: repo, force: true) }
        }
    }

    private var pullSync: NoopPullSync {
        let live = model.live
        #if DEBUG

        if CommandLine.arguments.contains("--noop-pull-demo") {
            return NoopPullSync(state: .ready, result: pullSyncResult) {
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    NoopHaptics.play(.syncDone)
                    pullSyncResult = "+3h 12m from your strap"
                    try? await Task.sleep(for: .seconds(2.6))
                    pullSyncResult = nil
                }
            }
        }
        #endif
        let state: NoopPullSyncState = StrapStatus(live) == .needsYou(.historyHeld) ? .held
            : glance.syncing ? .syncing
            : live.historyReady ? .ready : .waiting
        return NoopPullSync(state: state, result: pullSyncResult) {
            pulledSyncSince = live.lastSyncedAt ?? 0
            if live.historyReady { model.ble.syncNow() } else { model.ble.armPendingManualSync() }
        }
    }

    private func pulledSyncEnded() {
        guard let since = pulledSyncSince else { return }
        pulledSyncSince = nil
        let live = model.live
        let result: String
        if live.lastSyncError != nil {
            result = String(localized: "Sync stopped early")
        } else if live.syncChunksThisSession > 0, since > 0, let now = live.lastSyncedAt, now - since >= 60 {
            let span = Duration.seconds(now - since).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
            result = String(localized: "+\(span) from your strap")
            NoopHaptics.play(.syncDone)
        } else {
            result = String(localized: "Up to date")
            NoopHaptics.play(.tick)
        }
        pullSyncResult = result
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if pullSyncResult == result { pullSyncResult = nil }
        }
    }

    private var todayHeroID: String? {
        todayLayout.order.first { NoopAgesPlanTodayCard.heroes.contains($0) && !baseSectionEmpty($0) }
    }

    private var todayPromptCards: [NoopStackCard] {
        guard !todayEditing.active, !pastDay else { return [] }
        var cards: [NoopStackCard] = []

        if let note = NoopSveaTodayCard.latest(coach: coach), sveaToday.notes.last != nil {

            cards.append(.init(id: "svea-\(note.page)-\(Repository.localDayKey(note.writtenAt))", NoopSveaTodayCard(note: note)))
        }
        if let check = planCheck {
            cards.append(.init(id: check.id, NoopPlanCheckInCard(card: check, openPlan: { navigation.push(.ages) }) {
                withAnimation(NoopMotion.reveal) { planCheck = nil }
            }))
        }
        if !cycleCardDone, day.cycleShift > 0 {
            cards.append(.init(id: "cycle", NoopCycleDayCard { withAnimation(NoopMotion.reveal) { cycleCardDone = true } }))
        }
        if askingLook {
            cards.append(.init(id: "look", NoopNewLookCard { withAnimation(NoopMotion.reveal) { askingLook = false } }))
        }
        if !strapPaired && battery == nil && !pairDeferred && !fitbitOnly {
            cards.append(.init(id: "pair", NoopPairStrapCard(onPair: { navigation.push(.pair) }, onLater: {
                NoopPairStrapCard.deferredThisLaunch = true
                withAnimation(NoopMotion.reveal) { pairDeferred = true }
            })))
        }
        if askingWeatherPlace, skyOn {
            cards.append(.init(id: "weather-place", NoopWeatherPlaceCard(onPick: { weatherPlaceOpen = true },
                onLater: { withAnimation(NoopMotion.reveal) { askingWeatherPlace = false } })))
        }
        if !longNightDone, let night = day.rest.latest, NoopLongNight.isDue(night, needMin: day.rest.needMin) {
            cards.append(.init(id: "long-night", NoopLongNightCard(night: night, onAllSleep: {
                withAnimation(NoopMotion.reveal) { longNightDone = true }
            }, onFix: {
                longNightDone = true
                navigation.push(.rest)
            })))
        }
        if offeringBedtime {
            cards.append(.init(id: "bedtime", NoopBedtimeOfferCard { on in
                AuraNotices.set(.bedtime, on)
                Task { await AuraNotices.refresh(repo: repo) }
                withAnimation(NoopMotion.reveal) { offeringBedtime = false }
            }))
        }
        if toReviewCount > toReviewLaterCount {
            if let row = NoopActivityQuickFixCard.quick(toReviewRows) {
                cards.append(.init(id: "review-\(row.startTs)", NoopActivityQuickFixCard(row: row, onChange: {
                    navigation.push(.fitness)
                }, onLater: {
                    withAnimation(NoopMotion.reveal) { toReviewLaterCount = toReviewCount }
                }, onDone: {
                    Task { await reloadToReview() }
                })))
            } else {
                cards.append(.init(id: "review", NoopToReviewTodayCard(count: toReviewCount, onReview: {
                    navigation.push(.fitness)
                }, onLater: {
                    withAnimation(NoopMotion.reveal) { toReviewLaterCount = toReviewCount }
                })))
            }
        }

        if UserDefaults.standard.object(forKey: Repository.autoLogActivitiesKey) as? Bool ?? true,
           let unsure = Repository.unsureActivities.last {
            cards.append(.init(id: "unsure-\(unsure.row.startTs)", NoopActivityOffer()))
        }
        if let moved = nudges.moved {
            cards.append(.init(id: "maintenance-moved-\(Int(moved.to.rounded()))", NoopMaintenanceMovedCard(moved: moved, onSee: {
                withAnimation(NoopMotion.reveal) { nudges.moved = nil }
                navigation.push(.nutrition)
            }, onDone: {
                withAnimation(NoopMotion.reveal) { nudges.moved = nil }
            })))
        }

        if !pastDay, NoopJetLagStackCard.shows(jetLag) {

            let step = jetLag.plan.map { NoopJetLagAdvice.now($0, at: Date()).step } ?? ""
            cards.append(.init(id: "jetlag-\(step)", NoopJetLagStackCard(model: jetLag) {
                NotificationCenter.default.post(name: .noopOpenJetLag, object: nil)
            }))
        }
        if NoopFastingStackCard.shows(fast), let fast {
            cards.append(.init(id: "fast-\(fast.start)", NoopFastingStackCard(fast: fast, goalHours: NutritionGoals.load().fastGoalHours, onEnd: {
                guard let row = fast.row else { return }
                Task { await repo.endFast(row) }
            }, onOpen: {
                navigation.push(.nutrition)
            }, onHide: {
                withAnimation(NoopMotion.reveal) { self.fast = nil }
            })))
        }
        if nudges.weighIn {
            cards.append(.init(id: "weigh-in", NoopWeighInCard {
                withAnimation(NoopMotion.reveal) { nudges.weighIn = false }
            }))
        }
        if let kcal = nudges.fullDayKcal, let key = nudges.fullDay {
            cards.append(.init(id: "full-day-\(key)", NoopFullDayCard(kcal: kcal) { all in
                NoopMaintenanceNudges.skipFullDay(key)
                withAnimation(NoopMotion.reveal) { nudges.fullDayKcal = nil }
                Task {
                    try? await repo.storeHandle()?.setFoodDayComplete(deviceId: repo.deviceId, day: key, complete: all)
                    NoopMaintenance.forget()
                }
            }))
        }
        cards += updateCards
        if !releaseCardHidden, let release = updates.newest, NoopNewReleaseCard.isDue(release) {
            cards.append(.init(id: "release", NoopNewReleaseCard(release: release, onOpen: {
                updates.present(build: release.build)
            }, onLater: {
                withAnimation(NoopMotion.reveal) { releaseCardHidden = true }
            })))
        }
        if offeringBackupPlace {
            cards.append(.init(id: "backup", NoopBackupPlaceCard(onMove: {
                offeringBackupPlace = false
                navigation.push(.backup)
            }, onLater: {
                withAnimation(NoopMotion.reveal) { offeringBackupPlace = false }
            })))
        }

        let week = AuraShareWeek.from(repo.days)
        if !askingLook, day.loaded || Self.weekMomentForced,
           AuraShareMoment.current(day.rings, weekReady: week.isReady) != nil {
            cards.append(.init(id: "share", AuraShareMomentBanner(rings: day.rings, record: day, week: week)))
        }
        return cards
    }

    private var updateCards: [NoopStackCard] {
        liveInboxItems.filter { $0.showsUnreadDot && $0.decision == nil }.compactMap { item -> NoopStackCard? in
            guard let sourceID = item.sourceItemID else { return nil }
            let read = { updateStore.markRead(sourceID) }
            let id = "update-\(item.id)"
            switch item.action {
            case .proposal:
                return NoopStackCard(id: id, NoopNoticeCard(tint: NoopHTMLColor.blue, eyebrow: "Svea's proposal",
                                                            title: item.title, message: item.subtitle,
                                                            decline: "Decline", accept: "Accept",
                                                            onDecline: { decideInbox(item, as: .decline) },
                                                            onAccept: { decideInbox(item, as: .accept) },
                                                            onOpen: { decideInbox(item, as: .change) }) {
                    Image(systemName: "sparkles")
                })
            case .release:
                return NoopStackCard(id: id, NoopNoticeCard(tint: NoopHTMLColor.blue, eyebrow: "What's new",
                                                            title: item.title, message: item.subtitle,
                                                            decline: "Later", accept: "Read it",
                                                            onDecline: read,
                                                            onAccept: { read(); showReleaseNotes = true }) {
                    Image(systemName: "gift.fill")
                })
            case .report:
                return NoopStackCard(id: id, NoopNoticeCard(tint: NoopHTMLColor.warm, eyebrow: "Help Aura",
                                                            title: item.title, message: item.subtitle,
                                                            decline: "Got it", accept: "Report a bug",
                                                            onDecline: read,
                                                            onAccept: {
                                                                read()
                                                                NotificationCenter.default.post(name: .noopOpenBugReport, object: nil)
                                                            }) {
                    Image(systemName: "ladybug.fill")
                })
            case .none:
                return NoopStackCard(id: id, NoopNoticeCard(tint: NoopHTMLColor.night, eyebrow: "Update",
                                                            title: item.title, message: item.subtitle,
                                                            decline: "Later", accept: "Got it",
                                                            onDecline: read, onAccept: read) {
                    Image(systemName: "bell.fill")
                })
            case .restore, .update, .download:
                return nil
            }
        }
    }

    @ViewBuilder private var todayPrompts: some View {
        if !pastDay { NoopSveaTodayNoteWriter(day: day) }

        if !todayEditing.active { todayStack }
    }

    private var todayStack: some View {
        NoopTodayStack(cards: todayPromptCards,
                       onAllUpdates: updateStore.items.isEmpty ? nil : { openOverview() },
                       onOverview: { openOverview() },
                       plan: pastDay || !NoopAgesPlanTodayCard.hasPlan ? nil
                           : (NoopAgesPlanTodayCard.summary, { navigation.push(.ages) }))
            .environment(\.noopSkyBehind, skyOn)

            .environment(\.noopSkyWeather, skyOn && !pastDay ? skyNow : nil)
            .noopTracksFrame(stackFrame)

            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.pageSpace)).maxY } action: { y in

                let depth = max(430, y)
                if abs(depth - skyDepth) > 4 { skyDepth = depth }
            }
    }

    private var todayScreen: some View {
        NoopScreen(topInset: Self.pageTop, initialScrollID: todayInitialScrollID,
                   pullToSync: strapPaired ? pullSync : fitbitOnly && google.state == .connected ? googlePullSync : nil) {
            VStack(spacing: 0) {
                todayHeader
                    .task(id: repo.refreshSeq) {
                        await reloadNudges()
                        _ = await DaySky.refresh()
                        withAnimation(NoopMotion.fade) { skyNow = DaySky.now }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .noopWeatherPlaceChanged)) { _ in
                        withAnimation(NoopMotion.fade) { skyNow = DaySky.now }
                    }

                if todayHeroID == nil { todayPrompts }

                NoopEditableSections(layout: todayLayout, editing: $todayEditing,
                                     isEmpty: todaySectionEmpty) { id in
                    VStack(spacing: 0) {
                        todaySection(id)
                        if id == todayHeroID { todayPrompts }
                    }
                }

                    .environment(\.noopSkyBehind, skyOn)
                    .padding(.top, 4)
            }

            .environment(\.noopPageHidden, pageHidden || overviewOpen)

            .environment(\.noopSkyFrost, skyOn && !pastDay ? NoopGlassFrost.amount(tempC: skyNow?.tempC ?? 20) : 0)
            .opacity(overviewOpen ? 0 : 1)
            .allowsHitTesting(!overviewOpen)
            .coordinateSpace(name: Self.pageSpace)

            .background(alignment: .top) {
                if !pastDay, let skyNow {
                    NoopWeatherSky(now: skyNow, light: skyNow.light(), land: DaySky.land.scene(),
                                   depth: skyDepth, pageTop: Self.pageTop)

                        .environment(\.noopPageHidden, pageHidden || overviewOpen)
                        .frame(height: NoopWeatherSky.height(depth: skyDepth))
                        .padding(.horizontal, -40)
                        .offset(y: -NoopWeatherSky.above)
                        .transition(.opacity)
                }
            }
        }
        .overlay {
            if overviewOpen {
                overviewScreen
                    .transition(reduceMotion ? .opacity
                                : .offset(y: max(0, stackFrame.frame.minY - 150)).combined(with: .opacity))
            }
        }
        .noopEditBar($todayEditing, layout: todayLayout) { navigation.push(.settingsToday) }

        .auraShareSheet(isPresented: $sharingToday) {
            .build(origin: sharingWeek ? .week : .today, record: day, week: AuraShareWeek.from(repo.days))
        }
        #if DEBUG
        .sheet(isPresented: $debugFastHistory) {
            let goals = NutritionGoals.load()
            NoopFastHistorySheet(goalHours: goals.fastGoalHours, rule: goals.fastRule) { debugFastHistory = false }.noopSheet()
        }
        #endif
        .onAppear {
            NoopAgesPlanTodayCard.leaveTodayOnce(todayLayout)
            if !askingLook { offeringBedtime = AuraNotices.shouldOfferBedtime(sleeps: repo.sleeps) }
            offeringBackupPlace = NoopBackupPlaceCard.isDue(nights: repo.sleeps.count)
            Task {
                await reloadToReview()
            }
            todayPulseAnchor = Date()
            #if DEBUG

            if CommandLine.arguments.contains("--noop-fast-history") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { debugFastHistory = true }
            }
            if CommandLine.arguments.contains("--noop-open-stress") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { navigation.stressSheetPresented = true }
            }

            if CommandLine.arguments.contains("--aura-open-share") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { sharingToday = true }
            }
            if CommandLine.arguments.contains("--aura-open-share-week") {
                sharingWeek = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { sharingToday = true }
            }
            #endif
            revealMorning()
        }

        .onChange(of: visits) { _, _ in Task { await reloadToReview(); await reloadNudges() } }
        .onReceive(NotificationCenter.default.publisher(for: .noopFastChanged)) { _ in Task { await reloadFast() } }
        .onReceive(NotificationCenter.default.publisher(for: JetLagTrips.changed)) { _ in Task { await jetLag.reload(repo: repo) } }
        .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in Task { await reloadFast() } }

        .onChange(of: repo.days.last?.recovery) { _, _ in revealMorning() }

        .onChange(of: true) { _, loaded in
            if loaded, !askingLook, !offeringBedtime {
                offeringBedtime = AuraNotices.shouldOfferBedtime(sleeps: repo.sleeps)
            }
        }
    }

    static let ringsGap: CGFloat = 34

    private static let morningKey = "noop.haptics.morningReveal"

    private func revealMorning() {
        let key = Repository.localDayKey(Date())
        guard let r = repo.days.last(where: { $0.day == key })?.recovery,
              UserDefaults.standard.string(forKey: Self.morningKey) != key else { return }
        UserDefaults.standard.set(key, forKey: Self.morningKey)
        NoopHaptics.play(r >= 67 ? .morningGreen : r >= 34 ? .morningYellow : .morningRed)
    }

    static let todaySections: [NoopPageSection] = [
        NoopPageSection(id: "rings-gyro", title: "Rings · Gyro", detail: "Three orbits turning around a glowing core", onByDefault: false),
        NoopPageSection(id: "rings-donuts", title: "Rings · Donuts", detail: "Three thick rings, with strain's target", onByDefault: false),
        NoopPageSection(id: "rings-dials", title: "Rings · Dials", detail: "Three plain dials, recovery coloured by its band", onByDefault: false),
        NoopPageSection(id: "rings", title: "Rings · Living", detail: "Recovery, strain and sleep as living rings", onByDefault: false),
        NoopPageSection(id: "rings-segmented", title: "Rings · Segmented", detail: "Sleep in its stages, strain heating up, recovery on a gauge", onByDefault: false),
        NoopPageSection(id: "rings-glance", title: "Rings · Glance", detail: "Recovery as a sphere of light, strain and sleep as dot meters, vitals in one line", onByDefault: false),

        NoopPageSection(id: "breathe", title: "Breathing orb", detail: "Your pulse as a breathing sphere; tap it to breathe"),
        NoopPageSection(id: "status", title: "Activity status", detail: "Active, sick, injured or on a break, and for how long", onByDefault: false, half: true),
        NoopTodayTile.bedtime.section,
        NoopTodayTile.heart.section,
        NoopPageSection(id: "heart-big", title: String(localized: "Heart rate · Big"), detail: String(localized: "Your pulse in large digits, its zone and the last half hour"), onByDefault: false),
        NoopPageSection(id: "heart-zones", title: String(localized: "Heart rate · Zones"), detail: String(localized: "A header like the breathing orb: your pulse, the five zones and how long you have been in yours"), onByDefault: false),
        NoopTodayTile.effort.section,
        NoopTodayTile.steps.section,
        NoopTodayTile.calories.section,
        NoopTodayTile.stress.section,
        NoopTodayTile.debt.section,
        NoopTodayTile.workout.section,
        NoopTodayTile.weight.section,
        NoopTodayTile.cycle.section,
        NoopTodayTile.breathe.section,
        NoopTodayTile.recovery.section,
        NoopTodayTile.sleep.section,
        NoopTodayTile.stacks.section,
        NoopTodayTile.food.section,
        NoopTodayTile.rhythm.section,
        NoopPageSection(id: "sleep", title: "Last night", detail: "Sleep against your need"),

        NoopWaterSlotStyle.glass.section,
        NoopWaterSlotStyle.pill.section,
        NoopWaterSlotStyle.line.section,
        NoopWaterSlotStyle.tide.section,
        NoopPageSection(id: "sleep-tide", title: "Last night · Tide", detail: "The night drawn as water, its depth the depth of sleep", onByDefault: false),
        NoopPageSection(id: "coach", title: "Svea", detail: "Your morning read and the conversation"),
        NoopPageSection(id: "day", title: "Your day", detail: "Heart rate from bedtime to now, with stress"),
        NoopPageSection(id: "energy", title: "Energy", detail: "What today has cost"),
        NoopPageSection(id: "energy-reservoir", title: "Energy · Reservoir", detail: "The day's burn filling toward midnight", onByDefault: false),
        NoopPageSection(id: "vitals", title: "Vitals", detail: "Five signals, each against your own zone"),
        NoopPageSection(id: "vitals-constellation", title: "Vitals · Constellation", detail: "Five signals as stars around your own zone", onByDefault: false),
        NoopPageSection(id: "stress-card", title: "Stress", detail: "Today's level, its half hours and time spent high", onByDefault: false),
        NoopPageSection(id: "experiment", title: String(localized: "Experiment"), detail: String(localized: "Test one thing on your sleep: which night tonight is, and one tap to log it")),
        NoopPageSection(id: "logged", title: "Timeline", detail: "The day so far, and one tap to add to it"),
        NoopPageSection(id: "stacks", title: "Stacks", detail: "Your supplements for today, to tick off", onByDefault: false),
        NoopPageSection(id: "alarm", title: "Alarm", detail: "Your next alarm, and when to be asleep for it", onByDefault: false),
        NoopPageSection(id: "timer", title: "Timer", detail: "A nap, the eggs: the strap buzzes when time is up", onByDefault: false),

        NoopPageSection(id: "fasting", title: String(localized: "Fasting"), detail: String(localized: "Your fast, its goal, and Start or End"), onByDefault: false),
        NoopPageSection(id: "detox", title: String(localized: "Detox"), detail: String(localized: "Days without sugar, caffeine, alcohol or your own"), onByDefault: false),

        NoopPageSection(id: NoopAgesPlanTodayCard.sectionID, title: String(localized: "Your plan"),
                        detail: String(localized: "Get younger: this week's habit and aim for each target"), onByDefault: false)
    ]

    static let demoRings = NoopRingValues(recovery: 68, strain: 54, sleep: 0.92, sleepMinutes: 432, sleepRuns: nil)

    private func openOverview() {
        navigation.push(.inbox)
    }

    private var sveaOn: Bool { NoopAISwitches.companionOn && coach.isConfigured }

    private var overviewOpen: Bool { navigation.overviewPresented && navigation.route == .today }

    private func closeOverview() {
        noopWithAnimation(NoopMotion.grow) { navigation.overviewPresented = false }
    }

    private func openRing(_ metric: NoopRingMetric) {

        navigation.pushOriginFrame = ringsFrame.frame
        switch metric {
        case .recovery:
            navigation.scoreDayOffset = navigation.todayDayOffset
            navigation.push(.recovery)
        case .strain:
            navigation.scoreDayOffset = navigation.todayDayOffset
            navigation.push(.strain)
        case .sleep: openSleep()
        }
    }

    private func openSleep(_ open: ((NoopRoute) -> Void)? = nil) {
        navigation.selectedRestDay = min(navigation.todayDayOffset, NoopRestRecord.olderDays)
        if let open { open(.rest) } else { navigation.push(.rest) }
    }

    private var todayRings: NoopRingValues {
        #if DEBUG
        if CommandLine.arguments.contains("--noop-demo-rings") {
            var demo = Self.demoRings
            demo.sleepRuns = day.rest.latest?.runs
            return demo
        }
        #endif
        return day.rings ?? Self.demoRings
    }

    private func todaySectionEmpty(_ id: String) -> Bool {
        return baseSectionEmpty(id)
    }

    private func baseSectionEmpty(_ id: String) -> Bool {
        if pastDay, Self.liveOnlySections.contains(id) { return true }
        switch id {

        case "coach": return (!NoopAISwitches.companionOn || !coach.isConfigured || coach.proactiveLevel == .off)
        case "sleep-tide": return day.rest.latest == nil
        case "energy-reservoir": return day.energy == nil
        case "experiment": return pastDay
        case NoopAgesPlanTodayCard.sectionID: return !NoopAgesPlanTodayCard.hasPlan
        default: return false
        }
    }

    @ViewBuilder
    private func todaySection(_ id: String) -> some View {
        switch id {
        case "experiment":
            NoopExperimentTodayCard(navigation: navigation).noopCardGap()
        case "fasting":
            NoopIntakeFastingSlot().noopCardGap().environment(\.noopSkyBehind, skyOn)
        case "detox":
            NoopIntakeDetoxSlot().noopCardGap().environment(\.noopSkyBehind, skyOn)
        case let id where NoopTodayTile(sectionID: id) != nil:
            let tile = NoopTodayTile(sectionID: id)!

            if tile == .heart {
                NoopLiveBPMReader(off: pastDay) { bpm in
                    NoopTodayTileView(tile: tile, navigation: navigation, day: day, liveBPM: bpm)
                }
            } else {
                NoopTodayTileView(tile: tile, navigation: navigation, day: day, liveBPM: nil)
            }
        case "status":
            NoopSlotPill(symbol: activityStatus.status.symbol, tint: activityStatus.status.tint,
                         title: activityStatus.status.title, subtitle: activityStatus.untilText, accessory: .menu,
                         accessibility: "Activity status, \(activityStatus.status.title), \(activityStatus.untilText)") {
                activityStatusOpen = true
            }
        case "sleep-tide":
            if let night = day.rest.latest {
                NoopOriginCard(navigation: navigation) { open in
                    NoopSleepTide(night: night, needMin: day.rest.needMin(of: night)) { openSleep(open) }
                }
            }
        case "energy-reservoir":
            if let energy = day.energy {
                NoopOriginCard(navigation: navigation) { open in NoopEnergyReservoir(summary: energy) { open(.energy) } }
            }
        case "vitals-constellation":
            NoopOriginCard(navigation: navigation) { open in NoopVitalsConstellation(vitals: day.vitals ?? []) { open(.vitals) } }
        case "rings-gyro":
            NoopTodayRings(values: todayRings, style: .gyro, open: openRing)
                .noopTracksFrame(ringsFrame)
                .padding(.bottom, Self.ringsGap)
        case "rings-donuts":
            NoopTodayRings(values: todayRings, style: .donuts, open: openRing)
                .noopTracksFrame(ringsFrame)
                .padding(.bottom, Self.ringsGap)
        case "rings-dials":
            NoopTodayRings(values: todayRings, style: .dials, open: openRing)
                .noopTracksFrame(ringsFrame)
                .padding(.bottom, Self.ringsGap)
        case "rings":
            NoopTodayRings(values: todayRings, style: .living, open: openRing)
                .noopTracksFrame(ringsFrame)
                .padding(.bottom, Self.ringsGap)
        case "rings-segmented":
            NoopTodayRings(values: todayRings, style: .segmented, open: openRing)
                .noopTracksFrame(ringsFrame)
                .padding(.bottom, Self.ringsGap)
        case "rings-glance":
            NoopGlanceHeader(values: todayRings, kcal: day.energy?.totalBurnedSoFar,
                             sleepNeedMin: day.rest.latest.map { day.rest.needMin(of: $0) },
                             vitalsLine: todayVitalsValue, vitalsOut: todayVitalsOut,
                             open: openRing, openVitals: { navigation.push(.vitals) })
                .noopTracksFrame(ringsFrame)
                .padding(.bottom, Self.ringsGap)
        case "breathe":
            VStack(spacing: NoopSpace.cardGap) {

                Button { navigation.push(.breathe) } label: {
                    NoopLiveBPMReader(off: pastDay) { bpm in
                        Act2BreathingOrb(

                            wakeCharge: 92,
                            charge: 56,
                            recordedBPM: 72,
                            isHistorical: false,
                            measured: true,
                            liveBPM: bpm
                        )
                    }
                }
                .buttonStyle(NoopHTMLPressStyle())

                .overlay {
                    Circle()
                        .fill(Color.clear)
                        .frame(width: 176, height: 176)
                        .contentShape(Circle())
                        .onTapGesture { navigation.push(.breathe) }
                        .accessibilityLabel("Breathe")
                        .accessibilityAddTraits(.isButton)
                }
            }
        case "sleep":
            VStack(spacing: NoopSpace.cardGap) {
                if let night = day.rest.latest, day.rest.needMin > 0 {

                    NoopOriginCard(navigation: navigation) { open in
                        NoopTodayNightCard(night: night, needMin: day.rest.needMin(of: night),
                                           nightWorker: isNightWorker) { openSleep(open) }
                    }
                } else if todayLastSleepLine != nil {
                HStack(spacing: 12) {
                    Act2Glyph(.moon, size: 19, color: NoopHTMLColor.night)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(todayLastSleepLine ?? (isNightWorker ? "Last sleep · 7h 12m, 7m over your need" : "Last night · 7h 12m, 7m over your need"))
                            .font(NoopHTMLFont.sans(NoopType.footnote))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                        if let note = todayLastSleepNote {
                            Text(note.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(Color(hex: 0x7F8A85))
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, NoopSpace.cardPadding)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NoopHTMLColor.night.opacity(0.09), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.night.opacity(0.2), lineWidth: 0.5))
                }

                if day.rest.latest == nil || (day.rest.needMin ?? 0) <= 0 {
                act2DestinationRow(
                    title: "Rest",
                    detail: "Last night, tonight and sleep debt",
                    glyph: .moon,
                    tint: NoopHTMLColor.night,
                    value: nil,
                    valueColor: NoopHTMLColor.nightLight
                ) { openSleep() }
                }
            }
        case "coach":

            if let step = SveaAgesPlan.todayStep() {
                NoopSveaFloat(line: String(localized: "Today for your plan: \(step.name)")) {
                    NotificationCenter.default.post(name: .noopAskSvea, object: String(localized:
                        "What should I do today for my plan? My step this week: \(step.habit)"),
                        userInfo: ["origin": String(localized: "Your plan")])
                }
            } else if AgesTargets.shared.all.isEmpty, SveaAgesPlan.record?.currentInputs != nil {
                NoopSveaFloat(line: String(localized: "Make a plan with Svea")) {
                    NotificationCenter.default.post(name: .noopAskSvea, object: String(localized:
                        "Suggest a Get younger plan for me from my data."),
                        userInfo: ["origin": String(localized: "Your plan")])
                }
            } else {
                NoopSveaFloat(line: day.briefWrittenAt != nil
                              ? String(localized: "Svea has read your morning")
                              : String(localized: "Ask Svea about your day")) {
                    navigation.openSvea(configured: coach.isConfigured)
                }
            }
        case "day":
            VStack(spacing: NoopSpace.cardGap) {
                NoopLiveBPMReader(off: pastDay) { bpm in
                    NoopTodayDayRibbon(points: day.ribbonPoints, sleep: day.ribbonSleep,
                                       sessions: day.ribbonSessions, resting: todayResting?.value,
                                       liveBPM: bpm, stress: day.stressTimeline,
                                       onStress: { navigation.stressSheetPresented = true },
                                       openPastMidnight: !pastDay && day.cycleShift > 0,
                                       charging: day.ribbonCharging,
                                       until: pastDay ? day.dayEnd : nil) { navigation.push(.heart) }
                }

            }
        case "energy":
            NoopOriginCard(navigation: navigation) { open in NoopTodayEnergyCard(record: day) { open(.energy) } }
        case "vitals":
            NoopOriginCard(navigation: navigation) { open in
                act2DestinationRow(
                    title: "Vitals",
                    detail: "Five signals, each against your own zone",
                    glyph: .lungs,
                    tint: todayVitalsOut > 0 ? Color(hex: 0xF2B45C) : NoopHTMLColor.blue,
                    value: todayVitalsValue,
                    valueColor: todayVitalsOut > 0 ? Color(hex: 0xF3C888) : NoopHTMLColor.blueLight
                ) { open(.vitals) }
            }
        case "heart-big", "heart-zones":
            NoopLiveBPMReader(off: pastDay) { bpm in
                NoopBigHeartCard(style: id == "heart-zones" ? .zones : .line,
                                 liveBPM: bpm, lastToday: day.dayHRPoints.last.map { ($0.ts, $0.bpm) },
                                 zones: profile.hrZoneSet) { navigation.push(.heart) }
            }
        case "stress-card":
            NoopTodayStressCard(timeline: day.stressTimeline) { navigation.stressSheetPresented = true }
        case "logged":
            NoopTimelineCard(navigation: navigation, daysBack: navigation.todayDayOffset)
        case let id where NoopWaterSlotStyle(rawValue: id) != nil:
            NoopWaterSlot(style: NoopWaterSlotStyle(rawValue: id)!, navigation: navigation)
        case "stacks":

            NoopStacksCard(navigation: navigation, day: pastDay
                ? Repository.localDayKey(Calendar.current.date(byAdding: .day, value: -navigation.todayDayOffset, to: Date()) ?? Date())
                : nil)
        case "alarm":
            NoopAlarmRow(navigation: navigation, needMin: day.rest.needMin, latencyMin: day.rest.latencyMin)
        case "timer":
            NoopTimerCard()
        case NoopAgesPlanTodayCard.sectionID:
            NoopOriginCard(navigation: navigation) { open in NoopAgesPlanTodayCard(open: { open(.ages) }) {
                withAnimation(NoopMotion.reveal) {
                    todayLayout.save(todayLayout.order.filter { $0 != NoopAgesPlanTodayCard.sectionID })
                }
            } }
        default:
            EmptyView()
        }
    }

    private var todayLastSleepLine: String? {
        guard let night = day.rest.latest, day.rest.needMin > 0 else { return nil }
        let recent = Date().timeIntervalSince(night.endDate) < 36 * 3600
        let lead = recent ? (isNightWorker ? "Last sleep" : "Last night") : night.longDate
        let diff = (night.asleepMin - day.rest.needMin).rounded()
        let delta = diff >= 0
            ? "\(NoopRestRecord.duration(diff)) over your need"
            : "\(NoopRestRecord.duration(-diff)) short of your need"
        return "\(lead) \u{00B7} \(NoopRestRecord.duration(night.asleepMin)), \(delta)"
    }

    private var todayLastSleepNote: String? {
        guard let stages = day.rest.latest?.stages else { return nil }
        let parts = [("Deep", stages.deep), ("REM", stages.rem)]
            .filter { $0.1 > 0 }
            .map { "\($0.0) \(NoopRestRecord.duration($0.1))" }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }

    private var dayClose: Date { day.dayEnd ?? Date() }

    private var todayResting: NoopVital? { day.vitals.first { $0.key == "rhr" } }

    private var todayVitalsOut: Int { day.vitalsOut ?? 1 }

    private var todayVitalsValue: String? {
        guard day.vitalsBanded > 0 else { return nil }
        let phrases = [String(localized: "all in zone"), String(localized: "one to watch"), String(localized: "two to watch"),
                       String(localized: "three to watch"), String(localized: "four to watch"), String(localized: "five to watch")]
        return phrases[min(5, day.vitalsOut)]
    }

    private var todayHeader: some View {

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
            Button {
                NoopHaptics.play(.tick)
                todayCalendarOpen = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {

                        ViewThatFits(in: .horizontal) {
                            titleText(todayTitle)
                            titleText(todayTitleShort)
                            titleText(todayTitleShort).minimumScaleFactor(0.7)
                        }
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(NoopHTMLColor.faint)
                    }

                    if !pastDay, day.cycleShift > 0 {
                        Text("Until you sleep")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.muted)
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel(!pastDay && day.cycleShift > 0 ? String(localized: "\(todayTitle.noopLocalized), until you sleep, open the calendar") : String(localized: "\(todayTitle), open the calendar"))

                Spacer(minLength: 4)

                HStack(spacing: 9) {
                    NoopBatteryChip(percent: battery, syncing: glance.syncing,
                                    charging: charging) { navigation.push(.strap) }
                        .noopFrostRim(Capsule())
                    if pastDay {
                        Button {
                            NoopHaptics.play(.tick)
                            withAnimation(NoopMotion.swap) { navigation.todayDayOffset = 0 }
                        } label: {
                            Text("Today")
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .padding(.horizontal, NoopSpace.s)
                                .frame(height: NoopControlSize.small.height)
                                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 0.5))
                                .noopHitTarget()
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    } else {

                    Button { sharingToday = true } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: NoopControlSize.small.icon, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .frame(width: NoopControlSize.small.height, height: NoopControlSize.small.height)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
                            .noopFrostRim(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                            .noopHitTarget()
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Share today")
                    }

                    Button {
                        navigation.settingsQuery = ""
                        navigation.push(.settings)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: NoopControlSize.small.icon, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .frame(width: NoopControlSize.small.height, height: NoopControlSize.small.height)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
                            .noopFrostRim(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                            .noopHitTarget()
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Settings")
                }
                .fixedSize()
            }

        }
        .padding(.bottom, 4)

        .onAppear { activityStatus = .load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { activityStatus = .load() }
            if phase == .active { Task { await askAboutLastNight() } }
        }
        .task(id: day.rest.latest?.dayKey) { await askAboutLastNight() }
        .sheet(isPresented: Binding(get: { lastNightAsked != nil }, set: { open in
            if !open, let night = lastNightAsked { NoopLastNightSheet.close(night); lastNightAsked = nil }
        })) {
            if let night = lastNightAsked {
                NoopLastNightSheet(night: night) {
                    NoopLastNightSheet.close(night)
                    lastNightAsked = nil
                }
                .noopSheet()
            }
        }

        .sheet(item: Binding(get: { repo.loaded && lastNightAsked == nil && !showReleaseNotes ? support.showing : nil },
                             set: { support.showing = $0 })) { ask in
            NoopSupportSheet(ask: ask, loadDays: {

                let wake = await repo.allSleepSessions().map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.endTs))) }
                return NoopSupportPrompt.days(wakeDays: wake, importedDays: Set(repo.importedSleep.keys),
                                              since: UserDefaults.standard.string(forKey: NoopSupportPrompt.sinceKey),
                                              today: Repository.localDayKey(Date()))
            }) {
                support.showing = nil
            }
            .noopSheet([.large])

            .environment(\.noopAccent, NoopAccent(fill: NoopHTMLColor.warm, ink: NoopHTMLColor.warmInk))
        }
        #if DEBUG
        .onAppear { support.showDemoIfAsked() }
        #endif
        .sheet(isPresented: $weatherPlaceOpen) {
            NoopWeatherPlaceSheet(
                title: "Weather place",
                intro: "Where the weather sky and Water's hot days read the weather. Open-Meteo gets only this place.",
                onClose: { weatherPlaceOpen = false },
                onChange: {
                    guard DayWeather.source != .off else { return }
                    NoopWeatherPlaceCard.answer()
                    askingWeatherPlace = false
                }, startsOn: .city)
        }
        .sheet(isPresented: $activityStatusOpen) {
            NoopActivityStatusSheet(state: $activityStatus)
                .noopFloatingSheet(height: NoopActivityStatusSheet.height)
        }
        .sheet(isPresented: $todayCalendarOpen) {

            NoopDayCalendarSheet(offset: $navigation.todayDayOffset, metrics: [
                NoopMonthSheetMeasure(id: "recovery", title: String(localized: "Recovery")) { date in
                    repo.days.last { $0.day == Repository.localDayKey(date) }?.recovery
                        .map { (min(1, $0 / 100), NoopHeroFamily.current.dayColor(.recovery, $0)) }
                },
                NoopMonthSheetMeasure(id: "strain", title: String(localized: "Strain")) { date in
                    repo.days.last { $0.day == Repository.localDayKey(date) }?.strain
                        .map { (min(1, $0 / 100), NoopHeroFamily.current.dayColor(.strain, $0)) }
                },

                NoopMonthSheetMeasure(id: "sleep", title: String(localized: "Sleep")) { date in
                    let rest = day.rest, key = Repository.localDayKey(date)
                    guard rest.needMin > 0,
                          let n = rest.slots.lazy.compactMap({ $0 }).first(where: { $0.dayKey == key }) else { return nil }
                    let fill = n.score.map { $0 / 100 } ?? n.asleepMin / rest.needMin(of: n)
                    return (min(1, fill), NoopHeroFamily.current.dayColor(.sleep, n.asleepMin))
                },
            ])
            .noopFloatingSheet(height: NoopDayCalendarSheet.height)
        }
    }

    private func titleText(_ text: String) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
            .tracking(-0.4)

            .foregroundStyle(NoopHTMLColor.inkSoft)
            .lineLimit(1)
    }

    private var todayCycleDate: Date {
        Calendar.current.date(byAdding: .day, value: -day.cycleShift, to: Date()) ?? Date()
    }

    private var todayTitleShort: String {
        let date = pastDay ? (Calendar.current.date(byAdding: .day, value: -navigation.todayDayOffset, to: Date()) ?? Date())
            : todayCycleDate
        let day = Self.shortTitleFormatter.string(from: date)
        guard pastDay else { return String(localized: "Today, \(day)") }
        return navigation.todayDayOffset == 1 ? String(localized: "Yesterday, \(day)") : Self.weekdayFormatter.string(from: date) + ", " + day
    }

    private static let shortTitleFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMMd"); return f
    }()

    private var todayTitle: String {
        guard pastDay, let date = Calendar.current.date(byAdding: .day, value: -navigation.todayDayOffset, to: Date()) else {
            return String(localized: "Today, \(Self.titleFormatter.string(from: todayCycleDate))")
        }
        return navigation.todayDayOffset == 1
            ? String(localized: "Yesterday, \(Self.titleFormatter.string(from: date))")
            : Self.weekdayFormatter.string(from: date) + ", " + Self.titleFormatter.string(from: date)
    }

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE"); return f
    }()

    private static let titleFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMMM d"); return f
    }()

    private func act2DestinationRow(
        title: String,
        detail: String,
        glyph: Act2GlyphKind,
        tint: Color,
        value: String?,
        valueColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Act2Glyph(glyph, size: 21, color: tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    Text(detail.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineSpacing(2)
                }
                Spacer(minLength: 5)
                if let value {
                Text(value.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(valueColor)
                    .fixedSize(horizontal: true, vertical: false)
                }
                Act2CSSChevron(size: 8, color: NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCardFill(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var overviewScreen: some View {
        let cards = todayPromptCards

        let shown = Set(cards.map(\.id))
        let groups = inboxGroups.compactMap { group -> Act2InboxGroup? in
            let items = group.items.filter { !shown.contains("update-\($0.id)") }
            return items.isEmpty ? nil : Act2InboxGroup(id: group.id, title: group.title, note: group.note, items: items)
        }
        return NoopScreen(bottomInset: sveaOn ? 110 : 40, topInset: 58) {
            VStack(alignment: .leading, spacing: 0) {
                NoopGlassDisc(symbol: "xmark", label: "Close", action: closeOverview)
                    .padding(.bottom, 14)

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Date().formatted(.dateTime.month(.wide).day()))
                            .font(NoopHTMLFont.outfit(NoopType.title2))
                            .tracking(-0.625)
                        Text("Overview")
                            .font(NoopHTMLFont.sans(NoopType.footnote))
                            .foregroundStyle(NoopHTMLColor.copy)
                    }
                    .padding(.bottom, 4)

                    NoopTodayStack(cards: cards, listed: true)

                    if sveaOn {
                        ForEach(sveaToday.notes.dropLast().reversed(), id: \.page) { note in
                            NoopSveaTodayNoteView(note: note) {
                                NotificationCenter.default.post(name: .noopOpenSveaNote, object: note,
                                                                userInfo: ["origin": String(localized: "Today")])
                            }
                        }
                    }

                    if groups.isEmpty, cards.isEmpty {
                        VStack(spacing: 9) {
                            Text("Nothing waiting")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                            Text("Proposals, notices and anything you put away land here. Nothing is repeated, and a run of the same finding counts once.")
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(Color(hex: 0x7F8A85))
                                .lineSpacing(4.56)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 26)
                        .frame(maxWidth: .infinity)
                        .modifier(NoopStackSurface())
                    }

                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                NoopSectionLabel(group.title)
                                Spacer()
                                Text(group.note.noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                                    .foregroundStyle(NoopHTMLColor.faint)
                            }
                            .padding(.horizontal, 2)
                            .padding(.top, 6)

                            VStack(spacing: 0) {
                                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 {
                                        Divider().overlay(NoopHTMLColor.border)
                                    }
                                    inboxRow(item)
                                }
                            }
                            .padding(.horizontal, NoopSpace.cardPadding)
                            .padding(.vertical, 2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .modifier(NoopStackSurface())
                        }
                    }

                }

                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 320)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: closeOverview)
                    .accessibilityHidden(true)
            }
        }

        .overlay(alignment: .bottom) {
            if sveaOn {
                NoopSveaFloat(line: String(localized: "Ask Svea anything")) {
                    navigation.openSvea(configured: coach.isConfigured)
                }
                .padding(.horizontal, NoopSpace.gutter)
                .padding(.bottom, NoopSpace.l)
            }
        }
        .environment(\.noopSkyBehind, skyOn)
        .onAppear {

            if !askingLook { offeringBedtime = AuraNotices.shouldOfferBedtime(sleeps: repo.sleeps) }
            offeringBackupPlace = NoopBackupPlaceCard.isDue(nights: repo.sleeps.count)
            Task {
                await reloadToReview()
                await reloadNudges()
            }
            updateStore.pruneExpired()

            let gone = Set(updateStore.items.filter { $0.read && $0.category == .informative && $0.kind != .newVersion }.map(\.id))

            let cardIDs = Set(todayPromptCards.map(\.id))
            let read = Set(updateStore.items.filter { item in
                guard !item.read else { return false }
                let waiting = item.category == .actionable
                    && inboxDecision(for: item.id.uuidString) == nil
                    && storedDecision(for: item.planProposalId) == nil
                return !waiting && !cardIDs.contains("update-\(item.id.uuidString)")
            }.map(\.id))

            updateStore.settle(read: read, remove: gone)

        }
    }

    private func inboxRow(_ item: Act2InboxItem) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Circle()
                .fill(item.showsUnreadDot ? NoopHTMLColor.blue : Color.clear)
                .frame(width: 6, height: 6)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(item.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: item.titleIsBold ? .semibold : .regular))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(item.when.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text(item.subtitle.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .lineSpacing(3.96)
                    .fixedSize(horizontal: false, vertical: true)

                inboxActions(for: item)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        .padding(.top, 15)
        .padding(.bottom, item.usesActionSpacing ? 17.5 : 16.5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func inboxActions(for item: Act2InboxItem) -> some View {
        if let decision = item.decision {
            Text(inboxResolution(for: item, decision: decision))
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(decision == .accept ? Color(hex: 0x8FE3B4) : Color(hex: 0x7F8A85))
                .lineSpacing(3.26)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        } else {
            switch item.action {
            case .proposal:
                HStack(spacing: 7) {
                    inboxActionButton("Accept", tint: NoopHTMLColor.blue, ink: NoopHTMLColor.blueLight) {
                        decideInbox(item, as: .accept)
                    }
                    inboxActionButton("Change", tint: NoopHTMLColor.night, ink: Color(hex: 0xC9D0EE)) {
                        decideInbox(item, as: .change)
                    }
                    inboxActionButton("Decline", tint: Color.white, ink: NoopHTMLColor.inkSoft) {
                        decideInbox(item, as: .decline)
                    }
                }
                .padding(.top, 6)
            case .restore:
                HStack {
                    inboxActionButton("Put it back", tint: NoopHTMLColor.blue, ink: NoopHTMLColor.blueLight) {
                        restoreInboxItem(item)
                    }
                    Spacer()
                }
                .padding(.top, 6)
            case .release:
                HStack {
                    inboxActionButton("Read it", tint: NoopHTMLColor.blue, ink: NoopHTMLColor.blueLight) {

                        if let sourceItemID = item.sourceItemID {
                            withAnimation(NoopMotion.reveal) { updateStore.remove(sourceItemID) }
                        }
                        showReleaseNotes = true
                    }
                    Spacer()
                }
                .padding(.top, 6)
            case .update(let build):
                HStack {
                    inboxActionButton("Read and download", tint: NoopHTMLColor.blue, ink: NoopHTMLColor.blueLight) {
                        if let sourceItemID = item.sourceItemID {
                            updateStore.markRead(sourceItemID)
                        }
                        NoopUpdateCenter.shared.present(build: build)
                    }
                    Spacer()
                }
                .padding(.top, 6)
            case .download(let url):
                HStack {
                    inboxActionButton("Open release", tint: NoopHTMLColor.blue, ink: NoopHTMLColor.blueLight) {
                        if let sourceItemID = item.sourceItemID {
                            updateStore.markRead(sourceItemID)
                        }
                        UIApplication.shared.open(url)
                    }
                    Spacer()
                }
                .padding(.top, 6)
            case .report:
                HStack {
                    inboxActionButton("Report a bug", tint: NoopHTMLColor.blue, ink: NoopHTMLColor.blueLight) {

                        if let sourceItemID = item.sourceItemID {
                            withAnimation(NoopMotion.reveal) { updateStore.remove(sourceItemID) }
                        }
                        NotificationCenter.default.post(name: .noopOpenBugReport, object: nil)
                    }
                    Spacer()
                }
                .padding(.top, 6)
            case .none:
                EmptyView()
            }
        }
    }

    private func inboxActionButton(
        _ label: String,
        tint: Color,
        ink: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(tint.opacity(0.34), lineWidth: 0.5))
        }
        .buttonStyle(NoopPlainHitStyle())
    }

    private var inboxGroups: [Act2InboxGroup] {
        liveInboxGroups
    }

    private var liveInboxItems: [Act2InboxItem] {
        updateStore.sortedItems.map { item in
            let key = item.id.uuidString
            let decision = inboxDecision(for: key) ?? storedDecision(for: item.planProposalId)
            let action: Act2InboxAction
            if item.kind == .whatsNew {
                action = .release
            } else if item.deepLink == UpdateStore.bugReportLink {
                action = .report
            } else if item.kind == .newVersion, let link = item.deepLink, link.hasPrefix(UpdateWatch.buildLinkPrefix),
                      let build = Int(link.dropFirst(UpdateWatch.buildLinkPrefix.count)) {
                action = .update(build)
            } else if item.kind == .newVersion, let link = item.deepLink, let url = URL(string: link),
                      url.scheme == "https" {
                action = .download(url)
            } else if item.category == .actionable, decision == nil {
                action = .proposal(planProposalID: item.planProposalId)
            } else if item.category == .statusReminder, item.kind == .dismissedCard {
                action = .restore
            } else {
                action = .none
            }
            return Act2InboxItem(
                id: key,
                title: item.title,
                subtitle: item.message,
                when: inboxWhen(item.date),
                action: action,
                decision: decision,
                acceptedCopy: "Accepted.",
                sourceItemID: item.id,
                showsUnreadDot: !item.read,
                titleIsBold: item.category == .actionable
            )
        }
    }

    private var liveInboxGroups: [Act2InboxGroup] {
        let needs = liveInboxItems.filter { item in
            guard let sourceID = item.sourceItemID,
                  let source = updateStore.items.first(where: { $0.id == sourceID }) else { return false }
            return source.category == .actionable
        }
        let knowing = liveInboxItems.filter { item in
            guard let sourceID = item.sourceItemID,
                  let source = updateStore.items.first(where: { $0.id == sourceID }) else { return false }
            return source.category == .informative
        }
        let away = liveInboxItems.filter { item in
            guard let sourceID = item.sourceItemID,
                  let source = updateStore.items.first(where: { $0.id == sourceID }) else { return false }
            return source.category == .statusReminder && source.keptUntil == nil
        }

        let earlier = liveInboxItems.filter { item in
            guard let sourceID = item.sourceItemID,
                  let source = updateStore.items.first(where: { $0.id == sourceID }) else { return false }
            return source.keptUntil != nil
        }
        let pending = needs.filter { $0.decision == nil }.count
        return [
            needs.isEmpty ? nil : Act2InboxGroup(id: "decision", title: String(localized: "Needs a decision"), note: pending == 0 ? String(localized: "all answered") : String(localized: "\(pending) waiting"), items: needs),
            knowing.isEmpty ? nil : Act2InboxGroup(id: "knowing", title: "Worth knowing", note: "nothing to answer", items: knowing),
            away.isEmpty ? nil : Act2InboxGroup(id: "away", title: "Put away", note: "kept for seven days", items: away),
            earlier.isEmpty ? nil : Act2InboxGroup(id: "earlier", title: "Earlier", note: "kept for 90 days", items: earlier)
        ].compactMap { $0 }
    }

    private func decideInbox(_ item: Act2InboxItem, as decision: Act2InboxDecision) {
        navigation.inboxDecisionValues[item.id] = decision.rawValue
        if case let .proposal(planProposalID) = item.action, let planProposalID {
            switch decision {
            case .accept:
                planStore.accept(planProposalID)
            case .decline:
                planStore.decline(planProposalID)
            case .change:
                break
            }
        }
        if let sourceID = item.sourceItemID {
            updateStore.markRead(sourceID)
        }
    }

    private func restoreInboxItem(_ item: Act2InboxItem) {
        guard let sourceID = item.sourceItemID,
              let source = updateStore.items.first(where: { $0.id == sourceID }) else {
            navigation.inboxRestored = true
            return
        }
        if let payload = source.restorePayload {
            UserDefaults.standard.set(false, forKey: TodayCardDismissal.flagKey(payload))
        }
        updateStore.requestRestore(source)
    }

    private func inboxResolution(for item: Act2InboxItem, decision: Act2InboxDecision) -> String {
        switch decision {
        case .accept:
            return item.acceptedCopy
        case .change:
            return "Opened for editing — nothing changes until you save it."
        case .decline:
            return "Declined. Svea will not raise it again this week."
        }
    }

    private func inboxDecision(for id: String) -> Act2InboxDecision? {
        navigation.inboxDecisionValues[id].flatMap(Act2InboxDecision.init(rawValue:))
    }

    private func storedDecision(for proposalID: UUID?) -> Act2InboxDecision? {
        guard let proposalID,
              let proposal = planStore.proposals.first(where: { $0.id == proposalID }) else { return nil }
        switch proposal.status {
        case .proposed:
            return nil
        case .accepted, .completed:
            return .accept
        case .declined, .skipped:
            return .decline
        case .modifiedByUser, .paused, .rescheduled:
            return .change
        }
    }

    private func inboxWhen(_ date: Date) -> String {
        let calendar = Calendar.autoupdatingCurrent
        if calendar.isDateInToday(date) {
            return String(localized: "Today · \(AppClock.hourMinute(date))")
        }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return Self.inboxDateFormatter.string(from: date)
    }

    private var heartScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NoopLiveBPMReader(off: pastDay) { bpm in
                    Act2LiveHeartHero(anchor: heartPulseAnchor, bpm: heartHeroBPM(day, live: bpm),
                                      caption: heartHeroCaption(day, live: bpm))
                }

                NoopHeartDayChart(dayPoints: day.dayHRPoints, start: day.dayStart, end: dayClose,
                                  resting: todayResting?.value, past: pastDay)

                if let zones = liveHeartZones {
                    VStack(alignment: .leading, spacing: 13) {
                        NoopSectionLabel("Where the day was spent")
                        Act2WeightedZoneBar(zones: zones)
                        VStack(spacing: 9) {
                            ForEach(zones, id: \.name) { zone in
                                HStack(spacing: 11) {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(zone.color).frame(width: 10, height: 10)
                                    Text(zone.name.noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.footnote))
                                        .foregroundStyle(NoopHTMLColor.inkSoft)
                                    Spacer()
                                    Text(zone.range.noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.caption))
                                        .foregroundStyle(NoopHTMLColor.faint)
                                    Text(zone.time.noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.caption))
                                        .frame(width: 62, alignment: .trailing)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .padding(.top, 16)
                    .padding(.bottom, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                }

                Button { zonesOpen = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blush)
                            .frame(width: 36, height: 36)
                            .background(NoopHTMLColor.blush.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your zones")
                                .font(NoopHTMLFont.sans(NoopType.body, weight: .medium))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text("five bands for your effort")
                                .font(NoopHTMLFont.sans(NoopType.footnote))
                                .foregroundStyle(NoopHTMLColor.copy)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.faint)
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                }
                .buttonStyle(NoopHTMLPressStyle())

                Act2SpotReadingCard(lastNight: heartLastNightHRV)

                if !heartLiveRows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(heartLiveRows.enumerated()), id: \.offset) { index, row in
                        metricRow(row.title, note: row.note, value: row.value, warm: row.warm)
                        if index < heartLiveRows.count - 1 { Divider().overlay(NoopHTMLColor.border) }
                    }
                }
                .padding(.horizontal, NoopSpace.cardPadding)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                }

                NoopEcgReadingsSection()

                Text("Wrist optical readings lag a sharp change by a few seconds and lose accuracy in cold hands. Beat-to-beat is the honest one — it is what everything else here is built from.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }
            .padding(.horizontal, 18)
            .padding(.top, NoopSpace.xs)
            .padding(.bottom, 30)
        }
        .noopSheetHeader(inset: 18, top: 18) {
            NoopSheetHeader(title: "Heart", subtitle: (pastDay ? day.dayStart ?? Date() : Date())
                                .formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                navigation.heartSheetPresented = false
            }
        }
        .background(NoopCanvasFill())
        .onAppear { heartPulseAnchor = Date() }
        .sheet(isPresented: $zonesOpen) {
            NoopZonesScreen(navigation: navigation, zones: model.personalZones) { zonesOpen = false }
                .noopSheet()
        }
    }

    private var heartLastNightHRV: String {
        return day.vitals.first { $0.key == "hrv" }.map { String(localized: "\($0.format($0.value)) ms") } ?? "\u{2014}"
    }

    private var liveHeartZones: [Act2HeartZone]? {
        guard NoopZoneSource.current(profile).trusted, !day.dayHRPoints.isEmpty else { return nil }
        let set = profile.hrZoneSet
        let colors = Self.heartZoneColors
        var minutes = Array(repeating: 0, count: 5)
        var resting = 0
        for point in day.dayHRPoints {
            let zone = set.zoneNumber(forBPM: point.bpm)
            if (1...5).contains(zone) { minutes[zone - 1] += 5 } else if zone < 1 { resting += 5 }
        }
        let restingRow = set.zones.first.map { z in
            Act2HeartZone(name: String(localized: "Resting"), range: String(localized: "under \(Int(z.lower.rounded()))"),
                          time: resting == 0 ? "\u{2014}" : NoopRestRecord.duration(Double(resting)),
                          weight: resting, color: Color.white.opacity(0.16))
        }
        return (restingRow.map { [$0] } ?? []) + set.zones.prefix(5).enumerated().map { index, z in
            let lo = Int(z.lower.rounded()), hi = Int(z.upper.rounded())
            let m = minutes[index]
            return Act2HeartZone(name: NoopZoneSource.name(index + 1),
                                 range: index == 4 ? "\(lo)+" : "\(lo)\u{2013}\(hi)",
                                 time: m == 0 ? "\u{2014}" : NoopRestRecord.duration(Double(m)),
                                 weight: m, color: colors[min(index, colors.count - 1)])
        }
    }

    private func heartHeroBPM(_ day: NoopDayRecord, live: Int?) -> Int? {
        if let live { return live }
        #if DEBUG

        if day.dayHRPoints.isEmpty, CommandLine.arguments.contains("--noop-sample-heart") { return 72 }
        #endif
        return day.dayHRPoints.last.map { Int($0.bpm.rounded()) }
    }

    private func heartHeroCaption(_ day: NoopDayRecord, live: Int?) -> String {
        if live != nil {
            return FitbitLiveLink.shared.streaming ? String(localized: "bpm, live from your Fitbit") : String(localized: "bpm, live")
        }
        guard let last = day.dayHRPoints.last else { return "bpm" }
        let time = Date(timeIntervalSince1970: TimeInterval(last.ts + 150))
        return "bpm at \(AppClock.hourMinuteFormatter().string(from: time))"
    }

    private var heartLiveRows: [(title: String, note: String, value: String, warm: Bool)] {
        var rows: [(title: String, note: String, value: String, warm: Bool)] = []
        if let rhr = todayResting {
            var note = ""
            if let base = rhr.baseline {
                let diff = Int((rhr.value - base).rounded())
                let n = abs(diff)
                let count = n < Self.numberWords.count ? Self.numberWords[n] : "\(n)"
                note = diff == 0 ? "at your baseline"
                    : (diff < 0 ? String(localized: "\(count) beats under your baseline") : String(localized: "\(count) beats over your baseline"))
            }
            rows.append(("Resting heart rate", note, rhr.format(rhr.value), false))
        }
        if let hrv = day.vitals.first(where: { $0.key == "hrv" }) {
            rows.append(("HRV", "", String(localized: "\(hrv.format(hrv.value)) ms"), false))
        }
        if let peak = day.dayHRPoints.max(by: { $0.maxBpm < $1.maxBpm }) {
            let time = AppClock.hourMinuteFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(peak.ts)))
            rows.append(("Highest today", String(localized: "at \(time)"), String(localized: "\(Int(peak.maxBpm.rounded()))"), true))
        }
        return rows
    }

    private func metricRow(_ title: String, note: String, value: String, warm: Bool = false) -> some View {

        let metricID: String? = ["Resting heart rate": "rhr", "HRV": "hrv"][title]
        return Button {
            if let metricID { navigation.metricSheet = NoopMetricSheetRequest(metricID: metricID) }
        } label: {
            HStack(spacing: NoopSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                    if !note.isEmpty {
                        Text(note.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                Spacer()
                Text(value.noopLocalized)
                    .font(NoopHTMLFont.outfit(NoopType.title3))
                    .foregroundStyle(warm ? Color(hex: 0xF2B45C) : NoopHTMLColor.blue)
                if metricID != nil { NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim) }
            }
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(metricID == nil)
    }

    private var vitalsScreen: some View {
        NoopScreen(topInset: 58) {
            VStack(spacing: 0) {
                Act2BackBar(label: "Vitals", action: { back(to: .today) })
                    .padding(.bottom, 16)

                VStack(spacing: 14) {
                    HStack(spacing: 11) {
                        ZStack {
                            Circle()
                                .fill(vitalsDotColor.opacity(0.16))
                                .frame(width: 17, height: 17)
                            Circle()
                                .fill(vitalsDotColor)
                                .frame(width: 9, height: 9)
                        }
                        .frame(width: 9, height: 9)
                        Text(vitalsSummaryText.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.footnote))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                        Spacer()
                    }
                    .opacity(vitalsSummaryText.isEmpty ? 0 : 1)
                    .frame(height: vitalsSummaryText.isEmpty ? 0 : nil)

                    VStack(spacing: 9) {
                        ForEach(vitalCards, id: \.name) { vital in
                            Act2VitalCard(vital: vital)
                        }
                    }

                    if vitalCards.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("No vitals recorded yet")
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text(fitbitOnly
                                 ? "Each signal appears here after a night with your Fitbit on, set against your own normal range."
                                 : "Each signal appears here after a night with the strap on, set against your own normal range.")
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.copy)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                            if !strapPaired && battery == nil && !fitbitOnly {
                                NoopActionButton(title: "Pair a strap", size: .small, fullWidth: false) {
                                    NoopHaptics.play(.tick)
                                    navigation.push(.pair)
                                }
                                .padding(.top, 8)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                    }

                    if fitnessAgeFigure != nil {
                        HStack(spacing: 14) {
                            Text(fitnessAgeFigure ?? "")
                                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light))
                                .tracking(-0.9)
                                .foregroundStyle(NoopHTMLColor.blue)
                                .monospacedDigit()
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Fitness age").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                Text(fitnessAgeLine ?? "")
                                    .font(NoopHTMLFont.sans(NoopType.caption))
                                    .foregroundStyle(NoopHTMLColor.copy)
                                    .lineSpacing(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
                    }

                    if !vitalCards.isEmpty {
                    Text("The shaded stretch is your own normal zone, the pale line inside it is your baseline. If the dot sits in the shade, there is nothing to read.")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 2)
                    }
                }
            }
        }
    }

    private var vitalCards: [Act2Vital] {
        return day.vitals.map { v in
            let base = v.baseline
            return Act2Vital(name: v.name, value: v.format(v.value), unit: v.unit, window: v.window,
                             delta: v.delta ?? "", plain: "",
                             lowLabel: v.format(v.low),
                             baselineLabel: base.map { String(localized: "your normal \(v.format($0))") } ?? "",
                             highLabel: v.format(v.high),
                             bandStart: v.fraction(v.low), bandWidth: v.fraction(v.high) - v.fraction(v.low),
                             baseline: base.map { v.fraction($0) } ?? -1,
                             position: v.fraction(v.value), outside: v.outside, deltaIsGood: v.deltaIsGood)
        }
    }

    private var vitalsSummaryText: String {
        return NoopVital.summary(day.vitals) ?? ""
    }

    private var vitalsDotColor: Color {
        let out = day.vitals.contains(where: \.outside)
        return out ? Color(hex: 0xF2B45C) : NoopHTMLColor.blue
    }

    private var fitnessAgeFigure: String? {
        return day.fitnessAge.map { String(Int($0.value.rounded())) }
    }

    private var fitnessAgeLine: String? {
        let tail = String(localized: "An estimate from resting heart rate and recovery \u{2014} treat it as a direction, not a fact.")
        guard let fa = day.fitnessAge else { return nil }
        let years = fa.chrono - Int(fa.value.rounded())
        if years == 0 { return String(localized: "The same as your own.") + " " + tail }
        let n = abs(years)
        let word = n.noopSpelled(Self.numberWords)
        let lead = word.prefix(1).uppercased() + word.dropFirst()
        let line = years > 0
            ? (n == 1 ? String(localized: "\(lead) year under your own.") : String(localized: "\(lead) years under your own."))
            : (n == 1 ? String(localized: "\(lead) year over your own.") : String(localized: "\(lead) years over your own."))
        return line + " " + tail
    }

    private static let numberWords = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight",
                                      "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen",
                                      "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]

    private var isNightWorker: Bool { NoopScheduleInference.isNightWorker(kind: scheduleKind) }

    private func back(to fallback: NoopRoute) {
        navigation.canGoBack ? navigation.back() : navigation.reset(to: fallback)
    }
}

private extension NoopAct2Screens {
    static let inboxDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppClock.activeLocale
        formatter.timeZone = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter
    }()

    static let heartZoneColors = [Color(hex: 0x3E6C86), Color(hex: 0x4FB8E8), NoopHTMLColor.blue,
                                  Color(hex: 0xF2B45C), NoopHTMLColor.amber]

}

struct NoopStackCard: Identifiable {
    let id: String
    let view: AnyView
    init(id: String, _ view: some View) {
        self.id = id
        self.view = AnyView(view)
    }
}

struct NoopTodayStack: View {
    let all: [NoopStackCard]

    var onAllUpdates: (() -> Void)? = nil

    var onOverview: (() -> Void)? = nil

    var plan: (text: String, open: () -> Void)? = nil

    var listed = false

    @AppStorage("noop.today.cardArrivals") private var arrivalsRaw = ""

    @AppStorage("noop.today.openedCards") private var openedRaw = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var undoID: String?
    @State private var undoTask: Task<Void, Never>?

    init(cards: [NoopStackCard], onAllUpdates: (() -> Void)? = nil, onOverview: (() -> Void)? = nil,
         plan: (text: String, open: () -> Void)? = nil, listed: Bool = false) {
        all = cards
        self.onAllUpdates = onAllUpdates
        self.onOverview = onOverview
        self.plan = plan
        self.listed = listed
    }

    private var arrivals: [String: Double] {
        let parts = arrivalsRaw.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == today else { return [:] }
        var out: [String: Double] = [:]
        for pair in parts[1].split(separator: ";") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2, let t = Double(kv[1]) { out[String(kv[0])] = t }
        }
        return out
    }

    private func noteArrivals() {
        var known = arrivals
        let now = Date().timeIntervalSince1970.rounded()
        var changed = false
        for card in all where known[card.id] == nil {
            known[card.id] = now
            changed = true
        }
        guard changed else { return }
        arrivalsRaw = today + "|" + known.map { "\($0.key)=\(Int($0.value))" }.sorted().joined(separator: ";")
    }

    private var ordered: [NoopStackCard] {
        let known = arrivals
        return all.enumerated().sorted { a, b in
            let ta = known[a.element.id] ?? .infinity, tb = known[b.element.id] ?? .infinity
            return ta != tb ? ta > tb : a.offset < b.offset
        }.map(\.element)
    }

    private var today: String { Repository.localDayKey(Date()) }
    private var opened: Set<String> {
        let parts = openedRaw.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == today else { return [] }
        return Set(parts[1].split(separator: ",").map(String.init))
    }
    private func setOpened(_ ids: Set<String>) {
        openedRaw = today + "|" + ids.sorted().joined(separator: ",")
    }
    private var cards: [NoopStackCard] { ordered.filter { !opened.contains($0.id) } }

    private var putAway: [NoopStackCard] { ordered.filter { opened.contains($0.id) } }

    private func tracked(_ card: NoopStackCard) -> some View {
        card.view.simultaneousGesture(TapGesture().onEnded {

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                let ids = opened.union([card.id])
                withAnimation(NoopMotion.reveal) { setOpened(ids) }
            }
        })
    }

    private var waiting: Int { min(2, cards.count - 1) }

    @State private var dragX: CGFloat = 0

    @State private var pastThreshold = false
    private static let threshold: CGFloat = 130

    private func swipe(_ card: NoopStackCard) -> some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                dragX = value.translation.width
                let past = abs(dragX) > Self.threshold
                if past != pastThreshold {
                    pastThreshold = past
                    if past { NoopHaptics.play(.tick) }
                }
            }
            .onEnded { value in
                guard dragX != 0 else { return }
                pastThreshold = false
                if abs(value.predictedEndTranslation.width) > Self.threshold {
                    NoopHaptics.play(.remove)
                    let away: CGFloat = value.translation.width > 0 ? 500 : -500
                    withAnimation(.easeOut(duration: 0.22)) { dragX = away }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                        let ids = opened.union([card.id])
                        withAnimation(NoopMotion.reveal) { setOpened(ids) }
                        dragX = 0
                        offerUndo(card.id)

                        if cards.isEmpty { NoopHaptics.play(.land) }
                    }
                } else {
                    withAnimation(.spring(duration: 0.35, bounce: 0.3)) { dragX = 0 }
                }
            }
    }

    private func offerUndo(_ id: String) {
        undoTask?.cancel()
        withAnimation(NoopMotion.reveal) { undoID = id }
        undoTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(NoopMotion.reveal) { undoID = nil }
        }
    }

    private func undo() {
        guard let id = undoID else { return }
        NoopHaptics.play(.tick)
        undoTask?.cancel()
        withAnimation(NoopMotion.reveal) {
            setOpened(opened.subtracting([id]))
            undoID = nil
        }
    }

    var body: some View {
        if listed { list } else { stack }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            ForEach(cards) { tracked($0) }
            if !putAway.isEmpty {
                NoopSectionLabel("Put away")
                    .padding(.horizontal, 2)
                    .padding(.top, cards.isEmpty ? 0 : 6)
                ForEach(putAway) { $0.view }
            }
        }
        .environment(\.noopInStack, true)
        .animation(NoopMotion.reveal, value: cards.map(\.id))
        .onAppear(perform: noteArrivals)
    }

    private var stack: some View {
        VStack(spacing: 6) {
            if let top = cards.first {
                tracked(top)
                    .noopCardWeather()
                    .id(top.id)

                    .offset(x: dragX)
                    .rotationEffect(.degrees(reduceMotion ? 0 : Double(dragX) / 45), anchor: .bottom)
                    .opacity(1 - min(0.5, abs(Double(dragX)) / 400))
                    .simultaneousGesture(swipe(top))
                    .background(alignment: .bottom) { slivers }
                    .padding(.bottom, CGFloat(waiting) * 9)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 14)),
                                                                      removal: .opacity.combined(with: .scale(scale: 0.96))))
            }

            if cards.isEmpty { allSet }
            if undoID != nil { undoPill.transition(.opacity.combined(with: .scale(scale: 0.94))) }

            else if cards.count > 1 || (cards.count == 1 && (!putAway.isEmpty || onAllUpdates != nil)) { chevron }
        }
        .padding(.top, 12)
        .environment(\.noopInStack, true)
        .animation(NoopMotion.reveal, value: cards.map(\.id))
        .onAppear(perform: noteArrivals)
        .onChange(of: all.map(\.id)) { _, _ in noteArrivals() }
    }

    private var undoPill: some View {
        Button(action: undo) {
            HStack(spacing: 6) {
                Text("Put away").foregroundStyle(NoopHTMLColor.inkSoft)
                Text("Undo").foregroundStyle(NoopHTMLColor.ink)
            }
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(height: 28)
            .noopPopupGlass(Capsule())
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel("Undo put away")
    }

    private var allSet: some View {
        VStack(spacing: NoopSpace.s) {
            VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.green)
                Text("You're all set for now")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Spacer(minLength: 8)
                if !putAway.isEmpty || onAllUpdates != nil { Button {
                    NoopHaptics.play(.tick)

                    onOverview?()
                } label: {
                    Text("See all")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle()) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            if plan != nil {
                Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16)
                planLine
            }
            }
            .modifier(NoopStackSurface())
            .noopCardWeather()
        }
        .transition(.opacity)
    }

    @ViewBuilder private var planLine: some View {
        if let plan {
            Button {
                NoopHaptics.play(.tick)
                plan.open()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "leaf.fill").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.green)
                    Text(plan.text).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit().lineLimit(1)
                    Spacer(minLength: 8)
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
    }

    private var slivers: some View {
        ZStack(alignment: .bottom) {
            ForEach((0..<waiting).reversed(), id: \.self) { depth in
                let level = CGFloat(depth + 1)
                Color.clear
                    .modifier(NoopStackSurface())
                    .opacity(1 - 0.3 * (level - 1))
                    .scaleEffect(x: 1 - 0.05 * level, y: 1, anchor: .bottom)
                    .offset(y: 9 * level)
            }
        }
        .accessibilityHidden(true)
    }

    private var chevron: some View {
        Button {
            NoopHaptics.play(.tick)
            onOverview?()
        } label: {

            HStack(spacing: 5) {
                if cards.count > 1 {
                    Text(String(localized: "\(cards.count - 1) more"))
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .contentTransition(.numericText())
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Color.white.opacity(0.06), in: Capsule())
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cards.count > 1 ? "Show all \(cards.count) cards" : "Show the overview")
    }
}
