import SwiftUI
import StrandDesign

struct NoopPageSection: Identifiable, Hashable {
    let id: String
    let title: String

    let detail: String
    var removable = true

    var onByDefault = true

    var liveWhileEditing = false

    var half = false
}

@MainActor
final class NoopPageLayout: ObservableObject {
    let page: String
    let catalog: [NoopPageSection]
    @Published private(set) var order: [String]

    @Published private(set) var suggestions: [String] = []

    @Published private(set) var justAdded: String?
    static let showSection = Notification.Name("noop.page.showSection")
    static func anchor(_ id: String) -> String { "noop.section." + id }

    private var orderKey: String { Self.orderKey(page) }
    private var knownKey: String { "noop.layout.\(page).known" }
    private var versionKey: String { "noop.layout.\(page).version" }
    private var resetObserver: NSObjectProtocol?
    private var placedObserver: NSObjectProtocol?
    private var savedObserver: NSObjectProtocol?

    static func orderKey(_ page: String) -> String { "noop.layout.\(page)" }

    static let version = 2

    static let reoffered: [String: [String]] = ["nutrition": ["intake-weight"]]

    init(page: String, catalog: [NoopPageSection]) {
        self.page = page
        self.catalog = catalog
        let defaults = UserDefaults.standard
        let ids = Self.standardOrder(page: page, catalog: catalog)
        if defaults.integer(forKey: "noop.layout.\(page).version") < Self.version {
            defaults.removeObject(forKey: "noop.layout.\(page)")
            defaults.removeObject(forKey: "noop.layout.\(page).known")
            defaults.set(Self.version, forKey: "noop.layout.\(page).version")
        }
        if let saved = defaults.string(forKey: "noop.layout.\(page)") {
            let allIDs = catalog.map(\.id)
            var known = Set((defaults.string(forKey: "noop.layout.\(page).known") ?? saved).split(separator: ",").map(String.init))
            for id in Self.reoffered[page] ?? [] where !defaults.bool(forKey: "noop.layout.\(page).reoffered.\(id)") {
                known.remove(id)
                defaults.set(true, forKey: "noop.layout.\(page).reoffered.\(id)")

                defaults.set(known.sorted().joined(separator: ","), forKey: "noop.layout.\(page).known")
            }
            var result = saved.split(separator: ",").map(String.init).filter { allIDs.contains($0) || Self.isSpacer($0) }

            for (index, section) in catalog.enumerated() where !section.removable && !result.contains(section.id) {
                result.insert(section.id, at: min(index, result.count))
            }
            order = result

            suggestions = ids.filter { !Self.isSpacer($0) && !known.contains($0) && !result.contains($0) }
        } else {
            order = ids
        }
        resetObserver = NotificationCenter.default.addObserver(forName: Self.resetAll, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.useDefault() }
        }

        placedObserver = NotificationCenter.default.addObserver(forName: Self.placed, object: nil, queue: .main) { [weak self] note in
            guard (note.object as? String) == page else { return }
            MainActor.assumeIsolated { self?.reloadPlaced() }
        }

