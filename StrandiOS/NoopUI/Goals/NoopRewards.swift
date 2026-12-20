#if os(iOS)
import SwiftUI
import StrandFitness

struct NoopFlameSkin: Identifiable, Equatable {
    let id: String
    let name: String
    let rarity: RewardChest.Tier

    let outer: [Color]
    let glow: Color
    let core: [Color]

    var item: RewardItem { RewardItem(id: id, rarity: rarity) }

    var line: String {
        switch id {
        case "sunset": String(localized: "Lit by those who train at the end of a long day. Proof the day is not over until you say so.")
        case "citrus": String(localized: "Sharp and bright, the flame of the early hour, before the excuses wake up.")
        case "ocean": String(localized: "Steady as the tide. It comes to keepers who return the same way, day after day.")
        case "jade": String(localized: "Calm, and very hard to break. The keepers said it takes root after a month without a gap.")
        case "rose": String(localized: "Soft colour, hard habit. The flame of keepers who are kind to themselves and go on anyway.")
        case "ice": String(localized: "It burns cold and never flickers. For those who no longer wait to feel like it.")
        case "gold": String(localized: "The promise kept. Carried by the ones who never miss.")
        case "aurora": String(localized: "Rare light. Those who see it were already someone new when it found them.")
        case "void": String(localized: "The last flame of the legend. It burns where nothing else does, and no two keepers agree on how it is found.")
        default: "The first fire. Every keeper's story starts here."
        }
    }

    static let legend = "Long before anyone counted steps, people kept a fire. Leave it one night and it went cold; tend it every day and it grew. The old keepers said a fire tended long enough changes colour, taking on something of the one who keeps it. Ten colours are told of. Ember is where everyone starts. The rest are found along the way, in chests earned by keeping your word. None can be bought."

    static let ember = NoopFlameSkin(id: "ember", name: "Ember", rarity: .common,
                                     outer: [Color(hex: 0xFFD27A), NoopHTMLColor.warm, NoopHTMLColor.amber],
                                     glow: NoopHTMLColor.amber, core: [Color(hex: 0xFFF3D6), Color(hex: 0xFFD27A)])

    static let catalog: [NoopFlameSkin] = [
        NoopFlameSkin(id: "sunset", name: "Sunset", rarity: .common,
                      outer: [Color(hex: 0xFFC1A1), Color(hex: 0xFF7A59), Color(hex: 0xE0445A)],
                      glow: Color(hex: 0xFF7A59), core: [Color(hex: 0xFFF0E6), Color(hex: 0xFFC1A1)]),
        NoopFlameSkin(id: "citrus", name: "Citrus", rarity: .common,
                      outer: [Color(hex: 0xF4FF9A), Color(hex: 0xD4F04A), Color(hex: 0x8DBF2A)],
                      glow: Color(hex: 0xD4F04A), core: [Color(hex: 0xFCFFE6), Color(hex: 0xF4FF9A)]),
        NoopFlameSkin(id: "ocean", name: "Ocean", rarity: .rare,
                      outer: [Color(hex: 0x9FE7FF), Color(hex: 0x3BB4F2), Color(hex: 0x1F6FD1)],
                      glow: Color(hex: 0x3BB4F2), core: [Color(hex: 0xF0FBFF), Color(hex: 0x9FE7FF)]),
        NoopFlameSkin(id: "jade", name: "Jade", rarity: .rare,
                      outer: [Color(hex: 0xA8F5CF), Color(hex: 0x34C98A), Color(hex: 0x138A5E)],
                      glow: Color(hex: 0x34C98A), core: [Color(hex: 0xEFFFF7), Color(hex: 0xA8F5CF)]),
        NoopFlameSkin(id: "rose", name: "Rose", rarity: .rare,
                      outer: [Color(hex: 0xFFD1DC), Color(hex: 0xF07A9A), Color(hex: 0xC2456A)],
                      glow: Color(hex: 0xF07A9A), core: [Color(hex: 0xFFF2F5), Color(hex: 0xFFD1DC)]),
        NoopFlameSkin(id: "ice", name: "Ice", rarity: .epic,
                      outer: [Color.white, Color(hex: 0xBFE9FF), Color(hex: 0x7CC4F0)],
                      glow: Color(hex: 0xBFE9FF), core: [Color.white, Color(hex: 0xE6F7FF)]),
        NoopFlameSkin(id: "gold", name: "Gold", rarity: .epic,
                      outer: [Color(hex: 0xFFF1B8), Color(hex: 0xE9C15A), Color(hex: 0xB8862B)],
                      glow: Color(hex: 0xE9C15A), core: [Color(hex: 0xFFFBEA), Color(hex: 0xFFF1B8)]),
        NoopFlameSkin(id: "aurora", name: "Aurora", rarity: .legendary,
                      outer: [Color(hex: 0x7CF5D8), Color(hex: 0x5AA9F5), Color(hex: 0xB678F0)],
                      glow: Color(hex: 0x5AA9F5), core: [Color.white, Color(hex: 0xC9FFF1)]),
        NoopFlameSkin(id: "void", name: "Void", rarity: .legendary,
                      outer: [Color(hex: 0xE8E6FF), Color(hex: 0x6B6BFF), Color(hex: 0x2A2A55)],
                      glow: Color(hex: 0x6B6BFF), core: [Color.white, Color(hex: 0xE8E6FF)]),
    ]

