import SwiftUI
import StrandDesign
import WhoopStore
import StrandAnalytics
import StrandFitness

enum NoopWaterTone {
    static let fresh: [Color] = [Color(hex: 0x5DB3FF), Color(hex: 0x2A86E8), Color(hex: 0x145BB0)]
    static let dull: [Color] = [Color(hex: 0x7FA3C2), Color(hex: 0x577A97), Color(hex: 0x3B566C)]
    static let murky: [Color] = [Color(hex: 0x8F9A97), Color(hex: 0x6A716B), Color(hex: 0x4E5049)]
    static let glassTop = Color(hex: 0x17242C)
    static let glassBottom = Color(hex: 0x0C1317)
    static let tickIdle = Color.white.opacity(0.13)

    static func drink(_ d: HydrationDrink) -> Color {
        switch d {
        case .water: NoopIntakeTone.water
        case .sparkling: NoopHTMLColor.blueLight
        case .electrolyte: NoopIntakeTone.supplements
        case .tea: Color(hex: 0xC9D98A)
        case .coffee: NoopIntakeTone.caffeine
        case .milk: NoopHTMLColor.inkSoft
        case .juice: NoopHTMLColor.amber
        case .beer: NoopHTMLColor.warm
        case .wine: NoopIntakeTone.alcohol
        }
    }

    static func symbol(_ d: HydrationDrink) -> String {
        switch d {
        case .water: "drop.fill"
        case .sparkling: "bubbles.and.sparkles.fill"
        case .electrolyte: "bolt.fill"
        case .tea: "mug.fill"
        case .coffee: "cup.and.saucer.fill"
        case .milk: "waterbottle.fill"
        case .juice: "takeoutbag.and.cup.and.straw.fill"
        case .beer: "mug"
        case .wine: "wineglass.fill"
        }
    }
}