        savedObserver = NotificationCenter.default.addObserver(forName: Self.saved, object: nil, queue: .main) { [weak self] note in
            guard (note.object as? String) == page else { return }
            MainActor.assumeIsolated {
                guard let self, (note.userInfo?["sender"] as? ObjectIdentifier) != ObjectIdentifier(self) else { return }
                self.reloadPlaced()
            }
        }
    }

    static let saved = Notification.Name("noop.layout.saved")

    deinit {
        if let resetObserver { NotificationCenter.default.removeObserver(resetObserver) }
        if let placedObserver { NotificationCenter.default.removeObserver(placedObserver) }
        if let savedObserver { NotificationCenter.default.removeObserver(savedObserver) }
    }

    func section(_ id: String) -> NoopPageSection? { catalog.first { $0.id == id } ?? Self.spacerSection(id) }

    static func withdrawn(_ id: String) -> Bool { !NoopFood.on && foodSections.contains(id) }
    static let foodSections: Set<String> = ["tile-food"]

    var editableOrder: [String] { order.filter { !Self.withdrawn($0) } }

    func saveEdited(_ edited: [String]) {
        var result = edited
        for (index, id) in order.enumerated() where Self.withdrawn(id) && !result.contains(id) {
            result.insert(id, at: min(index, result.count))
        }
        save(result)
    }

    static let spacePrefix = "noop.space."
    static let dividerPrefix = "noop.divider."

    static func isSpacer(_ id: String) -> Bool { id.hasPrefix(spacePrefix) || id.hasPrefix(dividerPrefix) }

    enum SpaceSize: String, CaseIterable {
        case small = "s", medium = "m", large = "l"
        var height: CGFloat { switch self { case .small: 12; case .medium: 28; case .large: 56 } }
        var title: String { switch self { case .small: "Small space"; case .medium: "Space"; case .large: "Large space" } }
    }

    static func spaceSize(_ id: String) -> SpaceSize {
        let rest = id.dropFirst(spacePrefix.count)
        guard rest.count > 2, rest.dropFirst().first == "." else { return .medium }
        return SpaceSize(rawValue: String(rest.prefix(1))) ?? .medium
    }

    static func newSpacerID(divider: Bool, size: SpaceSize = .medium) -> String {
        let n = String(UUID().uuidString.prefix(8)).lowercased()
        return divider ? dividerPrefix + n : spacePrefix + size.rawValue + "." + n
    }

    static func spacerSection(_ id: String) -> NoopPageSection? {
        if id.hasPrefix(spacePrefix) {
            let size = spaceSize(id)
            return NoopPageSection(id: id, title: size.title, detail: String(localized: "A blank gap, \(Int(size.height)) points tall"))
        }
        if id.hasPrefix(dividerPrefix) { return NoopPageSection(id: id, title: "Divider", detail: "A thin line between sections") }
        return nil
    }

    func save(_ newOrder: [String]) {
        order = newOrder

        suggestions.removeAll { newOrder.contains($0) }
        UserDefaults.standard.set(newOrder.joined(separator: ","), forKey: orderKey)

        UserDefaults.standard.set(catalog.map(\.id).filter { !suggestions.contains($0) }.joined(separator: ","), forKey: knownKey)
        UserDefaults.standard.set(Self.version, forKey: versionKey)
        NotificationCenter.default.post(name: Self.saved, object: page, userInfo: ["sender": ObjectIdentifier(self)])
    }

    var defaultOrder: [String] { Self.standardOrder(page: page, catalog: catalog) }

    static let standardOrders: [String: [String]] = [
        "today": ["breathe", "tile-sleep", "tile-effort", "sleep", "water-glass", "day", "experiment", "logged"],
        "trends": ["hero", "markers", "changes", "then-now", "bloodwork", "experiments", "explore"],
        "fitness": ["week", "activity", "tally", "routines", "sports", "heatmap"],
        "nutrition": ["rings", "training", "intake-food", "intake-water", "intake-alcohol", "intake-caffeine", "intake-stacks", "intake-nights", "intake-weight", "intake-detox", "myfoods"]
    ]

    static func standardOrder(page: String, catalog: [NoopPageSection]) -> [String] {
        guard let standard = standardOrders[page] else { return catalog.filter(\.onByDefault).map(\.id) }
        let ids = Set(catalog.map(\.id))
        return standard.filter { ids.contains($0) || isSpacer($0) }
    }

    func acceptSuggestion(_ id: String) {
        UserDefaults.standard.set(true, forKey: offeredKey(id))
        suggestions.removeAll { $0 == id }
        justAdded = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            NotificationCenter.default.post(name: Self.showSection, object: id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.justAdded == id { self?.justAdded = nil }
        }
        reloadPlaced()
        var result = order
        let ids = defaultOrder
        if let index = ids.firstIndex(of: id), !result.contains(id) {
            let before = ids[..<index].last { result.contains($0) }
            let at = before.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(id, at: at)
        } else if !result.contains(id) {

            result.insert(id, at: min(1, result.count))
        }
        save(result)
    }

    func offer(_ id: String) {
        guard !UserDefaults.standard.bool(forKey: offeredKey(id)), !order.contains(id), !suggestions.contains(id),
              catalog.contains(where: { $0.id == id }) else { return }
        suggestions.append(id)
    }

    private func offeredKey(_ id: String) -> String { "noop.layout.\(page).offered.\(id)" }

    func declineSuggestion(_ id: String) {
        UserDefaults.standard.set(true, forKey: offeredKey(id))
        reloadPlaced()
        suggestions.removeAll { $0 == id }
        save(order)
    }

    func useDefault() {
        UserDefaults.standard.removeObject(forKey: orderKey)
        UserDefaults.standard.removeObject(forKey: knownKey)
        suggestions = []
        order = defaultOrder
    }

    static func place(_ id: String, page: String, catalog: [NoopPageSection], after: [String]) {
        let defaults = UserDefaults.standard
        var ids = defaults.string(forKey: orderKey(page)).map { $0.split(separator: ",").map(String.init) }
            ?? standardOrder(page: page, catalog: catalog)
        guard !ids.contains(id) else { return }
        ids.insert(id, at: ids.firstIndex { after.contains($0) }.map { $0 + 1 } ?? 0)
        let knownKey = "noop.layout.\(page).known"
        var known = Set((defaults.string(forKey: knownKey) ?? catalog.map(\.id).joined(separator: ",")).split(separator: ",").map(String.init))
        known.insert(id)
        defaults.set(ids.joined(separator: ","), forKey: orderKey(page))
        defaults.set(known.sorted().joined(separator: ","), forKey: knownKey)
        defaults.set(version, forKey: "noop.layout.\(page).version")
        NotificationCenter.default.post(name: placed, object: page)
    }

    static let placed = Notification.Name("noop.layout.placed")

    private func reloadPlaced() {
        guard let saved = UserDefaults.standard.string(forKey: orderKey) else { return }
        let allIDs = catalog.map(\.id)
        order = saved.split(separator: ",").map(String.init).filter { allIDs.contains($0) || Self.isSpacer($0) }
        suggestions.removeAll { order.contains($0) }
    }

    static let resetAll = Notification.Name("noop.layout.resetAll")

    static func hasArrangement(page: String, catalog: [NoopPageSection]) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: "noop.layout.\(page).version") >= version,
              let saved = defaults.string(forKey: orderKey(page)) else { return false }
        let allIDs = Set(catalog.map(\.id))
        let order = saved.split(separator: ",").map(String.init).filter { allIDs.contains($0) || isSpacer($0) }
        return order != standardOrder(page: page, catalog: catalog)
    }

    static func resetAllToDefault(pages: [String]) {
        for page in pages {
            UserDefaults.standard.removeObject(forKey: orderKey(page))
            UserDefaults.standard.removeObject(forKey: "noop.layout.\(page).known")
        }
        NotificationCenter.default.post(name: resetAll, object: nil)
    }
}

struct NoopPageEditing {
    var active = false
    var draft: [String] = []
    var adding = false

    var saves = 0

    var addBeside: String?

    var incoming: String?
}

struct NoopEditableSections<Section: View>: View {
    @ObservedObject var layout: NoopPageLayout
    @Binding var editing: NoopPageEditing
    var spacing: CGFloat = NoopSpace.cardGap

    var isEmpty: (String) -> Bool = { _ in false }

    var trailing: AnyView? = nil
    @ViewBuilder let section: (String) -> Section

    @State private var dragging: String?
    @State private var dragStartMid: CGPoint = .zero

    @StateObject private var carryMotion = NoopCarryMotion()

    @State private var frameStore = NoopSectionFrames()
    private var frames: [String: CGRect] {
        get { frameStore.rects }
        nonmutating set { frameStore.rects = newValue }
    }

