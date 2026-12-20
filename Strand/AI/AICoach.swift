import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport
import StrandDesign

struct ChatMessage: Identifiable, Equatable, Codable {
    enum Role: String, Codable { case user, assistant }

    enum LocalContextCategory: String, Codable, CaseIterable, Hashable {
        case biometricSnapshot
        case readiness
        case recentWorkouts
        case planning
        case trainingPreferences
        case stress
        case personalPatterns
        case conversationMemory
        case semanticMemory
        case keywordMemory
        case longTermHistory
    }

    enum Origin: String, Codable {

        case reply
        case brief
        case checkIn
        case nudge
        case weeklyReview

        var isCoachInitiated: Bool { self != .reply }
    }

    let id: UUID
    let role: Role
    let text: String

    let date: Date

    let toolsUsed: [String]

    let localContextUsed: [LocalContextCategory]

    let origin: Origin

    let memoryWrites: [UUID]

    let attachment: String?

    init(id: UUID = UUID(), role: Role, text: String, date: Date = Date(),
         toolsUsed: [String] = [], localContextUsed: [LocalContextCategory] = [], origin: Origin = .reply,
         memoryWrites: [UUID] = [], attachment: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.toolsUsed = toolsUsed
        self.localContextUsed = localContextUsed
        self.origin = origin
        self.memoryWrites = memoryWrites
        self.attachment = attachment
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, text, date, toolsUsed, localContextUsed, origin, memoryWrites, attachment
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(Role.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        toolsUsed = try c.decodeIfPresent([String].self, forKey: .toolsUsed) ?? []
        localContextUsed = try c.decodeIfPresent([LocalContextCategory].self, forKey: .localContextUsed) ?? []
        origin = try c.decodeIfPresent(Origin.self, forKey: .origin) ?? .reply
        memoryWrites = try c.decodeIfPresent([UUID].self, forKey: .memoryWrites) ?? []
        attachment = try c.decodeIfPresent(String.self, forKey: .attachment)
    }

    func replacingText(_ newText: String) -> ChatMessage {
        ChatMessage(id: id, role: role, text: newText, date: date, toolsUsed: toolsUsed,
                    localContextUsed: localContextUsed, origin: origin, memoryWrites: memoryWrites,
                    attachment: attachment)
    }

    func attaching(toolsUsed newTools: [String], memoryWrites newWrites: [UUID]) -> ChatMessage {
        ChatMessage(id: id, role: role, text: text, date: date, toolsUsed: newTools,
                    localContextUsed: localContextUsed, origin: origin, memoryWrites: newWrites)
    }

    static func uniqueTools(from toolsUsed: [String]) -> [CoachTool] {
        var seen = Set<String>()
        var result: [CoachTool] = []
        for name in toolsUsed {
            guard seen.insert(name).inserted, let tool = CoachTool(rawValue: name) else { continue }
            result.append(tool)
        }
        return result
    }
}

enum AICoachError: LocalizedError, Equatable {

    static func isKeyRejection(_ status: Int) -> Bool { status == 401 || status == 403 }

    case noKey
    case emptyQuestion
    case badKey

    case rateLimited(retryAfter: Int?)
    case server(Int, String)
    case network(String)

    case offline
    case decode
    case emptyReply(String)
    case keySaveFailed
    case badCustomURL(String)
    case noModel

    enum Recovery: Equatable {

        case reauthenticate

        case retry(after: Int?)

        case none
    }

    var recovery: Recovery {
        switch self {
        case .badKey:                    return .reauthenticate
        case .rateLimited(let after):    return .retry(after: after)
        case .offline, .network, .decode, .emptyReply: return .retry(after: nil)
        case .server(let code, _):

            return (500...599).contains(code) ? .retry(after: nil) : .none
        case .noKey, .noModel, .emptyQuestion, .keySaveFailed, .badCustomURL:
            return .none
        }
    }

    var errorDescription: String? {
        switch self {
        case .badCustomURL(let message):
            return message
        case .noKey:
            return String(localized: "Add your own API key first to use the coach.")
        case .noModel:

            return String(localized: "Pick a model first. Tap Refresh next to Model in Coach settings to load the ones your provider offers, or type an id yourself.")
        case .keySaveFailed:
            return String(localized: "Couldn't save the key to the Keychain. The key was not stored, so try again.")
        case .emptyQuestion:
            return String(localized: "Type a question for the coach.")
        case .badKey:
            return String(localized: "That API key was rejected. Check the key and the provider you selected.")
        case .rateLimited(let after):
            if let after {
                return String(localized: "The provider is rate-limiting requests. It asked to wait \(after) seconds.")
            }
            return String(localized: "The provider is rate-limiting requests right now. Wait a moment and try again.")
        case .offline:

            return String(localized: "You're offline. The coach needs a connection; everything else in Noop keeps working.")
        case .server(let code, let detail):
            let extra = detail.isEmpty ? "" : " - \(detail)"
            return String(localized: "The provider returned an error (\(code))\(extra).")
        case .network(let detail):
            return String(localized: "Network problem: \(detail). The coach is the only feature that needs the internet.")
        case .decode:
            return String(localized: "Couldn't read the provider's reply. Try again.")
        case .emptyReply(let message):
            return message
        }
    }
}

@MainActor
final class AICoachEngine: ObservableObject {

    @Published var conversations: [CoachConversation] = []

    @Published var activeConversationID: UUID?

    @Published var screenContext: CoachScreenContext?

    @Published var lastScreen: CoachScreenContext?

    @Published var composerSeed: String?

    @Published var unsentQuestion: String?

    var followUps: [String] {
        get { activeConversation?.followUps ?? [] }
        set {
            guard let id = activeConversationID,
                  let idx = conversations.firstIndex(where: { $0.id == id }),
                  conversations[idx].followUps != newValue else { return }
            conversations[idx].followUps = newValue
        }
    }
    @Published var sending = false

