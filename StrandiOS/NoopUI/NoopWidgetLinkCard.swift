import SwiftUI

struct NoopWidgetLinkCard: View {
    @State private var status = WidgetSnapshot.storageStatus()
    @State private var help = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(detail.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .lineSpacing(2.7)
                    .fixedSize(horizontal: false, vertical: true)
                if !isConnected {
                    Button("How to fix it") { help = true }
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.blueLight)
                        .buttonStyle(.plain)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .onAppear { status = WidgetSnapshot.storageStatus() }
        .sheet(isPresented: $help) { NoopWidgetHelpSheet { help = false }.noopSheet() }
    }

    private var isConnected: Bool {
        if case .connected = status { return true }
        return false
    }

    private var tint: Color {
        switch status {
        case .connected: NoopHTMLColor.green
        case .noWidgetRead: NoopHTMLColor.warm
        case .notShared: NoopHTMLColor.red
        }
    }

    private var title: String {
        switch status {
        case .connected: "Widgets are connected"
        case .noWidgetRead: "No widget has read the app yet"
        case .notShared: "Widgets can’t reach the app"
        }
    }

    private var detail: String {
        switch status {
        case .connected(let lastRead):
            return String(localized: "A widget last read Rhino’s data \(lastRead.formatted(.relative(presentation: .named))).")
        case .noWidgetRead:
            return "Add one from the Home Screen. If it stays empty, the tool that installed Rhino signed the widget without the app’s shared storage."
        case .notShared:
            return "The tool that installed Rhino gave it no shared storage (App Group), so widgets can’t read anything."
        }
    }
}