    @Environment(\.dynamicTypeSize) private var rhinoTypeSize
    @State private var carriedHomeMoves = 0

    @State private var screenFrame = NoopFrameBox()

    @State private var wave: NoopSurfaceWave?
    @State private var waveProgress: Double = 0

    @StateObject private var incomingDrag = NoopIncomingDrag()

    @State private var holding: String?

    private var entries: [String] {
        let ids = (editing.active ? editing.draft : layout.order.filter { !isEmpty($0) }).filter { !NoopPageLayout.withdrawn($0) }
        guard editing.active else { return ids }
        var result: [String] = []
        var index = 0
        while index < ids.count {
            let id = ids[index]
            result.append(id)
            if isHalf(id) {
                if index + 1 < ids.count, isHalf(ids[index + 1]) {
                    result.append(ids[index + 1])
                    index += 1
                } else if dragging == nil {
                    result.append(Self.besidePrefix + id)
                }
            }
            index += 1
        }
        return result
    }

    private static var besidePrefix: String { "noop.add-beside." }
    private func isHalf(_ id: String) -> Bool {
        id.hasPrefix(Self.besidePrefix) || (layout.section(id)?.half ?? false)
    }

    @AppStorage(NoopDefaults.lookChoiceKey) private var lookChoice = ""

    @AppStorage(NoopFood.key) private var foodOn = true
    private var offersSuggestions: Bool { !lookChoice.isEmpty || !NoopDefaults.lookChoicePendingAtLaunch }

    var body: some View {
        NoopSectionFlow(spacing: spacing, duo: !editing.active && !rhinoTypeSize.isAccessibilitySize) {

            if !editing.active, offersSuggestions, let id = layout.suggestions.first(where: { !isEmpty($0) && !NoopPageLayout.withdrawn($0) }),
               let info = layout.section(id) {
                suggestionCard(info)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            ForEach(entries, id: \.self) { id in
                Group {
                    if id.hasPrefix(Self.besidePrefix) {
                        addBeside(String(id.dropFirst(Self.besidePrefix.count)))
                    } else if editing.active {
                        editable(id)
                    } else {
                        draw(id)
                            .disabled(holding == id)
                            .allowsHitTesting(holding != id)
                    }
                }
                .layoutValue(key: NoopHalfWidth.self, value: isHalf(id))
                .layoutValue(key: RhinoCard.self, value: !id.hasPrefix("hero"))
                .id(NoopPageLayout.anchor(id))
                .overlay {
                    if layout.justAdded == id {
                        NoopJustAddedGlow().allowsHitTesting(false)
                    }
                }

                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { frames[id] = proxy.frame(in: .named("noop.sections")) }
                            .onChange(of: proxy.frame(in: .named("noop.sections"))) { _, frame in
                                frames[id] = frame
                                if dragging == id { carriedHomeMoves &+= 1 }
                            }
                    }
                }
                .modifier(NoopWaveMotion(wave: wave, id: id, frame: frames[id], progress: waveProgress))

                .modifier(NoopReorderPress(enabled: editing.active && !id.hasPrefix(Self.besidePrefix),
                                           holdSeconds: 0.18) { phase in carry(id, phase) })

                .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    guard !editing.active else { return }
                    NoopHaptics.prepare()
                    NoopHaptics.play(.enterEdit)

                    holding = id
                    DispatchQueue.main.async {
                        editing.draft = layout.editableOrder
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { editing.active = true }
                    }
                }, including: editing.active ? .subviews : .all)

