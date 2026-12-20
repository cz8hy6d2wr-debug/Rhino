#if os(iOS)
import SwiftUI
import StrandFitness

enum NoopChestPreview {

    static func rarities(for tier: RewardChest.Tier) -> [RewardChest.Tier] {
        RewardChest.Tier.allCases.filter { ChestRoll.weights[tier.rawValue][$0.rawValue] > 0 }
    }

    @MainActor static func left(for tier: RewardChest.Tier, owned: Set<String>) -> [(title: String, count: Int)] {
        let can = Set(rarities(for: tier))
        let flames = NoopFlameSkin.catalog.filter { can.contains($0.rarity) && !owned.contains($0.id) }.count
        var out: [(String, Int)] = flames > 0 ? [(String(localized: "Flames"), flames)] : []
        for kind in NoopCollectible.Kind.allCases {
            let n = NoopCollectible.inChests.filter { $0.kind == kind && can.contains($0.rarity) && !owned.contains($0.id) }.count
            if n > 0 { out.append((kind.title.noopLocalized, n)) }
        }
        return out
    }
}

struct NoopChestPreviewSheet: View {
    let tier: RewardChest.Tier
    let target: Int
    let done: Int

    @ObservedObject private var store = NoopGoalsStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let left = NoopChestPreview.left(for: tier, owned: Set(store.owned))
        let daysLeft = max(0, target - done)
        VStack(spacing: NoopSpace.m) {
            NoopChestArt(tier: tier, size: 96)
                .frame(height: 96)
                .padding(.top, NoopSpace.l)
            VStack(spacing: 6) {
                Text("\(tier.label) chest")
                    .font(NoopHTMLFont.outfit(NoopType.title3)).tracking(-0.4).foregroundStyle(NoopHTMLColor.ink)
                Text(daysLeft == 0 ? String(localized: "Yours today")
                     : daysLeft == 1 ? String(localized: "Day \(target) · 1 day to go")
                     : String(localized: "Day \(target) · \(daysLeft) days to go"))
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("It can hold")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(0.8).textCase(.uppercase)
                    .foregroundStyle(NoopHTMLColor.muted)
                    .padding(.bottom, 6)

                let freeze = (store.streak?.freezesBanked ?? 0) < ChestRoll.freezeCap || left.isEmpty
                if freeze { row(String(localized: "A streak freeze"), detail: nil) }
                ForEach(Array(left.enumerated()), id: \.element.title) { i, kind in
                    if freeze || i > 0 { Divider().overlay(NoopHTMLColor.border) }
                    row(kind.title, detail: kind.count == 1 ? String(localized: "1 you don't have") : String(localized: "\(kind.count) you don't have"))
                }
            }
            .padding(NoopSpace.m)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            Text(rarityLine)
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            NoopActionButton(title: "Keep going", variant: .secondary, size: .medium) { dismiss() }
        }
        .padding(.horizontal, NoopSpace.l).padding(.bottom, NoopSpace.m)
    }

    private func row(_ title: String, detail: String?) -> some View {
        HStack {
            Text(title).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            Spacer(minLength: 8)
            if let detail {
                Text(detail).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
            }
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    private var rarityLine: String {
        let names = NoopChestPreview.rarities(for: tier).map { $0.label.lowercased() }
        return String(localized: "Draws from \(names.formatted(.list(type: .or))) finds. Nothing you already have.")
    }
}
#endif
