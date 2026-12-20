import SwiftUI

struct NoopShortcutsGuide: View {
    var navigation: NoopNavigation
    @Environment(\.openURL) private var openURL

    private struct Idea: Identifiable {
        let title: String
        let when: String
        let then: String
        let symbol: String
        var id: String { title }
    }

    private static let actions: [(String, String, String)] = [
        ("Sync Strap", "“Sync my Rhino strap” — pulls what the band has buffered", "arrow.triangle.2.circlepath"),
        ("Buzz Strap", "“Buzz my Rhino strap” — one buzz, to find it or to test it", "waveform"),
        ("Mark a Moment", "“Mark a moment in Rhino” — a timestamp you can find later", "bookmark.fill"),
        ("Ask Svea", "“Ask Rhino how I’m doing” — opens the conversation with your question", "bubble.left.fill"),
        ("Recovery Status", "says this morning’s recovery out loud", "speaker.wave.2.fill"),
        ("Refresh Health Export", "rewrites the Shortcuts export files, for the HealthKit-free path", "doc.text.fill"),
        ("Export Workout Route", "hands a recorded route to another app", "map.fill"),
    ]

    static let tone = Color(hex: 0xBF5AF2)

    private static let ideas: [(String, [Idea])] = [
        ("Every morning", [
            Idea(title: "Scores ready when you wake", when: "When your alarm stops", then: "Sync Strap and Apple Health",
                 symbol: "alarm"),
            Idea(title: "Hear your brief", when: "When your alarm stops", then: "Read My Morning Brief, then Speak Text",
                 symbol: "speaker.wave.2"),
            Idea(title: "A quiet day after a hard night", when: "At 8:00",
                 then: "Get Today's Score: Recovery. If under 33, turn on a Focus", symbol: "moon"),
        ]),
        ("Training", [
            Idea(title: "Start at the gym", when: "When you arrive at the gym", then: "Start a Session: Strength",
                 symbol: "dumbbell"),
            Idea(title: "Heart rate on the Lock Screen", when: "Press the Action Button", then: "Live Heart Rate: Toggle",
                 symbol: "heart"),
        ]),
        ("Logging", [
            Idea(title: "One press for coffee", when: "Press the Action Button", then: "Log Something: Coffee",
                 symbol: "cup.and.saucer"),
            Idea(title: "Your evening supplements", when: "At 22:00", then: "Log Something: Magnesium",
                 symbol: "pills"),
        ]),
        ("At night", [
            Idea(title: "Set tomorrow's alarm", when: "When Sleep Focus turns on", then: "Set Smart Alarm: On, 7:00",
                 symbol: "bed.double"),
            Idea(title: "Charge before bed", when: "At 21:30",
                 then: "Get Strap Battery. If under 20, show a notification", symbol: "battery.25"),
            Idea(title: "Back up on charge", when: "When the phone connects to power", then: "Back Up Rhino",
                 symbol: "externaldrive"),
        ]),
    ]

    private static func tint(for group: String) -> Color {
        switch group {
        case "Every morning": Color(hex: 0xFF9F0A)
        case "Training": Color(hex: 0x30D158)
        case "Logging": Color(hex: 0x0A84FF)
        default: Color(hex: 0x5E5CE6)
        }
    }

    var body: some View {
        NoopScreen(bottomInset: 116, topInset: 56) {
            VStack(alignment: .leading, spacing: 22) {
                NoopBackHeader(label: "Settings") { navigation.back(or: .settings) }
                    .padding(.bottom, -8)
                hero
                VStack(alignment: .leading, spacing: 9) {
                    NoopSectionLabel("Ready-made actions").padding(.horizontal, 2)
                    NoopDiscCard {
                        ForEach(Array(Self.actions.enumerated()), id: \.offset) { index, action in
                            NoopDiscRow(symbol: action.2, tint: Self.tone, title: action.0, detail: action.1)
                                .accessibilityElement(children: .combine)
                            if index < Self.actions.count - 1 { NoopDiscDivider() }
                        }
                    }
                }
                ForEach(Self.ideas, id: \.0) { group in
                    VStack(alignment: .leading, spacing: 9) {
                        NoopSectionLabel(group.0).padding(.horizontal, 2)
                        NoopDiscCard {
                            ForEach(Array(group.1.enumerated()), id: \.element.id) { index, idea in
                                row(idea, tint: Self.tint(for: group.0))
                                if index < group.1.count - 1 { NoopDiscDivider() }
                            }
                        }
                    }
                }
                Text("Sync Strap and Live Heart Rate also go straight on Control Center or the Action Button, with no setup. A Shortcut runs on this phone. Asking Svea sends only your question and the grants you allowed to the provider you set up; every other action stays here.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            NoopSectionLabel("Siri and Shortcuts", color: Self.tone.opacity(0.9))
            Text("\(Self.actions.count) actions")
                .font(NoopHTMLFont.outfit(NoopType.title1, weight: .light))
                .tracking(-0.6)
                .foregroundStyle(NoopHTMLColor.ink)
                .padding(.top, 4)
            Text("Already on your phone, with nothing to set up: say them to Siri, find them in Spotlight, or use them in a Shortcut, a Back Tap or an automation.")
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.copy)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            NoopActionButton(title: "Open Shortcuts", systemImage: "square.2.layers.3d") {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            }
            .environment(\.noopAccent, NoopAccent(fill: Self.tone, ink: Color(hex: 0x1E0829)))
            .padding(.top, 18)
        }
        .modifier(NoopToneCard(tone: Self.tone, strength: 0.18, radius: 24))
    }

    private func row(_ idea: Idea, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: idea.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(idea.title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(idea.when.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(tint)
                Text(idea.then.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }
}

private struct NoopClosedExplainer: ViewModifier {
    @AppStorage(SyncReminder.closedByUserKey) private var closedByUser = false
    @AppStorage("noop.closedExplained") private var explained = false

    func body(content: Content) -> some View {

        content.sheet(isPresented: Binding(get: { closedByUser && !explained }, set: { if !$0 { explained = true } })) {
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                Text("Leave Rhino open in the background")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text("Swiping it away stops syncing until you open it again. Left in the background it syncs quietly, so your scores are ready when you look.")
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                NoopActionButton(title: "Got it", variant: .secondary) { explained = true }
                    .padding(.top, NoopSpace.xs)
            }
            .padding(NoopSpace.l)
            .noopFloatingSheet(height: 230)
        }
    }
}

extension View {
    func noopClosedExplainer() -> some View { modifier(NoopClosedExplainer()) }
}
