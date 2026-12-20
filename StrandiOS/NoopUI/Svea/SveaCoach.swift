import Biscuit
import Combine
import StrandDesign
import SwiftUI

struct NoopSveaCoach: View {
    var navigation: NoopNavigation
    @EnvironmentObject private var coach: AICoachEngine
    @Environment(\.noopLiveBarInset) private var liveBarInset
    @ObservedObject private var memoryStore = CoachMemory.shared
    @AppStorage("noop.html.svea-grant-count") private var grantCount = 5

    @AppStorage("noop.schedule.kind") private var scheduleKind = "mostly-nights"

    private var isNightWorker: Bool { NoopScheduleInference.isNightWorker(kind: scheduleKind) }
    @State private var proposal = "open"

    @State private var draft = NoopSveaDraft()
    @State private var asked = ""
    @State private var answerKind = ""
    @FocusState private var askFocused: Bool

    @StateObject private var voice = CoachVoiceInput()
    @State private var micPhase: NoopSveaMicPhase = .idle
    @State private var micStartedAt: Date?
    @State private var micNote: String?

    @State private var voiceAskOpen = false

    @StateObject private var biscuit = BiscuitController(mood: .neutral)
    @ObservedObject private var pokes = NoopBiscuitPokes.shared
    @ObservedObject private var style = NoopBiscuitStyle.shared
    @Environment(\.auraDayStore) private var dayStore

    @Environment(\.noopSveaInSheet) private var inSheet
    @Environment(\.dismiss) private var dismissSheet

    @State private var scrollOffset: CGFloat = 0

    @State private var endBelow = false

    @State private var barGrowth: CGFloat = 0

    @State private var endDistance: CGFloat = 0

    @State private var scrollRequest: NoopSveaScrollRequest?
    @State private var scrollBaseline: CGFloat?

    @State private var answerLanded: Date?
    @ObservedObject private var flight = NoopBiscuitFlight.shared

    @State private var landing: CGFloat = 0
    @State private var proudTask: Task<Void, Never>?
    @State private var aboutOpen = false

    @AppStorage("noop.svea.thinkMode") private var thinkMode = false
    private var thinking: Bool { thinkMode && coach.hasDeepAnalysisModel }

    @State private var earlierShownFor: UUID?

    @State private var replyTicking = false

    @State private var replyBubbles = 0

    private var restingMood: BiscuitMood { NoopBiscuitDay.current(dayStore?.record).mood() }

    private func dressBiscuit() {
        let ghost = coach.activeConversation?.isUnsaved == true
        if biscuit.isGhost != ghost { biscuit.isGhost = ghost }
        let reading = coach.sending || answerLanded.map { Date().timeIntervalSince($0) < 6 } ?? false
        let outfits = style.outfits(NoopBiscuitDay.current(dayStore?.record).outfits(sessionLive: liveBarInset > 0, readingData: reading))
        if biscuit.outfits != outfits { biscuit.outfits = outfits }
        style.apply(to: biscuit)
    }

    private var ghostGoes: String {
        guard let at = coach.activeConversation?.vanishesAt else { return String(localized: "It goes when you close Aura.") }
        return String(localized: "It goes at \(at.formatted(date: Calendar.current.isDateInToday(at) ? .omitted : .abbreviated, time: .shortened)).")
    }

    private var conversationStarted: Bool {
        coach.sending || coach.messages.contains { $0.id != todaysBrief?.id }
    }

    private var dock: CGFloat {
        conversationStarted ? 1 : min(1, max(0, scrollOffset / 120))
    }