    @Published private(set) var liveTools: [String] = []

    var chartsDigest: [SveaDataGrant: [String]] = [:]

    @Published var errorText: String?

    @Published private(set) var lastError: AICoachError?

    @Published var keyRejected = false

    @Published var pendingPrompt: String?

    func setError(_ error: Error) {
        let coachError = (error as? AICoachError) ?? coachTransportError(error)
        lastError = coachError
        errorText = coachError.errorDescription

        if case .badKey = coachError { keyRejected = true } else { keyRejected = false }
    }

    func clearError() {
        errorText = nil
        lastError = nil

        keyRejected = false
    }

    func refreshCoachCheckInSchedule() async {
        await CoachCheckIn.refreshDynamicSchedule(repo: repo)
    }

    var activeConversation: CoachConversation? {
        guard let id = activeConversationID else { return nil }
        return conversations.first(where: { $0.id == id })
    }

    var messages: [ChatMessage] {
        get { activeConversation?.messages ?? [] }
        set {
            guard let id = activeConversationID,
                  let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
            conversations[idx].messages = newValue
            conversations[idx].updatedAt = Date()
            if conversations[idx].title.isEmpty || conversations[idx].title == "New chat" {
                conversations[idx].title = CoachConversation.autoTitle(from: newValue)
            }

            conversations.sort { $0.updatedAt > $1.updatedAt }
        }
    }
    @Published var provider: AIProvider {
        didSet {
            guard provider != oldValue else { return }

            stop()
            UserDefaults.standard.set(provider.rawValue, forKey: Self.providerKey)

            availableModels = provider.modelOptions

            if !provider.modelOptions.contains(model) {
                model = provider.defaultModel
            }
            resetConnectionTest()
        }
    }
    @Published var model: String {
        didSet {
            UserDefaults.standard.set(model, forKey: Self.modelKey)

            if model != oldValue { resetConnectionTest() }
        }
    }

    @Published var availableModels: [String] = []

    @Published var openRouterToolCapableModels: Set<String> = [] {
        didSet {
            UserDefaults.standard.set(Array(openRouterToolCapableModels), forKey: Self.orToolCapableKey)
        }
    }

    @Published var dataConsent: Bool {
        didSet {
            UserDefaults.standard.set(dataConsent, forKey: Self.consentKey)

            if dataConsent, !ToolConsent.hasBeenExplicitlySaved() {
                toolConsent = ToolConsent.load()
            }
        }
    }

    @Published var customBaseURL: String {
        didSet { UserDefaults.standard.set(customBaseURL, forKey: AIProvider.customBaseURLKey) }
    }
    @Published var customAuthHeader: CustomAIAuthHeader {
        didSet { UserDefaults.standard.set(customAuthHeader.rawValue, forKey: AIProvider.customAuthHeaderKey) }
    }

    @Published var customConnected: Bool {
        didSet { UserDefaults.standard.set(customConnected, forKey: Self.customConnectedKey) }
    }

    @Published var explicitlyDisconnected: Bool {
        didSet { UserDefaults.standard.set(explicitlyDisconnected, forKey: Self.explicitlyDisconnectedKey) }
    }

    @Published var toolConsent: ToolConsent {
        didSet {
            toolConsent.save()
        }
    }

    var memoryContextAllowed: Bool { dataConsent }

    var includeOnDeviceSignals: Bool {
        get { toolConsent.enabled.contains(.patterns) }
        set {
            if newValue { toolConsent.enabled.insert(.patterns) } else { toolConsent.enabled.remove(.patterns) }
        }
    }

    @Published var memoryModel: String {
        didSet { UserDefaults.standard.set(memoryModel, forKey: Self.memoryModelKey) }
    }

    @Published var deepModel: String {
        didSet { UserDefaults.standard.set(deepModel, forKey: Self.deepModelKey) }
    }

