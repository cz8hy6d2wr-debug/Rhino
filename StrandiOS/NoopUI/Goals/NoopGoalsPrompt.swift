#if os(iOS)
import SwiftUI

private struct NoopGoalsPrompt: ViewModifier {
    var navigation: NoopNavigation
    @ObservedObject private var store = NoopGoalsStore.shared
    @AppStorage("noop.goals.opens") private var opens = 0
    @AppStorage("noop.goals.promptDone") private var done = false
    @State private var counted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let openToAsk = 5

    private static let cardInk = Color(hex: 0x2A1600)

    private var showing: Bool {
        opens >= Self.openToAsk && !done && !store.goalsOn && navigation.selectedTab == .today
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if showing {
                    card
                        .padding(.horizontal, NoopSpace.m)
                        .padding(.bottom, 104)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 16)))
                }
            }
            .noopAnimation(NoopMotion.glide, value: showing)
            .onAppear {
                guard !counted else { return }
                counted = true
                opens += 1
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                opens += 1
            }
    }

    private var card: some View {
        HStack(alignment: .center, spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Goals and streaks")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(Self.cardInk)
                Text("Off until you want them.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Self.cardInk.opacity(0.74))
            }
            .layoutPriority(1)
            Spacer(minLength: NoopSpace.xs)
            NoopActionButton(title: "See them", size: .small) {
                done = true
                navigation.push(.settingsFitness)
            }
            .environment(\.noopAccent, NoopAccent(fill: Self.cardInk, ink: Color.white))
            .fixedSize()
            Button {
                done = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Self.cardInk.opacity(0.74))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not now")
        }
        .padding(.leading, NoopSpace.m).padding(.trailing, NoopSpace.xs).padding(.vertical, NoopSpace.xs)
        .background(LinearGradient(colors: [Color(hex: 0xFFC94D), Color(hex: 0xFF8A3D)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .shadow(color: Color(hex: 0xFF8A3D).opacity(0.35), radius: 18, y: 6)
    }
}

extension View {
    func noopGoalsPrompt(navigation: NoopNavigation) -> some View {
        modifier(NoopGoalsPrompt(navigation: navigation))
    }
}
#endif
