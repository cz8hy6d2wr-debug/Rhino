#if os(iOS)
import SwiftUI

enum NoopCardioGoalText {
    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    static func km(_ meters: Double) -> String {
        let k = max(0, meters) / 1000
        return k >= 10 && k.rounded() == k ? String(format: "%.0f", locale: AppLanguage.activeLocale, k) : String(format: "%.1f", locale: AppLanguage.activeLocale, k)
    }

    static func short(_ goal: CardioGoal) -> String {
        switch goal {
        case .time(let s): s % 3600 == 0 ? String(localized: "\(s / 3600) h") : s >= 3600 ? String(localized: "\(s / 3600) h \(s % 3600 / 60) min") : String(localized: "\(s / 60) min")
        case .distance(let m): String(localized: "\(km(m)) km")
        }
    }
}

struct NoopCardioGoalSheet: View {
    enum Mode { case start, edit }
    private enum Kind: Hashable { case open, time, distance, route }

    let sport: String
    var mode: Mode = .start
    let commit: (CardioGoal?, Int?) -> Void

    @Environment(ProfileStore.self) private var profile
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Kind
    @State private var minutes: Int

    @State private var tenths: Int
    @State private var zone: Int?

    @State private var route: NoopPlannedRoute?
    @State private var planning = false

    @Namespace private var zoom
    @ObservedObject private var savedRoutes = NoopSavedRoutes.shared

