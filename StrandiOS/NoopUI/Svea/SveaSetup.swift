import Biscuit
import Combine
import StrandDesign
import SwiftUI

struct NoopSveaSetup: View {
    var navigation: NoopNavigation
    @EnvironmentObject private var coach: AICoachEngine
    @AppStorage("noop.html.svea-provider") private var provider = "Anthropic"
    @AppStorage("noop.html.svea-proactive") private var proactive = "Never"
    @AppStorage("noop.svea.backgroundProactiveEnabled") private var backgroundProactiveEnabled = false
    @AppStorage("noop.html.svea-grant-count") private var consentGrantCount = 5
    @AppStorage("noop.html.svea-granted-purpose-ids") private var consentGrantIDs = ""
    @AppStorage(CoachPendingWrite.directKey) private var logsDirectly = false
    @ObservedObject private var usage = CoachUsageLog.shared
    @State private var replacingKey = false
    @State private var showModels = false
    @State private var behaviourOpen = false
    @State private var keyDraft = ""
    @FocusState private var keyFocused: Bool

    private let providers = ["Anthropic", "OpenAI", "Gemini", "On this iPhone"]
    private let advancedProviders = ["OpenRouter", "Custom"]
    @State private var showAdvanced = false

    private var keyPage: URL? {
        switch provider {
        case "Anthropic": URL(string: "https://console.anthropic.com/settings/keys")
        case "OpenAI": URL(string: "https://platform.openai.com/api-keys")
        case "Gemini": URL(string: "https://aistudio.google.com/apikey")
        case "OpenRouter": URL(string: "https://openrouter.ai/settings/keys")
        default: nil
        }
    }

    private var providerNote: String? {
        switch provider {
        case "On this iPhone":
            return AppleOnDeviceClient.isAvailable
                ? "Free, no key, and nothing leaves your phone. It is much weaker: short answers, a small memory, no charts, plans or logging, and more likely to get things wrong. Good for quick questions."
                : "This needs Apple Intelligence turned on, on an iPhone 15 Pro or newer."
        case "Gemini":
            return "Use a project with billing on. On Google's free tier, people at Google may read what you send and it can be used to train its models, so it is not safe for health data outside the EEA, UK and Switzerland."
        case "OpenRouter":
            return "Reaches many models. Free ones are limited, and some keep or train on what you send, so check each model's policy before sending health data."
        case "Custom":
            return "A model on your own computer, such as Ollama, is free and stays on your network."
        default:
            return nil
        }
    }

    private var shownProactiveOptions: [(String, String)] {
        return [
            ("Never", "Svea only speaks when asked"),
            ("When something changed", "may send a brief or a detected change"),
            ("Freely", "may also raise sessions, trends or goals")
        ]
    }

