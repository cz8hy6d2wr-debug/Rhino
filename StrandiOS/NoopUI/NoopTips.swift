import SwiftUI
import TipKit

enum NoopTips {
    static let tabTapped = Tips.Event(id: "noop.tabTapped")
    static let foodTyped = Tips.Event(id: "noop.foodTyped")
    static let memorySaved = Tips.Event(id: "noop.memorySaved")
    static let nutritionOpened = Tips.Event(id: "noop.nutritionOpened")

    static let resetKey = "noop.tips.resetNextLaunch"

    static func configure() {
        if UserDefaults.standard.bool(forKey: resetKey) {
            try? Tips.resetDatastore()
            UserDefaults.standard.set(false, forKey: resetKey)
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--noop-show-tips") { Tips.showAllTipsForTesting() }
        #endif
        try? Tips.configure([.displayFrequency(.daily)])
    }

    static func donate(_ event: Tips.Event<Tips.EmptyDonation>) {
        Task { await event.donate() }
    }

    static let all: [(symbol: String, title: String, message: String)] = [
        ("hand.draw", String(localized: "Slide between tabs"), String(localized: "Press the tab bar and slide your finger along it to move between pages.")),
        ("camera.viewfinder", String(localized: "Scan your food"), String(localized: "Point the camera at a barcode or a nutrition label. With an AI set up, a photo of your plate works too.")),
        ("sparkles", String(localized: "Biscuit memory"), String(localized: "Foods the AI works out are kept, so the next time you type them they log straight away, with no AI.")),
        ("calendar", String(localized: "Look back at any day"), String(localized: "Step back through past days with the arrows next to the title. Every card follows.")),
        ("hand.tap", String(localized: "Make a page yours"), String(localized: "Hold any card to move it, remove it or add others.")),
    ]
}

struct NoopTabBarDragTip: Tip {

    @Parameter(.transient) static var barInView: Bool = true

    var title: Text { Text("Slide between tabs") }
    var message: Text? { Text("Press the bar and slide your finger along it.") }
    var image: Image? { Image(systemName: "hand.draw") }
    var rules: [Rule] {
        [#Rule(NoopTips.tabTapped) { $0.donations.count >= 4 }, #Rule(Self.$barInView) { $0 == true }]
    }
}

struct NoopFoodCameraTip: Tip {
    var title: Text { Text("Scan your food") }
    var message: Text? { Text("A barcode or a nutrition label fills the food in for you.") }
    var image: Image? { Image(systemName: "camera.viewfinder") }
    var rules: [Rule] { [#Rule(NoopTips.foodTyped) { $0.donations.count >= 1 }] }
}

struct NoopBiscuitMemoryTip: Tip {
    var title: Text { Text("Biscuit remembers") }
    var message: Text? { Text("Foods the AI worked out are kept. Type them again and they log straight away, with no AI.") }
    var image: Image? { Image(systemName: "sparkles") }
    var rules: [Rule] { [#Rule(NoopTips.memorySaved) { $0.donations.count >= 1 }] }
}

struct NoopDayStepperTip: Tip {
    var title: Text { Text("Look back at any day") }
    var message: Text? { Text("Every card follows the day you pick.") }
    var image: Image? { Image(systemName: "calendar") }
    var rules: [Rule] { [#Rule(NoopTips.nutritionOpened) { $0.donations.count >= 3 }] }
}

struct NoopTipsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var resetAsked = UserDefaults.standard.bool(forKey: NoopTips.resetKey)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.cardGap) {
                ForEach(NoopTips.all, id: \.title) { tip in
                    HStack(alignment: .top, spacing: NoopSpace.s) {
                        Image(systemName: tip.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueLight)
                            .frame(width: 36, height: 36)
                            .background(NoopHTMLColor.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tip.title.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text(tip.message.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.footnote))
                                .foregroundStyle(NoopHTMLColor.copy)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(NoopSpace.cardPadding)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                }
                NoopActionButton(title: resetAsked ? String(localized: "Tips will show again") : String(localized: "Show tips again"),
                                 systemImage: resetAsked ? "checkmark" : "arrow.counterclockwise",
                                 enabled: !resetAsked) {
                    UserDefaults.standard.set(true, forKey: NoopTips.resetKey)
                    NoopHaptics.play(.save)
                    noopWithAnimation(NoopMotion.pop) { resetAsked = true }
                }
                .padding(.top, NoopSpace.s)
                Text("Tips come back the next time you open Aura, one a day at most, each when it is useful.".noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader { NoopSheetHeader(title: "Tips") { dismiss() } }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
    }
}