    private static let yourColour = LinearGradient(colors: [Color(hex: 0x5F6FD0), Color(hex: 0x4A56A8)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing)

    private static let heroSize: CGFloat = 132, dockedSize: CGFloat = 56
    private static let heroTop: CGFloat = 70, dockedTop: CGFloat = 42

    private static let bottomMarker = "svea-end"

    private var chatTitle: String? {
        guard !coach.messages.isEmpty, let title = coach.activeConversation?.title,
              !title.isEmpty, title != "New chat" else { return nil }
        return title
    }

    private var lastReplyBubbleCount: Int {
        guard let last = coach.messages.last, last.role == .assistant, coach.chartsByMessage[last.id] == nil else { return 0 }
        return Self.bubbleGroups(paragraphs(coach.sending ? CoachFollowUps.visible(last.text) : last.text)).count
    }
    private var shownMessages: [ChatMessage] { coach.messages.filter { $0.id != todaysBrief?.id } }

    private var turnStart: Int { shownMessages.lastIndex { $0.role == .user } ?? shownMessages.endIndex }

    private var sheetLift: CGFloat { inSheet ? 36 : 0 }
    private var bottomGap: CGFloat { inSheet ? 0 : NoopWindow.bottomInset }

    private var islandDrop: CGFloat { inSheet ? 0 : 14 }
    private var chatBottomInset: CGFloat {

        (askFocused ? 16 + Self.barHeight - 2 : (inSheet ? 0 : NoopWindow.bottomInset) + 4 + Self.barHeight - 2) + barGrowth
            + (coach.screenContext == nil ? 0 : 40) + (coach.messages.isEmpty ? 40 : 0)
    }

    private static var usesBars: Bool {
        if #available(iOS 26.0, *) { true } else { false }
    }

    private var headerHeight: CGFloat { (conversationStarted ? 132 + islandDrop : 258) - sheetLift }

    private var sveaTint: Color { NoopAISwitches.biscuitOn ? biscuit.bodyColor.swiftUI : NoopHTMLColor.night }

    var body: some View { chrome(chatScreen) }

    private var chatScreen: some View {

        NoopSveaScrollScreen(bottomInset: Self.usesBars ? 12 : chatBottomInset, scroll: scrollRequest,
                             startsAtEnd: conversationStarted) {
            VStack(spacing: 0) {

                Color.clear

                    .frame(height: Self.usesBars ? 0 : headerHeight)
                    .background(GeometryReader { proxy in
                        Color.clear.onChange(of: proxy.frame(in: .global).minY) { old, new in
                            if scrollBaseline == nil { scrollBaseline = old }
                            scrollOffset = (scrollBaseline ?? new) - new
                            biscuit.reactToScroll(delta: Double(old - new))
                        }
                    })
                liveConversation
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

            }
        }

        .id(coach.activeConversationID)

        .modifier(NoopSveaChatBars(top: { coachHeader.frame(height: headerHeight, alignment: .top) },
                                   bottom: { composerDock }))
        .animation(NoopMotion.dock, value: conversationStarted)
        .onChange(of: coach.sending) { _, sending in
            defer { dressBiscuit() }
            if sending { replyTicking = true }
            if sending {
                biscuit.mood = .focused

                scrollRequest = .init(id: Self.bottomMarker, topClearance: nil)
            } else {
                let failed = coach.errorText != nil
                biscuit.mood = failed ? .worried : .happy
                biscuit.play(failed ? .sigh : .nod)
                answerLanded = Date()
            }
        }

        .onChange(of: coach.messages.last?.text) { _, _ in
            guard replyTicking || coach.sending else { replyBubbles = 0; return }
            let count = lastReplyBubbleCount
            defer { replyBubbles = count }
            guard count > replyBubbles else { return }
            for k in 0..<min(count - replyBubbles, 3) { NoopHaptics.play(.tick, after: 0.1 * Double(k)) }
        }
        .task(id: coach.sending) {
            guard !coach.sending, replyTicking else { return }

            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            replyTicking = false
        }

        .onChange(of: coach.messages.last?.text.count) { _, _ in
            guard coach.sending, endDistance < 300 else { return }
            scrollRequest = .init(id: Self.bottomMarker, topClearance: nil, animated: false)
        }

        .onChange(of: askFocused) { _, focused in
            if focused, conversationStarted, endDistance < 300 {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.35))
                    scrollRequest = .init(id: Self.bottomMarker, topClearance: nil)
                }
            }
            guard !coach.sending, proudTask == nil else { return }
            biscuit.mood = focused ? .listening : restingMood
        }

        .onChange(of: flight.trip == nil) { _, down in
            guard down, !coach.sending else { return }
            biscuit.mood = .proud
            landing = 1
            withAnimation(.spring(duration: 0.45, bounce: 0.45)) { landing = 0 }
            navigation.askFocusRequest += 1
            proudTask?.cancel()
            proudTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.4))
                guard !Task.isCancelled else { return }
                proudTask = nil
                if !coach.sending { biscuit.mood = askFocused ? .listening : restingMood }
            }
        }

        .task(id: answerLanded) {
            guard answerLanded != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            dressBiscuit()
            guard !coach.sending, !askFocused else { return }
            biscuit.mood = restingMood
        }
        .onChange(of: liveBarInset) { _, _ in dressBiscuit() }

        .task(id: coach.sending) {
            guard coach.sending else { return }
            while !Task.isCancelled {
                biscuit.play(.think)
                try? await Task.sleep(for: .seconds(2.6))
            }
        }

        .overlay(alignment: .bottomTrailing) {
            if endBelow, !coach.messages.isEmpty, !askFocused {
                Button {
                    scrollRequest = .init(id: Self.bottomMarker, topClearance: nil)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .frame(width: 36, height: 36)
                        .modifier(NoopHeaderGlass(shape: Circle()))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityLabel(Text("Scroll to the end"))
                .padding(.trailing, 14)
                .padding(.bottom, chatBottomInset - 52)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .animation(NoopMotion.swap, value: endBelow)
    }

    private func chrome(_ screen: some View) -> some View {
        screen

        .background { NoopSveaRoomBackground(tint: sveaTint, paintsCanvas: inSheet) }

        .overlay(alignment: .leading) {
            Color.clear
                .frame(width: 20)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                    guard value.translation.width > 50, !coach.sending else { return }
                    askFocused = false
                    navigation.sveaChatsOpen = true
                })
        }

        .overlay { if inSheet { NoopSveaChatsSidebar(navigation: navigation) } }
        .onChange(of: navigation.askFocusRequest) { _, _ in askFocused = true }

        .onChange(of: coach.unsentQuestion, initial: true) { _, unsent in
            guard let unsent else { return }
            if draft.text.isEmpty { draft.text = unsent }
            coach.unsentQuestion = nil
        }
        .sheet(isPresented: $voiceAskOpen) {
            NoopPermissionPrimer(kind: .voice, ask: askForVoice)
        }
        .sheet(isPresented: $aboutOpen) { aboutSheet }
        .task {

            if !inSheet { coach.openTodaysChatIfNewDay() }
            if navigation.askFocusRequest > 0, flight.trip == nil { askFocused = true }
            grantCount = SveaDataGrants.load().allowed.count
            if flight.trip != nil { biscuit.mood = .delighted } else if !askFocused, !coach.sending { biscuit.mood = restingMood }
            dressBiscuit()
        }

        .onReceive(Publishers.Merge(
            (dayStore?.$record.map { _ in () }.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()),
            NoopGoalsStore.shared.$streak.map { _ in () }.eraseToAnyPublisher()
        )) { _ in
            dressBiscuit()
            guard proudTask == nil, !askFocused, !coach.sending, answerLanded.map({ Date().timeIntervalSince($0) > 6 }) ?? true else { return }

            if biscuit.mood != restingMood { biscuit.mood = restingMood }
        }
        .task(id: style.revision) {
            biscuit.bodyColor = pokes.coat(recovery: dayStore?.record.rings.recovery)
            dressBiscuit()
        }
        .onChange(of: coach.activeConversationID) { _, _ in dressBiscuit() }

        .onChange(of: coach.composerSeed, initial: true) { _, seed in
            guard let seed else { return }
            draft.text = seed
            askFocused = true
            coach.composerSeed = nil
        }

        .task {
            while !Task.isCancelled {
                coach.sweepVanishedGhosts()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private var coachHeader: some View {
        let size = Self.heroSize + (Self.dockedSize - Self.heroSize) * dock
        let top = Self.heroTop + (Self.dockedTop - Self.heroTop) * dock
        return VStack(spacing: 6) {
            if NoopAISwitches.biscuitOn {
                BiscuitView(controller: biscuit)
                    .frame(width: size, height: size)
                    .biscuitReactions(biscuit)
                    .scaleEffect(x: 1 + NoopBiscuitHop.flatX * landing, y: 1 - NoopBiscuitHop.flatY * landing, anchor: .bottom)
                    .noopBiscuitFlightOrigin()
            } else {
                NoopSveaLiveOrb(diameter: 66 + (52 - 66) * dock, busy: coach.sending)
                    .frame(width: size, height: size)
            }

            Text("Svea")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .lineLimit(1)
                .opacity(dock)
                .frame(maxHeight: 16 * dock)

                .padding(.top, -4 * dock - 6 * (1 - dock))
                .allowsHitTesting(false)
                .accessibilityHidden(dock < 0.5)
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text("Svea")
                        .font(NoopHTMLFont.outfit(20, weight: .regular))
                        .tracking(-0.44)
                        .frame(minHeight: 22, alignment: .top)
                        .allowsHitTesting(false)

                    Button { aboutOpen = true } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Color(hex: 0x7F8A85))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("About Svea's answers")
                }
                .padding(.leading, 28)

                Text(pokes.line ?? chatTitle ?? String(localized: "\(coach.provider.noopDisplayName) · your key · \(grantCount == 7 ? String(localized: "reads all your data") : String(localized: "reads \(grantCount) of 7"))"))
                    .font(NoopHTMLFont.sans(11))
                    .foregroundStyle(pokes.line == nil && chatTitle == nil ? Color(hex: 0x7F8A85) : NoopHTMLColor.inkSoft)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(NoopMotion.swap, value: pokes.line)
                    .animation(NoopMotion.swap, value: chatTitle)
                    .allowsHitTesting(false)
            }

            .opacity(1 - dock)
            .frame(maxHeight: 44 * (1 - dock), alignment: .top)
            .clipped()
            .allowsHitTesting(dock < 0.5)
        }
        .padding(.horizontal, 96)
        .padding(.top, top - sheetLift + islandDrop * dock)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {

            ZStack {
                LinearGradient(stops: [.init(color: NoopHTMLColor.canvas.opacity(0.9), location: 0),
                                       .init(color: NoopHTMLColor.canvas.opacity(0.7), location: 0.65),
                                       .init(color: NoopHTMLColor.canvas.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)

                LinearGradient(stops: [.init(color: sveaTint.opacity(0.14), location: 0),
                                       .init(color: sveaTint.opacity(0.08), location: 0.65),
                                       .init(color: sveaTint.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
                .opacity(Self.usesBars ? 0 : dock)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {

            headerButton("sidebar.left", label: "Chats") { navigation.sveaChatsOpen = true }
                .disabled(coach.sending)
                .opacity(coach.sending ? 0.4 : 1)
                .padding(.leading, 12)
                .padding(.top, 48 - sheetLift + islandDrop * dock)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {

                headerButton("square.and.pencil", label: "New chat") { coach.newConversation() }
                    .disabled(coach.sending || coach.messages.isEmpty)
                    .opacity(coach.sending || coach.messages.isEmpty ? 0.4 : 1)

                headerButton("xmark", label: "Close") {
                    askFocused = false
                    if inSheet { dismissSheet() } else { navigation.closeSvea() }
                }
            }
                .padding(.trailing, 12)
                .padding(.top, 48 - sheetLift + islandDrop * dock)
        }
    }

    private func headerButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .frame(width: 36, height: 36)
                .modifier(NoopHeaderGlass(shape: Circle()))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(Text(label))
    }

    private var composerDock: some View {
        composer
            .padding(.horizontal, 14)
            .padding(.bottom, askFocused ? 16 : bottomGap + 4)

            .animation(.smooth(duration: 0.3), value: askFocused)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if micPhase == .idle {

                if coach.messages.isEmpty {
                    actionCards
                }
            }

            if let caption = micCaption {
                Text(caption.noopLocalized)
                    .font(NoopHTMLFont.sans(11))
                    .foregroundStyle(Color(hex: 0x8B958F))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            if micPhase == .idle, let screen = coach.screenContext {
                screenChip(screen)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            switch micPhase {
            case .recording: micRecordingBar
            case .transcribing: micTranscribingBar
            case .unclear: micUnclearCard
            case .idle: askBar
            }
        }
    }

    private func screenChip(_ screen: CoachScreenContext) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.on.rectangle")
            Text(screen.label).lineLimit(1)
            Button { coach.screenContext = nil } label: {
                Image(systemName: "xmark").frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .accessibilityLabel("Remove \(screen.label)")
        }
        .font(NoopHTMLFont.sans(11.5, weight: .semibold))
        .foregroundStyle(NoopHTMLColor.inkSoft)
        .padding(.leading, 12)
        .padding(.trailing, 2)
        .background(Color(hex: 0x171C1A, alpha: 0.92), in: Capsule())
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.5))
    }

    private var addMenu: some View {
        Menu {
            if let last = coach.lastScreen {
                Button("Screen context: \(last.label)", systemImage: "rectangle.on.rectangle") {
                    coach.screenContext = last
                }
            } else {
                Button("Screen context: open a measure first", systemImage: "rectangle.on.rectangle") {}
                    .disabled(true)
            }
            Button("New ghost chat", systemImage: "eye.slash") { coach.newUnsavedConversation() }

            if coach.hasDeepAnalysisModel {
                Picker("Answer", selection: $thinkMode) {
                    Label("Fast", systemImage: "bolt").tag(false)
                    Label("Think it through", systemImage: "brain").tag(true)
                }
            }
        } label: {

            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .frame(width: Self.barHeight, height: Self.barHeight)
                .modifier(NoopSveaGlass(shape: Circle()))
                .contentShape(Circle())
        }
        .accessibilityLabel("Add to your question")
        .disabled(coach.sending)
    }

    private static let barHeight: CGFloat = 40

    private var actionCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                actionCard("Plan my day", "From recovery and sleep", "sun.max") {
                    ask(String(localized: "What should I do today, based on my recovery and last night's sleep?"))
                }
                actionCard("Review my week", "Against the week before", "calendar") {
                    ask(String(localized: "How did my week go? Compare my sleep, recovery and strain with the week before."))
                }
                actionCard("What moves recovery", "From your logs and habits", "chart.line.uptrend.xyaxis") {
                    ask(String(localized: "What in my logs and habits moves my recovery the most?"))
                }
                actionCard("Log something", "Food, water, a feeling", "plus.circle") {
                    draft.text = String(localized: "Log ")
                    askFocused = true
                }
            }
        }
        .scrollClipDisabled()
    }

    private func actionCard(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ symbol: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.nightLight)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(NoopHTMLFont.sans(12.5, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(detail)
                        .font(NoopHTMLFont.sans(11))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: 150, alignment: .leading)
            .background(Color(hex: 0x171C1A, alpha: 0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(coach.sending)
    }

    private var askBar: some View {
        let field = RoundedRectangle(cornerRadius: Self.barHeight / 2, style: .continuous)
        return HStack(alignment: .bottom, spacing: 12) {
            addMenu
            HStack(alignment: .bottom, spacing: 4) {
                NoopSveaDraftField(draft: draft, focused: $askFocused,
                                   prompt: thinking ? String(localized: "Ask Svea to think it through…")
                                                    : String(localized: "Ask about your own data…"))
                if coach.sending {

                    Button {
                        NoopHaptics.play(.cancel)
                        coach.stop()
                    } label: {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(NoopHTMLColor.blueInk)
                            .frame(width: 11, height: 11)
                            .frame(width: 32, height: 32)
                            .background(NoopHTMLColor.night, in: Circle())
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Stop")
                    .padding(4)
                } else {

                    NoopSveaFieldAction(draft: draft, fill: Self.yourColour, voice: CoachVoiceInput.isSupported,
                                        send: sendQuestion) { micButton }
                        .padding(4)
                }
            }
            .padding(.leading, 16)
            .frame(minHeight: Self.barHeight)

            .modifier(NoopSveaGlass(shape: field))

            .overlay(field.stroke(sveaTint.opacity(askFocused ? 0.45 : 0), lineWidth: 1))

            .modifier(NoopSveaEdge(shape: field, color: sveaTint, busy: true, on: coach.sending))
            .background(GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in
                    let growth = max(0, height - Self.barHeight)
                    if abs(growth - barGrowth) > 1 { barGrowth = growth }
                }
            })
        }
    }

    private var micCaption: String? {
        switch micPhase {
        case .recording: "Release to send. The words are made here on the phone — the audio is not written to a file."
        case .transcribing: "Turning it into text on this phone. Nothing has gone out; you read the sentence before it does."
        case .unclear: "The recording is already gone. It was never a file, and none of it left the phone."
        case .idle: micNote
        }
    }

    private var micButton: some View {
        NoopSveaMicGlyph(color: Color(hex: 0xC6CEC9))
            .frame(width: 32, height: 32)
            .contentShape(Circle())
            .gesture(holdToSpeak)
            .accessibilityLabel("Hold to speak")
            .accessibilityAddTraits(.isButton)
    }

    private var holdToSpeak: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in if micPhase != .recording { micDown() } }
            .onEnded { _ in micUp() }
    }

    private func micDown() {
        micNote = nil
        switch voice.authorization {
        case .notDetermined:

            askFocused = false
            voiceAskOpen = true
            return
        case .authorized:
            guard voice.canUseVoice else {
                micNote = voice.statusMessage ?? "On-device speech is not available for this language, so voice stays off rather than sending audio anywhere."
                return
            }
        default:
            micNote = "Voice needs Microphone and Speech Recognition, both on this phone. Allow them in Settings, or type instead."
            return
        }
        askFocused = false
        micStartedAt = Date()
        withAnimation(NoopMotion.enterShort) { micPhase = .recording }
        voice.startTranscribing { _ in }
    }

    private func askForVoice() {
        voice.requestAuthorization { state in
            voiceAskOpen = false
            if state != .authorized {
                micNote = "Voice needs Microphone and Speech Recognition, both on this phone. Allow them in Settings, or type instead."
            }
        }
    }

    private func micUp() {
        guard micPhase == .recording, let started = micStartedAt else { return }
        micStartedAt = nil

        if Date().timeIntervalSince(started) < 0.7 {
            voice.stopTranscribing { _ in }
            withAnimation(NoopMotion.enterShort) { micPhase = .unclear }
            return
        }
        withAnimation(NoopMotion.enterShort) { micPhase = .transcribing }
        voice.stopTranscribing { text in
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else {
                withAnimation(NoopMotion.enterShort) { micPhase = .unclear }
                return
            }
            micPhase = .idle
            draft.text = clean
            sendQuestion()
        }
    }

    private func micCancel() {
        micStartedAt = nil
        voice.stopTranscribing { _ in }
        withAnimation(NoopMotion.enterShort) { micPhase = .idle }
    }

    private var micRecordingBar: some View {
        HStack(spacing: 11) {
            Button("Cancel", action: micCancel)
                .font(NoopHTMLFont.sans(11.5, weight: .semibold))
                .foregroundStyle(Color(hex: 0xC6CEC9))
                .buttonStyle(NoopPlainHitStyle())

            NoopAnimatedTimeline(minimumInterval: 0.1) { timeline in
                let ms = (micStartedAt.map { timeline.date.timeIntervalSince($0) } ?? 0) * 1000
                HStack(spacing: 11) {
                    HStack(spacing: 3) {
                        ForEach(0..<20, id: \.self) { i in
                            let seed = abs(sin(Double(i) * 12.9898 + 4.1))
                            let h = 4 + abs(sin(Double(i) * 0.8 + ms / 150)) * (7 + seed * 15)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(Color(hex: 0xC9D0EE))
                                .frame(width: 3, height: h.rounded())
                                .opacity(0.45 + (h / 26) * 0.5)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    Text(String(format: "%.1fs".noopLocalized, locale: AppLanguage.activeLocale, ms / 1000))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: 0xDDE3F6))
                }
            }
            NoopSveaMicGlyph(color: Color(hex: 0x0C1024))
                .frame(width: 40, height: 40)
                .background(NoopHTMLColor.night, in: Circle())
                .padding(.vertical, -3)
                .gesture(holdToSpeak)
        }
        .padding(.leading, 15)
        .padding(.trailing, 9)
        .padding(.vertical, 9)
        .background(NoopHTMLColor.night.opacity(0.18), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.night.opacity(0.5), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 13, y: 8)
    }

    private var micTranscribingBar: some View {
        HStack(spacing: 12) {
            Text(voice.partialTranscript.isEmpty ? " " : voice.partialTranscript)
                .font(NoopHTMLFont.sans(13))
                .foregroundStyle(Color(hex: 0xC6CEC9))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            ProgressView()
                .tint(Color(hex: 0xA9B4E0))
                .controlSize(.small)
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.vertical, 13)
        .background(Color(hex: 0x171C1A, alpha: 0.92), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 13, y: 8)
    }

    private var micUnclearCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("I did not catch that.")
                .font(NoopHTMLFont.sans(13.5))
                .foregroundStyle(NoopHTMLColor.ink)
            Text("Nothing came through clearly enough to be a question. Hold the mic down while you speak — a tap is too short to hear anything.")
                .font(NoopHTMLFont.sans(11.5))
                .foregroundStyle(Color(hex: 0x8B958F))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 7) {
                Text("Hold to speak")
                    .font(NoopHTMLFont.sans(12.5, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x0C1024))
                    .frame(maxWidth: .infinity).frame(minHeight: 42)
                    .background(NoopHTMLColor.night, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .gesture(holdToSpeak)
                Button(action: micCancel) {
                    Text("Type it instead")
                        .font(NoopHTMLFont.sans(12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xC6CEC9))
                        .frame(maxWidth: .infinity).frame(minHeight: 42)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(NoopPlainHitStyle())
            }
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.top, 15)
        .padding(.bottom, 16)
        .background(Color(hex: 0x171C1A, alpha: 0.94), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 13, y: 8)
    }

    private var todaysBrief: ChatMessage? {
        coach.messages.last { $0.origin == .brief && Calendar.current.isDateInToday($0.date) }
    }

    private func paragraphs(_ text: String) -> [String] {
        var body = text
        if body.hasPrefix(AICoachEngine.briefHeading) {
            body = String(body.dropFirst(AICoachEngine.briefHeading.count))
        }
        return body.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    @ViewBuilder
    private var earlierMessages: some View {
        let earlier = (coach.activeConversation?.earlierMessages ?? []).filter { !$0.text.isEmpty }
        if !earlier.isEmpty {
            if earlierShownFor == coach.activeConversationID {
                ForEach(earlier) { message in
                    if message.role == .user {
                        liveUserBubble(message.text)
                    } else {
                        liveGeneratedCard(paragraphs(message.text))
                    }
                }
            } else {
                Button("Show earlier messages") { earlierShownFor = coach.activeConversationID }
                    .font(NoopHTMLFont.sans(11.5, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(NoopHTMLPressStyle())
            }
        }
    }

    @ViewBuilder
    private var liveConversation: some View {
        VStack(alignment: .leading, spacing: 10) {
            if coach.proactiveLevel == .off || todaysBrief != nil {
                liveBriefCard
            }
            earlierMessages
            ForEach(Array(shownMessages[..<turnStart])) { messageRow($0) }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(shownMessages[turnStart...])) { messageRow($0) }
                NoopSveaPlanCard()
                ForEach(coach.pendingWrites) { write in
                    NoopSveaPendingWriteCard(write: write)
                }
                if coach.activeConversation?.isUnsaved == true {
                    if coach.messages.isEmpty {

                        VStack(spacing: 6) {
                            Image(systemName: "eye.slash")
                                .font(.system(size: 22, weight: .regular))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                            Text("Ghost chat")
                                .font(NoopHTMLFont.sans(15, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text("\(ghostGoes) Svea keeps nothing from it.")
                                .font(NoopHTMLFont.sans(12))
                                .foregroundStyle(NoopHTMLColor.copy)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                    } else {
                        Text("Ghost chat. \(ghostGoes)")
                            .font(NoopHTMLFont.sans(11))
                            .foregroundStyle(NoopHTMLColor.faint)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }

                if coach.sending, coach.messages.last?.role != .assistant {
                    liveGeneratedCard([], writing: true)
                }
                if let error = coach.errorText {
                    Text(error.noopLocalized)
                        .font(NoopHTMLFont.sans(12.5))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .noopSveaLineBox(fontSize: 12.5, ratio: 1.55)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
                }
            }

            Color.clear
                .frame(height: 1)
                .id(Self.bottomMarker)
                .background(GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.frame(in: .global).minY, initial: true) { _, y in
                        endDistance = y - (UIScreen.main.bounds.height - chatBottomInset)
                        let below = endDistance > 40
                        if below != endBelow { endBelow = below }
                    }
                })
        }
    }

    @ViewBuilder
    private func messageRow(_ message: ChatMessage) -> some View {
        if message.role == .user {
            VStack(alignment: .trailing, spacing: 4) {
                liveUserBubble(message.text)
                    .contextMenu { userMenu(message) }
                if let attachment = message.attachment {
                    Label(String(localized: "With what \(attachment) shows"), systemImage: "rectangle.on.rectangle")
                        .font(NoopHTMLFont.sans(11))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .padding(.trailing, 4)
                }
            }
        } else if let chart = coach.chartsByMessage[message.id] {
            NoopSveaChartCard(artifact: chart)
        } else {
            VStack(alignment: .trailing, spacing: 4) {
                let writing = coach.sending && message.id == coach.messages.last?.id
                NoopSveaToolSteps(toolNames: writing ? coach.liveTools : message.toolsUsed, live: writing)
                liveGeneratedCard(paragraphs(writing ? CoachFollowUps.visible(message.text) : message.text), writing: writing)
                    .contextMenu { if !writing { replyMenu(message) } }
                if !message.memoryWrites.isEmpty {
                    NoopSveaSavedToMemory(factIDs: message.memoryWrites, navigation: navigation)
                }
            }
        }
    }

    private var liveBriefCard: some View {
        let off = coach.proactiveLevel == .off
        let fmt = AppClock.hourMinuteFormatter()
        return NoopSveaGradientCard(
            tint: NoopHTMLColor.night, startOpacity: 0.14, endOpacity: 0.03, angle: 160,
            borderOpacity: 0.30, radius: 26, horizontalPadding: 16, topPadding: 16, bottomPadding: 15
        ) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    NoopSveaEyebrow(off ? "Proactive briefs · paused"
                                    : String(localized: "Today's brief · \(todaysBrief.map { fmt.string(from: $0.date) } ?? "")"),
                                    size: 9.5, color: Color(hex: 0xC9D0EE))
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    Text(off ? "PAUSED" : "WRITTEN")
                        .font(NoopHTMLFont.sans(9, weight: .semibold))
                        .noopCapsTracking(1.08)
                        .foregroundStyle(Color(hex: 0xA9B4E0))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(NoopHTMLColor.night.opacity(0.45), lineWidth: 0.5))
                }
                ForEach(off
                        ? ["Proactive briefs are paused while Svea's manner is Off. You can still ask a question below."]
                        : paragraphs(todaysBrief?.text ?? ""), id: \.self) { paragraph in
                    NoopSveaReplyText(text: paragraph, size: 17, ratio: 1.25, color: Color(hex: 0xDCE3E0))
                }
            }
        }
    }

    private func liveGeneratedCard(_ lines: [String], writing: Bool = false) -> some View {
        let groups = Self.bubbleGroups(lines)

        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                replyBubble(group, last: index == groups.count - 1, writing: writing && index == groups.count - 1)
            }
            if groups.isEmpty, writing { replyBubble([], last: true, writing: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func bubbleGroups(_ lines: [String]) -> [[String]] {
        var groups: [[String]] = []
        for line in lines.flatMap(textChunks) {
            let isList = line.hasPrefix("- ") || line.hasPrefix("• ") || line.hasPrefix("* ")
                || line.first.map { $0.isNumber && line.dropFirst().hasPrefix(".") } == true

            let afterHeading = groups.last.map { $0.count == 1 && $0[0].hasPrefix("**") && $0[0].hasSuffix("**") } ?? false
            if isList || afterHeading, !groups.isEmpty { groups[groups.count - 1].append(line) } else { groups.append([line]) }
        }
        return groups
    }

    private static func textChunks(_ paragraph: String) -> [String] {

        let isList = paragraph.hasPrefix("- ") || paragraph.hasPrefix("• ") || paragraph.hasPrefix("* ")
            || paragraph.range(of: #"^\d+[.)]\s"#, options: .regularExpression) != nil
        let isBlock = paragraph.hasPrefix("#") || paragraph.hasPrefix("|")
        guard !isList, !isBlock, paragraph.count > 120 else { return [paragraph] }
        var sentences: [String] = []
        paragraph.enumerateSubstrings(in: paragraph.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !sentence.isEmpty {
                sentences.append(sentence)
            }
        }
        guard sentences.count > 1 else { return [paragraph] }
        var chunks: [String] = []
        var current = ""
        var inCurrent = 0
        for sentence in sentences {

            let boldOpen = current.components(separatedBy: "**").count % 2 == 0
            if !current.isEmpty, !boldOpen, inCurrent >= 2 || current.count + sentence.count > 140 {
                chunks.append(current)
                current = ""
                inCurrent = 0
            }
            current += current.isEmpty ? sentence : " " + sentence
            inCurrent += 1
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    private static let herBubble = Color(uiColor: .systemGray5)

    private static let yourBubble = NoopHTMLColor.nightDeep

    private func replyBubble(_ lines: [String], last: Bool, writing: Bool) -> some View {

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    NoopSveaReplyText(text: line, size: 17, ratio: 1.25, color: NoopHTMLColor.ink, systemBody: true)
                }
                if writing { NoopSveaTypingDots() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(NoopSveaBubbleShape(tail: last, trailing: false).fill(Self.herBubble))
            Spacer(minLength: 0)
        }
        .frame(maxWidth: Self.bubbleMaxWidth, alignment: .leading)
    }

    private static var bubbleMaxWidth: CGFloat { UIScreen.main.bounds.width * 0.75 }

    @ViewBuilder
    private func userMenu(_ message: ChatMessage) -> some View {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.text }
        if !coach.sending, message.id == coach.messages.last(where: { $0.role == .user })?.id {
            Button("Edit", systemImage: "pencil") {
                if let text = coach.reclaimLastQuestion() {
                    draft.text = text
                    askFocused = true
                }
            }
        }
    }

    @ViewBuilder
    private func replyMenu(_ message: ChatMessage) -> some View {
        let text = CoachReplyMarkdown.plain(message.text)
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }

        if !coach.sending, message.id == coach.messages.last(where: { $0.role == .assistant })?.id,
           coach.messages.contains(where: { $0.role == .user }) {
            Button("Try again", systemImage: "arrow.clockwise") { coach.regenerate() }
            if coach.hasDeepAnalysisModel {
                Button("Think harder", systemImage: "brain") { coach.regenerateDeeply() }
            }
        }
        ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") }
    }

    private var aboutSheet: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            NoopSheetHeader(title: "About Svea's answers") { aboutOpen = false }
            Text("Everything periwinkle on this screen was generated. Everything in a bordered tile with a monospace figure was measured on your wrist. The app will never mix those two into one sentence.")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.l)
        .noopSheet()
        .presentationDetents([.height(220)])
    }

    private func liveUserBubble(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 0)
            Text(text.noopLocalized)

                .font(.body)

                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(NoopSveaBubbleShape(tail: true, trailing: true).fill(Self.yourBubble))
                .frame(maxWidth: Self.bubbleMaxWidth, alignment: .trailing)
        }
    }

    private var brief: [String] {

        if coach.proactiveLevel == .off {
            return [
                "No brief this morning. Speaks first is set to Never, so nothing was fetched and no request left the phone — ask below and she answers."
            ]
        }
        return [
            "You slept 7h 12m against a need of 7h 05m, and your variability has come up for the fourth night running. That is the pattern that has preceded your easier sessions all year.",
            "Nothing in the last three days argues for a hard effort, and nothing argues against a moderate one. If you want a session today, this is a good day for the kind you can hold a conversation through.",
            "One thing worth naming: bedtime drifted 40 minutes later across the week. It has not cost you yet, and it is the one lever you have before it does."
        ]
    }

    private struct Source {
        let label: String
        let value: String
        let grant: SveaDataGrant
    }

    private var allSources: [Source] {
        [
            .init(label: "Sleep", value: "7h 12m", grant: .sleep),
            .init(label: "HRV", value: "68 ms", grant: .vitals),
            .init(label: "Resting HR", value: "52 bpm", grant: .vitals),
            .init(label: "Journal", value: "3 entries", grant: .journal),
            .init(label: "Body age", value: "34 yr", grant: .ages)
        ]
    }

    private var sources: [Source] {
        let grants = SveaDataGrants.load()
        return allSources.filter { grants.allows($0.grant) }
    }

    private func suggestion(_ label: String, kind: String) -> some View {
        let selected = asked == label
        return Button { beginAnswer(label, kind: kind) } label: {
            Text(label.noopLocalized)
                .font(NoopHTMLFont.sans(12, weight: .semibold))
                .foregroundStyle(selected ? Color(hex: 0xDDE3F6) : NoopHTMLColor.inkSoft)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: 35)
                .background(
                    selected ? NoopHTMLColor.night.opacity(0.20) : Color(hex: 0x171C1A, alpha: 0.90),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(selected ? NoopHTMLColor.night.opacity(0.50) : Color.white.opacity(0.10), lineWidth: 0.5)
                )
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func sendQuestion() {
        let clean = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        draft.text = ""
        askFocused = false
        ask(clean)
    }

    private func ask(_ text: String) {
        guard !coach.sending else { return }
        askFocused = false
        if thinking { coach.sendThinking(text) } else if coach.hasDeepAnalysisModel { coach.sendFast(text) } else { coach.startSend(text) }
    }

    private func beginAnswer(_ prompt: String, kind: String) {
        withAnimation(NoopMotion.enter) {
            asked = prompt
            answerKind = "streaming"
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1_500))
            guard asked == prompt else { return }
            answerKind = kind
        }
    }

}

