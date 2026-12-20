#if os(iOS)
import SwiftUI
import StrandDesign
import RiveRuntime
import StrandFitness

@MainActor
final class NoopRiveChest {
    enum Kind: Equatable {

        case lootBox

        case chest

        case quest

        init(_ tier: RewardChest.Tier) {
            self = tier >= .epic ? .quest : tier == .rare ? .chest : .lootBox
        }

        var holds: Bool { self == .quest }
    }

    static let holdSeconds = 3.0

    let kind: Kind
    let model: RiveViewModel
    private var instance: RiveDataBindingViewModel.Instance?
    private var openedListener: UUID?

    var onOpened: (() -> Void)?

    init(chest: RewardChest) {
        let tier = chest.tier
        kind = Kind(tier)
        switch kind {
        case .lootBox:
            model = RiveViewModel(fileName: "chest_common", stateMachineName: "State Machine 1", fit: .cover)
        case .chest:
            model = RiveViewModel(fileName: "chest_rare", stateMachineName: "State Machine 1", fit: .cover)
        case .quest:
            model = RiveViewModel(fileName: "chest_quest", stateMachineName: "State Machine 1", fit: .cover,
                                  artboardName: "Page")
            let setting = Self.nextSetting
            model.riveModel?.enableAutoBind { [weak self] instance in
                MainActor.assumeIsolated { self?.bound(instance, setting: setting) }
            }
        }
    }

    private static let settings = ["bgJungle", "bgEgypt", "bgCrypt"]

    private static let openedKey = "noop.chest.scenesOpened"

    private static var nextSetting: String {
        settings[UserDefaults.standard.integer(forKey: openedKey) % settings.count]
    }

    private func bound(_ instance: RiveDataBindingViewModel.Instance, setting: String) {
        self.instance = instance
        instance.enumProperty(fromPath: "propertyOfBackgroundImage/enumProperty")?.value = setting
        openedListener = instance.booleanProperty(fromPath: "propertyOfSafeAnim/openLid")?.addListener { [weak self] open in
            guard open else { return }
            MainActor.assumeIsolated {
                guard let self, self.onOpened != nil else { return }
                UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.openedKey) + 1, forKey: Self.openedKey)
                self.onOpened?()
                self.onOpened = nil
            }
        }
    }

    func open() {
        switch kind {
        case .lootBox: model.setInput("IsChestOpened", value: true)
        case .chest: model.triggerInput("Open_Pushed")
        case .quest: break
        }
    }

    func hold(_ down: Bool) {
        instance?.booleanProperty(fromPath: "propertyOfSafeAnim/longPress")?.value = down
    }
}

struct NoopRiveChestView: View {
    let chest: NoopRiveChest

    var body: some View {
        chest.model.view()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct NoopRiveGift: View {
    @State private var model = RiveViewModel(fileName: "gift_waiting", stateMachineName: "State Machine 1", fit: .cover)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    static let bounce: Duration = .seconds(4)

    var body: some View {
        let still = motion.poseStill(reduceMotion)
        model.view()

            .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 0, endRadius: 24))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: still) {
                guard !still else { model.pause(); return }
                model.play()
                try? await Task.sleep(for: Self.bounce)
                if !Task.isCancelled { model.pause() }
            }
            .onDisappear { model.pause() }
    }
}
#endif