    private static let minuteSteps = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 75, 90, 105, 120, 150, 180, 240]
    private static let minutePresets = [15, 20, 30, 45, 60, 90]
    private static let kmPresets = [10, 30, 50, 100, 211]

    init(sport: String, mode: Mode = .start, goal: CardioGoal? = nil, zone: Int? = nil,
         commit: @escaping (CardioGoal?, Int?) -> Void) {
        self.sport = sport
        self.mode = mode
        self.commit = commit
        switch goal {
        case .time(let s)?:
            _kind = State(initialValue: .time); _minutes = State(initialValue: max(5, s / 60)); _tenths = State(initialValue: 50)
        case .distance(let m)?:
            _kind = State(initialValue: .distance); _minutes = State(initialValue: 30); _tenths = State(initialValue: max(1, Int((m / 100).rounded())))
        case nil:
            _kind = State(initialValue: .open); _minutes = State(initialValue: 30); _tenths = State(initialValue: 50)
        }
        _zone = State(initialValue: zone)
    }

    private var hasRoute: Bool { WorkoutCatalog.sport(named: sport)?.isDistanceSport ?? false }
    private var zonesTrusted: Bool { NoopZoneSource.current(profile).trusted }
    private var zones: [(Int, Int)] {
        profile.hrZoneSet.zones.map { (Int($0.lower.rounded()), Int($0.upper.rounded())) }
    }

    private var goal: CardioGoal? {
        switch kind {
        case .open: nil
        case .time: .time(seconds: minutes * 60)
        case .distance: .distance(meters: Double(tenths) * 100)
        case .route: route.map { .distance(meters: $0.meters) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero.padding(.bottom, NoopSpace.xl)

                NoopTabs(options: hasRoute && mode == .start
                         ? [("Open", Kind.open), ("Time", .time), ("Distance", .distance), ("Route", .route)]
                         : hasRoute || kind == .distance
                         ? [("Open", Kind.open), ("Time", .time), ("Distance", .distance)]
                         : [("Open", Kind.open), ("Time", .time)],
                         selection: $kind)
                    .padding(.bottom, NoopSpace.l)

                ZStack {
                    switch kind {
                    case .open: openNote.transition(.opacity)
                    case .time:
                        dial(value: "\(minutes)", unit: "min",
                             minus: { step(&minutes, in: Self.minuteSteps, by: -1) },
                             plus: { step(&minutes, in: Self.minuteSteps, by: 1) },
                             presets: Self.minutePresets.map { p in ("\(p)", p == minutes, { minutes = p }) })
                            .transition(.opacity)
                    case .distance:
                        dial(value: NoopCardioGoalText.km(Double(tenths) * 100), unit: "km",
                             minus: { tenths = max(1, tenths - (tenths > 100 ? 10 : 5)) },
                             plus: { tenths = min(4220, tenths + (tenths >= 100 ? 10 : 5)) },
                             presets: Self.kmPresets.map { p in (NoopCardioGoalText.km(Double(p) * 100), p == tenths, { tenths = p }) })
                            .transition(.opacity)
                    case .route: routes.transition(.opacity)
                    }
                }
                .frame(minHeight: 196, alignment: .top)
                .noopAnimation(NoopMotion.swap, value: kind)

                zonePicker.padding(.top, NoopSpace.m)
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xl)
        }
        .noopSheetHeader(top: NoopSpace.m) {
            NoopSheetHeader(title: "Goal") { dismiss() }
        }
        .safeAreaInset(edge: .bottom) {
            NoopActionButton(title: mode == .start ? String(localized: "Start \(sport.lowercased())") : String(localized: "Save goal"),
                             systemImage: mode == .start ? "play.fill" : nil, enabled: kind != .route || route != nil) {
                if mode == .start { NoopSavedRoutes.shared.active = kind == .route ? route : nil }
                commit(goal, zonesTrusted ? zone : nil)
                dismiss()
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xs)
            .background(NoopHTMLColor.canvas.opacity(0.92).ignoresSafeArea())
        }
        .background { NoopActivityBackdrop(tint: NoopHTMLColor.blueLight, center: UnitPoint(x: 0.5, y: 0.14)) }
        .fullScreenCover(isPresented: $planning) {
            NoopRoutePlannerScreen(sport: sport) { planned in

                planning = false
                commit(.distance(meters: planned.meters), zonesTrusted ? zone : nil)
                dismiss()
            }
            .zoomDestination(id: "plan", namespace: zoom)
        }
        .environment(\.noopAccent, NoopAccent(fill: NoopHTMLColor.blueLight, ink: NoopHTMLColor.blueInk))
        .sensoryFeedback(.selection, trigger: minutes)
        .sensoryFeedback(.selection, trigger: tenths)
        .sensoryFeedback(.selection, trigger: zone)
    }

    private var hero: some View {
        VStack(spacing: NoopSpace.s) {
            ZStack {
                Circle().fill(RadialGradient(colors: [NoopHTMLColor.blueLight.opacity(0.32), .clear], center: .center,
                                             startRadius: 10, endRadius: 58))
                    .frame(width: 116, height: 116)
                Circle().fill(NoopHTMLColor.blueLight.opacity(0.14))
                    .overlay(Circle().strokeBorder(NoopHTMLColor.blueLight.opacity(0.28), lineWidth: 0.6))
                    .frame(width: 68, height: 68)
                Image(systemName: NoopFitnessCardioLive.symbol(for: sport))
                    .font(.system(size: 29, weight: .medium)).foregroundStyle(NoopHTMLColor.blueLight)
                    .symbolEffect(.bounce, value: kind)
            }
            .frame(height: 96)
            Text(sport.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title2, weight: .light)).foregroundStyle(NoopHTMLColor.ink)
            Text(mode == .start ? "Set a goal, or just go" : "Change what this session is aiming for")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
        }
    }

    private var routes: some View {
        let list = savedRoutes.routes(for: sport)
        return VStack(spacing: NoopSpace.s) {
            Button { planning = true } label: {
                HStack(spacing: 13) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(NoopHTMLColor.blueLight)
                        .frame(width: 42, height: 42)
                        .background(NoopHTMLColor.blueLight.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Plan a route").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text("A loop from here, or your own stops on the map")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                .padding(13)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            }
            .buttonStyle(NoopHTMLPressStyle())
            .zoomSource(id: "plan", namespace: zoom)
            if !list.isEmpty {
                VStack(spacing: 0) {
                    ForEach(list) { r in
                        Button { noopWithAnimation(NoopMotion.toggle) { route = route?.id == r.id ? nil : r } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: route?.id == r.id ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20)).foregroundStyle(route?.id == r.id ? NoopHTMLColor.blueLight : NoopHTMLColor.faint)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                    Text(NoopCardioGoalText.km(r.meters) + " km").font(NoopHTMLFont.sans(NoopType.caption))
                                        .foregroundStyle(NoopHTMLColor.copy)
                                }
                                Spacer()
                            }
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .contextMenu {
                            Button("Delete route", systemImage: "trash", role: .destructive) {
                                if route?.id == r.id { route = nil }
                                savedRoutes.delete(r.id)
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if r.id != list.last?.id { Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5) }
                        }
                    }
                }
                .padding(.horizontal, NoopSpace.m)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            }
        }
    }

    private var openNote: some View {
        VStack(spacing: NoopSpace.xs) {
            Image(systemName: "infinity").font(.system(size: 30, weight: .light)).foregroundStyle(NoopHTMLColor.blueLight)
                .frame(height: 64)
            Text("No finish line").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            Text("The clock runs until you finish. Heart rate, Strain\(hasRoute ? " and route" : "") are kept either way.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, NoopSpace.m)
        .frame(maxWidth: .infinity)
    }

    private func dial(value: String, unit: String, minus: @escaping () -> Void, plus: @escaping () -> Void,
                      presets: [(String, Bool, () -> Void)]) -> some View {
        VStack(spacing: NoopSpace.m) {
            HStack(spacing: NoopSpace.m) {
                stepButton("minus", label: "Less", action: minus)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value.noopLocalized).font(NoopHTMLFont.outfit200(76)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(unit.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.blueLight)
                }
                .frame(maxWidth: .infinity)
                .noopAnimation(NoopMotion.snappyShort, value: value)
                .accessibilityElement(children: .combine)
                stepButton("plus", label: "More", action: plus)
            }
            .padding(.horizontal, NoopSpace.m)
            HStack(spacing: NoopSpace.xs) {
                ForEach(Array(presets.enumerated()), id: \.offset) { _, p in
                    NoopChip(title: p.0, isOn: p.1, action: p.2)
                }
            }
        }
        .padding(.vertical, NoopSpace.m)
        .frame(maxWidth: .infinity)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button { noopWithAnimation(NoopMotion.snappyShort) { action() } } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                .frame(width: 48, height: 48).background(Color.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label.noopLocalized)
    }

    private func step(_ value: inout Int, in steps: [Int], by direction: Int) {
        if direction > 0 { value = steps.first { $0 > value } ?? value }
        else { value = steps.last { $0 < value } ?? value }
    }

    private var zonePicker: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Heart-rate zone")
            HStack(spacing: NoopSpace.xs) {
                NoopChip(title: "Off", isOn: zone == nil) { zone = nil }
                ForEach(1...5, id: \.self) { z in
                    NoopChip(title: "\(z)", dot: NoopFitnessZonesCard.colors[z - 1], isOn: zone == z) { zone = z }
                }
            }
            .disabled(!zonesTrusted)
            .opacity(zonesTrusted ? 1 : 0.4)
            Group {
                if !zonesTrusted {
                    Text("Confirm your age or set your max heart rate in You, and the strap can coach you by zone.")
                } else if let zone, zones.indices.contains(zone - 1) {
                    Text("Zone \(zone) · \(zones[zone - 1].0)–\(zones[zone - 1].1) bpm. The strap nudges you up when you drift under it and eases you off above it.")
                } else {
                    Text("Pick a zone and the strap nudges you back into it. Off, it stays quiet.")
                }
            }
            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            .fixedSize(horizontal: false, vertical: true)
            .noopAnimation(nil, value: zone)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
