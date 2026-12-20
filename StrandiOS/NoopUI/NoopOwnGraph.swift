import SwiftUI
import UIKit
import StrandDesign

struct NoopOwnGraph<Content: View>: View {
    @ViewBuilder var content: () -> Content

    @Environment(\.noopDrawFinished) private var drawFinished
    @Environment(\.noopReturning) private var returning
    @Environment(\.noopPageHidden) private var pageHidden
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var onScreen = true

    var body: some View {
        if drawFinished {
            content()
        } else {
            NoopOwnGraphHost(root: NoopOwnGraphRoot(content: content(), returning: returning,
                                                    hidden: pageHidden || !onScreen,
                                                    locale: locale, typeSize: typeSize))
                .modifier(NoopSlotVisibility(onScreen: $onScreen))
        }
    }
}

private struct NoopOwnGraphRoot<Content: View>: View {
    let content: Content
    let returning: Bool
    let hidden: Bool
    let locale: Locale
    let typeSize: DynamicTypeSize

    var body: some View {
        content
            .environment(\.noopReturning, returning)
            .environment(\.noopPageHidden, hidden)
            .environment(\.locale, locale)
            .environment(\.dynamicTypeSize, typeSize)
    }
}

private struct NoopOwnGraphHost<Root: View>: UIViewControllerRepresentable {
    let root: Root

    func makeUIViewController(context: Context) -> UIHostingController<Root> {
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear

        host.view.isUserInteractionEnabled = false
        host.safeAreaRegions = []
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Root>, context: Context) {
        host.rootView = root
    }
}
