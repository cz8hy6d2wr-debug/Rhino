#if os(iOS)
import SwiftUI
import WhoopStore

extension DetoxLog.Target {
    var tint: Color {
        switch self {
        case .kind(.sugar): Color(hex: 0xF5A3C7)
        case .kind(.caffeine): NoopIntakeTone.caffeine
        case .kind(.alcohol): NoopIntakeTone.alcohol
        case .item, .own: NoopIntakeTone.detox
        }
    }
}

struct NoopIntakeDetoxSlot: View {
    @Environment(\.noopVisits) private var visits
    @Environment(Repository.self) private var repo
    @State private var detoxes: [DetoxLog.State] = []
    @State private var loaded = false
    @State private var starting = false
    @State private var stopping: DetoxLog.State?
    @State private var open: DetoxLog.State?

    @State private var comparisons: [String: DetoxLog.Comparison] = [:]
    @State private var retiming: LogEntryRow?

    @State private var milestone: (detox: String, days: Int)?

    private let tone = NoopIntakeTone.detox
    static let milestones = [7, 30]

    var body: some View {
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "leaf.fill", tint: tone, title: "Detox", chevron: false)
            if loaded {
                if detoxes.isEmpty {
                    Text("Cut out sugar, caffeine, alcohol or anything you name, and Aura counts your days clean.".noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    TimelineView(.periodic(from: .now, by: 300)) { context in
                        VStack(alignment: .leading, spacing: NoopSpace.m) {
                            ForEach(detoxes) { row($0, now: Int(context.date.timeIntervalSince1970)) }
                        }
                    }
                }
                NoopCapsuleAction(title: String(localized: "Start a detox"), tint: tone) {
                    NoopHaptics.play(.tick)
                    starting = true
                }
            }
        }
        .task(id: visits) { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in Task { await reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .noopDetoxChanged)) { _ in Task { await reload() } }
        .sheet(isPresented: $starting) {
            NoopDetoxStartSheet(taken: Set(detoxes.map(\.target))) { target, goal in
                starting = false
                NoopHaptics.play(.save)
                Task { await repo.startDetox(target, goalDays: goal, day: NoopCycleDay.day(for: Date())) }
            }
            .noopFloatingSheet(height: 560)
        }
        .sheet(item: $open) { d in
            NoopDetoxChangeSheet(detox: d, comparison: comparison(d)) { open = nil }
                .noopFloatingSheet(height: comparison(d).ready ? 500 : 420)
        }
        .sheet(item: $retiming) { row in
            NoopDetoxSlipTimeSheet(at: Date(timeIntervalSince1970: TimeInterval(row.start ?? Int(Date().timeIntervalSince1970)))) { at in
                retiming = nil
                Task {
                    await repo.updateLogEntry(row, start: Int(at.timeIntervalSince1970), end: nil, amount: row.amount, note: row.note)
                    NotificationCenter.default.post(name: .noopDetoxChanged, object: nil)
                }
            }
            .noopFloatingSheet(height: 360)
        }
        .sensoryFeedback(.success, trigger: milestone?.days)
        .confirmationDialog(stopping.map { String(localized: "Stop your \($0.target.title.noopLocalized.lowercased()) detox?") } ?? "",
                            isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
                            titleVisibility: .visible) {
            Button("Stop detox", role: .destructive) {
                guard let detox = stopping else { return }
                stopping = nil
                Task { await repo.stopDetox(detox.row) }
            }
        } message: {
            Text("Its days stay on your Timeline.")
        }
    }

    private func comparison(_ d: DetoxLog.State) -> DetoxLog.Comparison {
        comparisons[d.id] ?? DetoxLog.compare(days: repo.days, start: Date(timeIntervalSince1970: TimeInterval(d.started)))
    }

    private func row(_ d: DetoxLog.State, now: Int) -> some View {
        let days = d.days(now: now)
        let progress = min(1, Double(now - d.since) / Double(d.goalDays * 86_400))
        let change = comparison(d).visible.first
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                NoopHaptics.play(.tick)
                open = d
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        NoopDetoxDisc(target: d.target, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.target.title.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(d.target.tint)
                            HStack(spacing: 6) {
                                Text(d.done(now: now) ? String(localized: "\(days) days")
                                                      : String(localized: "\(days) of \(d.goalDays) days"))
                                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                                    .foregroundStyle(NoopHTMLColor.ink)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .lineLimit(1)
                                if d.done(now: now) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(d.target.tint)
                                        .accessibilityLabel("Goal reached")
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        if let change { NoopDetoxDeltaChip(change: change) }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.muted)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(d.target.tint.opacity(0.14))
                            Capsule().fill(d.target.tint).frame(width: max(8, geo.size.width * progress))
                        }
                    }
                    .frame(height: 8)
                    Text(line(d, now: now))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityHint("Shows what changed in your nights")
            if let m = milestone, m.detox == d.id {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(d.target.tint)
                    Text(String(localized: "\(m.days) days clean")).foregroundStyle(NoopHTMLColor.ink)
                    Spacer(minLength: 0)
                    Button { withAnimation(NoopMotion.reveal) { milestone = nil } } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.muted)
                            .noopHitTarget()
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Close")
                }
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .padding(.horizontal, 12)
                .background(d.target.tint.opacity(0.14), in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            HStack(spacing: NoopSpace.m) {

                Button {
                    slip(d)
                } label: {
                    Text("I slipped").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
                        .noopHitTarget()
                }
                Button { stopping = d } label: {
                    Text("Stop").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.muted)
                        .noopHitTarget()
                }
                Spacer(minLength: 0)
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
    }

    private func slip(_ d: DetoxLog.State) {
        Task {
            guard let row = await repo.logDetoxSlip(d.target, day: NoopCycleDay.day(for: Date())) else { return }
            NoopToastCenter.shared.show(String(localized: "Slip logged"), symbol: "arrow.counterclockwise", tint: d.target.tint,
                                        actions: [.init(title: String(localized: "Change time")) { retiming = row },
                                                  .init(title: String(localized: "Undo")) { undo(row) }])
        }
    }

    private func undo(_ row: LogEntryRow) {
        NoopHaptics.play(.cancel)
        Task {
            _ = await repo.deleteLogEntry(row)
            NotificationCenter.default.post(name: .noopDetoxChanged, object: nil)
        }
    }

    private func line(_ d: DetoxLog.State, now: Int) -> String {
        let longest = d.longest / 86_400
        guard let slip = d.lastSlip else { return String(localized: "Since \(NoopDetoxText.day(d.started))") }
        return longest > d.days(now: now)
            ? String(localized: "Last slip \(NoopDetoxText.day(slip)) · best \(longest) d")
            : String(localized: "Last slip \(NoopDetoxText.day(slip))")
    }

    private func reload() async {
        let next = await repo.runningDetoxes()
        if next != detoxes { withAnimation(NoopMotion.reveal) { detoxes = next } }
        var c: [String: DetoxLog.Comparison] = [:]
        for d in next { c[d.id] = DetoxLog.compare(days: repo.days, start: Date(timeIntervalSince1970: TimeInterval(d.started))) }
        comparisons = c

        let now = Int(Date().timeIntervalSince1970)
        for d in next {
            let days = d.days(now: now)
            for m in (Self.milestones + [d.goalDays]).sorted(by: >) where days >= m {
                let key = "noop.detox.milestone.\(d.id).\(m)"
                if !UserDefaults.standard.bool(forKey: key) {
                    UserDefaults.standard.set(true, forKey: key)
                    withAnimation(NoopMotion.reveal) { milestone = (d.id, m) }
                }
                break
            }
        }
        loaded = true
    }
}

