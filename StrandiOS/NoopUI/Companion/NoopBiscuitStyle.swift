#if os(iOS)
import Biscuit
import StrandFitness
import SwiftUI

enum NoopBiscuitCoat: Hashable {
    case recovery
    case preset(Int)
    case earned(NoopBiscuitEarnedCoat)
    case seasonal
    case custom(UInt32)

    var key: String {
        switch self {
        case .recovery: "recovery"
        case .preset(let i): "preset:\(i)"
        case .earned(let coat): "earned:\(coat.rawValue)"
        case .seasonal: "seasonal"
        case .custom(let hex): "custom:" + String(hex, radix: 16, uppercase: true)
        }
    }

    init?(key: String) {
        let parts = key.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "recovery": self = .recovery
        case "seasonal": self = .seasonal
        case "preset": guard let i = parts.last.flatMap(Int.init), NoopBiscuitStyle.presets.indices.contains(i) else { return nil }; self = .preset(i)
        case "earned": guard let coat = parts.last.flatMap(NoopBiscuitEarnedCoat.init(rawValue:)) else { return nil }; self = .earned(coat)
        case "custom": guard let hex = parts.last.flatMap({ UInt32($0, radix: 16) }) else { return nil }; self = .custom(hex)
        default: return nil
        }
    }
}

enum NoopBiscuitEarnedCoat: String, CaseIterable {
    case toasted, ember, gold, aurora

    var title: String { rawValue.capitalized }
    var color: BiscuitColor {
        switch self {
        case .toasted: .toasted
        case .ember: BiscuitColor(hex: 0xD9603A)
        case .gold: BiscuitColor(hex: 0xC9962A)
        case .aurora: BiscuitColor(hex: 0x3B8FA8)
        }
    }

    var how: String {
        switch self {
        case .toasted: "Poke Biscuit 500 times."
        case .ember: "Keep a 30-day streak."
        case .gold: "Keep a 100-day streak."
        case .aurora: "Keep a 365-day streak."
        }
    }
    @MainActor var unlocked: Bool {
        let longest = NoopGoalsStore.shared.streak?.longest ?? 0
        switch self {
        case .toasted: return NoopBiscuitPokes.shared.toastedUnlocked
        case .ember: return longest >= 30
        case .gold: return longest >= 100
        case .aurora: return longest >= 365
        }
    }
}

enum NoopBiscuitHaptics: String, CaseIterable { case on, soft, off }

enum NoopBiscuitAutoOutfit: String, CaseIterable {
    case nightcap, crown, coach, glasses
    var title: String {
        switch self {
        case .nightcap: "Nightcap at bedtime"
        case .crown: "Crown on a streak milestone"
        case .coach: "Coach gear during a session"
        case .glasses: "Glasses while Svea reads"
        }
    }
}

@MainActor
final class NoopBiscuitStyle: ObservableObject {
    static let shared = NoopBiscuitStyle()
    private static let prefix = "noop.biscuit.style."
    private let defaults = UserDefaults.standard

    static let defaultName = "Biscuit"
    static let nameLimit = 14

    static let presets: [(name: String, color: BiscuitColor)] = [
        (String(localized: "Mint"), BiscuitColor(hex: 0x26A68F)), (String(localized: "Leaf"), BiscuitColor(hex: 0x3E9F62)),
        ("Sky", BiscuitColor(hex: 0x3A86C8)), ("Lilac", BiscuitColor(hex: 0x8A6BD0)),
        ("Berry", BiscuitColor(hex: 0xC9507A)), ("Peach", BiscuitColor(hex: 0xD97E52)),
        ("Honey", BiscuitColor(hex: 0xC48F2A)), ("Slate", BiscuitColor(hex: 0x587687)),
        ("Cocoa", BiscuitColor(hex: 0x86583F)),

        ("Dusk", BiscuitColor(hex: 0x5A67B4))
    ]

    @Published private(set) var revision = 0

    @Published var name: String { didSet { save("name", cleanName) } }
    @Published var coat: NoopBiscuitCoat { didSet { save("coat", coat.key) } }
    @Published var glowShowsRecovery: Bool { didSet { save("glow", glowShowsRecovery) } }
    @Published var alwaysWear: BiscuitOutfit? { didSet { save("always", alwaysWear?.rawValue ?? "") } }
    @Published var autoOff: Set<NoopBiscuitAutoOutfit> { didSet { save("autoOff", autoOff.map(\.rawValue).sorted().joined(separator: ",")) } }
    @Published var temper: BiscuitTemper { didSet { save("temper", temper.rawValue) } }
    @Published var liveliness: BiscuitLiveliness { didSet { save("liveliness", liveliness.rawValue) } }
    @Published var haptics: NoopBiscuitHaptics { didSet { save("haptics", haptics.rawValue) } }
    @Published var talk: NoopBiscuitTalkLevel { didSet { save("talk", talk.rawValue) } }
    @Published var eyes: BiscuitEyeStyle { didSet { save("eyes", eyes.rawValue) } }