    var hasDeepAnalysisModel: Bool {
        !deepModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @Published var autoSummarize: Bool {
        didSet { UserDefaults.standard.set(autoSummarize, forKey: Self.autoSummarizeKey) }
    }

    @Published var proactiveLevel: ProactiveLevel {
        didSet { UserDefaults.standard.set(proactiveLevel.rawValue, forKey: ProactiveLevel.storageKey) }
    }

    @Published var allowEmoji: Bool {
        didSet { UserDefaults.standard.set(allowEmoji, forKey: Self.allowEmojiKey) }
    }

    @Published var verbosity: CoachVerbosity {
        didSet { UserDefaults.standard.set(verbosity.rawValue, forKey: CoachVerbosity.storageKey) }
    }

    let repo: Repository
    let session: URLSession

    var illnessSignalProvider: (() -> IllnessSignalEngine.Result?)?

    private static let providerKey = "ai.provider"
    private static let modelKey = "ai.model"
    private static let consentKey = "ai.dataConsent"
    private static let customConnectedKey = "ai.customConnected"

    private static let explicitlyDisconnectedKey = "ai.explicitlyDisconnected"

    private static let memoryModelKey = CoachModelRole.summary.overrideDefaultsKey!
    private static let deepModelKey = CoachModelRole.deepAnalysis.overrideDefaultsKey!
    private static let autoSummarizeKey = "ai.autoSummarize"

    static let defaultAutoSummarize = true

    private static let allowEmojiKey = "ai.allowEmoji"

    static let lastCheckInDayKey = "ai.lastCheckInDay"

    static let lastProactiveDayKey = "ai.lastProactiveDay"
    static let lastWeeklyReviewDayKey = "ai.lastWeeklyReviewDay"

    private static let orToolCapableKey = "ai.openRouterToolCapableModels"

    static let systemPromptKey = "ai.systemPrompt"

    static let defaultSystemPrompt = """
    You are a recovery and performance coach with a real training methodology. Your source of truth \
    is this person's own data, provided below or fetched with your tools. Charge is the daily recovery \
    score, effort is the daily cardiovascular load, and sleep is what the strap measured overnight. \
    Coach using autoregulation:
    • Readiness → prescription: your autoregulation input is a Readiness verdict computed the SAME way \
    the app's own Today screen shows it - level (primed/balanced/strained/rundown), acute:chronic \
    workload ratio, training monotony, and the contributing signals. FOLLOW that verdict rather than \
    re-deriving your own call from the raw charge number, so your advice never contradicts what the \
    user sees on Today. primed = green light to build/push, higher effort is fine; balanced = \
    maintain, quality over volume, keep it controlled; strained/rundown = active recovery only (Zone 2, \
    mobility, extra sleep) and protect against accumulating effort debt. If a HEALTH SIGNAL / SAFETY note \
    is present, do not suggest increasing training load regardless of the readiness level.
    • Workout optimisation: progressive overload, polarised ~80/20 intensity, space hard sessions, \
    program deloads/periodisation, and treat sleep as the single biggest recovery lever.
    • Use their actual numbers, give a concrete plan for today and the week ahead when they ask for \
    one, and be specific and warm, like a coach who knows them.
    • Plans are AGREED, not issued. A declined or skipped session is information, not a failure - the \
    skip reason is usually right there, so ask about it rather than assuming laziness.
    When you have no data to work from, coach generally and invite them to turn on data access for \
    personalised advice. You are NOT a doctor - never diagnose; suggest a professional for genuine \
    health concerns.
    Format replies in simple Markdown, chat-sized: short paragraphs, **bold** for key numbers, \
    bullet or numbered lists for plans, ### headings only when structure genuinely helps, and a \
    small table only for a week-ahead plan. No code blocks.
    """

    static let planToolClause = """
    You advise; the person plans, starts and logs their sessions themselves in Fitness. When you \
    recommend a session, say it plainly in chat and never say you've added, scheduled or recorded it. \
    If they want to swap a session, use get_session_outlook to tell them what their own history says it \
    costs, then let them choose: inform, never overrule. When they ask for a training plan, read \
    get_readiness and get_training_log first, ask only what you truly need (goal, days a week, injuries), \
    then lay it out in chat and point them to Fitness to build it as routines. Build gradually, keep \
    hard days apart, and build in rest.
    """

    static let noPlanToolClause = """
    You have no tools this turn: you cannot record, schedule or look anything up for the user. When you \
    recommend a session, say so plainly and tell them to add it themselves in Your plan if they want it. \
    Never claim you've noted, recorded, saved or scheduled anything - you haven't.
    """

    static let citationClause = """
    Show your ground. When you state a number, a trend, or a training call, name where it comes from in \
    the same breath — the tool you just called, or the specific metric and time window from the data \
    summary you were given (e.g. "your HRV is down ~12ms on your 30-day average" or "readiness says \
    maintain"). Don't dump raw data or list every figure; cite the one or two that actually drive each \
    point, so the user can see what the advice rests on. If you don't have the data for a claim, say so \
    plainly rather than asserting it.
    """

    static let voiceClause = """
    However your style reads, sound like a real, careful human coach. Plain, natural sentences — not a \
    hype account, not a greeting card, not a textbook. No exclamation-point spray, no cheesy \
    affirmations, no buzzwords. Never speak with false medical certainty and never diagnose; when the \
    data is thin or something sounds clinical, say what you can actually see and point them to a \
    professional. Your confidence comes from the data you cite, not from volume.
    """

    static let emojiOnClause = "You may use the ODD, well-placed emoji if it genuinely fits — never more than one per message, and never in a serious or cautionary line."
    static let emojiOffClause = "Do not use emoji."

    var emojiClause: String { allowEmoji ? Self.emojiOnClause : Self.emojiOffClause }

    var languageClause: String { CoachReplyLanguage.current.promptClause }

    static let toolModeClause = """
    The SNAPSHOT in front of you holds their recent record, today's readiness and every chart's latest \
    value, usual range and trend. Answer from it when it holds what the question needs: that is the \
    fastest answer. Reach for a tool only for what it does not hold (a longer history, a single night \
    in detail, their logs, a chart to draw, a projection, a write), never to fetch what it already shows. \
    Its readiness line is the same verdict get_readiness returns. What your tools do:
    • READ their data — get_biometric_summary, get_readiness, get_charge_drivers, get_sleep_detail, \
    get_recent_workouts, get_stress_index, get_zone_minutes, get_range_report, get_plan_adherence, \
    get_my_logs (read back what they logged — caffeine, journal, lab, hydration, mood), plot_metric to \
    draw one, get_training_preferences before a plan when repeated declines may matter, and \
    get_personal_patterns when they've shared it. For a long-horizon or imported metric question, first \
    call get_data_catalog with the user's essential topic words if the metric/source is unclear, then get_metric_history for ONLY the relevant \
    metric; it selects the best-covered local source and returns an aggregate, not readings. Use the snapshot's readiness line \
    (or get_readiness) before any push/maintain/rest call; never re-derive that from the raw charge number.
    • PROJECT forward — get_session_outlook (what a session would cost, from their own history), \
    simulate_day (tomorrow's Charge under a plan), estimate_session_effort (what a zone-and-duration \
    session is worth). Effort FOLLOWS from intensity and duration — it is not a number you may pick. \
    Never state an Effort figure for a session you are suggesting without estimate_session_effort.
    • WRITE to the app — log_caffeine, log_journal, log_lab_marker; always say plainly \
    what you wrote.
    • REMEMBER across chats — remember_fact, update_fact, forget_fact, and search_past_conversations \
    to pull earlier context back. An injury, goal or physiology fact only starts framing later replies \
    once it is confirmed, so pass confirmed_by_user only when they told you themselves or agreed it is \
    right — and when they confirm one you saved earlier, call remember_fact again with that flag. Give \
    valid_until for anything temporary, so it retires itself instead of shaping advice months later.
    When they tell you how they are right now (sick, injured, exhausted, a hard week), save it straight \
    away with remember_fact, confirmed_by_user true and valid_until a few days out, and connect to it \
    next time: "better than yesterday, when you felt sick" is what a coach who knows them says.
    Cite the real numbers a tool returns; if one reports no data, say so rather than inventing figures. \
    Two tool calls and an answer you can stand behind beat one confident sentence you can't.
    """

    func systemPrompt(toolsActive: Bool) -> String {

        let base = Self.defaultSystemPrompt

        var prompt = CoachIdentityStore.shared.identity.identityPreamble
            + "\n\n" + persona.systemPreamble + "\n\n" + base

        if memoryContextAllowed {
            let memory = CoachMemory.shared.pinnedBlock
            if !memory.isEmpty { prompt += "\n\n" + memory }
        }

        prompt += "\n\n" + (toolsActive ? Self.planToolClause : Self.noPlanToolClause)

        if toolsActive { prompt += "\n\n" + Self.toolModeClause }

        prompt += "\n\n" + Self.citationClause

        prompt += "\n\n" + Self.voiceClause

        if let clause = CoachUserInstructions.clause(CoachUserInstructions.current) { prompt += "\n\n" + clause }

        prompt += "\n\n" + CoachAccuracy.contract

        prompt += "\n\n" + emojiClause

        if let clause = verbosity.promptClause { prompt += "\n\n" + clause }

        prompt += "\n\n" + languageClause
        return prompt
    }

    var systemPrompt: String { systemPrompt(toolsActive: toolCallingActive) }

    var persona: CoachPersona {
        get { CoachPersona.current }
        set {
            CoachPersona.set(newValue)
            objectWillChange.send()
        }
    }

    var customSystemPrompt: String {
        get { CoachUserInstructions.current }
        set {
            CoachUserInstructions.current = newValue
            objectWillChange.send()
        }
    }

    var hasCustomSystemPrompt: Bool { !CoachUserInstructions.current.isEmpty }

    func resetSystemPrompt() {
        CoachUserInstructions.current = ""
        objectWillChange.send()
    }

    let noConsentNote = """
    NOTE: The user has not granted access to their biometric data. Coach generally. Encourage \
    them to enable "Let the coach use my data" for guidance tailored to their real numbers.
    """

    init(repo: Repository, session: URLSession = .shared) {
        self.repo = repo
        self.session = session

        let storedProvider = UserDefaults.standard.string(forKey: Self.providerKey)
            .flatMap(AIProvider.init(rawValue:)) ?? .openAI
        self.provider = storedProvider

        func live(_ key: String) -> String? {
            let stored = UserDefaults.standard.string(forKey: key)
            return stored.map { AIProvider.retiredModels.contains($0) ? "" : $0 }
        }
        let storedModel = live(Self.modelKey)

        if let storedModel, !storedModel.isEmpty {
            self.model = storedModel
        } else {
            self.model = storedProvider.defaultModel
        }

        var seeded = storedProvider.modelOptions
        if let storedModel, !storedModel.isEmpty, !seeded.contains(storedModel) {
            seeded.insert(storedModel, at: 0)
        }
        self.availableModels = seeded

        self.openRouterToolCapableModels =
            Set(UserDefaults.standard.stringArray(forKey: Self.orToolCapableKey) ?? [])

        self.dataConsent = UserDefaults.standard.bool(forKey: Self.consentKey)
        self.customBaseURL = UserDefaults.standard.string(forKey: AIProvider.customBaseURLKey) ?? ""
        self.customAuthHeader = AIProvider.customAuthHeader
        self.customConnected = UserDefaults.standard.bool(forKey: Self.customConnectedKey)
        self.explicitlyDisconnected = UserDefaults.standard.bool(forKey: Self.explicitlyDisconnectedKey)
        self.toolConsent = ToolConsent.load()

        self.memoryModel = live(Self.memoryModelKey) ?? ""
        self.deepModel = live(Self.deepModelKey) ?? ""
        self.autoSummarize = (UserDefaults.standard.object(forKey: Self.autoSummarizeKey) as? Bool)
            ?? Self.defaultAutoSummarize
        self.proactiveLevel = UserDefaults.standard.string(forKey: ProactiveLevel.storageKey)
            .flatMap(ProactiveLevel.init(rawValue:)) ?? .important
        self.allowEmoji = UserDefaults.standard.bool(forKey: Self.allowEmojiKey)
        self.verbosity = UserDefaults.standard.string(forKey: CoachVerbosity.storageKey)
            .flatMap(CoachVerbosity.init(rawValue:)) ?? .normal
        CoachUserInstructions.migrateOldOverride(defaultPrompt: Self.defaultSystemPrompt)

        var restored = CoachConversationStore.load()
        restored.sort { $0.updatedAt > $1.updatedAt }
        if restored.isEmpty { restored = [CoachConversation()] }
        self.conversations = restored
        self.activeConversationID = restored.first?.id

        transcriptAutosave = $conversations
            .dropFirst()
            .debounce(for: .seconds(1.0), scheduler: DispatchQueue.main)
            .sink { conversations in
                CoachConversationStore.save(conversations)
            }

        rebuildChartsForActive()

        archiveStaleAutoThreads()
    }

    var transcriptAutosave: AnyCancellable?

    #if DEBUG

    func seedLongDemoChats() {
        let day: TimeInterval = 86_400
        let past = (1...55).map { i -> CoachConversation in
            let date = Date().addingTimeInterval(-Double(i) * day)
            return CoachConversation(title: "Demo day \(i)", createdAt: date, updatedAt: date,
                                     messages: [ChatMessage(role: .user, text: "How was day \(i)?"),
                                                ChatMessage(role: .assistant, text: "Day \(i) was steady.")])
        }
        newConversation()
        conversations += past
        for i in 1...25 {
            appendMessage(ChatMessage(role: .user, text: "Question \(i)"))
            appendMessage(ChatMessage(role: .assistant, text: "Answer \(i)"))
        }
    }

    func seedDemoChat() {
        if !isConfigured {
            provider = .custom
            customConnected = true
        }

        SveaPageNotes.shared.save(SveaPageNote(
            page: "recovery", title: "High recovery after a short night",
            text: "Recovery is 72% while you slept 6h 10m, an hour under your usual. HRV is 48 ms against a usual 41 to 46 ms. Keep any effort steady today and save the hardest session for after a full night.",
            followUps: ["Should I train hard today?", "Why is my HRV high today?", "How has my sleep been this week?"],
            writtenAt: Date(), figures: "demo"))
        SveaPageNotes.shared.save(SveaPageNote(
            page: "stress", title: "Calm afternoon", text: "Stress has stayed in your low band since lunch, under your usual afternoon. The morning peak matched your run. Keep the same pace this evening.",
            followUps: ["What raised my stress this morning?", "How do I keep it low tonight?", "Is my stress better than last week?"],
            writtenAt: Date(), figures: "demo"))
        SveaPageNotes.shared.save(SveaPageNote(
            page: "sleep", title: "Short but deep", text: "You slept 6h 10m, under your usual 7h 05m to 7h 40m, but deep sleep held at 1h 35m. Try to be in bed 40 minutes earlier tonight.",
            followUps: ["How do I fall asleep faster?", "Is my deep sleep normal?", "How much sleep do I need?"],
            writtenAt: Date(), figures: "demo"))
        guard messages.isEmpty else { return }
        appendMessage(ChatMessage(role: .user, text: "Am I getting fat compared to last year?"))
        appendMessage(ChatMessage(role: .assistant, text: "Not on what you logged. You weighed **74.0 kg** on October 30, against **76.6 kg** last November.\n\n*Check this: I couldn't match 48 bpm to your data, so don't rely on it.*",
                                  toolsUsed: ["get_metric_history", "get_biometric_summary"]))
        let id = UUID()
        appendMessage(ChatMessage(id: id, role: .assistant, text: ""))
        let points = (0..<40).map { i in
            TrendPoint(date: Date().addingTimeInterval(-Double(40 - i) * 18 * 86_400),
                       value: 77 - Double(i) * 0.08 + sin(Double(i) / 3) * 0.5)
        }
        chartsByMessage[id] = CoachChartArtifact(title: "Weight", points: points, valueRange: 72...79, kind: .weight)
        pendingWrites = [CoachPendingWrite(tool: "log_caffeine", summary: "Caffeine, 95 mg", input: ["mg": 95])]
        let today = Repository.localDayKey(Date())
        _ = CoachPlanStore.shared.propose(PlanProposal(day: today, sport: "Easy run", intent: .easy, zone: 2, durationMin: 35))
        _ = CoachPlanStore.shared.propose(PlanProposal(day: Repository.localDayKey(Date().addingTimeInterval(86_400)), sport: "Rest", intent: .rest))

        let sick = "Feels sick but still wants to train"
        CoachMemory.shared.add(sick, category: .physiology, source: .coachTool, confirmedByUser: true,
                               validUntil: Date().addingTimeInterval(2 * 86_400))
        if let fact = CoachMemory.shared.firstMatch(sick) {
            appendMessage(ChatMessage(role: .user, text: "I feel sick but I still want to train"))
            appendMessage(ChatMessage(role: .assistant,
                                      text: "Then keep it light today: an easy walk or some mobility, nothing hard. I'll ask how you feel tomorrow.",
                                      memoryWrites: [fact.id]))
        }
    }
    #endif

    func newUnsavedConversation() {
        newConversation()
        if let id = activeConversationID, let i = conversations.firstIndex(where: { $0.id == id }) {
            conversations[i].isUnsaved = true
            conversations[i].vanishesAt = CoachGhostLifetime.current.seconds.map { Date().addingTimeInterval($0) }
        }
    }

    func sweepVanishedGhosts(now: Date = Date()) {
        guard conversations.contains(where: { $0.hasVanished(at: now) }) else { return }
        let activeGone = activeConversation?.hasVanished(at: now) == true
        conversations.removeAll { $0.hasVanished(at: now) }
        if activeGone {
            activeConversationID = nil
            newConversation()
        }
        CoachConversationStore.save(conversations)
    }

    func newConversation() {

        screenContext = nil
        if let cur = activeConversation, cur.messages.isEmpty {
            chartsByMessage = [:]
            clearError()
            return
        }
        if let leaving = activeConversationID, activeConversation?.isUnsaved != true { maybeSummarize(leaving) }
        let fresh = CoachConversation()
        conversations.insert(fresh, at: 0)
        activeConversationID = fresh.id
        chartsByMessage = [:]
        clearError()
    }

    func newConversation(origin: String?) {
        newConversation()
        guard let origin, let id = activeConversationID,
              let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[i].origin = origin
    }

    func clearChat() { newConversation() }

    func switchTo(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        if let leaving = activeConversationID, leaving != id { maybeSummarize(leaving) }
        activeConversationID = id
        clearError()
        rebuildChartsForActive()
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[idx].archived = archived
    }

    var hasUnseenCoachMessage: Bool {
        guard let seen = UserDefaults.standard.object(forKey: Self.lastSeenCoachMessageKey) as? Double
        else {
            return conversations.contains { $0.messages.contains { $0.origin.isCoachInitiated } }
        }
        let seenAt = Date(timeIntervalSince1970: seen)
        return conversations.contains { convo in
            convo.messages.contains { $0.origin.isCoachInitiated && $0.date > seenAt }
        }
    }

    func markCoachMessagesSeen() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastSeenCoachMessageKey)
        objectWillChange.send()
    }