enum NoopSveaMicPhase { case idle, recording, transcribing, unclear }

struct NoopSveaMicGlyph: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let k = min(size.width, size.height) / 24
            let ox = (size.width - 24 * k) / 2, oy = (size.height - 24 * k) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * k, y: oy + y * k) }
            var path = Path()
            path.addRoundedRect(in: CGRect(origin: p(9.4, 4.2), size: CGSize(width: 5.2 * k, height: 9.7 * k)),
                                cornerSize: CGSize(width: 2.6 * k, height: 2.6 * k))
            path.move(to: p(6.6, 11.3))
            path.addQuadCurve(to: p(17.4, 11.3), control: p(12, 22.1))
            path.move(to: p(12, 16.7))
            path.addLine(to: p(12, 19.8))
            context.stroke(path, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 17, height: 17)
    }
}

struct NoopSveaTypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NoopAnimatedTimeline(minimumInterval: 1 / 30) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = reduceMotion ? 0.5 : (sin(t * 4.2 - Double(i) * 0.9) + 1) / 2
                    Circle()
                        .fill(NoopHTMLColor.night)
                        .frame(width: 6, height: 6)
                        .opacity(0.35 + 0.65 * wave)
                        .offset(y: -2.5 * wave)
                }
            }
            .frame(height: 12)
        }
        .accessibilityLabel("Svea is writing")
    }
}