    private init() {
        let d = UserDefaults.standard, p = Self.prefix
        name = d.string(forKey: p + "name") ?? Self.defaultName

        coat = d.string(forKey: p + "coat").flatMap(NoopBiscuitCoat.init(key:))
            ?? (d.bool(forKey: "noop.biscuit.toasted") ? .earned(.toasted) : .recovery)
        glowShowsRecovery = d.object(forKey: p + "glow") as? Bool ?? true
        alwaysWear = d.string(forKey: p + "always").flatMap(BiscuitOutfit.init(rawValue:))
        autoOff = Set((d.string(forKey: p + "autoOff") ?? "").split(separator: ",").compactMap { NoopBiscuitAutoOutfit(rawValue: String($0)) })
        temper = d.string(forKey: p + "temper").flatMap(BiscuitTemper.init(rawValue:)) ?? .usual
        liveliness = d.string(forKey: p + "liveliness").flatMap(BiscuitLiveliness.init(rawValue:)) ?? .usual
        haptics = d.string(forKey: p + "haptics").flatMap(NoopBiscuitHaptics.init(rawValue:)) ?? .on
        talk = d.string(forKey: p + "talk").flatMap(NoopBiscuitTalkLevel.init(rawValue:)) ?? .usual
        eyes = d.string(forKey: p + "eyes").flatMap(BiscuitEyeStyle.init(rawValue:)) ?? .biscuit
    }

    private func save(_ key: String, _ value: Any) {
        defaults.set(value, forKey: Self.prefix + key)
        revision &+= 1
    }

    var cleanName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultName : String(trimmed.prefix(Self.nameLimit))
    }

    func coatColor(recovery: Double?, on date: Date = Date(), calendar: Calendar = .current) -> BiscuitColor {
        switch coat {
        case .recovery: return .recovery(recovery)
        case .preset(let i): return Self.presets[i].color
        case .earned(let earned): return earned.unlocked ? earned.color : .recovery(recovery)
        case .seasonal: return Self.seasonal(on: date, calendar: calendar)?.color ?? .recovery(recovery)
        case .custom(let hex): return Self.readable(BiscuitColor(hex: hex))
        }
    }

    func glowColor(recovery: Double?) -> BiscuitColor {
        glowShowsRecovery && coat != .recovery ? .recovery(recovery) : coatColor(recovery: recovery)
    }

    static func seasonal(on date: Date, calendar: Calendar = .current) -> (name: String, color: BiscuitColor)? {
        switch calendar.component(.month, from: date) {
        case 10: ("Pumpkin", BiscuitColor(hex: 0xD9702A))
        case 12: ("Frost", BiscuitColor(hex: 0x4E93B8))
        default: nil
        }
    }

    static let minimumContrast = 2.0
    private static let eye = BiscuitColor(hex: 0xFBF6EA)

    static func contrast(_ a: BiscuitColor, _ b: BiscuitColor) -> Double {
        func luminance(_ c: BiscuitColor) -> Double {
            func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(c.red) + 0.7152 * lin(c.green) + 0.0722 * lin(c.blue)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func readable(_ color: BiscuitColor) -> BiscuitColor {
        var c = color
        var steps = 0
        while contrast(c, eye) < minimumContrast, steps < 40 {
            c = BiscuitColor(red: c.red * 0.95, green: c.green * 0.95, blue: c.blue * 0.95)
            steps += 1
        }
        return c
    }

    func outfits(_ automatic: Set<BiscuitOutfit>) -> Set<BiscuitOutfit> {
        var out = automatic
        for auto in autoOff {
            switch auto {
            case .nightcap: out.remove(.nightcap)
            case .crown: out.remove(.crown)
            case .coach: out.remove(.coach)
            case .glasses: out.remove(.glasses)
            }
        }
        if let alwaysWear {

            if BiscuitOutfit.hats.contains(alwaysWear) { out.subtract(BiscuitOutfit.hats) }
            out.insert(alwaysWear)
        }
        return out
    }

    func apply(to biscuit: BiscuitController) {
        if biscuit.temper != temper { biscuit.temper = temper }
        if biscuit.liveliness != liveliness { biscuit.liveliness = liveliness }
        if biscuit.eyeStyle != eyes { biscuit.eyeStyle = eyes }
    }

    static func play(_ kind: NoopHaptics.Kind, after delay: TimeInterval = 0) {
        switch shared.haptics {
        case .on: NoopHaptics.play(kind, after: delay)
        case .soft:
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.45)
            }
        case .off: break
        }
    }
}

extension BiscuitColor {
    var hex: UInt32 {
        func channel(_ v: Double) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
        return channel(red) << 16 | channel(green) << 8 | channel(blue)
    }
}

