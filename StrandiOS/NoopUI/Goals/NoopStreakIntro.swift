#if os(iOS)
import SwiftUI
import StrandDesign
import StrandFitness

struct NoopStreakIntro: View {

    static let seenKey = "noop.streaks.introSeen"

    let done: () -> Void

    @State private var step = 0
    @State private var lit = false
    @State private var burst: Date?
    @State private var filled = 0
    @State private var told = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let last = 3

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [NoopHTMLColor.warm.opacity(lit ? 0.2 : 0), .clear],
                           center: .init(x: 0.5, y: 0.34), startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                Spacer()
                Group {
                    switch step {
                    case 0: fire
                    case 1: week
                    case 2: chest
                    default: flames
                    }
                }
                .frame(height: 260)
                words
                    .padding(.top, NoopSpace.xl)
                Spacer()
                NoopActionButton(title: buttonTitle) { advance() }
                    .environment(\.noopAccent, .of(NoopHTMLColor.warm))
                    .padding(.horizontal, NoopSpace.l)
                    .opacity(told ? 1 : 0)
                    .disabled(!told)
            }
            .padding(.bottom, NoopSpace.l)
        }
        .overlay(alignment: .topTrailing) {
            if step < last {
                Button("Skip") { done() }
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.muted)
                    .frame(minWidth: 44, minHeight: 44)
                    .padding(.horizontal, NoopSpace.m)
            }
        }
        .task(id: step) { await play() }
    }

    private var fire: some View {
        ZStack {
            NoopStreakFlame(count: lit ? 1 : 0, size: 150, breathes: lit)
                .scaleEffect(lit || reduceMotion ? 1 : 0.86, anchor: .bottom)
            if let burst, !reduceMotion { NoopSparkBurst(start: burst, colors: [NoopHTMLColor.warm, NoopLegBar.warmTop], count: 24, origin: CGPoint(x: 0.5, y: 0.6)) }
        }
    }

    private var week: some View {
        VStack(spacing: NoopSpace.xxl) {
            NoopStreakFlame(count: 1, size: CGFloat(84 + filled * 6), breathes: true)
                .frame(height: 140, alignment: .bottom)
            HStack(spacing: NoopSpace.xs) {
                ForEach(0..<7, id: \.self) { i in
                    let on = i < filled
                    Circle()
                        .fill(on ? NoopHTMLColor.warm : Color.white.opacity(0.07))
                        .frame(width: 36, height: 36)
                        .overlay {
                            Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                                .foregroundStyle(NoopHTMLColor.warmInk)
                                .opacity(on ? 1 : 0)
                        }
                        .scaleEffect(on && !reduceMotion ? 1 : 0.92)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var chest: some View {
        NoopLegBar(challenge: StreakChallenge(target: 7, acceptedAt: Date(), runStart: nil, startCount: 0, base: 0),
                   done: 7, chest: .rare, from: 0, hero: true)
            .padding(.horizontal, NoopSpace.xl)
    }

    private var flames: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: NoopSpace.xs), count: 5), spacing: NoopSpace.m) {
            NoopStreakFlame(count: 1, size: 44, skin: .ember)
            ForEach(NoopFlameSkin.catalog) { skin in
                Image(systemName: "flame.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(skin.glow.opacity(0.28))
                    .frame(height: 48)
            }
        }
        .padding(.horizontal, NoopSpace.xl)
        .accessibilityHidden(true)
    }

    private var title: String {
        switch step {
        case 0: lit ? "It's yours now" : "Keep a fire"
        case 1: "Tend it"
        case 2: "Reach the chest"
        default: "Ten flames"
        }
    }

    private var line: String {
        switch step {
        case 0: lit ? "Leave it one night and it goes cold." : "Long before anyone counted steps, people kept one."
        case 1: "Train and it grows. Earned rest still counts. A freeze covers a missed day."
        case 2: "Every stretch ends in one. You only learn what's inside when it opens."
        default: "Tended long enough, a fire changes colour. None can be bought."
        }
    }

    private var words: some View {
        VStack(spacing: NoopSpace.s) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).tracking(-0.6)
                .foregroundStyle(NoopHTMLColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text(line.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.body)).foregroundStyle(NoopHTMLColor.inkSoft)
                .multilineTextAlignment(.center).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, NoopSpace.xxl)
        .id("\(step)-\(lit)")
        .transition(.opacity)
    }

    private var buttonTitle: String {
        switch step {
        case 0: lit ? "Go on" : "Light it"
        case last: "I'll keep it"
        default: "Go on"
        }
    }

    private func advance() {
        if step == 0, !lit { ignite(); return }
        if step == last {
            NoopHaptics.play(.settle)
            done()
            return
        }
        NoopHaptics.play(.pageTurn)
        noopWithAnimation(NoopMotion.glide) { told = false; step += 1 }
    }

    private func ignite() {
        told = false
        NoopHaptics.play(.streakUp)
        Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0 : NoopHaptics.streakHitAt))
            burst = Date()
            noopWithAnimation(.spring(duration: 0.5, bounce: 0.3)) { lit = true }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 700))
            noopWithAnimation(NoopMotion.glide) { told = true }
        }
    }

    private func play() async {
        switch step {
        case 1:
            try? await Task.sleep(for: .milliseconds(350))
            for i in 1...7 {
                if Task.isCancelled { return }
                NoopHaptics.play(.tick)
                noopWithAnimation(.spring(duration: 0.3, bounce: 0.4)) { filled = i }
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 170))
            }
        case 2:
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 1500))
        default:
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 500))
        }
        if !Task.isCancelled { noopWithAnimation(NoopMotion.glide) { told = true } }
    }
}
#endif