enum NoopDetoxText {
    static func day(_ t: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(t)).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func value(_ m: DetoxLog.Metric, _ v: Double) -> String {
        switch m {
        case .hrv: "\(Int(v.rounded())) ms"
        case .restingHR: "\(Int(v.rounded())) bpm"
        case .sleep: NoopDurationText.short(minutes: Int(v.rounded()))
        case .recovery: "\(Int(v.rounded())) %"
        }
    }

    static func delta(_ c: DetoxLog.Change) -> String {
        let sign = c.delta >= 0 ? "+" : "−"
        let a = abs(c.delta)
        switch c.metric {
        case .hrv: return "\(sign)\(Int((a / max(c.before, 1) * 100).rounded())) %"
        case .restingHR: return "\(sign)\(Int(a.rounded())) bpm"
        case .sleep: return "\(sign)\(NoopDurationText.short(minutes: Int(a.rounded())))"
        case .recovery: return "\(sign)\(Int(a.rounded()))"
        }
    }

    static func phrase(_ c: DetoxLog.Change) -> String {
        let up = c.delta > 0
        let a = abs(c.delta)
        switch c.metric {
        case .hrv: return up ? String(localized: "HRV \(Int((a / max(c.before, 1) * 100).rounded())) % higher")
                             : String(localized: "HRV \(Int((a / max(c.before, 1) * 100).rounded())) % lower")
        case .restingHR: return up ? String(localized: "resting heart rate \(Int(a.rounded())) bpm higher")
                                   : String(localized: "resting heart rate \(Int(a.rounded())) bpm lower")
        case .sleep: return up ? String(localized: "\(NoopDurationText.short(minutes: Int(a.rounded()))) more sleep")
                               : String(localized: "\(NoopDurationText.short(minutes: Int(a.rounded()))) less sleep")
        case .recovery: return up ? String(localized: "recovery \(Int(a.rounded())) points higher")
                                  : String(localized: "recovery \(Int(a.rounded())) points lower")
        }
    }

