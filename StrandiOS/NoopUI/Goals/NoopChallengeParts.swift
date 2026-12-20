#if os(iOS)
import SwiftUI
import StrandFitness

struct NoopChallengePanel: View {
    @ObservedObject private var store = NoopGoalsStore.shared
    @State private var previewing = false

    @MainActor static var hasContent: Bool { NoopGoalsStore.shared.legShown != nil }

    var body: some View {
        if let (c, done) = store.legShown {
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                if case let .broken(_, at)? = store.challengeEnd {
                    Text("Last run ended at \(at)")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                }
                NoopLegBar(challenge: c, done: done, chest: RewardChest.tier(forLeg: c.legStart, target: c.target),
                           onChest: { previewing = true })
            }
            .padding(.horizontal, NoopSpace.m)
            .padding(.vertical, NoopSpace.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).fill(NoopHTMLColor.card))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            .sheet(isPresented: $previewing) {
                NoopChestPreviewSheet(tier: RewardChest.tier(forLeg: c.legStart, target: c.target), target: c.target, done: done)
                    .noopFloatingSheet(height: 560)
            }
        }
    }
}

struct NoopLegBar: View {
    let challenge: StreakChallenge
    let done: Int
    let chest: RewardChest.Tier
    var from: Int?
    var hero = false

    var onChest: (() -> Void)?

    @State private var shown: Double?
    @State private var arrived = false
    @State private var nudge = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var start: Int { challenge.legStart }
    private var span: Double { Double(max(1, challenge.target - start)) }
    private func share(_ n: Int) -> Double { min(1, max(0, Double(n - start) / span)) }
    private var reached: Bool { done >= challenge.target }

    private var close: Bool { !reached && challenge.target - done <= 2 }
    private var trackHeight: CGFloat { hero ? 16 : 12 }
    private var chestSize: CGFloat { hero ? 46 : 36 }

    var body: some View {
        let fill = shown ?? share(done)
        HStack(spacing: hero ? 12 : 10) {
            if start > 0 { NoopDayBadge(day: start, lit: true, hero: hero) }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(LinearGradient(colors: [NoopLegBar.warmTop, NoopHTMLColor.warm], startPoint: .top, endPoint: .bottom))

                        .overlay(alignment: .top) {
                            Capsule().fill(Color.white.opacity(0.32))
                                .frame(height: trackHeight * 0.22)
                                .padding(.horizontal, trackHeight * 0.45)
                                .padding(.top, trackHeight * 0.2)
                        }
                        .frame(width: fill > 0 ? max(trackHeight, geo.size.width * fill) : 0)
                        .opacity(fill > 0 ? 1 : 0)
                }
            }
            .frame(height: trackHeight)
            if let onChest {
                Button { NoopHaptics.play(.lift); onChest() } label: { chestEnd }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel(String(localized: "Chest at day \(challenge.target)"))
                    .accessibilityHint("Shows what it can hold")
            } else {
                chestEnd
            }
        }
        .frame(height: chestSize + 18)
        .onAppear { land() }
        .onChange(of: done) { _, now in
            noopWithAnimation(NoopMotion.glide) { shown = share(now) }
            if now >= challenge.target { arrive() }
        }
        .accessibilityElement()
        .accessibilityLabel(reached ? String(localized: "Day \(challenge.target) reached, chest earned")
                            : String(localized: "Day \(done) of \(challenge.target). A chest at day \(challenge.target)"))
    }

    private var chestEnd: some View {
        ZStack(alignment: .bottom) {

            Circle().fill(NoopHTMLColor.warm.opacity(arrived ? 0.35 : close ? 0.18 : 0))
                .frame(width: chestSize * 1.3, height: chestSize * 1.3)
                .blur(radius: chestSize * 0.3)
                .offset(y: -chestSize * 0.25)
            NoopChestArt(tier: chest, size: chestSize)
                .frame(width: chestSize, height: chestSize * 0.92, alignment: .top)
                .saturation(arrived || reached ? 1 : 0.75)
                .scaleEffect(arrived && !reduceMotion ? 1.08 : 1, anchor: .bottom)

                .rotationEffect(.degrees(nudge ? 5 : 0), anchor: .bottom)

                .offset(y: -chestSize * 0.36)
            NoopDayBadge(day: challenge.target, lit: reached, hero: hero)
        }
        .frame(width: max(chestSize, 34))
        .task(id: close && !reduceMotion) {
            guard close, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                for _ in 0..<2 {
                    withAnimation(.easeInOut(duration: 0.09)) { nudge = true }
                    try? await Task.sleep(for: .milliseconds(90))
                    withAnimation(.easeInOut(duration: 0.09)) { nudge = false }
                    try? await Task.sleep(for: .milliseconds(90))
                }
            }
        }
    }

    private func land() {
        guard let from, from < done, !reduceMotion else { shown = nil; return }
        shown = share(from)
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            noopWithAnimation(.spring(duration: 0.7, bounce: 0.12)) { shown = share(done) }
            if reached {
                try? await Task.sleep(for: .milliseconds(520))
                arrive()
            }
        }
    }

    private func arrive() {
        guard !arrived else { return }
        NoopHaptics.play(.goalReached)
        noopWithAnimation(.spring(duration: 0.5, bounce: 0.35)) { arrived = true }
    }

    static let warmTop = Color(hex: 0xFFC56B)
}