    var body: some View {
        NoopSveaScrollScreen(bottomInset: 130) {
            VStack(spacing: 0) {
                NoopSveaRouteHeader(label: "Svea") {
                    if navigation.canGoBack { navigation.back() } else { navigation.reset(to: .coach) }
                }

                VStack(alignment: .leading, spacing: 12) {
                    if coach.messages.isEmpty, !coach.isConfigured {
                        Text("Step 2 of 3")
                            .font(NoopHTMLFont.sans(11.5, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xA9B4E0))
                    }
                    NoopSveaRouteTitle("Who answers you")
                    connectionStatus
                    providerCards
                    modelSummary
                    if usage.dayQuestionCount > 0 {
                        Text("Today: " + CoachUsageLog.cumulativeSummaryLine(for: usage.dayTotal, questionCount: usage.dayQuestionCount))
                            .font(NoopHTMLFont.sans(11.5))
                            .foregroundStyle(Color(hex: 0x7F8A85))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16)
                    }
                    behaviourLink
                    consentLink
                }
                .padding(.horizontal, 20)
                .padding(.top, 5)
            }
        }
        .sheet(isPresented: $behaviourOpen) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    NoopSveaRouteTitle("How she behaves")
                    mannerCard
                    loggingCard
                }
                .padding(20)
            }
            .noopSheet()
        }
        .task {
            provider = coach.provider.noopDisplayName
            let explicitlyEnabled = backgroundProactiveEnabled && proactive != "Never"
            if !explicitlyEnabled {
                coach.proactiveLevel = .off

                SveaProactiveBackgroundTask.updateSchedule(enabled: backgroundProactiveEnabled)
            } else {
                coach.proactiveLevel = proactive == "Freely" ? .normal : .important
                SveaProactiveBackgroundTask.updateSchedule(enabled: true)
            }
        }
    }

    private var connectionStatus: some View {
        let (color, text): (Color, String) = {
            let name = title(for: provider)
            switch coach.connectionTest {
            case .testing: return (Color(hex: 0xA9B4E0), String(localized: "Asking \(name.noopLocalized) to answer…"))
            case .failed(let reason):
                let rejected = reason == AICoachError.badKey.errorDescription
                return (Color(hex: 0xF3C888), rejected ? String(localized: "\(name.noopLocalized) didn’t accept this key") : String(localized: "\(name.noopLocalized) didn’t answer"))
            case .ok: return (NoopHTMLColor.green, String(localized: "\(name.noopLocalized) is answering you"))
            case .untested:
                return coach.isConfigured ? (NoopHTMLColor.green, String(localized: "\(name.noopLocalized) is set up")) : (Color(hex: 0x7F8A85), "Not connected yet")
            }
        }()
        return HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text.noopLocalized)
                .font(NoopHTMLFont.sans(13))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .contentTransition(.opacity)
        }
        .animation(NoopMotion.fadeShort, value: text)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var providerCards: some View {
        VStack(spacing: 8) {
            ForEach(providers, id: \.self) { providerCard($0) }
            if showAdvanced || advancedProviders.contains(provider) {
                ForEach(advancedProviders, id: \.self) { providerCard($0) }
            } else {
                Button {
                    withAnimation(NoopMotion.swap) { showAdvanced = true }
                } label: {
                    Text("Advanced")
                        .font(NoopHTMLFont.sans(12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xA9B4E0))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
            }
        }
    }

    private func title(for item: String) -> String {
        switch item {
        case "Anthropic": "Claude"
        case "OpenAI": "ChatGPT"
        default: item
        }
    }

    private func subtitle(for item: String) -> String {
        switch item {
        case "Anthropic": String(localized: "By Anthropic. You pay them for what you use.")
        case "OpenAI": String(localized: "By OpenAI. You pay them for what you use.")
        case "Gemini": String(localized: "By Google. Pay for what you use, or a limited free tier.")
        case "On this iPhone": String(localized: "Free, and nothing leaves your phone. Much weaker.")
        case "OpenRouter": String(localized: "Many models through one key.")
        default: "A model on your own computer or server."
        }
    }

    private func providerCard(_ item: String) -> some View {
        let selected = provider == item
        return NoopSveaPlainCard(radius: 22, horizontalPadding: 16, topPadding: 14, bottomPadding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Button { selectProvider(item) } label: {
                    HStack(spacing: 12) {
                        NoopSveaRadioMark(selected: selected)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title(for: item))
                                .font(NoopHTMLFont.sans(14.5))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text(subtitle(for: item))
                                .font(NoopHTMLFont.sans(11.5))
                                .foregroundStyle(Color(hex: 0x7F8A85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())

                if selected {
                    connectArea
                        .transition(.opacity)
                }
            }
        }
    }

    private var connectArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let providerNote {
                Text(providerNote.noopLocalized)
                    .font(NoopHTMLFont.sans(11))
                    .foregroundStyle(Color(hex: 0x7F8A85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if provider == "Custom" {
                TextField("", text: $coach.customBaseURL,
                          prompt: Text("http://192.168.1.10:11434/v1").font(NoopHTMLFont.sans(13)).foregroundColor(NoopHTMLColor.faint))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { coach.connectCustom() }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.5))
                Text("Plain http only reaches this network. Anything farther needs https.")
                    .font(NoopHTMLFont.sans(11))
                    .foregroundStyle(Color(hex: 0x7F8A85))
            }

            if provider != "On this iPhone" {
                if coach.hasKey, !replacingKey {
                    HStack(spacing: 10) {
                        NoopSveaGlyph(name: .lock, size: 15, color: Color(hex: 0xA9B4E0))
                        Text(keyMask.noopLocalized)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Replace") {
                            replacingKey = true
                            keyFocused = true
                        }
                        .font(NoopHTMLFont.sans(11.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xA9B4E0))
                        .buttonStyle(NoopPlainHitStyle())
                    }
                    .frame(minHeight: 44)
                } else {
                    HStack(spacing: 8) {
                        SecureField("", text: $keyDraft, prompt: Text(provider == "Custom" ? "API key, if your server asks" : "Your key").font(NoopHTMLFont.sans(13)).foregroundColor(NoopHTMLColor.faint))
                            .focused($keyFocused)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { connect(keyDraft) }

                        PasteButton(payloadType: String.self) { pasted in
                            if let key = pasted.first {
                                Task { @MainActor in connect(key) }
                            }
                        }
                        .labelStyle(.titleOnly)
                        .buttonBorderShape(.capsule)
                        .tint(Color(hex: 0xA9B4E0))
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 7)
                    .frame(height: 48)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.5))
                    if let keyPage {
                        Link("Get a key from \(title(for: provider))", destination: keyPage)
                            .font(NoopHTMLFont.sans(12, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xA9B4E0))
                            .frame(minHeight: 32)
                    }
                }
                if let keyError = coach.errorText, keyError == AICoachError.keySaveFailed.errorDescription {
                    Text(keyError.noopLocalized)
                        .font(NoopHTMLFont.sans(11.5))
                        .foregroundStyle(Color(hex: 0xF3C888))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Kept in the iPhone keychain. Never in backups or exports.")
                    .font(NoopHTMLFont.sans(11))
                    .foregroundStyle(Color(hex: 0x7F8A85))
            }

            connectionResult
        }
    }

    @ViewBuilder private var connectionResult: some View {
        switch coach.connectionTest {
        case .testing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Testing…")
                    .font(NoopHTMLFont.sans(12))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
            }
            .frame(minHeight: 44)
        case .ok:
            Button("Ask your first question") {
                navigation.reset(to: .coach)
                navigation.askFocusRequest += 1
            }
            .buttonStyle(NoopHTMLButtonStyle(kind: .primary, fullWidth: true))
        case .failed(let reason):
            Text(reason.noopLocalized)
                .font(NoopHTMLFont.sans(11.5))
                .foregroundStyle(Color(hex: 0xF3C888))
                .fixedSize(horizontal: false, vertical: true)
            testButton("Try again")
        case .untested:
            if provider == "On this iPhone" || coach.hasKey || provider == "Custom" {
                testButton("Test the connection")
            }
        }
    }

    private func testButton(_ label: String) -> some View {
        Button(label.noopLocalized) { connect(keyDraft) }
            .buttonStyle(NoopSveaTintButtonStyle())
            .disabled(missingServer)
            .opacity(missingServer ? 0.5 : 1)
    }

    private func connect(_ key: String) {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            coach.setKey(clean)
            guard coach.hasKey else { return }
            keyDraft = ""
            replacingKey = false
            keyFocused = false
        }
        if provider == "Custom" { coach.connectCustom() }
        Task { await coach.testConnection() }
    }

    private static func shortModel(_ id: String) -> String {
        for family in ["fable", "opus", "sonnet", "haiku"] where id.lowercased().contains(family) {
            return family.capitalized
        }
        return id
    }

    @ViewBuilder private var modelSummary: some View {
        if provider != "On this iPhone" {
            if showModels {
                modelCard.transition(.opacity)
            } else {
                linkRow("Models", detail: String(localized: "\(Self.shortModel(modelLabel(coach.model(for: .chat)))) for chat, \(Self.shortModel(modelLabel(coach.model(for: .summary)))) for background")) {
                    withAnimation(NoopMotion.swap) { showModels = true }
                }
            }
        }
    }

    private var behaviourLink: some View {
        linkRow("How she behaves", detail: "\(coach.persona.title.noopLocalized), \(logsDirectly ? String(localized: "logs without asking") : String(localized: "asks before logging"))") {
            behaviourOpen = true
        }
    }

    private func linkRow(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NoopSveaPlainCard(radius: 22, horizontalPadding: 16, topPadding: 14, bottomPadding: 14) {
                HStack(spacing: 13) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.noopLocalized)
                            .font(NoopHTMLFont.sans(14))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text(detail.noopLocalized)
                            .font(NoopHTMLFont.sans(11.5))
                            .foregroundStyle(Color(hex: 0x7F8A85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    NoopSveaChevron(size: 9, color: Color(hex: 0xA9B4E0))
                }
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var modelCard: some View {
        NoopSveaPlainCard(radius: 24, horizontalPadding: 16, topPadding: 16, bottomPadding: 6) {
            VStack(alignment: .leading, spacing: 0) {
                NoopSveaEyebrow("A model per job")
                    .frame(height: 20, alignment: .topLeading)
                ForEach(Array(models.enumerated()), id: \.offset) { index, model in
                    modelRowShell(index: index) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.title.noopLocalized)
                                .font(NoopHTMLFont.sans(13.5))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text(model.detail.noopLocalized)
                                .font(NoopHTMLFont.sans(11.5))
                                .foregroundStyle(Color(hex: 0x7F8A85))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(model.value.noopLocalized)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(hex: 0xA9B4E0))

                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .truncationMode(.middle)
                            .layoutPriority(1)
                            .frame(maxWidth: 190, alignment: .trailing)
                    }
                    .frame(minHeight: 62)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                    }
                    if index < models.count - 1 {
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                    }
                }
            }
        }
    }

    private var loggingCard: some View {
        NoopSveaPlainCard(radius: 24, horizontalPadding: 16, topPadding: 16, bottomPadding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                NoopSveaEyebrow("What she logs")
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Log without asking")
                            .font(NoopHTMLFont.sans(13.5))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text(logsDirectly
                             ? "She saves caffeine, journal answers and lab results as soon as you tell her. A wrong guess goes straight into your record."
                             : "She shows you each entry first, and nothing is saved until you tap Save.")
                            .font(NoopHTMLFont.sans(11.5))
                            .foregroundStyle(Color(hex: 0x7F8A85))
                            .noopSveaLineBox(fontSize: 11.5, ratio: 1.55)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    NoopSveaToggle(isOn: logsDirectly, tint: NoopHTMLColor.night) { logsDirectly.toggle() }
                        .padding(.top, 2)
                }
            }
        }
    }

    private var mannerCard: some View {
        NoopSveaPlainCard(radius: 24, horizontalPadding: 16, topPadding: 16, bottomPadding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                NoopSveaEyebrow("How it talks")
                VStack(alignment: .leading, spacing: 9) {
                    Text("How often it speaks first")
                        .font(NoopHTMLFont.sans(12.5))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                    ForEach(Array(shownProactiveOptions.enumerated()), id: \.offset) { index, item in
                        Button { selectProactive(item.0) } label: {
                            HStack(spacing: 11) {
                                NoopSveaRadioMark(selected: proactive == item.0)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.0)
                                        .font(NoopHTMLFont.sans(13))
                                        .foregroundStyle(NoopHTMLColor.ink)
                                    Text(item.1)
                                        .font(NoopHTMLFont.sans(11.5))
                                        .foregroundStyle(Color(hex: 0x7F8A85))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: 50)
                            .padding(.top, index > 0 ? 1 : 0)
                            .overlay(alignment: .top) {
                                if index > 0 { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
                            }
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                    if proactive != "Never" {
                        Text("Enabled by you: Svea may contact \(provider) in the background for proactive briefs.")
                            .font(NoopHTMLFont.sans(11))
                            .foregroundStyle(Color(hex: 0xA9B4E0))
                            .noopSveaLineBox(fontSize: 11, ratio: 1.55)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private var consentLink: some View {
        Button { navigation.push(.consent) } label: {
            NoopSveaGradientCard(
                tint: NoopHTMLColor.night,
                startOpacity: 0.16,
                endOpacity: 0.03,
                angle: 158,
                borderOpacity: 0.30,
                radius: 24,
                horizontalPadding: 16,
                topPadding: 16,
                bottomPadding: 16
            ) {
                HStack(spacing: 13) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("What Svea may read")
                            .font(NoopHTMLFont.sans(14))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text(consentSummary.noopLocalized)
                            .font(NoopHTMLFont.sans(11.5))
                            .foregroundStyle(Color(hex: 0xB7C3C9))
                            .noopSveaLineBox(fontSize: 11.5, ratio: 1.5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    NoopSveaChevron(size: 9, color: Color(hex: 0xA9B4E0))
                }
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var keyMask: String {
        if let key = AIKeyStore.read(for: coach.provider.rawValue), !key.isEmpty { return "•••• \(key.suffix(4))" }
        return "••••"
    }

    private var missingServer: Bool {
        provider == "Custom" && coach.customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var consentSummary: String {
        let hasTender = consentGrantIDs.split(separator: ",").contains("tender")
        return hasTender ? String(localized: "Reads \(consentGrantCount) of 7 kinds of data · sensitive topics included") : String(localized: "Reads \(consentGrantCount) of 7 kinds of data · sensitive topics excluded")
    }

    private func selectProvider(_ item: String) {
        guard let selected = AIProvider(noopDisplayName: item) else { return }
        withAnimation(NoopMotion.swap) { provider = item }
        coach.provider = selected
        keyDraft = ""
        replacingKey = false
        coach.resetConnectionTest()
    }

    private func selectProactive(_ value: String) {
        proactive = value
        backgroundProactiveEnabled = value != "Never"
        coach.proactiveLevel = value == "Never" ? .off : value == "Freely" ? .normal : .important
        SveaProactiveBackgroundTask.updateSchedule(enabled: backgroundProactiveEnabled)
    }

    private struct ModelRow {
        let title: String
        let detail: String
        let value: String
    }

    private var models: [ModelRow] {
        [
            .init(title: "Conversation", detail: "every answer she writes to you", value: modelLabel(coach.model(for: .chat))),
            .init(title: "Summaries", detail: "background work, kept on a cheaper model", value: modelLabel(coach.model(for: .summary))),
            .init(title: "Deep work", detail: "only when a question needs going into properly",
                  value: coach.deepModel.isEmpty ? "Not chosen" : coach.deepModel)
        ]
    }

    private func modelJob(_ index: Int) -> (path: ReferenceWritableKeyPath<AICoachEngine, String>, fallback: String, fallbackTitle: String) {
        switch index {
        case 0: (\.model, coach.provider.defaultModel, "Provider default")
        case 1: (\.memoryModel, coach.provider.cheapModel, "Provider default")
        default: (\.deepModel, coach.provider.suggestedDeepModel, "Suggested")
        }
    }

    @ViewBuilder
    private func modelRowShell<Content: View>(index: Int, @ViewBuilder content: () -> Content) -> some View {
        let job = modelJob(index)
        Menu {
            if index == 2 {
                Button("Not chosen") { coach.deepModel = "" }
                if !job.fallback.isEmpty {
                    Button("\(job.fallbackTitle) (\(job.fallback))") { coach.deepModel = job.fallback }
                }
            } else {
                Button("\(job.fallbackTitle) (\(job.fallback.isEmpty ? "none" : job.fallback))") {
                    coach[keyPath: job.path] = ""
                }
            }
            ForEach(coach.availableModels, id: \.self) { id in
                Button {
                    coach[keyPath: job.path] = id
                } label: {
                    if id == coach[keyPath: job.path] { Label(id, systemImage: "checkmark") } else { Text(id.noopLocalized) }
                }
            }
            Divider()
            Button("Fetch the latest list from \(provider)") { Task { await coach.refreshModels() } }
        } label: {
            content().multilineTextAlignment(.leading)
        }
        .accessibilityHint("Choose the model for this job")
    }

    private func modelLabel(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Not selected" : value
    }

}

struct NoopSveaTalkSheet: View {
    let close: () -> Void
    @EnvironmentObject private var coach: AICoachEngine
    @State private var persona: CoachPersona = .current
    @State private var instructions = CoachUserInstructions.current
    @FocusState private var writing: Bool
    @AppStorage("noop.html.svea-proactive") private var proactive = "Never"
    @AppStorage("noop.svea.backgroundProactiveEnabled") private var backgroundProactiveEnabled = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                NoopSheetHeader(title: "How she talks") { save(); close() }
                cards
                choice("Length", options: CoachVerbosity.allCases.map { ($0.rawValue, $0.label) },
                       selected: coach.verbosity.rawValue) { coach.verbosity = CoachVerbosity(rawValue: $0) ?? .normal }

                choice("Speaks first", options: [("Never", "Never"), ("When something changed", "When something changed"),
                                                 ("Freely", "Freely")],
                       selected: proactive) { value in
                    proactive = value
                    backgroundProactiveEnabled = value != "Never"
                    coach.proactiveLevel = value == "Never" ? .off : value == "Freely" ? .normal : .important
                    SveaProactiveBackgroundTask.updateSchedule(enabled: backgroundProactiveEnabled)
                }
                instructionsBox
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .onDisappear(perform: save)
    }

    private var cards: some View {
        VStack(spacing: NoopSpace.s) {
            TabView(selection: $persona) {
                ForEach(CoachPersona.allCases) { p in
                    card(p).tag(p).padding(.horizontal, 2)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 250)
            .onChange(of: persona) { _, p in
                NoopHaptics.play(.tick)
                coach.persona = p
            }
            HStack(spacing: 6) {
                ForEach(CoachPersona.allCases) { p in
                    Circle().fill(p == persona ? NoopHTMLColor.night : Color.white.opacity(0.18)).frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
        }
    }

    private func card(_ p: CoachPersona) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: p.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.night)
                    .frame(width: 36, height: 36)
                    .background(NoopHTMLColor.night.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(p.subtitle.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer(minLength: 0)
                if p == persona {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(NoopHTMLColor.night).accessibilityLabel("Chosen")
                }
            }
            HStack(spacing: 6) {
                ForEach(p.traits, id: \.self) { trait in
                    Text(trait.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.white.opacity(0.07), in: Capsule())
                }
            }

            Text(p.sample.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(Color(hex: 0xDCE3E0))
                .fixedSize(horizontal: false, vertical: true)
                .padding(NoopSpace.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NoopHTMLColor.night.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(NoopHTMLColor.night.opacity(0.24), lineWidth: 0.5))
            Spacer(minLength: 0)
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
            .stroke(p == persona ? NoopHTMLColor.night.opacity(0.5) : Color.white.opacity(0.10), lineWidth: p == persona ? 1 : 0.5))
        .accessibilityElement(children: .combine)
    }

    private func choice(_ title: String, options: [(id: String, label: String)], selected: String,
                        pick: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            HStack(spacing: 6) {
                ForEach(options, id: \.id) { option in
                    NoopChip(title: option.label, isOn: option.id == selected) { pick(option.id) }
                }
            }
        }
    }

    private var instructionsBox: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text("Your instructions").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            TextField("", text: $instructions,
                      prompt: Text("Use kg. I train before work. Call me Sam.").foregroundColor(NoopHTMLColor.faint),
                      axis: .vertical)
                .lineLimit(3...6)
                .focused($writing)
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.ink)
                .padding(NoopSpace.s)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                .onChange(of: instructions) { _, text in
                    if text.count > CoachUserInstructions.maxLength { instructions = String(text.prefix(CoachUserInstructions.maxLength)) }
                }
            Text("Added to hers. Her safety and accuracy rules always come first. \(instructions.count)/\(CoachUserInstructions.maxLength)")
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.faint)
        }
    }

    private func save() { coach.customSystemPrompt = instructions }
}