    static func named(_ id: String?) -> NoopFlameSkin {
        catalog.first { $0.id == id } ?? .ember
    }

    static let storageKey = "noop.flame.skin"
}

extension RewardChest.Tier {
    var label: String {
        switch self {
        case .common: "Common"
        case .rare: "Rare"
        case .epic: "Epic"
        case .legendary: "Legendary"
        }
    }

    var stage: String {
        switch self {
        case .common: "Kindling"
        case .rare: "The Road"
        case .epic: "The Summit"
        case .legendary: "Beyond"
        }
    }

    var stageLine: String {
        switch self {
        case .common: "Flames of the first steps."
        case .rare: "Flames of those who kept going."
        case .epic: "Flames of the few who never miss."
        case .legendary: "Told of, rarely seen."
        }
    }

    var color: Color {
        switch self {
        case .common: Color(hex: 0xC9A26B)
        case .rare: Color(hex: 0x8FC3EA)
        case .epic: NoopHTMLColor.gold
        case .legendary: Color(hex: 0x7CF5D8)
        }
    }
}

struct NoopRewardsSheet: View {
    @ObservedObject private var store = NoopGoalsStore.shared
    @AppStorage(NoopFlameSkin.storageKey) private var skinId = NoopFlameSkin.ember.id
    @State private var opening: RewardChest?

    @Namespace private var zoom