struct NoopDayBadge: View {
    let day: Int
    let lit: Bool
    var hero = false

    var body: some View {
        Text("\(day)")
            .font(NoopHTMLFont.sans(hero ? NoopType.footnote : NoopType.caption, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(lit ? NoopHTMLColor.warmInk : NoopHTMLColor.inkSoft)
            .padding(.horizontal, hero ? 9 : 7)
            .frame(minWidth: hero ? 30 : 26, minHeight: hero ? 22 : 19)
            .background(Capsule().fill(lit ? NoopHTMLColor.warm : NoopHTMLColor.cardRaised))
            .overlay(Capsule().strokeBorder(lit ? Color.white.opacity(0.25) : NoopHTMLColor.borderStrong, lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct NoopNextLegView: View {

    let from: Int
    let options: [Int]
    let done: () -> Void

    @ObservedObject private var store = NoopGoalsStore.shared
    @State private var picked: Int
    @State private var shown = false
    @State private var hop = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(from: Int, options: [Int], done: @escaping () -> Void) {
        self.from = from; self.options = options; self.done = done
        _picked = State(initialValue: options.last ?? 0)
    }

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [NoopHTMLColor.warm.opacity(shown ? 0.16 : 0), .clear],
                           center: .init(x: 0.5, y: 0.42), startRadius: 10, endRadius: 380)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                Spacer()
                Text("Next chest")
                    .font(NoopHTMLFont.sans(NoopType.title2, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown || reduceMotion ? 0 : 8)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: NoopSpace.m) {
                    ForEach(Array(options.enumerated()), id: \.element) { i, days in
                        option(days, far: i == options.count - 1)
                            .opacity(shown ? 1 : 0)
                            .offset(y: shown || reduceMotion ? 0 : 16)
                            .scaleEffect(shown || reduceMotion ? 1 : 0.96)
                            .animation(reduceMotion ? nil : NoopMotion.glide.delay(0.12 + 0.05 * Double(i)), value: shown)
                    }
                }
                .padding(.horizontal, NoopSpace.l)
                .padding(.top, NoopSpace.xxl)
                Spacer()
                NoopActionButton(title: "I'm in") {
                    NoopHaptics.play(.add)
                    store.chooseLeg(picked)
                    done()
                }
                .environment(\.noopAccent, .of(NoopHTMLColor.warm))
                .padding(.horizontal, NoopSpace.l)
                .opacity(shown ? 1 : 0)
            }
            .padding(.bottom, NoopSpace.l)
        }
        .onAppear { noopWithAnimation(NoopMotion.reveal) { shown = true } }
    }

    private func option(_ days: Int, far: Bool) -> some View {
        let on = picked == days
        let tier = RewardChest.tier(forLeg: from, target: days)
        let size: CGFloat = far ? 96 : 72
        return Button {
            guard !on else { return }
            NoopHaptics.play(.tick)
            noopWithAnimation(NoopMotion.pop) { picked = days }
            hop += 1
        } label: {
            VStack(spacing: NoopSpace.s) {
                NoopChestArt(tier: tier, size: size)
                    .frame(width: size, height: size * 0.92, alignment: .top)
                    .frame(height: 96 * 0.92, alignment: .bottom)
                    .saturation(on ? 1 : 0.6)
                    .keyframeAnimator(initialValue: 0.0, trigger: on ? hop : -1) { v, y in
                        v.offset(y: reduceMotion ? 0 : y)
                    } keyframes: { _ in
                        KeyframeTrack {
                            SpringKeyframe(-10, duration: 0.16, spring: .snappy)
                            SpringKeyframe(0, duration: 0.4, spring: .bouncy)
                        }
                    }
                    .padding(.bottom, NoopSpace.xs)
                Text("\(days)")
                    .font(NoopHTMLFont.outfit(NoopType.display / 2, weight: .light)).tracking(-2).monospacedDigit()
                    .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.inkSoft)
                Text("days")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(on ? NoopHTMLColor.warm : NoopHTMLColor.muted)
                    .padding(.top, -6)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, NoopSpace.xl)
            .padding(.bottom, NoopSpace.l)
            .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .fill(on ? NoopHTMLColor.warm.opacity(0.09) : NoopHTMLColor.card))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(on ? NoopHTMLColor.warm : NoopHTMLColor.border, lineWidth: on ? 1.5 : 0.5))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(NoopHTMLColor.warmInk, NoopHTMLColor.warm)
                    .padding(NoopSpace.s)
                    .opacity(on ? 1 : 0)
                    .scaleEffect(on || reduceMotion ? 1 : 0.6)
            }
            .scaleEffect(on ? 1 : 0.97)
        }
        .buttonStyle(NoopLegPress())
        .accessibilityLabel(far ? String(localized: "\(days) days, bigger chest") : String(localized: "\(days) days, chest"))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct NoopLegPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(NoopMotion.quick, value: configuration.isPressed)
    }
}
#endif
