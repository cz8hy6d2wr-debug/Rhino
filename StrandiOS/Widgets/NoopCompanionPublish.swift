import SwiftUI
import WidgetKit
import Biscuit
import StrandFitness

@MainActor
enum NoopCompanionPublish {
    private static let signatureKey = "noop.widget.companion.pictures"

    static func publish(trainedToday: Bool, now: Date = Date()) {
        let store = NoopGoalsStore.shared
        let streak = store.streaksOn ? store.streak : nil
        let previous = WidgetCompanion.load()
        let leg = store.streaksOn ? store.legShown?.0 : nil
        let trained = trainedToday || streak?.todayCover == .trained
        let companion = WidgetCompanion(
            streaksOn: store.streaksOn,
            streakDays: streak?.current ?? 0,
            legStart: leg?.legStart,
            legTarget: leg?.target,
            trainedOn: trained ? now : previous?.trainedOn,
            restOn: streak?.todayCover == .earnedRest ? now : previous?.restOn,
            milestoneOn: trained && StreakChallenge.ladder.contains(streak?.current ?? 0) ? now : previous?.milestoneOn,
            ownsFire: store.owned.contains("widget-fire"),
            ownsRoad: store.owned.contains("widget-road"),
            biscuitOn: NoopAISwitches.biscuitOn)
        let wrote = companion.saveIfChanged()
        let drew = drawPictures(leg: leg)
        if wrote || drew {
            for kind in WidgetCompanion.kinds { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        }
    }

    private static func drawPictures(leg: StreakChallenge?) -> Bool {
        let face = UserDefaults.standard.string(forKey: NoopCollectible.faceKey) ?? ""
        let flame = UserDefaults.standard.string(forKey: NoopFlameSkin.storageKey) ?? NoopFlameSkin.ember.id
        let tier = leg.map { RewardChest.tier(forLeg: $0.legStart, target: $0.target) } ?? .rare
        let eyes = NoopBiscuitStyle.shared.eyes
        let signature = "\(face)|\(flame)|\(tier.rawValue)|\(eyes.rawValue)"
        guard UserDefaults.standard.string(forKey: signatureKey) != signature else { return false }
        let outfits = NoopCollectible.outfit(forFace: face).map { Set([$0]) } ?? []
        for mood in BiscuitMood.allCases where WidgetCompanion.moods.contains(mood.rawValue) {
            write(BiscuitStillView(mood: mood, outfits: outfits, eyes: eyes).frame(width: 160, height: 160), as: mood.rawValue)
        }
        write(NoopTierFlame(skin: NoopFlameSkin.named(flame), size: 130).frame(width: 180, height: 180), as: "flame")
        write(NoopChestArt(tier: tier, size: 120).frame(width: 120, height: 120), as: "chest")
        UserDefaults.standard.set(signature, forKey: signatureKey)
        return true
    }

    private static func write(_ view: some View, as name: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        renderer.isOpaque = false
        guard let url = WidgetCompanion.pictureURL(name), let data = renderer.uiImage?.pngData() else { return }
        try? data.write(to: url, options: .atomic)
    }
}