    private var skins: [NoopFlameSkin] { [.ember] + NoopFlameSkin.catalog }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.xl) {
                Text("Rewards").font(NoopHTMLFont.outfit(NoopType.title2)).tracking(-0.6).foregroundStyle(NoopHTMLColor.ink)

                if !store.unopened.isEmpty {
                    section("To open") {
                        ScrollView(.horizontal) {
                            HStack(alignment: .top, spacing: NoopSpace.s) {
                                ForEach(store.unopened) { c in
                                    Button { opening = c } label: {
                                        VStack(spacing: 8) {
                                            NoopChestArt(tier: c.tier, size: 80).frame(height: 76)
                                            Text(c.tier.label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                                .foregroundStyle(c.tier.color)
                                            Text(c.reason.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy)
                                                .lineLimit(2).multilineTextAlignment(.center)
                                        }
                                        .padding(.vertical, NoopSpace.s)
                                        .frame(width: 112)
                                        .frame(maxHeight: .infinity, alignment: .top)
                                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .zoomSource(id: "chest-\(c.id)", namespace: zoom)
                                    .accessibilityLabel("Open \(c.tier.label) chest, \(c.reason)")
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .scrollIndicators(.hidden)
                        .scrollClipDisabled()
                    }
                }

                section("Streak freezes") {
                    HStack(spacing: NoopSpace.m) {
                        Image(systemName: "snowflake").font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueLight)
                            .frame(width: 48, height: 48)
                            .background(NoopHTMLColor.blueLight.opacity(0.14), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            let n = store.streak?.freezesBanked ?? 0
                            Text(n == 0 ? String(localized: "None held") : n == 1 ? String(localized: "1 held") : String(localized: "\(n) held"))
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Text("Won from chests, up to \(ChestRoll.freezeCap). Each holds a missed day once this month's free one is used.")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(NoopSpace.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                }

                section(String(localized: "The ten flames · \(store.ownedFlames + 1) of \(skins.count) kept")) {
                    VStack(alignment: .leading, spacing: NoopSpace.l) {
                        Text(NoopFlameSkin.legend.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        yourFlame
                        ForEach(RewardChest.Tier.allCases, id: \.self) { tier in
                            let group = skins.filter { $0.rarity == tier }
                            VStack(alignment: .leading, spacing: NoopSpace.s) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(tier.stage.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                        .foregroundStyle(tier.color)
                                    Text(tier.stageLine.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                                }
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NoopSpace.s), count: 3), spacing: NoopSpace.s) {
                                    ForEach(group) { skin in skinTile(skin) }
                                }
                            }
                        }
                    }
                }

                NoopCollectionSections()
            }
            .padding(NoopSpace.l)
        }
        .scrollIndicators(.hidden)
        .fullScreenCover(item: $opening) { c in
            NoopChestOpenView(chest: c) { opening = nil }
                .zoomDestination(id: "chest-\(c.id)", namespace: zoom)
        }
    }

    private var yourFlame: some View {
        let skin = NoopFlameSkin.named(skinId)
        return HStack(alignment: .center, spacing: NoopSpace.m) {
            NoopStreakFlame(count: 1, size: 72, skin: skin)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(skin.rarity.stage) · \((skin == .ember ? "Starter" : skin.rarity.label).noopLocalized)").textCase(.uppercase).noopCapsTracking(1.2)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(skin.rarity.color)
                Text("\(skin.name) flame").font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Text(skin.line.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(skin.glow.opacity(0.5), lineWidth: 1))
        .noopAnimation(NoopMotion.reveal, value: skinId)
        .accessibilityElement(children: .combine)
    }

    private func skinTile(_ skin: NoopFlameSkin) -> some View {
        let have = skin.id == NoopFlameSkin.ember.id || store.owned.contains(skin.id)
        let on = skinId == skin.id
        return Button {
            guard have, !on else { return }
            skinId = skin.id
            NoopHaptics.play(.settle)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if have {
                        NoopStreakFlame(count: 1, size: 48, skin: skin)
                    } else {
                        Image(systemName: "flame.fill").font(.system(size: 40)).foregroundStyle(Color.white.opacity(0.07))
                        Image(systemName: "questionmark").font(.system(size: 14, weight: .bold)).foregroundStyle(NoopHTMLColor.muted)
                            .offset(y: 6)
                    }
                }
                .frame(height: 66)
                Text(have ? skin.name : "Not yet found").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(have ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                Text(skin == .ember ? "Starter" : skin.rarity.label).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                    .foregroundStyle(skin.rarity.color.opacity(have ? 1 : 0.5))
            }
            .frame(maxWidth: .infinity).padding(.vertical, NoopSpace.s)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(on ? skin.glow : NoopHTMLColor.border, lineWidth: on ? 1.5 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(have ? "\(skin.name) flame\(on ? ", in use" : "")" : "\(skin.rarity.label) flame, not found yet")
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionLabel(title)
            content()
        }
    }
}

struct NoopRewardsRow: View {
    @ObservedObject private var store = NoopGoalsStore.shared
    let action: () -> Void

    var body: some View {
        let freezes = store.streak?.freezesBanked ?? 0
        HStack(spacing: 12) {
            NoopChestArt(tier: .common, size: 38)
                .frame(width: 44, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Rewards")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("\(freezes == 1 ? "1 freeze" : "\(freezes) freezes") held · \(store.ownedFlames + 1) of \(NoopFlameSkin.catalog.count + 1) flames kept")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
            Spacer(minLength: 6)
            NoopChevron()
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .noopPressableCard(action)
        .accessibilityHint("Opens Rewards")
    }
}
#endif