struct NoopWaterPage: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject private var goals = NoopGoalsStore.shared
    @State private var day: HydrationDay?
    @State private var now = Date()
    @State private var pick: Pick?

    @State private var cancelFrame: CGRect = .zero

    @State private var pageWidth: CGFloat = 0
    private static let pickSpace = "water.pick"

    private static let arcStep: CGFloat = 46
    @State private var pressStart: Date?
    @State private var holdTask: Task<Void, Never>?
    @State private var rippleAt: Date?
    @State private var drinksOpen = false
    @State private var heatOpen = false
    @State private var goalOpen = false

    @State private var ownBase: Int?

    @State private var floodAt: Date?

    private static let dial: CGFloat = 344
    private static let orb: CGFloat = 230

    struct Pick: Equatable {
        var drink: Int
        var size: Int
        var hold: Bool
        var base: CGSize?
        var baseDrink = 0
        var baseSize = 0

        var position: Double = 0

        var cancelArmed = false

        var stepLeft: CGFloat = 46
        var stepRight: CGFloat = 46

        var order: [HydrationDrink] = HydrationDrink.allCases
        var kind: HydrationDrink { order[drink] }
        var ml: Int { kind.sizes[size] }
    }

    @ViewBuilder private var header: some View {
        if navigation.isTabRoot {
            HStack { NoopBackTitle("Water", named: true); Spacer() }
                .padding(.top, 2)
                .padding(.bottom, 14)
        } else {
            NoopBackHeader(label: "Nutrition", title: "Water") { navigation.back(or: .nutrition) }
        }
    }

    var body: some View {
        NoopScreen(topInset: 56) {
            VStack(spacing: NoopSpace.m) {
                header
                    .padding(.horizontal, -2)

                    .opacity(pick == nil ? 1 : 0)
                    .animation(NoopMotion.fade, value: pick == nil)
                if let day {
                    content(day)
                } else {
                    Color.clear.frame(height: Self.dial)
                }
            }
        }
        .overlay { if let floodAt { NoopWaterFlood(start: floodAt, reduceMotion: reduceMotion) } }
        .sheet(isPresented: $drinksOpen) { drinksSheet }
        .sheet(isPresented: $heatOpen) { heatSheet }
        .sheet(isPresented: $goalOpen) { goalSheet }
        .task {
            await reload()
            #if DEBUG

            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "--noop-water-pick"), i + 1 < args.count, let at = Double(args[i + 1]) {
                pick = Pick(drink: Int(at.rounded()), size: 2, hold: true, position: at,
                            cancelArmed: args.contains("--noop-water-cancel"), order: day?.arcOrder ?? HydrationDrink.allCases)
            }
            #endif
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = Date()
            }
        }

        .onChange(of: NoopCycleDay.day(for: now)) { Task { await reload() } }
        .onChange(of: repo.hydrationSeq) { Task { await reload() } }

        .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in Task { await reload() } }
    }

    @ViewBuilder private func content(_ day: HydrationDay) -> some View {
        let status = day.status(at: now)
        VStack(spacing: NoopSpace.m) {

            ZStack(alignment: .bottom) {
                if let pick { pickerTop(pick) } else { hero(day, status) }
            }
            .frame(height: 96)
            ZStack {
                dial(day, status).opacity(pick == nil ? 1 : 0.35)
                glass(day, status)
                    .opacity(pick?.cancelArmed == true ? 0.45 : 1)
                    .scaleEffect(pick?.cancelArmed == true ? 0.94 : 1)
                    .animation(NoopMotion.finger, value: pick?.cancelArmed)

                if let pick, !pick.hold { sizeColumn(pick) }
            }
            .frame(width: Self.dial, height: Self.dial)
            if let pick {
                pickerReadout(pick)
            } else {
                lines(day, status)
                usualsRow(day)
                drinksRow(day)
                goalRow(day)
                heatRow(day)
                if goals.streaksOn, let streak = goals.waterStreak { streakCard(streak) }
            }
        }
        .coordinateSpace(.named(Self.pickSpace))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
    }

    private func hero(_ day: HydrationDay, _ status: HydrationEngine.Status) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text((day.totalMl / 1000).formatted(.number.precision(.fractionLength(2))))
                        .font(NoopHTMLFont.outfit200(56)).tracking(-1.8).monospacedDigit()
                        .foregroundStyle(day.totalMl > 0 ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                        .contentTransition(.numericText(value: day.totalMl))
                    Text("L").font(NoopHTMLFont.outfit(NoopType.body, weight: .light)).foregroundStyle(NoopHTMLColor.copy)
                }
                Text(subLine(day)).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
            }
            Spacer(minLength: NoopSpace.xs)
            pill(day, status)
        }
    }

    private func subLine(_ day: HydrationDay) -> String {
        let goal = (Double(day.need.totalML) / 1000).formatted(.number.precision(.fractionLength(1)))
        guard day.eatenMl >= 50 else { return String(localized: "of \(goal) L today") }
        let food = (day.eatenMl / 1000).formatted(.number.precision(.fractionLength(1)))
        return String(localized: "of \(goal) L · \(food) from food")
    }

    private func pill(_ day: HydrationDay, _ s: HydrationEngine.Status) -> some View {
        let behind = !s.goalMet && day.totalMl > 0 && s.deficitML > HydrationEngine.onPaceToleranceML
        let tint = behind ? NoopHTMLColor.warm : day.totalMl == 0 ? NoopHTMLColor.copy : NoopHTMLColor.blueLight
        return HStack(spacing: 7) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(statusWord(day, s)).font(NoopHTMLFont.sans(NoopType.caption, weight: .bold)).lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, NoopSpace.s)
        .frame(height: 30)
        .background(tint.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func statusWord(_ day: HydrationDay, _ s: HydrationEngine.Status) -> String {
        if s.goalMet { return String(localized: "Goal met") }
        if day.totalMl == 0 { return String(localized: "Day just started") }
        if s.deficitML > HydrationEngine.onPaceToleranceML {
            return String(localized: "\(Int((s.deficitML / 10).rounded() * 10)) ml behind")
        }
        return s.deficitML < -150 ? String(localized: "Ahead of pace") : String(localized: "On pace")
    }

    private func position(ofShare share: Double, _ day: HydrationDay) -> Double {
        guard share > 0 else { return 0 }
        guard share < 1 else { return 1 }
        var x = 0.0
        while x < 1, HydrationEngine.paceShare(hour: day.window.start + x * day.window.length, window: day.window, shape: day.shape) < share {
            x += 0.002
        }
        return min(1, x)
    }

    private func nowPosition(_ day: HydrationDay) -> Double {
        min(1, max(0, (HydrationDay.hour(now) - day.window.start) / max(1, day.window.length)))
    }

    private func dial(_ day: HydrationDay, _ status: HydrationEngine.Status) -> some View {
        let reach = day.totalMl > 0 ? position(ofShare: day.totalMl / Double(max(1, day.need.totalML)), day) : 0
        let nowX = nowPosition(day)
        let dots = day.entries.map { (x: min(1, max(0, (HydrationDay.hour($0.loggedAt) - day.window.start) / max(1, day.window.length))),
                                      color: NoopWaterTone.drink($0.kind)) }
        return ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                func point(_ x: Double, _ r: CGFloat) -> CGPoint {
                    let a = (-135 + 270 * x) * .pi / 180
                    return CGPoint(x: c.x + r * sin(a), y: c.y - r * cos(a))
                }
                for i in 0...56 {
                    let x = Double(i) / 56, hour = i % 4 == 0
                    let color: Color = x <= reach && day.totalMl > 0
                        ? (status.goalMet ? NoopHTMLColor.blueLight : NoopIntakeTone.water)
                        : x <= nowX ? NoopHTMLColor.warm.opacity(0.85) : NoopWaterTone.tickIdle
                    var p = Path()
                    p.move(to: point(x, hour ? 136 : 139))
                    p.addLine(to: point(x, 150))
                    ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
                for d in dots {
                    let p = point(d.x, 162)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(d.color))
                }
                var n = Path()
                n.move(to: point(nowX, 134))
                n.addLine(to: point(nowX, 160))
                ctx.stroke(n, with: .color(NoopHTMLColor.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            dialLabel(String(localized: "now"), x: nowX, color: NoopHTMLColor.ink)
            if nowX > 0.1 { dialLabel(clock(day.window.start), x: 0, color: NoopHTMLColor.faint) }
            if nowX < 0.9 { dialLabel(clock(day.window.end), x: 1, color: NoopHTMLColor.faint) }
        }
        .accessibilityHidden(true)
    }

    private func dialLabel(_ text: String, x: Double, color: Color) -> some View {
        let a = (-135 + 270 * x) * .pi / 180, r = Self.dial / 2
        return Text(text)
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).monospacedDigit()
            .foregroundStyle(color)
            .fixedSize()
            .position(x: r + r * sin(a), y: r - r * cos(a))
    }

    private func clock(_ hour: Double) -> String {
        let m = Int((hour * 60).rounded())
        let d = Calendar.current.date(bySettingHour: (m / 60) % 24, minute: m % 60, second: 0, of: now) ?? now
        return d.formatted(date: .omitted, time: .shortened)
    }

    private func glass(_ day: HydrationDay, _ status: HydrationEngine.Status) -> some View {
        let picking = pick != nil
        let level = picking ? 0.18 + 0.7 * Double(pick?.size ?? 2) / 4 : min(1, day.totalMl / Double(max(1, day.need.totalML)))
        let fresh = status.freshness
        let tint = pick.map { NoopWaterTone.drink($0.kind) }
        return NoopAnimatedTimeline(minimumInterval: 1 / 30) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle().fill(RadialGradient(colors: [NoopWaterTone.glassTop, NoopWaterTone.glassBottom],
                                             center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: Self.orb * 0.6))
                ZStack {
                    if let tint {
                        LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    } else {
                        waterGradient(NoopWaterTone.fresh).opacity(fresh == .fresh ? 1 : 0)
                        waterGradient(NoopWaterTone.dull).opacity(fresh == .dull ? 1 : 0)
                        waterGradient(NoopWaterTone.murky).opacity(fresh == .murky ? 1 : 0)
                        LinearGradient(colors: [NoopHTMLColor.warm.opacity(0.22), .clear], startPoint: .bottom, endPoint: .center)
                            .opacity(fresh == .murky ? 1 : 0)
                    }
                    if !picking, fresh == .fresh, level > 0.12, !reduceMotion { bubbles(t, level: level) }
                }
                .mask(WaterSurface(level: level, phase: reduceMotion ? 0 : t * 1.6))
                .animation(NoopMotion.grow, value: fresh)
                .animation(NoopMotion.grow, value: level)
                if let rippleAt, !reduceMotion { ripple(since: t - rippleAt.timeIntervalSinceReferenceDate, level: level) }
                Circle().fill(RadialGradient(colors: [Color.white.opacity(fresh == .fresh || picking ? 0.32 : fresh == .dull ? 0.16 : 0.06), .clear],
                                             center: UnitPoint(x: 0.34, y: 0.22), startRadius: 0, endRadius: Self.orb * 0.32))
                    .allowsHitTesting(false)
                if level < 0.7 && !picking {
                    Text("TAP").font(NoopHTMLFont.outfit(NoopType.eyebrow, weight: .medium)).tracking(4)
                        .foregroundStyle(NoopHTMLColor.ink.opacity(0.55))
                        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 30)
                }
            }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        }
        .frame(width: Self.orb, height: Self.orb)

        .overlay {
            if status.goalMet && !picking {
                Circle()
                    .trim(from: 0.6, to: 0.9)
                    .stroke(LinearGradient(colors: [NoopWaterTone.fresh[0].opacity(0.2), NoopWaterTone.fresh[0], NoopWaterTone.fresh[0].opacity(0.2)],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: Self.orb + 6, height: Self.orb + 6)
                    .shadow(color: NoopWaterTone.fresh[0].opacity(0.6), radius: 6)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .animation(NoopMotion.grow, value: status.goalMet)
        .shadow(color: NoopIntakeTone.water.opacity(status.goalMet ? 0.45 : fresh == .fresh ? 0.18 : 0), radius: 30, y: 12)
        .scaleEffect(pressStart != nil && !picking ? 0.97 : picking ? 1.03 : 1)
        .animation(NoopMotion.enterShort, value: pressStart != nil)
        .contentShape(Circle())
        .gesture(orbGesture)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Glass of water"))
        .accessibilityValue(String(localized: "\(Int(day.totalMl)) of \(day.need.totalML) millilitres"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { log(.water, ml: day.glassMl) }
        .accessibilityAction(named: Text("Other drink")) { beginPick(hold: false) }
    }

    private func waterGradient(_ c: [Color]) -> LinearGradient {
        LinearGradient(colors: c, startPoint: .top, endPoint: .bottom)
    }

    private func bubbles(_ t: Double, level: Double) -> some View {
        let spots: [(x: CGFloat, size: CGFloat, delay: Double)] = [(0.18, 4, 0), (0.34, 3, 1.3), (0.52, 5, 2.4), (0.66, 3, 0.6), (0.78, 4, 3.1), (0.44, 2, 1.9)]
        let rise = CGFloat(level) * Self.orb
        return ZStack {
            ForEach(spots.indices, id: \.self) { i in
                let s = spots[i], p = ((t + s.delay).truncatingRemainder(dividingBy: 4)) / 4
                Circle().fill(Color.white.opacity(0.55 * min(1, p * 6) * (1 - p)))
                    .frame(width: s.size, height: s.size)
                    .position(x: s.x * Self.orb, y: Self.orb - CGFloat(p) * rise)
            }
        }
        .frame(width: Self.orb, height: Self.orb)
    }

    private func ripple(since dt: Double, level: Double) -> some View {
        let p = min(1, max(0, dt / 0.7))
        return Ellipse()
            .stroke(Color.white.opacity(0.55 * (1 - p)), lineWidth: 1.5)
            .frame(width: 60 + 140 * p, height: 12 + 22 * p)
            .position(x: Self.orb / 2, y: Self.orb * (1 - level))
            .opacity(dt < 0.7 ? 1 : 0)
            .allowsHitTesting(false)
    }

    private func lines(_ day: HydrationDay, _ s: HydrationEngine.Status) -> some View {
        let (first, second) = sentences(day, s)
        return VStack(spacing: NoopSpace.xxs) {
            Text(first).font(NoopHTMLFont.serif(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
            Text(second).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func sentences(_ day: HydrationDay, _ s: HydrationEngine.Status) -> (String, String) {
        let need = Double(max(1, day.need.totalML))
        func timeOf(_ ml: Double) -> String { clock(day.window.start + position(ofShare: ml / need, day) * day.window.length) }
        if s.goalMet { return (String(localized: "Goal met."), String(localized: "Anything more is a bonus. No more reminders today.")) }
        if day.totalMl == 0 {
            if HydrationDay.hour(now) < day.window.start {
                return (String(localized: "Your day starts at \(clock(day.window.start))."), String(localized: "A glass when you wake sets an easy pace."))
            }
            return (String(localized: "Your day started at \(clock(day.window.start))."), String(localized: "A glass now sets an easy pace."))
        }
        if s.deficitML > HydrationEngine.onPaceToleranceML {
            let glasses = Int((s.deficitML / Double(max(1, day.glassMl))).rounded(.up))
            let second = glasses <= 1 ? String(localized: "One glass catches you up.") : String(localized: "About \(glasses) glasses bring it back.")
            if s.freshness == .murky { return (String(localized: "Your glass is going stale."), second) }
            return (String(localized: "Your water is at \(timeOf(day.totalMl)). The clock says \(clock(HydrationDay.hour(now)))."), second)
        }
        let first = s.deficitML < -150 ? String(localized: "Fresh and ahead.") : String(localized: "Fresh and on time.")
        return (first, String(localized: "Next glass around \(timeOf(day.totalMl + Double(day.glassMl)))."))
    }

    private func usualsRow(_ day: HydrationDay) -> some View {
        VStack(spacing: NoopSpace.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NoopSpace.xs) {
                    ForEach(day.usuals) { u in
                        NoopChip(title: "\(u.drink.name) \(u.ml) ml", dot: NoopWaterTone.drink(u.drink), isOn: false, size: .medium) {
                            log(u.drink, ml: u.ml)
                        }
                        .fixedSize()
                    }
                }
                .padding(.horizontal, NoopSpace.gutter)
            }
            .padding(.horizontal, -NoopSpace.gutter)
            Text("Tap the glass for \(day.glassMl) ml · hold it for any drink")
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
        }
    }

    private func drinksRow(_ day: HydrationDay) -> some View {
        Button { drinksOpen = true } label: {
            HStack(spacing: NoopSpace.s) {
                HStack(spacing: -4) {
                    ForEach(Array(Set(day.entries.map(\.kind))).sorted { $0.rawValue < $1.rawValue }) { k in
                        Circle().fill(NoopWaterTone.drink(k)).frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(NoopHTMLColor.card, lineWidth: 2))
                    }
                }
                Text(drinksLine(day)).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Image(systemName: "chevron.right").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(minHeight: 56)
            .modifier(NoopPremiumSurface(tint: NoopIntakeTone.water))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private static func liters(_ ml: Int) -> String {
        (Double(ml) / 1000).formatted(.number.precision(.fractionLength(1)))
    }

    private func goalRow(_ day: HydrationDay) -> some View {
        let n = day.need
        func signed(_ ml: Int) -> String { ml < 0 ? "−\(-ml)" : "+\(ml)" }
        var parts = [n.ownBase ? String(localized: "your \(Self.liters(n.baseML)) L") : String(localized: "\(Self.liters(n.baseML)) L you")]
        if n.foodCreditML > 0 { parts.append(String(localized: "−\(n.foodCreditML) ml food")) }
        if abs(n.activityML) >= 50 { parts.append(String(localized: "\(signed(n.activityML)) ml activity")) }
        if abs(n.weatherML) >= 50 { parts.append(String(localized: "\(signed(n.weatherML)) ml weather")) }
        return Button { ownBase = HydrationGoal.ownBaseML; goalOpen = true } label: {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: "target").foregroundStyle(NoopIntakeTone.water)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Goal \(Self.liters(n.totalML)) L").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(parts.joined(separator: " · ")).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer()
                Image(systemName: "chevron.right").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(minHeight: 56)
            .modifier(NoopPremiumSurface(tint: NoopIntakeTone.water))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var goalSheet: some View {
        let suggested = day?.need.workedBaseML ?? 0
        let shown = ownBase ?? suggested
        return VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("Your goal is what your body uses, plus what your activity this week and the weather add.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            NoopTabs(options: [("Suggested", false), ("Your own", true)], selection: Binding(
                get: { ownBase != nil },
                set: { own in ownBase = own ? (ownBase ?? suggested) : nil }))
            HStack {
                if ownBase != nil {
                    NoopIconButton(systemImage: "minus", label: "Less") { ownBase = max(HydrationEngine.ownBaseRange.lowerBound, shown - 100) }
                }
                Spacer()
                VStack(spacing: 2) {
                    Text("\(Self.liters(shown)) L").font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.ink).contentTransition(.numericText(value: Double(shown)))
                    Text(ownBase == nil ? "Base" : "Your base").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                if ownBase != nil {
                    NoopIconButton(systemImage: "plus", label: "More") { ownBase = min(HydrationEngine.ownBaseRange.upperBound, shown + 100) }
                }
            }
            .animation(NoopMotion.arrive, value: shown)
            Text(ownBase == nil
                 ? "\(Self.liters(suggested)) L is your food and drinks on a light day in mild weather, from your weight, age and sex. It comes from a study that measured the water 5,604 people use each day (Yamada et al., Science 2022). Water in the food you log counts toward it. If you log no food for a week, 20% is left to food and the goal drops by that much."
                 : "What you want to drink on a quiet day. Water in the food you log still counts toward it. Workouts and hot days add on top.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
        .onChange(of: ownBase) { _, new in
            HydrationGoal.ownBaseML = new
            repo.noteHydrationChanged()
            Task { await reload() }
        }
        .noopSheetHeader { NoopSheetHeader(title: "Your goal") { goalOpen = false } }
        .background(NoopCanvasFill())
        .noopSheet()
    }

    private func heatRow(_ day: HydrationDay) -> some View {
        let high = DayWeather.high(day: NoopCycleDay.day(for: now))
        let line: String = {
            guard DayWeather.source != .off else { return String(localized: "Hot days · off") }
            guard let high else { return String(localized: "Hot days · waiting for today's weather") }
            let degrees = high.formatted(.number.precision(.fractionLength(0)))
            return day.need.weatherML >= 50 ? String(localized: "\(degrees)° today · +\(day.need.weatherML) ml for the weather")
                                             : String(localized: "\(degrees)° today · no extra water")
        }()
        return Button { heatOpen = true } label: {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: day.need.weatherML >= 50 ? "sun.max.fill" : "thermometer.medium")
                    .foregroundStyle(day.need.weatherML >= 50 ? NoopHTMLColor.warm : NoopHTMLColor.faint)
                Text(line).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer()
                Image(systemName: "chevron.right").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(minHeight: 56)
            .modifier(NoopPremiumSurface(tint: NoopIntakeTone.water))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var heatSheet: some View {
        NoopWeatherPlaceSheet(
            title: "Hot days",
            intro: "Warmer, more humid days and higher places raise your goal; cool, dry days lower it a little. The weather comes from Open-Meteo, once a day.",
            onClose: { heatOpen = false },
            onChange: { await heatChanged() })
    }

    private func heatChanged() async {
        _ = await DayWeather.refresh()
        repo.noteHydrationChanged()
        await reload()
    }

    private func streakCard(_ streak: ActivityStreak.Reading) -> some View {
        let leg = goals.waterLeg
        let done = leg.map { max(0, streak.current - $0.legStart) } ?? 0
        let span = leg.map { max(1, $0.target - $0.legStart) } ?? 1
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline, spacing: NoopSpace.xs) {
                Image(systemName: "drop.fill").foregroundStyle(streak.current > 0 ? NoopIntakeTone.water : NoopHTMLColor.faint)
                Text(streak.current > 0 ? String(localized: "\(streak.current)-day water streak") : String(localized: "Hit your water to start a streak"))
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .contentTransition(.numericText(value: Double(streak.current)))
                Spacer()
                if let leg {
                    Text("Chest at \(leg.target)")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(NoopHTMLColor.gold)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(NoopWaterTone.tickIdle)
                    Capsule().fill(NoopIntakeTone.water)
                        .frame(width: geo.size.width * min(1, Double(done) / Double(span)))
                }
            }
            .frame(height: 4)
            HStack(spacing: 0) {
                ForEach(goals.water.suffix(7), id: \.date) { d in
                    VStack(spacing: NoopSpace.xxs) {
                        dayDot(d)
                        Text(d.date.formatted(.dateTime.weekday(.narrow)))
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(d.date.formatted(.dateTime.weekday(.wide))))
                    .accessibilityValue(Text(d.perfect ? "Perfect day" : d.hit ? "Hit" : "Not hit"))
                }
            }
        }
        .padding(NoopSpace.cardPadding)
        .modifier(NoopPremiumSurface(tint: NoopIntakeTone.water))
    }

    private func dayDot(_ d: HydrationHistoryDay) -> some View {
        Circle()
            .fill(d.hit ? NoopIntakeTone.water : NoopWaterTone.tickIdle)
            .frame(width: 18, height: 18)
            .overlay(Circle().strokeBorder(NoopHTMLColor.gold, lineWidth: d.perfect ? 2 : 0).padding(-4))
            .frame(width: 26, height: 26)
    }

    private func drinksLine(_ day: HydrationDay) -> String {
        let n = day.entries.count + day.foodDrinks.count
        let drinks = n == 0 ? String(localized: "No drinks yet") : n == 1 ? String(localized: "1 drink") : String(localized: "\(n) drinks")
        guard day.eatenMl >= 50 else { return drinks }
        return drinks + " · " + String(localized: "\((day.eatenMl / 1000).formatted(.number.precision(.fractionLength(1)))) L from food")
    }

    private var orbGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.pickSpace))
            .onChanged { v in
                if pressStart == nil {
                    pressStart = Date()
                    holdTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(320))
                        if !Task.isCancelled, pick == nil { beginPick(hold: true) }
                    }
                }
                if var p = pick, p.hold {
                    let last = Double(p.order.count - 1)
                    if p.base == nil {
                        p.base = v.translation; p.baseDrink = p.drink; p.baseSize = p.size
                        (p.stepLeft, p.stepRight) = Self.steps(fingerX: v.location.x, width: pageWidth,
                                                               left: p.drink, right: Int(last) - p.drink)
                    }
                    let base = p.base ?? .zero
                    let dx = v.translation.width - base.width

                    p.position = min(last, max(0, Double(p.baseDrink) + Double(dx / (dx < 0 ? p.stepLeft : p.stepRight))))
                    p.drink = Int(p.position.rounded())
                    p.cancelArmed = cancelFrame.insetBy(dx: -18, dy: -18).contains(v.location)

                    let nearCancel = cancelFrame != .zero && v.location.y > cancelFrame.minY - 110
                    if !p.cancelArmed, !nearCancel {
                        p.size = min(4, max(0, p.baseSize + Int(((base.height - v.translation.height) / 34).rounded())))
                    }
                    if p != pick { pick = p }
                } else if hypot(v.translation.width, v.translation.height) > 12 {
                    holdTask?.cancel()
                }
            }
            .onEnded { v in
                holdTask?.cancel()
                let quick = Date().timeIntervalSince(pressStart ?? Date()) < 0.32
                pressStart = nil
                if let p = pick, p.hold {
                    if p.cancelArmed { cancelPick() } else { commitPick(p) }
                } else if pick == nil, quick, hypot(v.translation.width, v.translation.height) < 12, let day {
                    log(.water, ml: day.glassMl)
                }
            }
    }

    private func beginPick(hold: Bool) {

        let order = day?.arcOrder ?? HydrationDrink.allCases
        let start = order.count / 2
        let usual = day?.usuals.first { $0.drink == order[start] }
        let size = usual.flatMap { u in order[start].sizes.firstIndex(of: u.ml) } ?? 2
        noopWithAnimation(NoopMotion.enter) {
            pick = Pick(drink: start, size: size, hold: hold, position: Double(start), order: order)
        }
        NoopHaptics.play(.add)
    }

    static func steps(fingerX: CGFloat, width: CGFloat, left: Int, right: Int) -> (CGFloat, CGFloat) {
        guard width > 0 else { return (arcStep, arcStep) }
        let margin: CGFloat = 16
        func fit(_ room: CGFloat, _ count: Int) -> CGFloat {
            count > 0 ? min(arcStep, max(20, room / CGFloat(count))) : arcStep
        }
        return (fit(fingerX - margin, left), fit(width - margin - fingerX, right))
    }

    private func cancelPick() {
        noopWithAnimation(NoopMotion.enterShort) { pick = nil }
        NoopHaptics.play(.cancel)
    }

    private func commitPick(_ p: Pick) {
        noopWithAnimation(NoopMotion.enterShort) { pick = nil }
        log(p.kind, ml: p.ml)
    }

    private func pickerTop(_ p: Pick) -> some View {
        VStack(spacing: NoopSpace.xxs) {
            drinkArc(p)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(p.ml)").font(NoopHTMLFont.outfit200(54)).tracking(-1.2).monospacedDigit()
                    .contentTransition(.numericText(value: Double(p.ml)))
                Text("ml").font(NoopHTMLFont.outfit(NoopType.body, weight: .light)).foregroundStyle(NoopHTMLColor.copy)
            }
            .foregroundStyle(NoopHTMLColor.ink)
            .animation(NoopMotion.quick, value: p.ml)
        }
        .opacity(p.cancelArmed ? 0.35 : 1)
        .animation(NoopMotion.finger, value: p.cancelArmed)
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
    }

    private func drinkArc(_ p: Pick) -> some View {
        let drinks = p.order

        let centre = p.hold ? p.position : Double(p.drink)
        return ZStack {
            ForEach(Array(drinks.enumerated()), id: \.element) { i, d in
                let off = Double(i) - centre
                let lift = exp(-off * off / 0.8)
                Button { pick?.drink = i; pick?.position = Double(i); pick?.base = nil } label: {
                    NoopGlossDisc(symbol: NoopWaterTone.symbol(d), tint: NoopWaterTone.drink(d), size: 40)
                        .scaleEffect(0.72 + 0.68 * lift)
                        .shadow(color: NoopWaterTone.drink(d).opacity(0.55 * lift), radius: 14 * lift, y: 4)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(NoopHTMLPressStyle())
                .offset(x: CGFloat(off) * Self.arcStep, y: CGFloat(3.4 * off * off) - 6)
                .opacity(max(0, 1 - abs(off) / 4.6) * (0.45 + 0.55 * lift))
                .allowsHitTesting(abs(off) < 4)
                .accessibilityLabel(d.name)
                .accessibilityAddTraits(i == p.drink ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .animation(p.hold ? nil : NoopMotion.finger, value: centre)
        .sensoryFeedback(.selection, trigger: p.drink)
    }

    private func sizeColumn(_ p: Pick) -> some View {
        VStack(spacing: NoopSpace.xxs) {
            ForEach(Array(p.kind.sizes.enumerated().reversed()), id: \.offset) { i, ml in
                Button { pick?.size = i; pick?.base = nil } label: {
                    Text("\(ml)").font(NoopHTMLFont.outfit(NoopType.footnote, weight: i == p.size ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(i == p.size ? NoopHTMLColor.blueInk : NoopHTMLColor.faint)
                        .frame(width: 52, height: 32)
                        .background(i == p.size ? NoopHTMLColor.ink : .clear, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityLabel(String(localized: "\(ml) millilitres"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .animation(NoopMotion.swap, value: p.size)
        .sensoryFeedback(.selection, trigger: p.size)
    }

    private func pickerReadout(_ p: Pick) -> some View {
        let d = p.kind
        let counts = Int((Double(p.ml) * d.factor).rounded())
        let note = d.factor == 0 ? String(localized: "Doesn't count as water · logged as alcohol")
            : d == .coffee ? String(localized: "Counts \(counts) ml of water · starts your caffeine clock")
            : String(localized: "Counts \(counts) ml of water")
        return VStack(spacing: NoopSpace.xs) {
            Text(d.name).font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).tracking(-0.6)
                .padding(.top, -NoopSpace.l)
                .foregroundStyle(p.cancelArmed ? NoopHTMLColor.faint : NoopWaterTone.drink(d))
                .contentTransition(.interpolate)
                .animation(NoopMotion.quick, value: d)
            Text(p.cancelArmed ? String(localized: "Let go to cancel") : note)
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(NoopMotion.quick, value: p.cancelArmed)
            if p.hold {
                Text("Slide for the drink · up for more · let go to log")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    .opacity(p.cancelArmed ? 0 : 1)
                cancelTarget(armed: p.cancelArmed)
                    .padding(.top, NoopSpace.s)
            } else {
                HStack(spacing: NoopSpace.s) {
                    NoopActionButton(title: "Cancel", variant: .secondary) { noopWithAnimation(NoopMotion.enterShort) { pick = nil } }
                    NoopActionButton(title: "Log \(p.ml) ml") { commitPick(p) }
                }
                .padding(.top, NoopSpace.s)
            }
        }
        .transition(.opacity)
    }

    private func cancelTarget(armed: Bool) -> some View {
        ZStack {
            Image(systemName: "xmark")
                .font(.system(size: armed ? 24 : 18, weight: .semibold))
                .foregroundStyle(armed ? Color.white : NoopHTMLColor.copy)
                .frame(width: armed ? 72 : 56, height: armed ? 72 : 56)
                .background(armed ? NoopHTMLColor.red : NoopHTMLColor.cardRaised, in: Circle())
                .overlay(Circle().strokeBorder(armed ? Color.clear : NoopHTMLColor.borderStrong))
                .shadow(color: NoopHTMLColor.red.opacity(armed ? 0.45 : 0), radius: 18, y: 6)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.pickSpace)) } action: { cancelFrame = $0 }
        }

        .frame(height: 72)
        .animation(NoopMotion.finger, value: armed)
        .sensoryFeedback(.impact(weight: .light), trigger: armed)
        .accessibilityHidden(true)
    }

    private func log(_ drink: HydrationDrink, ml: Int) {
        let mark = NoopPerf.begin("water.log")
        let wasMet = day.map { $0.status(at: now).goalMet } ?? false
        let id = UUID(), at = Date()
        now = at
        if var shown = day, ml > 0 {
            let entry = HydrationEntry(id: id, amountMl: ml, loggedAt: at, drink: drink.rawValue)
            unwritten.append(entry)
            shown.entries.append(entry)
            noopWithAnimation(NoopMotion.grow) { day = shown }
            floodIfFirstGoal(shown)
        }
        rippleAt = at
        let met = day.map { $0.status(at: now).goalMet } ?? false
        NoopHaptics.play(!wasMet && met ? .hydrated : .plop)
        NoopPerf.end("water.log", mark)
        Task {

            let logged = await repo.logDrink(drink, ml: ml, at: at, id: id)
            unwritten.removeAll { $0.id == id }
            showToast(String(localized: "Added \(ml) ml \(drink.name.lowercased())"), logged: logged)
        }
    }

    @State private var unwritten: [HydrationEntry] = []

    private func removeShown(_ id: UUID) {
        guard var shown = day, shown.entries.contains(where: { $0.id == id }) else { return }
        shown.entries.removeAll { $0.id == id }
        noopWithAnimation(NoopMotion.grow) { day = shown }
    }

    private func reload() async {
        now = Date()
        var next = await NoopPerf.time("water.reload") { await repo.hydrationDay(sex: profile.sex) }

        for entry in unwritten where !next.entries.contains(where: { $0.id == entry.id }) { next.entries.append(entry) }
        if next != day { noopWithAnimation(NoopMotion.grow) { day = next } }
        floodIfFirstGoal(next)
    }

    private static let floodDayKey = "noop.water.flood.day"

    private func floodIfFirstGoal(_ day: HydrationDay) {
        let today = NoopCycleDay.day(for: now)
        guard day.status(at: now).goalMet, UserDefaults.standard.string(forKey: Self.floodDayKey) != today else { return }
        UserDefaults.standard.set(today, forKey: Self.floodDayKey)
        floodAt = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(NoopWaterFlood.length))
            floodAt = nil
        }
    }

    private func showToast(_ text: String, logged: (entry: HydrationEntry?, side: [LogEntryRow])?) {
        let undo = logged.map { logged in
            NoopToastCenter.Action(title: String(localized: "Undo")) {

                if let id = logged.entry?.id { removeShown(id) }
                Task { await repo.undoDrink(logged); await reload() }
            }
        }
        NoopToastCenter.shared.show(text, symbol: "drop.fill", tint: NoopHTMLColor.blueLight, actions: undo.map { [$0] } ?? [])
    }

    private var drinksSheet: some View {
        ScrollView {
            VStack(spacing: 0) {
                let entries = (day?.entries ?? []).reversed()
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Rectangle().fill(NoopHTMLColor.border).frame(height: 1) }
                    HStack(spacing: NoopSpace.s) {
                        NoopGlossDisc(symbol: NoopWaterTone.symbol(e.kind), tint: NoopWaterTone.drink(e.kind), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.kind.name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Text(e.loggedAt.formatted(date: .omitted, time: .shortened))
                                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        }
                        Spacer()
                        Text("\(e.amountMl) ml").font(NoopHTMLFont.outfit(NoopType.subhead)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                        NoopIconButton(systemImage: "xmark", label: String(localized: "Remove \(e.kind.name) at \(e.loggedAt.formatted(date: .omitted, time: .shortened))")) {
                            removeShown(e.id)
                            Task { await repo.deleteDrink(e); await reload() }
                        }
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .frame(minHeight: 56)
                }

                ForEach(day?.foodDrinks ?? []) { d in
                    if !(day?.entries.isEmpty ?? true) || d.id != day?.foodDrinks.first?.id {
                        Rectangle().fill(NoopHTMLColor.border).frame(height: 1)
                    }
                    HStack(spacing: NoopSpace.s) {
                        NoopGlossDisc(symbol: NoopWaterTone.symbol(d.kind), tint: NoopWaterTone.drink(d.kind), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Text(d.at.map { String(localized: "\($0.formatted(date: .omitted, time: .shortened)) · in Nutrition") } ?? String(localized: "In Nutrition"))
                                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        }
                        Spacer()
                        Text("\(Int(d.ml.rounded())) ml").font(NoopHTMLFont.outfit(NoopType.subhead)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .frame(minHeight: 56)
                }
                if (day?.entries.isEmpty ?? true) && (day?.foodDrinks.isEmpty ?? true) {
                    Text("Nothing logged today yet.").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .padding(NoopSpace.l)
                }
            }
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            if let day, day.eatenMl >= 50 {
                Text("Plus \((day.eatenMl / 1000).formatted(.number.precision(.fractionLength(1)))) L of water in what you ate today.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .padding(NoopSpace.l)
            }
        }
        .noopSheetHeader { NoopSheetHeader(title: "Drinks today") { drinksOpen = false } }
        .background(NoopCanvasFill())
        .noopSheet()
    }
}

struct WaterSurface: Shape {
    var level: Double
    var phase: Double
    var amplitude: CGFloat = 3.5

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y0 = rect.maxY - rect.height * level
        let amp: CGFloat = level <= 0 ? 0 : amplitude
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for i in 0...48 {
            let x = rect.minX + rect.width * CGFloat(i) / 48
            p.addLine(to: CGPoint(x: x, y: y0 + amp * sin(CGFloat(i) / 48 * .pi * 4 + phase)))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct NoopWaterFlood: View {
    let start: Date
    let reduceMotion: Bool

    static let length: Double = 2.8
    private static let rise = 0.55, hold = 1.5

    @State private var washUp = false

    var body: some View {
        Group {
            if reduceMotion {
                NoopWaterTone.fresh[1].opacity(washUp ? 0.28 : 0)
                    .onAppear {
                        withAnimation(.easeInOut(duration: Self.length / 2)) { washUp = true }
                        withAnimation(.easeInOut(duration: Self.length / 2).delay(Self.length / 2)) { washUp = false }
                    }
            } else {
                NoopAnimatedTimeline(minimumInterval: 1 / 60) { tl in
                    let t = tl.date.timeIntervalSince(start)
                    GeometryReader { geo in
                        let level = Self.level(t)
                        ZStack {
                            LinearGradient(colors: [NoopWaterTone.fresh[0].opacity(0.9), NoopWaterTone.fresh[2].opacity(0.95)],
                                           startPoint: .top, endPoint: .bottom)
                            bubbles(t, size: geo.size, level: level)
                        }
                        .mask(WaterSurface(level: level, phase: t * 5, amplitude: 10))
                        .overlay {

                            WaterSurface(level: level, phase: t * 5, amplitude: 10)
                                .stroke(Color.white.opacity(0.45), lineWidth: 2)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func level(_ t: Double) -> Double {
        let top = 0.36
        if t < rise {
            let p = t / rise
            return top * (1 - pow(1 - p, 3)) * (1 + 0.08 * sin(p * .pi))
        }
        if t < hold { return top + 0.012 * sin((t - rise) * 6) }
        let p = min(1, (t - hold) / (length - hold))
        return top * (1 - p * p)
    }

    private func bubbles(_ t: Double, size: CGSize, level: Double) -> some View {
        let spots: [(x: CGFloat, r: CGFloat, delay: Double)] = [(0.1, 6, 0), (0.24, 4, 0.3), (0.38, 8, 0.15), (0.55, 5, 0.45),
                                                                (0.68, 7, 0.1), (0.82, 4, 0.35), (0.92, 6, 0.2), (0.46, 3, 0.6)]
        let depth = size.height * level
        return ZStack {
            ForEach(spots.indices, id: \.self) { i in
                let s = spots[i], p = ((t + s.delay).truncatingRemainder(dividingBy: 1.2)) / 1.2
                Circle().fill(Color.white.opacity(0.5 * (1 - p)))
                    .frame(width: s.r, height: s.r)
                    .position(x: s.x * size.width, y: size.height - CGFloat(p) * depth)
            }
        }
    }
}