                .zIndex(dragging == id ? 1 : 0)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
            if let trailing, !editing.active { trailing }
            foot.padding(.top, 14)
        }

        .padding(.top, editing.active ? 52 : 0)
        .coordinateSpace(name: "noop.sections")
        .onChange(of: editing.active) { _, active in if !active { holding = nil } }

        .background(NoopIncomingObserver(drag: incomingDrag) { point in
            place(incomingAt: CGPoint(x: point.x - screenFrame.rect.minX, y: point.y - screenFrame.rect.minY))
        })
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screenFrame.rect = $0 }
        .onChange(of: editing.saves) {
            let middle = UIScreen.main.bounds.midY - screenFrame.rect.minY
            send(NoopSurfaceWave(origin: CGRect(x: 0, y: middle, width: screenFrame.rect.width, height: 0)))
        }

        .onReceive(NotificationCenter.default.publisher(for: .noopWelcomeWave)) { _ in
            let middle = UIScreen.main.bounds.midY - screenFrame.rect.minY
            send(NoopSurfaceWave(origin: CGRect(x: 0, y: middle, width: screenFrame.rect.width, height: 0)))
        }

        .onDisappear { if editing.active { editing.active = false } }
        #if DEBUG
        .onAppear {
            if CommandLine.arguments.contains("--noop-edit-page"), !editing.active {
                editing.draft = layout.editableOrder
                editing.active = true
            }
        }
        #endif
        .fullScreenCover(isPresented: $editing.adding, onDismiss: {
            editing.addBeside = nil

            if let id = incomingDrag.landed, let frame = frames[id] {
                send(NoopSurfaceWave(origin: frame, delay: 0.05, source: id))
            }
            incomingDrag.landed = nil
        }) {
            NoopAddSectionSheet(layout: layout, editing: $editing, drag: incomingDrag, isEmpty: isEmpty,
                                section: { id in AnyView(draw(id)) })
        }
    }

    private func suggestionCard(_ info: NoopPageSection) -> some View {
        NoopNoticeCard(tint: NoopHTMLColor.blue, eyebrow: "New on this page", title: info.title, message: info.detail,
                       decline: "Not now", accept: "Add it",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           withAnimation(NoopMotion.reveal) { layout.declineSuggestion(info.id) }
                       },
                       onAccept: {
                           NoopHaptics.play(.add)
                           withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { layout.acceptSuggestion(info.id) }
                       }) {
            Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold))
        }
    }

    @ViewBuilder
    private func draw(_ id: String) -> some View {
        if NoopPageLayout.isSpacer(id) {
            NoopLayoutSpacer(divider: id.hasPrefix(NoopPageLayout.dividerPrefix),
                             height: NoopPageLayout.spaceSize(id).height, editing: editing.active)
        } else {
            section(id)
        }
    }

    @ViewBuilder
    private func editable(_ id: String) -> some View {
        let info = layout.section(id)
        let _ = carriedHomeMoves
        Group {
            if isEmpty(id) {
                NoopSectionPlaceholder(title: info?.title ?? id, detail: info?.detail ?? "")
            } else {
                draw(id).allowsHitTesting(info?.liveWhileEditing ?? false)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())

        .background {
            if dragging == id {
                RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).fill(NoopHTMLColor.canvas)
            }
        }
        .scaleEffect(dragging == id ? 1.06 : 1)

        .opacity(editing.incoming == id ? 0 : dragging == id ? 0.94 : 1)
        .shadow(color: .black.opacity(dragging == id ? 0.55 : 0), radius: 22, y: 12)
        .overlay(alignment: .topLeading) {
            if (info?.removable ?? true) && dragging == nil {
                Button {
                    NoopHaptics.play(.remove)
                    withAnimation(NoopMotion.swap) { editing.draft.removeAll { $0 == id } }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .frame(width: 24, height: 24)
                        .background(Color(hex: 0x3A3F45), in: Circle())
                        .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                        .noopHitTarget()
                }
                .buttonStyle(NoopPlainHitStyle())
                .offset(x: -8, y: -8)
                .accessibilityLabel("Remove \(info?.title ?? id)")
            }
        }

        .modifier(NoopJiggle(active: editing.active && !editing.adding && dragging != id, seed: id.hashValue,
                             amplitude: (layout.section(id)?.half ?? false) ? 1.1 : 0.35))
        .modifier(NoopCarryOffset(motion: carryMotion, active: dragging == id,
                                  base: CGSize(width: dragStartMid.x - (frames[id]?.midX ?? dragStartMid.x),
                                               height: dragStartMid.y - (frames[id]?.midY ?? dragStartMid.y))))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(info?.title ?? id)
        .accessibilityAction(named: "Move up") { move(id, by: -1) }
        .accessibilityAction(named: "Move down") { move(id, by: 1) }
    }

    private func send(_ newWave: NoopSurfaceWave) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            wave = newWave
            waveProgress = 0
        }
        DispatchQueue.main.async {
            withAnimation(.linear(duration: NoopSurfaceWave.duration)) { waveProgress = 1 }
        }
    }

    private func move(_ id: String, by step: Int) {
        guard let from = editing.draft.firstIndex(of: id) else { return }
        let to = from + step
        guard editing.draft.indices.contains(to) else { return }
        withAnimation(NoopMotion.arrive) { editing.draft.swapAt(from, to) }
    }

    private func carry(_ id: String, _ phase: NoopReorderPress.Phase) {
        switch phase {
        case .began:
            if !editing.active {
                NoopHaptics.prepare()
                editing.draft = layout.editableOrder
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { editing.active = true }
            }
            guard editing.draft.contains(id) else { return }
            NoopHaptics.play(.lift)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                dragging = id
                dragStartMid = frames[id].map { CGPoint(x: $0.midX, y: $0.midY) } ?? .zero
                carryMotion.translation = .zero
            }
        case .moved(let delta):
            guard dragging == id else { return }
            carryMotion.translation = delta
            let point = CGPoint(x: dragStartMid.x + delta.width, y: dragStartMid.y + delta.height)
            let others = editing.draft.filter { $0 != id }
            let target = others.filter { Self.isBefore(frames[$0], point) }.count
            if editing.draft.firstIndex(of: id) != target {

                withAnimation(NoopMotion.pop) {
                    var order = others
                    order.insert(id, at: min(target, order.count))
                    editing.draft = order
                }
                NoopHaptics.play(.pass)
            }
        case .ended:
            guard dragging == id else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                dragging = nil
                carryMotion.translation = .zero
            }

            NoopHaptics.play(.land)
            if let landed = frames[id] {
                send(NoopSurfaceWave(origin: landed, delay: 0.12, source: id))
            }
        }
    }

    static func presentGallery(_ editing: Binding<NoopPageEditing>) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { editing.wrappedValue.adding = true }
    }

    private func place(incomingAt point: CGPoint) {
        guard let id = editing.incoming else { return }
        let others = editing.draft.filter { $0 != id }
        let target = others.filter { Self.isBefore(frames[$0], point) }.count
        guard editing.draft.firstIndex(of: id) != target else { return }
        let first = !editing.draft.contains(id)
        withAnimation(NoopMotion.pop) {
            var order = others
            order.insert(id, at: min(target, order.count))
            editing.draft = order
        }
        NoopHaptics.play(first ? .lift : .pass)
    }

    private static func isBefore(_ frame: CGRect?, _ point: CGPoint) -> Bool {
        guard let frame else { return false }
        if point.y > frame.maxY { return true }
        if point.y < frame.minY { return false }
        let full = frame.width > UIScreen.main.bounds.width * 0.66
        return full ? frame.midY < point.y : frame.midX < point.x
    }

    private func addBeside(_ id: String) -> some View {
        Button {
            NoopHaptics.play(.tick)
            editing.addBeside = id
            NoopEditableSections.presentGallery($editing)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                Text("Add").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            }
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: NoopSlotPill.height)
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            .contentShape(Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel("Add a tile beside \(layout.section(id)?.title ?? id)")
    }

    @ViewBuilder
    private var foot: some View {
        if editing.active {
            VStack(spacing: 12) {

                do {
                    Button { editing.addBeside = nil; NoopEditableSections.presentGallery($editing) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                            Text("Add section").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        }
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 92)
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
                NoopActionButton(title: "Reset to default", variant: .plain, size: .small) {
                    NoopHaptics.play(.add)
                    withAnimation(NoopMotion.swap) { editing.draft = layout.defaultOrder }
                }
            }
        } else {

            Button {
                NoopHaptics.prepare()
                NoopHaptics.play(.enterEdit)
                editing.draft = layout.editableOrder
                withAnimation(NoopMotion.swap) { editing.active = true }
            } label: {
                Text("Edit page")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
    }
}

struct NoopHalfWidth: LayoutValueKey {
    static let defaultValue = false
}

private struct RhinoCard: LayoutValueKey { static let defaultValue = false }

struct NoopSectionFlow: Layout {
    var spacing: CGFloat
    var duo: Bool = false

    static let gap: CGFloat = NoopSpace.cardGap

    static func halfWidth(of width: CGFloat) -> CGFloat { max(0, (width - gap) / 2) }

    private struct Row { var members: [Int]; var half: Bool }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var index = 0
        while index < subviews.count {
            if duo && width >= 720 && subviews[index][RhinoCard.self] {
                let w = Self.halfWidth(of: width)
                func fits(_ i: Int) -> Bool {
                    guard i < subviews.count, subviews[i][RhinoCard.self] else { return false }
                    let size = subviews[i].sizeThatFits(ProposedViewSize(width: w, height: nil))
                    return size.width <= w + 0.5 && size.height > 0
                }
                let pair = fits(index) && fits(index + 1)
                rows.append(Row(members: pair ? [index, index + 1] : [index], half: pair))
                index += pair ? 2 : 1
            } else if subviews[index][NoopHalfWidth.self] {
                if index + 1 < subviews.count, subviews[index + 1][NoopHalfWidth.self] {
                    rows.append(Row(members: [index, index + 1], half: true))
                    index += 2
                } else {
                    rows.append(Row(members: [index], half: true))
                    index += 1
                }
            } else {
                rows.append(Row(members: [index], half: false))
                index += 1
            }
        }
        return rows
    }

    private func heights(_ rows: [Row], width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        rows.map { row in
            let w = row.half ? Self.halfWidth(of: width) : width

            return row.members.map { member in
                let ideal = subviews[member].sizeThatFits(ProposedViewSize(width: w, height: nil)).height
                return subviews[member].sizeThatFits(ProposedViewSize(width: w, height: ideal)).height
            }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? UIScreen.main.bounds.width - 40
        let rows = rows(subviews, width: width)
        let total = heights(rows, width: width, subviews).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(subviews, width: bounds.width)
        let heights = heights(rows, width: bounds.width, subviews)
        var y = bounds.minY
        for (row, height) in zip(rows, heights) {
            let w = row.half ? Self.halfWidth(of: bounds.width) : bounds.width
            for (slot, member) in row.members.enumerated() {
                var x = bounds.minX + CGFloat(slot) * (w + Self.gap)

                if !row.half {
                    let fitted = subviews[member].sizeThatFits(ProposedViewSize(width: w, height: nil)).width
                    x += max(0, (w - fitted) / 2)
                }
                subviews[member].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                       proposal: ProposedViewSize(width: w, height: height))
            }
            y += height + spacing
        }
    }
}

