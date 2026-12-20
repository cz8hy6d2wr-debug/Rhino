import SwiftUI
import StrandDesign

struct ScreenScaffold<Content: View, Trailing: View>: View {

    let title: LocalizedStringKey?
    var subtitle: LocalizedStringKey? = nil

    var onRefresh: (() async -> Void)? = nil

    var lazy: Bool = false

    var topBackground: AnyView? = nil

    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif

    @Environment(\.scrollToTopSignal) private var scrollToTopSignal

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {

            Color.clear.frame(height: 0).id(screenScaffoldTopAnchorID)
            column

            .padding(.horizontal, NoopMetrics.screenHPadding)
            .padding(.top, 24)

            .padding(.bottom, 24)

            .frame(maxWidth: hSizeClass == .regular ? 700 : .infinity,
                   alignment: hSizeClass == .regular ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        #if os(iOS)

        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        #endif

        .background(alignment: .top) {
            ZStack(alignment: .top) {
                StrandPalette.surfaceBase
                topBackground
            }
            .ignoresSafeArea()
        }
        .modifier(RefreshableIfNeeded(onRefresh: onRefresh))
        #if os(iOS)

        .onChange(of: scrollToTopSignal) { _, _ in
            withAnimation(.easeOut(duration: 0.35)) { proxy.scrollTo(screenScaffoldTopAnchorID, anchor: .top) }
        }
        #endif
        }
    }

    @ViewBuilder private var column: some View {
        if lazy {
            LazyVStack(alignment: .leading, spacing: 20) {
                if title != nil || subtitle != nil { header }
                content()
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                if title != nil || subtitle != nil { header }
                content()
            }
        }
    }

    private var header: some View {

        let overSky = topBackground != nil
        let titleColor = overSky ? StrandPalette.onDarkPrimary : StrandPalette.textPrimary
        let subtitleColor = overSky ? StrandPalette.onDarkSecondary : StrandPalette.textSecondary
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    Text(title).font(StrandFont.title1).foregroundStyle(titleColor)
                }
                if let subtitle {
                    Text(subtitle).font(StrandFont.subhead).foregroundStyle(subtitleColor)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
    }
}

extension ScreenScaffold where Trailing == EmptyView {

    init(title: LocalizedStringKey?, subtitle: LocalizedStringKey? = nil,
         onRefresh: (() async -> Void)? = nil, lazy: Bool = false, topBackground: AnyView? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, onRefresh: onRefresh, lazy: lazy,
                  topBackground: topBackground, trailing: { EmptyView() }, content: content)
    }
}

private struct RefreshableIfNeeded: ViewModifier {
    let onRefresh: (() async -> Void)?
    func body(content: Content) -> some View {
        if let onRefresh {
            content.refreshable {
                await onRefresh()

                StrandHaptic.selection.play()
            }
        } else {
            content
        }
    }
}

func relativeAgo(_ epochSeconds: TimeInterval,
                 now: TimeInterval = Date().timeIntervalSince1970) -> String {
    let d = max(0, Int(now - epochSeconds))
    switch d {
    case ..<60:     return String(localized: "just now")
    case ..<3600:   return String(localized: "\(d / 60) min ago")
    case ..<86_400: return String(localized: "\(d / 3600) h ago")
    default:        return String(localized: "\(d / 86_400) d ago")
    }
}

private let screenScaffoldTopAnchorID = "screenScaffold.top"

private struct ScrollToTopSignalKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

extension EnvironmentValues {
    var scrollToTopSignal: Int {
        get { self[ScrollToTopSignalKey.self] }
        set { self[ScrollToTopSignalKey.self] = newValue }
    }
}

struct ComingSoon: View {

    enum Presentation { case inline, spacious }

    let what: LocalizedStringKey
    var symbol: String = "sparkles"

    var title: LocalizedStringKey = "Coming together"

    var loading: Bool = false
    var presentation: Presentation = .inline

    var action: (label: LocalizedStringKey, run: () -> Void)?

    static func loading(_ what: LocalizedStringKey,
                        title: LocalizedStringKey,
                        symbol: String = "sparkles") -> ComingSoon {
        ComingSoon(what: what, symbol: symbol, title: title, loading: true)
    }

    var body: some View {
        switch presentation {
        case .inline:   inlineBody
        case .spacious: spaciousBody
        }
    }

    @ViewBuilder
    private var inlineBody: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                if loading {

                    StatePill(title, tone: .accent, pulsing: true)
                } else {
                    Text(title)
                        .font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                }
                Text(what)
                    .font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                actionButton
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .frostedCardSurface()
    }

    @ViewBuilder
    private var spaciousBody: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 40)
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(StrandPalette.textTertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
            Text(what)
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            actionButton
            Spacer(minLength: 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 32)
    }

    @ViewBuilder
    private var actionButton: some View {
        if let action, !loading {
            Button(action.label, action: action.run)
                .buttonStyle(NoopButtonStyle(.secondary))
                .padding(.top, 2)
        }
    }
}