    static let better = NoopHTMLColor.green
    static let worse = Color(hex: 0xF2A65A)
}

struct NoopDetoxDisc: View {
    let target: DetoxLog.Target
    var size: CGFloat = 34
    var body: some View {
        Image(systemName: target.symbol)
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(.black.opacity(0.7))
            .frame(width: size, height: size)
            .background(target.tint, in: Circle())
    }
}

struct NoopDetoxDeltaChip: View {
    let change: DetoxLog.Change
    var body: some View {
        let tint = change.better == true ? NoopDetoxText.better : change.better == false ? NoopDetoxText.worse : NoopHTMLColor.muted
        HStack(spacing: 3) {
            Image(systemName: change.metric.symbol).font(.system(size: 10, weight: .bold))
            Text(NoopDetoxText.delta(change)).monospacedDigit()
        }
        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

struct NoopChangeRows: View {
    let changes: [DetoxLog.Change]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(changes.enumerated()), id: \.element.id) { i, c in
                if i > 0 { Divider().overlay(NoopHTMLColor.border) }
                HStack(spacing: 10) {
                    Image(systemName: c.metric.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.muted)
                        .frame(width: 20)
                    Text(c.metric.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    HStack(spacing: 4) {
                        Text(NoopDetoxText.value(c.metric, c.before)).foregroundStyle(NoopHTMLColor.muted)
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(NoopHTMLColor.muted)
                        Text(NoopDetoxText.value(c.metric, c.during)).foregroundStyle(NoopHTMLColor.ink)
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    if c.visible { NoopDetoxDeltaChip(change: c) }
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct NoopDetoxChangeSheet: View {
    let detox: DetoxLog.State
    let comparison: DetoxLog.Comparison
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            HStack(spacing: 12) {
                NoopDetoxDisc(target: detox.target, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "\(detox.target.title.noopLocalized) detox"))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                        .noopCapsTracking(0.9).textCase(.uppercase)
                        .foregroundStyle(detox.target.tint)
                    Text("What changed".noopLocalized)
                        .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                        .foregroundStyle(NoopHTMLColor.ink)
                }
            }
            if comparison.ready { ready } else { waiting }
            Spacer(minLength: 0)
            NoopActionButton(title: "Done", variant: .secondary) { done() }
        }
        .padding(NoopSpace.l)
    }

    private var headline: String {
        let visible = comparison.visible
        guard !visible.isEmpty else {
            return String(localized: "No clear change yet. Your nights look much as they did before.")
        }
        let list = visible.prefix(2).map(NoopDetoxText.phrase).formatted(.list(type: .and))
        return String(localized: "Since you cut out \(detox.target.title.noopLocalized.lowercased()): \(list).")
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text(headline)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            NoopChangeRows(changes: comparison.changes)
            Text(String(localized: "\(comparison.duringNights) nights since, against \(comparison.beforeNights) before"))
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
        }
    }

    private var waiting: some View {
        let have = min(comparison.duringNights, DetoxLog.minNights)
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            Text(comparison.beforeNights < DetoxLog.minNights
                 ? String(localized: "Aura needs a week of nights from before you began to compare with. Wear your strap at night and this fills in.")
                 : String(localized: "Your nights tell after a week. \(have) of \(DetoxLog.minNights) nights so far."))
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(0..<DetoxLog.minNights, id: \.self) { i in
                    Circle().fill(i < have ? detox.target.tint : detox.target.tint.opacity(0.15))
                        .frame(width: 14, height: 14)
                }
            }
            Text("Then HRV, resting heart rate, sleep and recovery show here, before and since.".noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NoopDetoxSlipTimeSheet: View {
    @State var at: Date
    let save: (Date) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("When was it?".noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                .foregroundStyle(NoopHTMLColor.ink)
            DatePicker("When", selection: $at, in: Date().addingTimeInterval(-7 * 86_400)...Date(),
                       displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .tint(NoopIntakeTone.detox)
            Spacer(minLength: 0)
            NoopActionButton(title: "Save") { save(min(at, Date())) }
        }
        .padding(NoopSpace.l)
    }
}

struct NoopDetoxStartSheet: View {
    let taken: Set<DetoxLog.Target>
    let start: (DetoxLog.Target, Int) -> Void
    @State private var kind: DetoxLog.Kind?
    @State private var own = false
    @State private var name = ""
    @State private var goal = 30
    @FocusState private var typing: Bool

    private var choices: [DetoxLog.Kind] { DetoxLog.Kind.allCases.filter { !taken.contains(.kind($0)) } }
    private var target: DetoxLog.Target? { own ? DetoxLog.Target.named(name) : kind.map { .kind($0) } }
    private var blocked: Bool { target.map { taken.contains($0) } ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("Start a detox".noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                .foregroundStyle(NoopHTMLColor.ink)
            NoopSectionLabel("Cut out")
            NoopFlowLayout(spacing: NoopSpace.xs) {
                ForEach(choices) { k in
                    NoopChip(title: k.title.noopLocalized, systemImage: k.symbol, isOn: !own && kind == k) { own = false; kind = k; typing = false }
                }
                NoopChip(title: String(localized: "Your own"), systemImage: "plus", isOn: own) { own = true; typing = true }
            }
            if own {
                TextField("", text: $name, prompt: Text("Nicotine, social media, late snacks…").foregroundStyle(NoopHTMLColor.muted))
                    .focused($typing)
                    .font(NoopHTMLFont.sans(NoopType.body))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .padding(.horizontal, NoopSpace.s)
                    .frame(minHeight: 48)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    .submitLabel(.done)
            }
            Text(explainer.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            NoopSectionLabel("For")
            NoopFlowLayout(spacing: NoopSpace.xs) {
                ForEach(DetoxLog.goals, id: \.self) { d in
                    NoopChip(title: String(localized: "\(d) days"), isOn: goal == d) { goal = d }
                }
            }
            Spacer(minLength: 0)
            NoopActionButton(title: "Start") {
                if let target, !blocked { start(target, goal) }
            }
            .disabled(blocked)
            .opacity(blocked ? 0.5 : 1)
        }
        .padding(NoopSpace.l)
        .onAppear { if kind == nil { kind = choices.first; own = choices.isEmpty } }
        .noopAnimation(NoopMotion.reveal, value: own)
        .sensoryFeedback(.selection, trigger: kind)
        .sensoryFeedback(.selection, trigger: goal)
    }

    private var explainer: String {
        switch target {
        case .kind(let k): k.counts + " A slip restarts the count. It never ends the detox."
        case .item(let id):
            "\(LogCatalog.item(id: id)?.name ?? id) is in your log: each time you log it counts as a slip. You can also tap I slipped."
        case .own: "Tap I slipped on the card when it happens. A slip restarts the count. It never ends the detox."
        case nil: "Type what you are cutting out."
        }
    }
}
#endif