final class NoopFrameBox {
    var rect: CGRect = .zero
}

final class NoopSectionFrames {
    var rects: [String: CGRect] = [:]
}

private struct NoopWaveMotion: ViewModifier, Animatable {
    var wave: NoopSurfaceWave?
    var id: String
    var frame: CGRect?
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let motion = reduceMotion || progress >= 1 ? nil
            : wave?.motion(of: id, frame: frame, elapsed: progress * NoopSurfaceWave.duration)
        content
            .scaleEffect(motion?.scale ?? 1)
            .offset(y: motion?.dy ?? 0)
    }
}

private struct NoopReorderPress: ViewModifier {
    enum Phase { case began, moved(CGSize), ended }
    var enabled = true
    var holdSeconds: Double = 0.35
    let onChange: (Phase) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), enabled {
            content.gesture(NoopReorderRecognizer(holdSeconds: holdSeconds, onChange: onChange))
        } else {
            content
        }
    }
}

private struct NoopJiggle: ViewModifier {
    let active: Bool
    let seed: Int
    let amplitude: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {

        let rocking = active && !reduceMotion
        NoopAnimatedTimeline(minimumInterval: 1.0 / 60.0, paused: !rocking) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let phase = Double(abs(seed % 1000)) / 1000 * .pi * 2
            content.rotationEffect(.degrees(rocking ? amplitude * sin(t * 2 * .pi * 3.4 + phase) : 0))
        }
    }
}

@available(iOS 18.0, *)
private struct NoopReorderRecognizer: UIGestureRecognizerRepresentable {
    var holdSeconds: Double
    let onChange: (NoopReorderPress.Phase) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = holdSeconds
        press.allowableMovement = 10
        return press
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.onChange = onChange
        recognizer.minimumPressDuration = holdSeconds
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        switch recognizer.state {
        case .began: coordinator.begin(recognizer)
        case .changed: coordinator.move(recognizer)
        default: coordinator.end()
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(onChange: onChange) }

    @MainActor
    final class Coordinator: NSObject {
        var onChange: (NoopReorderPress.Phase) -> Void
        private weak var scrollView: UIScrollView?
        private var startY: CGFloat = 0
        private var startX: CGFloat = 0
        private var startOffset: CGFloat = 0
        private var fingerY: CGFloat = 0
        private var fingerX: CGFloat = 0
        private var link: CADisplayLink?
        private var scrolling = false

        private static let edge: CGFloat = 120
        private static let topClear: CGFloat = 110
        private static let bottomClear: CGFloat = 120
        private static let maxSpeed: CGFloat = 900

