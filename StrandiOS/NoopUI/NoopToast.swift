#if os(iOS)
import SwiftUI

@MainActor
final class NoopToastCenter: ObservableObject {
    static let shared = NoopToastCenter()

    struct Action {
        let title: String
        let run: () -> Void
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let symbol: String?
        let tint: Color?
        let actions: [Action]
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    @Published private(set) var current: Toast?

    func show(_ text: String, symbol: String? = nil, tint: Color? = nil, actions: [Action] = []) {
        let toast = Toast(text: text, symbol: symbol, tint: tint, actions: Array(actions.prefix(2)))

        NoopHaptics.play(.tick)
        noopWithAnimation(NoopMotion.enterShort) { current = toast }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(actions.isEmpty ? 3.5 : 6))
            if current == toast { noopWithAnimation(NoopMotion.enterShort) { current = nil } }
        }
    }

    func dismiss() {
        noopWithAnimation(NoopMotion.enterShort) { current = nil }
    }
}

struct NoopToastSlot: View {
    @ObservedObject private var center = NoopToastCenter.shared

    var body: some View {
        if let toast = center.current {
            pill(toast)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(toast.id)
        }
    }

    private func pill(_ toast: NoopToastCenter.Toast) -> some View {
        HStack(spacing: NoopSpace.s) {
            if let symbol = toast.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(toast.tint ?? NoopHTMLColor.ink)
            }
            Text(toast.text)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(2)
            Spacer(minLength: NoopSpace.xs)
            ForEach(Array(toast.actions.enumerated()), id: \.offset) { _, action in
                NoopActionButton(title: action.title, variant: .secondary, size: .small, fullWidth: false) {
                    center.dismiss()
                    action.run()
                }
            }
        }
        .padding(.leading, NoopSpace.m).padding(.trailing, NoopSpace.xs)
        .frame(minHeight: 52)

        .noopPopupGlass(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous), tint: toast.tint)
        .accessibilityElement(children: .contain)
    }
}

private struct NoopToastHost: ViewModifier {
    let bottom: CGFloat
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            NoopToastSlot().padding(.horizontal, NoopSpace.gutter).padding(.bottom, bottom)
        }
    }
}

extension View {

    func noopToastHost(bottom: CGFloat = 24) -> some View { modifier(NoopToastHost(bottom: bottom)) }
}
#endif