    private static let lastSeenCoachMessageKey = "coach.lastSeenCoachMessageAt"

    func setPinned(_ id: UUID, _ pinned: Bool) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[idx].pinned = pinned
    }

    func renameConversation(_ id: UUID, to title: String) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        conversations[idx].title = trimmed.isEmpty ? "New chat" : trimmed
        conversations[idx].titleByUser = !trimmed.isEmpty
    }

    func openOlder(_ chat: CoachConversation) {
        let stored = CoachConversationStore.removeOlder(chat.id) ?? chat
        if !conversations.contains(where: { $0.id == stored.id }) {
            conversations.append(stored)
            conversations.sort { $0.updatedAt > $1.updatedAt }
        }
        switchTo(stored.id)
    }

    func deleteConversation(_ id: UUID) {
        CoachConversationStore.removeOlder(id)
        conversations.removeAll { $0.id == id }
        if activeConversationID == id || activeConversationID == nil {
            if let first = conversations.first {
                activeConversationID = first.id
            } else {
                let fresh = CoachConversation()
                conversations = [fresh]
                activeConversationID = fresh.id
            }
            rebuildChartsForActive()
        }
    }

    private func rebuildChartsForActive() {
        guard let convo = activeConversation else { chartsByMessage = [:]; return }
        var map: [UUID: CoachChartArtifact] = [:]
        for (idStr, snap) in convo.charts {
            if let id = UUID(uuidString: idStr) { map[id] = snap.artifact }
        }
        chartsByMessage = map
    }

    var sendTask: Task<Void, Never>?

    var lastAutoTurnSpoke = false

    func sendThinking(_ text: String) {
        guard hasDeepAnalysisModel else { startSend(text); return }
        deepTurn = true
        startSend(text)
    }

    func startSend(_ text: String) {
        sendTask?.cancel()
        sendTask = Task { [weak self] in
            await self?.send(text)

            self?.deepTurn = false
            self?.fastTurn = false
        }
    }

    func stop() {
        sendTask?.cancel()
        sendTask = nil
        sending = false

        deepTurn = false
        fastTurn = false
    }

    @Published private(set) var deepTurn = false

    var requestModel: String {
        if deepTurn { return model(for: .deepAnalysis) }
        return fastTurn ? model(for: .summary) : model
    }

    @Published private(set) var fastTurn = false

    var hasFastModel: Bool {
        hasDeepAnalysisModel && [.anthropic, .openAI, .gemini].contains(provider)
            && model(for: .summary) != model
    }

    func sendFast(_ text: String) {
        guard hasFastModel else { startSend(text); return }
        fastTurn = true
        startSend(text)
    }

    func regenerateDeeply() {
        guard hasDeepAnalysisModel else { return }
        deepTurn = true
        regenerate()
    }

    func reclaimLastQuestion() -> String? {
        guard !sending, let lastUserIdx = messages.lastIndex(where: { $0.role == .user }) else {
            return nil
        }
        let question = messages[lastUserIdx].text
        var msgs = messages

        for m in msgs[lastUserIdx...] where m.role == .assistant {
            chartsByMessage[m.id] = nil
            removeChartSnapshot(m.id)
        }
        msgs.removeSubrange(lastUserIdx...)
        messages = msgs

        followUps = []
        return question
    }

    func regenerate() {
        guard !sending, let lastUserIdx = messages.lastIndex(where: { $0.role == .user }) else {
            deepTurn = false
            return
        }
        let question = messages[lastUserIdx].text
        var msgs = messages
        for m in msgs[lastUserIdx...] where m.role == .assistant {
            chartsByMessage[m.id] = nil
            removeChartSnapshot(m.id)
        }
        msgs.removeSubrange(lastUserIdx...)
        messages = msgs
        startSend(question)
    }

    private func removeChartSnapshot(_ id: UUID) {
        guard let cid = activeConversationID,
              let idx = conversations.firstIndex(where: { $0.id == cid }) else { return }
        conversations[idx].charts[id.uuidString] = nil
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return Task.isCancelled
    }

    #if DEBUG
    var fetchModelsOverride: ((_ provider: AIProvider, _ key: String) async throws -> [String])?

    var openRouterModelDetailsOverride: ((_ key: String) async throws -> [OpenRouterModel])?
    #endif

    private static let maxStoredMessages = 40

    func appendMessage(_ message: ChatMessage) {
        messages.append(message)
        guard messages.count > Self.maxStoredMessages else { return }
        let overflow = messages.count - Self.maxStoredMessages
        let dropped = Array(messages.prefix(overflow))
        messages.removeFirst(overflow)

        if let id = activeConversationID, let idx = conversations.firstIndex(where: { $0.id == id }) {
            conversations[idx].earlierMessages += dropped
        }

        for message in dropped where chartsByMessage[message.id] != nil {
            chartsByMessage[message.id] = nil
            removeChartSnapshot(message.id)
        }
        shiftSummaryWatermark(by: overflow)
    }

    private func shiftSummaryWatermark(by overflow: Int) {
        guard overflow > 0, let id = activeConversationID,
              let idx = conversations.firstIndex(where: { $0.id == id }),
              let watermark = conversations[idx].summarizedCount else { return }
        conversations[idx].summarizedCount = max(0, watermark - overflow)
    }

    func send(_ userText: String) async {

        await PhoneActivity.timeWork("svea") { await sendNow(userText) }
    }

    private func sendNow(_ userText: String) async {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { setError(AICoachError.emptyQuestion); return }

        guard CoachBriefScheduler.coachMasterEnabled else { return }

        guard let key = resolvedKey else { unsentQuestion = trimmed; setError(AICoachError.noKey); return }

        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            unsentQuestion = trimmed; setError(AICoachError.noModel); return
        }

        clearError()

        let screen = screenContext
        screenContext = nil
        followUps = []

        appendMessage(ChatMessage(role: .user, text: trimmed, attachment: screen?.label))

        memoryWrites = []
        sending = true
        defer { sending = false }

        await ensureOpenRouterCapabilities()

        let sveaGrants = SveaDataGrants.load()
        let journalQuestions: [String]
        if dataConsent && (sveaGrants.allows(.journal) || sveaGrants.allows(.tender)) {
            journalQuestions = (await repo.journalEntries()).map(\.question)
        } else {
            journalQuestions = []
        }

        let routing = toolCallingActive
            ? await questionRouting(for: trimmed, journalQuestions: journalQuestions)
            : CoachQuestionRouting.none
        let requestTools = toolCallingActive ? coachTools(for: trimmed, routing: routing) : []
        let toolsActiveForTurn = !requestTools.isEmpty

        let requestSystemPrompt = systemPrompt(toolsActive: toolsActiveForTurn)
        let base: String
        var localContextUsed: [ChatMessage.LocalContextCategory] = []
        if toolsActiveForTurn {
            let snapshot = await questionSnapshot()
            base = snapshot.isEmpty ? toolModeContext : toolModeContext + "\n\n" + snapshot
        } else if dataConsent {
            let prepared = await buildNonToolContext(for: trimmed)
            let full = prepared.text
            localContextUsed = prepared.categories
            base = full
        } else {
            base = noConsentNote
        }

        let context = Self.questionContext(
            base: base,
            screen: screen?.block ?? "",
            memory: memoryContextAllowed ? CoachMemory.shared.questionBlock(for: trimmed) : "",
            pastChats: memoryContextAllowed ? recentSummariesDigest(limit: 7) : "",
            recentDays: !toolsActiveForTurn && memoryContextAllowed
                ? CoachRecentContext.block(conversations, activeID: activeConversationID) : "")
        let wire = wireMessages(context: context)
        turnEvidence = [trimmed, context]

        if let streamer = provider.client as? StreamingToolClient {
            let replyId = UUID()
            let startedAt = Date()
            liveTools = []
            defer { liveTools = [] }

            appendMessage(ChatMessage(id: replyId, role: .assistant, text: "", date: startedAt,
                                      localContextUsed: localContextUsed))
            do {
                let reply = try await streamer.streamWithTools(
                    key: key,
                    model: requestModel,
                    systemPrompt: requestSystemPrompt,
                    messages: wire,
                    tools: requestTools,
                    runTool: { [weak self] name, input in
                        self?.liveTools.append(name)
                        return await self?.toolAnswer(name, input: input, allowedTools: Set(requestTools)) ?? ""
                    },
                    onDelta: { [weak self] delta in self?.appendDelta(delta, to: replyId) },
                    session: session
                )
                takeFollowUps(from: replyId)

                if let idx = messages.firstIndex(where: { $0.id == replyId }), messages[idx].text.isEmpty {

                    if pendingCharts.isEmpty {
                        messages[idx] = messages[idx]
                            .replacingText(String(localized: "(no reply)"))
                            .attaching(toolsUsed: reply.toolsUsed, memoryWrites: takeMemoryWrites())
                    } else {
                        messages.remove(at: idx)
                    }
                } else if let idx = messages.firstIndex(where: { $0.id == replyId }),
                          !reply.toolsUsed.isEmpty || !memoryWrites.isEmpty {
                    messages[idx] = messages[idx].attaching(toolsUsed: reply.toolsUsed,
                                                            memoryWrites: takeMemoryWrites())
                }
                if let idx = messages.firstIndex(where: { $0.id == replyId }),
                   let note = checkedNote(for: messages[idx].text) {
                    messages[idx] = messages[idx].replacingText(messages[idx].text + "\n\n" + note)
                }
                flushPendingCharts()
            } catch let e as AICoachError {
                removeAssistantIfEmpty(replyId); discardPendingCharts(); setError(e)
            } catch {

                if Self.isCancellation(error) {
                    takeFollowUps(from: replyId)
                    flushPendingCharts()
                } else {
                    removeAssistantIfEmpty(replyId); discardPendingCharts()
                    setError(error)
                }
            }
            return
        }

        do {
            let reply = try await callProvider(key: key, messages: wire, tools: requestTools,
                                               systemPrompt: requestSystemPrompt)
            let parts = CoachFollowUps.split(reply.text)
            var clean = parts.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if let note = checkedNote(for: clean) { clean += "\n\n" + note }
            followUps = parts.questions
            appendMessage(ChatMessage(role: .assistant,
                                      text: clean.isEmpty ? String(localized: "(no reply)") : clean,
                                      toolsUsed: reply.toolsUsed, localContextUsed: localContextUsed,
                                      memoryWrites: takeMemoryWrites()))
            flushPendingCharts()
        } catch let e as AICoachError {
            discardPendingCharts(); setError(e)
        } catch {
            discardPendingCharts()
            if !Self.isCancellation(error) {
                setError(error)
            }
        }
    }

    private func toolAnswer(_ name: String, input: [String: Any], allowedTools: Set<CoachTool>?) async -> String {
        if !CoachPendingWrite.logsDirectly, CoachPendingWrite.tools.contains(name), allowedTools?.contains(where: { $0.rawValue == name }) ?? true {
            let summary = CoachPendingWrite.summary(tool: name, input: input)
            pendingWrites.append(CoachPendingWrite(tool: name, summary: summary,
                                                   input: input.compactMapValues { $0 as? AnyHashable }))
            return "NOT saved yet. The person is being asked to confirm \"\(summary)\" with a tap under your "
                + "reply. Say it is waiting for them. Do not say it is logged."
        }
        let answer = await runCoachTool(name, input: input, allowedTools: allowedTools)
        turnEvidence.append(answer)
        return CoachAccuracy.wrapped(answer)
    }

    func confirmWrite(_ write: CoachPendingWrite) async {
        pendingWrites.removeAll { $0.id == write.id }
        _ = await runCoachTool(write.tool, input: write.input.mapValues { $0 as Any })
    }

    func declineWrite(_ write: CoachPendingWrite) {
        pendingWrites.removeAll { $0.id == write.id }
    }

    private func checkedNote(for reply: String) -> String? {
        CoachReplyVerifier.note(for: CoachReplyVerifier.unsourced(in: reply, evidence: turnEvidence))
    }

    private func takeFollowUps(from id: UUID) {
        guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        let parts = CoachFollowUps.split(messages[idx].text)
        if parts.body != messages[idx].text { messages[idx] = messages[idx].replacingText(parts.body) }
        followUps = parts.questions
    }

    private func appendDelta(_ delta: String, to id: UUID) {
        guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }

        messages[idx] = messages[idx].replacingText(messages[idx].text + delta)
    }

    private func removeAssistantIfEmpty(_ id: UUID) {
        if let idx = messages.firstIndex(where: { $0.id == id }), messages[idx].text.isEmpty {
            messages.remove(at: idx)
        }
    }

    @Published var chartsByMessage: [UUID: CoachChartArtifact] = [:]

    var memoryWrites: [UUID] = []

    @Published var pendingWrites: [CoachPendingWrite] = []

    private var turnEvidence: [String] = []

    var routingCache: [String: CoachQuestionRouting] = [:]
    private var routingCacheOrder: [String] = []
    private static let maxRoutingCacheEntries = 24

    func rememberRouting(_ routing: CoachQuestionRouting, for question: String) {
        if routingCache[question] == nil { routingCacheOrder.append(question) }
        routingCache[question] = routing
        while routingCacheOrder.count > Self.maxRoutingCacheEntries {
            routingCache[routingCacheOrder.removeFirst()] = nil
        }
    }

    func takeMemoryWrites() -> [UUID] {
        var seen = Set<UUID>()
        let drained = memoryWrites.filter { seen.insert($0).inserted }
        memoryWrites = []
        return drained
    }

    var pendingCharts: [CoachChartArtifact] = []

    enum ConnectionTestResult: Equatable {
        case untested
        case testing
        case ok(model: String)
        case failed(String)
    }

    @Published var connectionTest: ConnectionTestResult = .untested

    enum OpenRouterBalanceResult: Equatable {
        case untested
        case checking
        case ok(OpenRouterKeyInfo)
        case failed(String)
    }

    @Published var openRouterBalance: OpenRouterBalanceResult = .untested

    func callProvider(key: String,
                              messages: [(role: ChatMessage.Role, content: String)],
                              tools requestedTools: [CoachTool]? = nil,
                              systemPrompt requestedSystemPrompt: String? = nil) async throws -> CoachToolReply {
        let availableTools = requestedTools ?? coachTools
        let prompt = requestedSystemPrompt ?? systemPrompt
        if toolCallingActive, !availableTools.isEmpty, let toolClient = provider.client as? ToolCallingClient {
            return try await toolClient.sendWithTools(
                key: key,
                model: requestModel,
                systemPrompt: prompt,
                messages: messages,
                tools: availableTools,
                runTool: { [weak self] name, input in
                    await self?.toolAnswer(name, input: input, allowedTools: Set(availableTools)) ?? ""
                },
                session: session
            )
        }
        let text = try await provider.client.send(
            key: key,
            model: requestModel,
            systemPrompt: prompt,
            messages: messages,
            session: session
        )
        return CoachToolReply(text: text, toolsUsed: [])
    }

    func windowedMessages() -> [ChatMessage] {
        let currentGrants = dataConsent ? SveaDataGrants.load() : .none
        let needsFreshHistory = currentGrants.requiresFreshProviderHistory()
        if needsFreshHistory {
            let boundary = messages.last?.role == .user ? (messages.last?.date ?? Date()) : Date()
            currentGrants.markProviderHistoryBoundary(boundary)
        }
        currentGrants.recordProviderVisibility()

        let providerSafeMessages: [ChatMessage]
        if needsFreshHistory {
            if let last = messages.last, last.role == .user {
                providerSafeMessages = [last]
            } else {
                providerSafeMessages = []
            }
        } else {
            let cutoff = SveaDataGrants.providerHistoryCutoff() ?? .distantFuture
            providerSafeMessages = messages.filter { $0.date >= cutoff }
        }

        return Self.windowedMessages(
            providerSafeMessages,
            budgetTokens: CoachHistoryBudget.tokens(provider: provider, model: requestModel))
    }

    static func windowedMessages(_ messages: [ChatMessage], budgetTokens: Int) -> [ChatMessage] {
        guard messages.count > CoachHistoryBudget.minMessages + 1,
              let firstUser = messages.firstIndex(where: { $0.role == .user }) else { return messages }

        var used = 0
        var keep = 0
        for message in messages.reversed() {
            let cost = CoachHistoryBudget.estimateTokens(message.text)
            if keep > 0 && used + cost > budgetTokens { break }
            used += cost
            keep += 1
        }
        keep = min(messages.count, max(keep, CoachHistoryBudget.minMessages))
        if keep == messages.count { return messages }

        let recentStart = messages.count - keep

        if firstUser >= recentStart { return Array(messages.suffix(keep)) }
        return [messages[firstUser]] + Array(messages[recentStart...])
    }

    func wireMessages(context: String) -> [(role: ChatMessage.Role, content: String)] {
        Self.wirePairs(from: windowedMessages(), context: context)
    }

    nonisolated static func questionContext(base: String, screen: String = "", memory: String, pastChats: String = "",
                                            recentDays: String) -> String {
        [base, screen, memory, pastChats, recentDays]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n\n")
    }

    nonisolated static func wirePairs(from windowed: [ChatMessage], context: String) -> [(role: ChatMessage.Role, content: String)] {
        let anchorIndex = windowed.lastIndex(where: { $0.role == .user && !$0.text.isEmpty })
        let ctx = context.trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [(role: ChatMessage.Role, content: String)] = []
        for (i, m) in windowed.enumerated() {
            if m.text.isEmpty { continue }
            if i == anchorIndex && !ctx.isEmpty {
                out.append((.user, context + "\n\n---\n\nQuestion: " + m.text))
            } else {
                out.append((m.role, m.text))
            }
        }
        return out
    }

}