        init(onChange: @escaping (NoopReorderPress.Phase) -> Void) { self.onChange = onChange }

        func begin(_ recognizer: UILongPressGestureRecognizer) {
            scrollView = recognizer.view?.window.flatMap { Self.pageScroller(in: $0, at: recognizer.location(in: $0)) }
            fingerY = recognizer.location(in: recognizer.view?.window).y
            fingerX = recognizer.location(in: recognizer.view?.window).x
            startY = fingerY
            startX = fingerX
            startOffset = scrollView?.contentOffset.y ?? 0
            onChange(.began)
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func move(_ recognizer: UILongPressGestureRecognizer) {
            fingerY = recognizer.location(in: recognizer.view?.window).y
            fingerX = recognizer.location(in: recognizer.view?.window).x
            report()
        }

        func end() {
            link?.invalidate()
            link = nil
            scrolling = false
            onChange(.ended)
        }

        private static func pageScroller(in root: UIView, at point: CGPoint) -> UIScrollView? {
            var found: UIScrollView?
            func visit(_ view: UIView) {
                guard !view.isHidden, view.alpha > 0.01 else { return }
                if let scroll = view as? UIScrollView, scroll.isScrollEnabled,
                   scroll.contentSize.height > scroll.bounds.height + 1,
                   scroll.bounds.contains(scroll.convert(point, from: root)) {
                    found = scroll
                }
                view.subviews.forEach(visit)
            }
            visit(root)
            return found
        }

        private func report() {
            let scrolled = (scrollView?.contentOffset.y ?? startOffset) - startOffset
            onChange(.moved(CGSize(width: fingerX - startX, height: fingerY - startY + scrolled)))
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let scrollView, let window = scrollView.window else { return }
            let height = window.bounds.height
            let top = Self.topClear + Self.edge, bottom = height - Self.bottomClear - Self.edge
            var speed: CGFloat = 0
            if fingerY < top { speed = -Self.maxSpeed * min(1, (top - fingerY) / Self.edge) }
            if fingerY > bottom { speed = Self.maxSpeed * min(1, (fingerY - bottom) / Self.edge) }
            let maxOffset = max(-scrollView.adjustedContentInset.top,
                                scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
            let minOffset = -scrollView.adjustedContentInset.top
            let current = scrollView.contentOffset.y
            let next = min(maxOffset, max(minOffset, current + speed * CGFloat(link.targetTimestamp - link.timestamp)))
            let moving = abs(next - current) > 0.5
            if moving != scrolling {

                NoopHaptics.play(moving ? .edge : .tick)
                scrolling = moving
            }
            guard moving else { return }
            scrollView.contentOffset.y = next
            report()
        }
    }
}

private struct NoopSectionPlaceholder: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !title.isEmpty {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
            }
            Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NoopSpace.cardPadding)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

struct NoopSectionPreview<Live: View>: View {
    let page: String
    let id: String
    let detail: String
    let empty: Bool
    @ViewBuilder let live: () -> Live
    @State private var shot: UIImage?

    var body: some View {
        if empty {
            NoopSectionPlaceholder(title: "", detail: detail)
        } else if let picture = shot ?? NoopGalleryShots.image(page: page, id: id) {
            Image(uiImage: picture).resizable().scaledToFit()
                .allowsHitTesting(false).accessibilityHidden(true)
        } else {
            NoopShotFit { live().allowsHitTesting(false) }
                .background(NoopGalleryShotProbe { picture in
                    NoopGalleryShots.save(picture, page: page, id: id)
                    shot = picture
                })
        }
    }
}

enum NoopGalleryShots {
    private static let memory = NSCache<NSString, UIImage>()

    private static var folder: URL {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("gallery-\(build)")
    }

    private static func file(page: String, id: String) -> URL { folder.appendingPathComponent("\(page)-\(id).png") }

    static func image(page: String, id: String) -> UIImage? {
        let key = "\(page)-\(id)" as NSString
        if let cached = memory.object(forKey: key) { return cached }
        guard let picture = UIImage(contentsOfFile: file(page: page, id: id).path) else { return nil }
        memory.setObject(picture, forKey: key)
        return picture
    }

    static func save(_ picture: UIImage, page: String, id: String) {
        memory.setObject(picture, forKey: "\(page)-\(id)" as NSString)
        let fm = FileManager.default
        let here = folder

        if !fm.fileExists(atPath: here.path), let all = try? fm.contentsOfDirectory(at: here.deletingLastPathComponent(), includingPropertiesForKeys: nil) {
            for old in all where old.lastPathComponent.hasPrefix("gallery-") { try? fm.removeItem(at: old) }
        }
        try? fm.createDirectory(at: here, withIntermediateDirectories: true)
        try? picture.pngData()?.write(to: file(page: page, id: id))
    }
}

private struct NoopShotFit<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var height: CGFloat = 0
    private var tallest: CGFloat { 560 }

    var body: some View {
        let scale = height > tallest ? tallest / height : 1
        content()
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .scaleEffect(scale, anchor: .top)
            .frame(height: height > 0 ? height * scale : nil, alignment: .top)
    }
}

private struct NoopGalleryShotProbe: UIViewRepresentable {
    let taken: (UIImage) -> Void
    func makeUIView(context: Context) -> ProbeView { ProbeView(taken: taken) }
    func updateUIView(_ view: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        let taken: (UIImage) -> Void
        private var done = false
        init(taken: @escaping (UIImage) -> Void) { self.taken = taken; super.init(frame: .zero); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError() }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !done else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.shoot() }
        }
        private func shoot() {
            guard !done, let window, bounds.width > 20, bounds.height > 20 else { return }
            let rect = convert(bounds, to: window)

            guard window.bounds.contains(rect.insetBy(dx: 1, dy: 1)) else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.shoot() }
                return
            }
            done = true
            let picture = UIGraphicsImageRenderer(bounds: rect).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            taken(picture)
        }
    }
}