@Observable final class NoopSveaDraft {
    var text = ""
}

private struct NoopSveaDraftField: View {
    @Bindable var draft: NoopSveaDraft
    var focused: FocusState<Bool>.Binding
    let prompt: String

    var body: some View {

        TextField(text: $draft.text, prompt: Text(prompt).foregroundColor(Color(uiColor: .secondaryLabel)), axis: .vertical) {}
            .lineLimit(1...5)
            .focused(focused)

            .font(.body)
            .foregroundStyle(NoopHTMLColor.ink)
            .tint(NoopHTMLColor.night)
            .textInputAutocapitalization(.sentences)

            .padding(.vertical, 9)
    }
}

private struct NoopSveaFieldAction<Mic: View>: View {
    let draft: NoopSveaDraft
    let fill: LinearGradient
    let voice: Bool
    let send: () -> Void
    @ViewBuilder let mic: Mic

    var body: some View {
        let empty = draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        Group {
            if empty, voice {
                mic.transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                Button(action: send) {
                    NoopSveaSendArrow(color: .white)
                        .frame(width: 13, height: 13)
                        .frame(width: 32, height: 32)
                        .background(fill, in: Circle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .disabled(empty)
                .opacity(empty ? 0.35 : 1)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
                .accessibilityLabel("Send")
            }
        }
        .animation(NoopMotion.fadeShort, value: empty)
    }
}

private struct NoopSveaGlass<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(Color(hex: 0x171C1A, alpha: 0.72), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.10), lineWidth: 0.5))
        }
    }
}

private struct NoopSveaBubbleShape: Shape {
    let tail: Bool
    let trailing: Bool

    func path(in rect: CGRect) -> Path {
        let body = Path(roundedRect: rect, cornerRadius: min(18, rect.height / 2), style: .continuous)
        guard tail else { return body }

        let x = rect.minX, y = rect.maxY
        var curl = Path()
        curl.move(to: CGPoint(x: x, y: y - 12))
        curl.addQuadCurve(to: CGPoint(x: x - 5, y: y), control: CGPoint(x: x, y: y - 3))
        curl.addQuadCurve(to: CGPoint(x: x + 10, y: y - 4), control: CGPoint(x: x + 3, y: y + 0.5))
        curl.addLine(to: CGPoint(x: x + 10, y: y - 12))
        curl.closeSubpath()
        if trailing {
            curl = curl.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0))
        }
        return body.union(curl)
    }
}

private struct NoopSveaChatBars<Top: View, Bottom: View>: ViewModifier {
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .safeAreaBar(edge: .top, spacing: 0) { top }
                .safeAreaBar(edge: .bottom, spacing: 0) { bottom }
                .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        } else {
            content
                .overlay(alignment: .top) { top }
                .overlay(alignment: .bottom) { bottom }
        }
    }
}