struct NoopBiscuitStylePage: View {
    var navigation: NoopNavigation
    @ObservedObject private var style = NoopBiscuitStyle.shared
    @ObservedObject private var pokes = NoopBiscuitPokes.shared
    @Environment(\.auraDayStore) private var dayStore
    @StateObject private var preview = BiscuitController(mood: .happy)
    @State private var lockedNote: String?
    @State private var customColor = Color(red: 0.24, green: 0.6, blue: 0.75)
    @FocusState private var naming: Bool

    private var recovery: Double? { dayStore?.record.rings.recovery }

    var body: some View {
        NoopUtilityPage(back: "Svea", title: style.cleanName,
                        lead: "Its name, its coat, what it wears and how it behaves. Every choice stays on this phone.",
                        navigation: navigation, fallback: .settingsSvea) {
            BiscuitView(controller: preview)
                .biscuitReactions(preview)
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .padding(.vertical, NoopSpace.s)
                .accessibilityLabel("\(style.cleanName), wearing your choices. Poke it.")

            nameSection
            eyesSection
            coatSection
            outfitSection
            personalitySection
            hapticSection
        }
        .task(id: style.revision) { dressPreview() }
        .onChange(of: pokes.count) { _, _ in dressPreview() }
    }

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionLabel("Name")
            TextField(NoopBiscuitStyle.defaultName, text: $style.name)
                .font(NoopHTMLFont.sans(NoopType.body))
                .foregroundStyle(NoopHTMLColor.ink)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($naming)
                .padding(.horizontal, NoopSpace.s)
                .frame(minHeight: 44)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                .onChange(of: style.name) { _, new in
                    if new.count > NoopBiscuitStyle.nameLimit { style.name = String(new.prefix(NoopBiscuitStyle.nameLimit)) }
                }
                .onSubmit { if style.cleanName != style.name { style.name = style.cleanName } }
            Text("Svea's page, the Lab and your stats use it.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
        }
        .padding(.top, NoopSpace.xs)
    }

    private var coatSection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Coat").padding(.top, NoopSpace.m)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NoopSpace.xs), count: 4), spacing: NoopSpace.s) {
                swatch("Recovery", fill: AnyShapeStyle(AngularGradient(colors: [BiscuitColor.goodRecovery.swiftUI, BiscuitColor.resting.swiftUI, BiscuitColor.lowRecovery.swiftUI, BiscuitColor.goodRecovery.swiftUI], center: .center)),
                       on: style.coat == .recovery) { style.coat = .recovery }
                ForEach(NoopBiscuitStyle.presets.indices, id: \.self) { i in
                    let preset = NoopBiscuitStyle.presets[i]
                    swatch(preset.name, fill: AnyShapeStyle(preset.color.swiftUI), on: style.coat == .preset(i)) { style.coat = .preset(i) }
                }
                if let season = NoopBiscuitStyle.seasonal(on: Date()) {
                    swatch(season.name, fill: AnyShapeStyle(season.color.swiftUI), on: style.coat == .seasonal) { style.coat = .seasonal }
                } else {
                    swatch("Seasonal", fill: AnyShapeStyle(AngularGradient(colors: [Color(hex: 0xD9702A), Color(hex: 0x4E93B8), Color(hex: 0xD9702A)], center: .center)),
                           on: style.coat == .seasonal) { style.coat = .seasonal }
                }
                ForEach(NoopBiscuitEarnedCoat.allCases, id: \.self) { earned in
                    swatch(earned.title, fill: AnyShapeStyle(earned.color.swiftUI), on: style.coat == .earned(earned),
                           locked: !earned.unlocked) {
                        if earned.unlocked { style.coat = .earned(earned); lockedNote = nil } else { lockedNote = earned.how }
                    }
                }
                customSwatch
            }
            if let note = coatNote {
                Text(note.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            NoopToggleRow(title: "Glow shows today's recovery",
                          subtitle: "The light under it in the tab bar keeps the recovery colour whatever the coat.",
                          isOn: $style.glowShowsRecovery, enabled: style.coat != .recovery)
        }
        .animation(NoopMotion.toggle, value: coatNote)
    }

    private var coatNote: String? {
        if let lockedNote { return lockedNote }
        switch style.coat {
        case .seasonal where NoopBiscuitStyle.seasonal(on: Date()) == nil:
            return "Pumpkin in October and frost in December; the rest of the year it follows your recovery."
        case .custom(let hex) where NoopBiscuitStyle.readable(BiscuitColor(hex: hex)).hex != hex:
            return "Darkened a little so its eyes still show."
        default: return nil
        }
    }

    private var customSwatch: some View {
        let isCustom: Bool = { if case .custom = style.coat { return true } else { return false } }()
        return VStack(spacing: 5) {
            ColorPicker("Custom coat", selection: $customColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 44, height: 44)
                .overlay(Circle().strokeBorder(NoopHTMLColor.ink, lineWidth: isCustom ? 2 : 0).padding(-4))
                .onChange(of: customColor) { _, new in
                    let ui = UIColor(new)
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                    ui.getRed(&r, green: &g, blue: &b, alpha: &a)
                    lockedNote = nil
                    style.coat = .custom(BiscuitColor(red: Double(r), green: Double(g), blue: Double(b)).hex)
                }
            Text("Custom").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(isCustom ? NoopHTMLColor.ink : NoopHTMLColor.copy)
        }
    }

    private func swatch(_ title: String, fill: AnyShapeStyle, on: Bool, locked: Bool = false, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            VStack(spacing: 5) {
                Circle().fill(fill)
                    .frame(width: 44, height: 44)
                    .overlay {
                        if locked {
                            Circle().fill(Color.black.opacity(0.45))
                            Image(systemName: "lock.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        }
                    }
                    .overlay(Circle().strokeBorder(NoopHTMLColor.ink, lineWidth: on ? 2 : 0).padding(-4))
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).lineLimit(1)
                    .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.copy)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(locked ? String(localized: "\(title.noopLocalized), locked") : title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var eyesSection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Eyes").padding(.top, NoopSpace.m)
            NoopTabs(options: BiscuitEyeStyle.allCases.map { ($0.title, $0) }, selection: $style.eyes)
            if style.eyes != .biscuit {
                Text("These eyes blink, look around and smile, but only Biscuit's own eyes change shape with its mood.".noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
    }

    private var outfitSection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Always wears").padding(.top, NoopSpace.m)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NoopSpace.xs) {
                    NoopChip(title: "Nothing extra", isOn: style.alwaysWear == nil) { style.alwaysWear = nil }
                    ForEach(BiscuitOutfit.allCases) { outfit in
                        NoopChip(title: outfit.title, isOn: style.alwaysWear == outfit) { style.alwaysWear = outfit }
                    }
                }
                .padding(.horizontal, 2)
            }
            .scrollClipDisabled()
            NoopSectionLabel("Puts on by itself").padding(.top, NoopSpace.xs)
            ForEach(NoopBiscuitAutoOutfit.allCases, id: \.self) { auto in
                NoopToggleRow(title: auto.title, isOn: Binding(
                    get: { !style.autoOff.contains(auto) },
                    set: { on in if on { style.autoOff.remove(auto) } else { style.autoOff.insert(auto) } }))
            }
        }
    }

    private var personalitySection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Temper").padding(.top, NoopSpace.m)
            NoopTabs(options: [("Patient", BiscuitTemper.patient), ("Usual", .usual), ("Touchy", .touchy)], selection: $style.temper)
            Text(temperLine.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            NoopSectionLabel("Liveliness").padding(.top, NoopSpace.xs)
            NoopTabs(options: [("Calm", BiscuitLiveliness.calm), ("Usual", .usual), ("Lively", .lively)], selection: $style.liveliness)
            Text(livelinessLine.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            NoopSectionLabel("Talks").padding(.top, NoopSpace.xs)
            NoopTabs(options: [("Never", NoopBiscuitTalkLevel.quiet), ("Usual", .usual), ("Chatty", .chatty)], selection: $style.talk)
            Text(talkLine.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
    }

    private var temperLine: String {
        switch style.temper {
        case .patient: "Takes a lot of poking before it rolls its eyes, and gets over it fast."
        case .usual: "Rolls its eyes after a few pokes and sulks if you keep going."
        case .touchy: "Short fuse. Grumpy sooner and for longer."
        }
    }

    private var livelinessLine: String {
        switch style.liveliness {
        case .calm: "Mostly sits and blinks; now and then a yawn or a look around."
        case .usual: "A little something about once a minute while you leave it be."
        case .lively: "Always up to something. Uses a little more battery."
        }
    }

    private var talkLine: String {
        switch style.talk {
        case .quiet: "Never says a word. It still waves and hops."
        case .usual: "Says good morning with your recovery, and nudges you before bedtime."
        case .chatty: "Also tells you when a sync lands and when it lies down for a nap."
        }
    }

    private var hapticSection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Haptics").padding(.top, NoopSpace.m)
            NoopTabs(options: [("On", NoopBiscuitHaptics.on), ("Soft", .soft), ("Off", .off)], selection: $style.haptics)
            Text("For pokes, jumps and landings. The rest of the app keeps its own.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(.bottom, NoopSpace.xl)
    }

    private func dressPreview() {
        preview.bodyColor = style.coatColor(recovery: recovery)
        let wanted = style.outfits([])
        if preview.outfits != wanted { preview.outfits = wanted }
        style.apply(to: preview)
    }
}
#endif