private struct NoopAddSectionSheet<Section: View>: View {
    @ObservedObject var layout: NoopPageLayout
    @Binding var editing: NoopPageEditing
    let drag: NoopIncomingDrag
    let isEmpty: (String) -> Bool
    let section: (String) -> Section
    @Environment(\.dismiss) private var dismiss

    @State private var lifted: NoopPageSection?
    @State private var fingerAt: CGPoint = .zero
    @State private var sheetOrigin: CGPoint = .zero

    @State private var shown = false

    @GestureState private var holding = false

    private func carryOut(_ info: NoopPageSection) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($holding) { _, state, _ in state = true }
            .onChanged { value in
                guard case .second(true, let moving) = value, let moving else { return }
                if lifted == nil {
                    NoopHaptics.play(.lift)
                    editing.addBeside = nil
                    editing.incoming = info.id
                    withAnimation(NoopMotion.snap) { lifted = info }
                }
                fingerAt = moving.location
                drag.point = moving.location
            }
            .onEnded { _ in land() }
    }

    private func carry(_ info: NoopPageSection, _ phase: NoopCarryOutPhase) {
        switch phase {
        case .moved(let point):
            if lifted == nil {
                NoopHaptics.play(.lift)
                editing.addBeside = nil
                editing.incoming = info.id
                withAnimation(NoopMotion.snap) { lifted = info }
            }
            fingerAt = point
            drag.point = point
        case .ended:
            land()
        }
    }

    private func land() {
                guard let info = lifted else { return }
                if !editing.draft.contains(info.id) { editing.draft.append(info.id) }
                drag.landed = info.id
                drag.point = nil
                NoopHaptics.play(.land)

                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    editing.incoming = nil
                    lifted = nil
                    editing.adding = false
                }
    }

    private var missing: [NoopPageSection] { layout.catalog.filter { !editing.draft.contains($0.id) && !NoopPageLayout.withdrawn($0.id) } }
    private var tiles: [NoopPageSection] { missing.filter(\.half) }
    private var sections: [NoopPageSection] { missing.filter { !$0.half } }

    @State private var spacers: [NoopPageSection] =
        NoopPageLayout.SpaceSize.allCases.map { NoopPageLayout.spacerSection(NoopPageLayout.newSpacerID(divider: false, size: $0))! }
        + [NoopPageLayout.spacerSection(NoopPageLayout.newSpacerID(divider: true))!]

    private func add(_ info: NoopPageSection) {
        NoopHaptics.play(.add)
        withAnimation(NoopMotion.swap) {
            if let beside = editing.addBeside, let at = editing.draft.firstIndex(of: beside) {
                editing.draft.insert(info.id, at: at + 1)
            } else if info.id.hasPrefix("hero-") {

                let at = editing.draft.firstIndex { $0.hasPrefix("hero") } ?? 0
                editing.draft.insert(info.id, at: at)
                editing.draft.removeAll { $0 == "hero" }
            } else {
                editing.draft.append(info.id)
            }
        }

        close()
    }

    private func close() {

        withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) { shown = false } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { editing.adding = false }
        }
    }

    var body: some View {

        ZStack(alignment: .bottom) {
            Color.black.opacity(lifted == nil && shown ? 0.4 : 0)
                .ignoresSafeArea()
                .onTapGesture { close() }
            panel
                .offset(y: lifted == nil && shown ? 0 : UIScreen.main.bounds.height)
        }
        .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { shown = true } }
        .overlay(alignment: .topLeading) {
            if let lifted {
                let width = UIScreen.main.bounds.width - 40
                section(lifted.id).allowsHitTesting(false)
                    .frame(width: lifted.half ? NoopSectionFlow.halfWidth(of: width) : width)
                    .scaleEffect(1.06)
                    .shadow(color: .black.opacity(0.55), radius: 22, y: 12)
                    .position(x: fingerAt.x - sheetOrigin.x, y: fingerAt.y - sheetOrigin.y)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { sheetOrigin = $0 }
        .presentationBackground(.clear)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: lifted == nil)
        .onChange(of: holding) { _, down in if !down { land() } }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {

                    if !tiles.isEmpty {
                        if editing.addBeside == nil && !sections.isEmpty { NoopSectionLabel("Tiles") }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: NoopSectionFlow.gap),
                                            GridItem(.flexible(), spacing: NoopSectionFlow.gap)],
                                  alignment: .leading, spacing: 18) {
                            ForEach(tiles) { info in
                                    VStack(alignment: .leading, spacing: 8) {

                                        NoopSectionPreview(page: layout.page, id: info.id, detail: info.detail, empty: isEmpty(info.id)) { section(info.id) }
                                        HStack(spacing: 5) {
                                            Image(systemName: "plus.circle.fill").font(.system(size: 14))
                                            Text(info.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                                .lineLimit(1).minimumScaleFactor(0.8)
                                        }
                                        .foregroundStyle(NoopHTMLColor.inkSoft)
                                        .padding(.leading, 6)
                                    }
                                    .contentShape(Rectangle())
                                    .modifier(NoopGalleryItem(info: info, add: add, fallback: carryOut(info)) { carry(info, $0) })
                                    .accessibilityLabel("Add \(info.title)")
                            }
                        }
                    }
                    if editing.addBeside == nil && !sections.isEmpty {
                        if !tiles.isEmpty { NoopSectionLabel("Sections").padding(.top, 6) }

                        LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(sections) { info in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(info.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                            .foregroundStyle(NoopHTMLColor.ink)
                                        Spacer()
                                        Image(systemName: "plus.circle.fill").font(.system(size: 20))
                                            .foregroundStyle(NoopHTMLColor.inkSoft)
                                    }
                                    NoopSectionPreview(page: layout.page, id: info.id, detail: info.detail, empty: isEmpty(info.id)) { section(info.id) }
                                }
                                .contentShape(Rectangle())
                                .modifier(NoopGalleryItem(info: info, add: add, fallback: carryOut(info)) { carry(info, $0) })
                        }
                        }
                    }
                    if editing.addBeside == nil {
                        NoopSectionLabel("Space and lines").padding(.top, 6)
                        ForEach(spacers) { info in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(info.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                        .foregroundStyle(NoopHTMLColor.ink)
                                    Text(info.detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").font(.system(size: 20))
                                    .foregroundStyle(NoopHTMLColor.inkSoft)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                            .modifier(NoopGalleryItem(info: info, add: add, fallback: carryOut(info)) { carry(info, $0) })
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .noopSheetHeader(top: 18) {
                NoopSheetHeader(title: editing.addBeside == nil ? "Add section" : "Add a tile") { close() }
            }
            .scrollDisabled(lifted != nil)
        }
        .frame(maxWidth: .infinity)
        .background(NoopHTMLColor.canvas,
                    in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous))
        .padding(.top, 58)
        .ignoresSafeArea(edges: .bottom)
    }
}

private struct NoopGalleryItem<Fallback: Gesture>: ViewModifier {
    let info: NoopPageSection
    let add: (NoopPageSection) -> Void
    let fallback: Fallback
    let onCarry: (NoopCarryOutPhase) -> Void

    func body(content: Content) -> some View {
        content
            .onTapGesture { add(info) }
            .modifier(NoopCarryOutPress(fallback: fallback, onChange: onCarry))
            .accessibilityAddTraits(.isButton)
    }
}

private enum NoopCarryOutPhase { case moved(CGPoint), ended }

private struct NoopCarryOutPress<Fallback: Gesture>: ViewModifier {
    let fallback: Fallback
    let onChange: (NoopCarryOutPhase) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(NoopCarryOutRecognizer(onChange: onChange))
        } else {
            content.simultaneousGesture(fallback)
        }
    }
}

@available(iOS 18.0, *)
private struct NoopCarryOutRecognizer: UIGestureRecognizerRepresentable {
    let onChange: (NoopCarryOutPhase) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.35
        press.allowableMovement = 10
        return press
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            onChange(.moved(recognizer.location(in: recognizer.view?.window)))
        case .ended, .cancelled, .failed:
            onChange(.ended)
        default:
            break
        }
    }
}

final class NoopCarryMotion: ObservableObject {
    @Published var translation: CGSize = .zero
}

private struct NoopCarryOffset: ViewModifier {
    @ObservedObject var motion: NoopCarryMotion
    let active: Bool

    let base: CGSize

    func body(content: Content) -> some View {
        content.offset(x: active ? base.width + motion.translation.width : 0,
                       y: active ? base.height + motion.translation.height : 0)
    }
}

final class NoopIncomingDrag: ObservableObject {
    @Published var point: CGPoint?
    var landed: String?
}

private struct NoopIncomingObserver: View {
    @ObservedObject var drag: NoopIncomingDrag
    let moved: (CGPoint) -> Void

    var body: some View {
        Color.clear
            .onChange(of: drag.point) { _, point in if let point { moved(point) } }
    }
}

struct NoopEditBar: ViewModifier {
    @Binding var editing: NoopPageEditing
    let layout: NoopPageLayout

    var settings: (() -> Void)? = nil

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if editing.active {
                HStack {
                    NoopActionButton(title: "Cancel", variant: .secondary, size: .small, fullWidth: false) {
                        NoopHaptics.play(.cancel)
                        withAnimation(NoopMotion.swap) { editing.active = false }
                    }
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: NoopControlSize.small.height / 2, style: .continuous))
                    Spacer()
                    if let settings {
                        Button {
                            layout.saveEdited(editing.draft)
                            withAnimation(NoopMotion.swap) { editing.active = false }
                            editing.saves += 1
                            NoopHaptics.play(.tick)
                            settings()
                        } label: {
                            NoopIconDiscShape(size: .small) {
                                Image(systemName: "gearshape").font(.system(size: NoopControlSize.small.icon, weight: .medium))
                            }
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityLabel("Page settings")
                        .accessibilityHint("Keeps this arrangement and opens the page's settings")
                        Spacer()
                    }
                    NoopActionButton(title: "Save", size: .small, fullWidth: false) {
                        layout.saveEdited(editing.draft)
                        withAnimation(NoopMotion.swap) { editing.active = false }
                        editing.saves += 1
                        NoopHaptics.play(.save)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 14)
                .background {

                    LinearGradient(stops: [.init(color: NoopHTMLColor.canvas, location: 0),
                                           .init(color: NoopHTMLColor.canvas, location: 0.7),
                                           .init(color: NoopHTMLColor.canvas.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .top)
                }
                .safeAreaPadding(.top, NoopWindow.statusInset)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }
}

extension View {
    func noopEditBar(_ editing: Binding<NoopPageEditing>, layout: NoopPageLayout,
                     settings: (() -> Void)? = nil) -> some View {
        modifier(NoopEditBar(editing: editing, layout: layout, settings: settings))
    }
}

struct NoopLayoutSpacer: View {
    let divider: Bool
    var height: CGFloat = 28
    var editing = false

    var body: some View {
        Group {
            if divider {
                Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
            } else {
                Color.clear.frame(height: height)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay {
            if editing {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .accessibilityHidden(!editing)
    }
}

private struct NoopJustAddedGlow: View {
    @Environment(\.noopAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false

    var body: some View {
        RoundedRectangle(cornerRadius: NoopRadius.card + 2, style: .continuous)
            .strokeBorder(accent.fill.opacity(lit ? 0.9 : 0), lineWidth: 2)
            .shadow(color: accent.fill.opacity(lit ? 0.55 : 0), radius: 14)
            .padding(-3)
            .task {
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.45)) { lit = true }
                try? await Task.sleep(for: .milliseconds(1100))
                withAnimation(.easeIn(duration: 0.6)) { lit = false }
            }
    }
}
