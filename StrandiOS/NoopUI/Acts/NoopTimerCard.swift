import SwiftUI

struct NoopTimerCard: View {
    @ObservedObject private var timer = AuraTimer.shared
    @State private var choosing = false
    @State private var minutes = 15

    @AppStorage("noop.timer.lastCustom") private var lastCustom = 0

    @State private var choosingRounds = false
    @AppStorage("noop.timer.rounds.work") private var roundsWork = 40
    @AppStorage("noop.timer.rounds.rest") private var roundsRest = 20
    @AppStorage("noop.timer.rounds.count") private var roundsCount = 8

    private static let presets: [Int] = [5, 10]
    private static let napMinutes = 20

    static let hour = 60

    private static let scale = 30

    private static var napLabel: String { String(localized: "Nap") }
    private static var timerLabel: String { String(localized: "Timer") }

    var body: some View {
        if let s = timer.state {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                running(s, now: context.date)
            }
            .sensoryFeedback(.success, trigger: s.isDone) { _, done in done }
        } else {
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                header(tone: NoopHTMLColor.aqua, title: Self.timerLabel, trailing: nil)
                if choosing { custom } else if choosingRounds { roundsEditor } else { idle }
            }
            .modifier(NoopToneCard(tone: NoopHTMLColor.aqua, strength: 0.10))
            .animation(NoopMotion.reveal, value: choosing)
            .animation(NoopMotion.reveal, value: choosingRounds)
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            minutePresets

            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopSpace.s) { tabataChip; minuteChip; ownChip }
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    HStack(spacing: NoopSpace.s) { tabataChip; minuteChip }
                    ownChip
                }
            }
        }
    }

    private var tabataChip: some View {
        NoopChip(title: String(localized: "Tabata 20/10 × 8"), systemImage: "repeat", isOn: false) {
            NoopHaptics.play(.tick)
            timer.start(intervals: .tabata, label: String(localized: "Tabata"))
        }
        .accessibilityLabel(String(localized: "Tabata: 8 rounds of 20 seconds on, 10 off"))
    }

    private var minuteChip: some View {
        NoopChip(title: String(localized: "1 min on/off × 10"), systemImage: "repeat", isOn: false) {
            NoopHaptics.play(.tick)
            timer.start(intervals: .minuteOnOff, label: String(localized: "Intervals"))
        }
        .accessibilityLabel(String(localized: "10 rounds of 1 minute on, 1 off"))
    }

    private var ownChip: some View {
        NoopChip(title: String(localized: "Your rounds"), systemImage: "slider.horizontal.3", isOn: false) {
            NoopHaptics.play(.tick)
            choosingRounds = true
        }
    }

    private var ownRounds: AuraTimer.Intervals { .init(work: roundsWork, rest: roundsRest, rounds: roundsCount) }

    private var roundsEditor: some View {
        VStack(spacing: NoopSpace.m) {
            NoopFitnessStepper(label: String(localized: "Work"), value: Self.clock(roundsWork),
                               decrement: { roundsWork = Self.step(roundsWork, by: -1, floor: 5) },
                               increment: { roundsWork = Self.step(roundsWork, by: 1, floor: 5) },
                               canDecrement: roundsWork > 5, canIncrement: roundsWork < 600)
            NoopFitnessStepper(label: String(localized: "Rest"), value: Self.clock(roundsRest),
                               decrement: { roundsRest = Self.step(roundsRest, by: -1, floor: 0) },
                               increment: { roundsRest = Self.step(roundsRest, by: 1, floor: 0) },
                               canDecrement: roundsRest > 0, canIncrement: roundsRest < 600)
            NoopFitnessStepper(label: String(localized: "Rounds"), value: "\(roundsCount)",
                               decrement: { roundsCount = max(1, roundsCount - 1) },
                               increment: { roundsCount = min(30, roundsCount + 1) },
                               canDecrement: roundsCount > 1, canIncrement: roundsCount < 30)
            Text(String(localized: "\(Self.clock(ownRounds.total)) in all"))
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.copy)
            HStack(spacing: NoopSpace.s) {
                NoopActionButton(title: String(localized: "Cancel"), variant: .secondary, size: .medium) { choosingRounds = false }
                NoopActionButton(title: String(localized: "Start"), size: .medium) {
                    timer.start(intervals: ownRounds, label: String(localized: "Rounds"))
                    choosingRounds = false
                }
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
    }

    static func step(_ seconds: Int, by direction: Int, floor: Int) -> Int {
        let size = direction > 0 ? (seconds < 60 ? 5 : seconds < 300 ? 15 : 30)
                                 : (seconds <= 60 ? 5 : seconds <= 300 ? 15 : 30)
        return min(600, max(floor, seconds + direction * size))
    }

    private var minutePresets: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Self.presets, id: \.self) { m in
                preset(String(m), caption: String(localized: "min"), arc: Double(m) / Double(Self.scale), tone: NoopHTMLColor.aqua,
                       label: String(localized: "\(m) minute timer")) {
                    timer.start(seconds: m * 60, label: Self.timerLabel)
                }
            }
            preset(String(Self.napMinutes), caption: Self.napLabel, arc: Double(Self.napMinutes) / Double(Self.scale),
                   tone: NoopHTMLColor.night, symbol: "moon.fill", label: String(localized: "20 minute nap")) {
                timer.start(seconds: Self.napMinutes * 60, label: Self.napLabel)
            }
            if lastCustom > 0, !Self.presets.contains(lastCustom), lastCustom != Self.napMinutes {
                preset(lastCustom < 60 ? String(lastCustom) : Self.length(lastCustom),
                       caption: lastCustom < 60 ? String(localized: "min") : String(localized: "last"),
                       arc: Double(lastCustom) / Double(Self.scale), tone: NoopHTMLColor.aqua,
                       label: String(localized: "\(Self.length(lastCustom)) timer")) {
                    timer.start(seconds: lastCustom * 60, label: Self.timerLabel)
                }
            }
            preset(nil, caption: String(localized: "Custom"), arc: 0, tone: NoopHTMLColor.aqua, symbol: "dial.low",
                   label: String(localized: "Custom timer")) {
                minutes = lastCustom > 0 ? lastCustom : 15
                choosing = true
            }
        }
    }

    private func preset(_ number: String?, caption: String, arc: Double, tone: Color, symbol: String? = nil,
                        label: String, action: @escaping () -> Void) -> some View {
        Button {
            NoopHaptics.play(.tick)
            action()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(tone.opacity(0.10))
                    Circle().stroke(Color.white.opacity(0.08), lineWidth: 3)
                    Circle().trim(from: 0, to: min(1, arc))
                        .stroke(tone, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if let number {
                        VStack(spacing: 0) {
                            if let symbol {
                                Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tone)
                            }
                            Text(number)
                                .font(NoopHTMLFont.outfit(number.count > 3 ? NoopType.footnote : NoopType.body, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(NoopHTMLColor.ink)
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                        }
                    } else if let symbol {
                        Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(tone)
                    }
                }
                .frame(width: 58, height: 58)
                Text(caption)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(label)
    }

    private var custom: some View {
        VStack(spacing: NoopSpace.m) {
            NoopTimerDial(minutes: $minutes, tone: NoopHTMLColor.aqua)
                .frame(maxWidth: .infinity)
            HStack(spacing: NoopSpace.s) {
                NoopActionButton(title: String(localized: "Cancel"), variant: .secondary, size: .medium) { choosing = false }
                NoopActionButton(title: String(localized: "Start"), size: .medium) {
                    lastCustom = minutes
                    timer.start(seconds: minutes * 60, label: Self.timerLabel)
                    choosing = false
                }
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
    }

    private func running(_ s: AuraTimer.State, now: Date) -> some View {
        let left = s.remaining(at: now)
        let phase = s.intervals.map { $0.phase(elapsed: s.total - left) }
        let tone = s.isDone ? NoopHTMLColor.warm : s.label == Self.napLabel ? NoopHTMLColor.night
            : phase.map { $0.working ? NoopHTMLColor.warm : NoopHTMLColor.aqua } ?? NoopHTMLColor.aqua
        let done = Double(s.total - left) / Double(max(1, s.total))
        let trailing: String = s.isDone ? String(localized: "Ended \(AppClock.hourMinute(s.doneAt ?? now))")
            : s.isPaused ? String(localized: "Paused")
            : String(localized: "Ends \(AppClock.hourMinute(s.endsAt))")
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            header(tone: tone, title: s.label, trailing: trailing)
            HStack(alignment: .center, spacing: NoopSpace.m) {
                Text(s.isDone ? String(localized: "Time's up") : Self.clock(phase?.left ?? left))
                    .font(NoopHTMLFont.outfit200(s.isDone ? NoopType.title2 : NoopType.title1 + 8))
                    .tracking(s.isDone ? 0 : -1.5)
                    .monospacedDigit()
                    .foregroundStyle(s.isDone ? tone : NoopHTMLColor.ink)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(NoopMotion.quick, value: left)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if !s.isDone {
                    ring(s, done: done, tone: tone)
                }
            }
            if let phase, let plan = s.intervals, !s.isDone {
                Text(String(localized: "\(phase.working ? String(localized: "Work") : String(localized: "Rest")) · round \(phase.round) of \(plan.rounds) · \(Self.clock(left)) in all"))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.copy)
            }
            HStack(spacing: NoopSpace.s) {
                if s.isDone {
                    NoopActionButton(title: String(localized: "Done"), size: .medium) { timer.clear() }
                } else {

                    if s.intervals == nil {
                        NoopActionButton(title: String(localized: "+1 min"), variant: .secondary,
                                         size: .small, fullWidth: false) {
                            timer.add(seconds: 60)
                        }
                    }
                    Spacer(minLength: 0)
                    NoopActionButton(title: String(localized: "Stop"), variant: .destructive, size: .small, fullWidth: false) {
                        timer.clear()
                    }
                }
            }
        }
        .modifier(NoopToneCard(tone: tone, strength: s.isDone ? 0.2 : 0.14, fill: s.isDone ? 0 : done))
    }

    private func ring(_ s: AuraTimer.State, done: Double, tone: Color) -> some View {
        Button {
            NoopHaptics.play(.tick)
            s.isPaused ? timer.resume() : timer.pause()
        } label: {
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: max(0.001, 1 - done))
                    .stroke(tone, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .scaleEffect(x: -1, y: 1)
                    .animation(.linear(duration: 1), value: done)
                Image(systemName: s.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tone)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 64, height: 64)
            .contentShape(Circle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(s.isPaused ? String(localized: "Resume") : String(localized: "Pause"))
    }

    private func header(tone: Color, title: String, trailing: String?) -> some View {
        HStack(spacing: NoopSpace.xs) {
            NoopCanonicalGlyph(name: .timer, size: 15, color: tone)
                .frame(width: 28, height: 28)
                .background(tone.opacity(0.16), in: Circle())
            Text(title)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(tone)
                    .monospacedDigit()
            }
        }
    }

    static func length(_ minutes: Int) -> String {
        minutes < 60 ? String(localized: "\(minutes) min")
            : minutes % 60 == 0 ? String(localized: "\(minutes / 60) h") : String(localized: "\(minutes / 60) h \(minutes % 60) min")
    }

    static func clock(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

private struct NoopTimerDial: View {
    @Binding var minutes: Int
    let tone: Color
    @State private var lastAngle: Double?
    @State private var exact: Double = 0

    private static let range = 1...180
    private static let side: CGFloat = 188

    var body: some View {
        let lap = minutes % NoopTimerCard.hour
        let fraction = lap == 0 ? 1 : Double(lap) / Double(NoopTimerCard.hour)
        ZStack {
            Circle().stroke(Color.white.opacity(0.07), lineWidth: 14)
            ForEach(0..<12, id: \.self) { i in
                Capsule().fill(Color.white.opacity(0.18))
                    .frame(width: 2, height: 6)
                    .offset(y: -Self.side / 2 + 20)
                    .rotationEffect(.degrees(Double(i) * 30))
            }
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(tone, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle()
                .fill(NoopHTMLColor.ink)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                .offset(y: -Self.side / 2)
                .rotationEffect(.degrees(fraction * 360))
            VStack(spacing: 2) {
                Text("\(minutes)")
                    .font(NoopHTMLFont.outfit200(NoopType.title1 + 12))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(minutes)))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(minutes >= 60 ? NoopTimerCard.length(minutes) : minutes == 1 ? String(localized: "minute") : String(localized: "minutes"))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let c = CGPoint(x: Self.side / 2, y: Self.side / 2)
                    let angle = atan2(value.location.x - c.x, c.y - value.location.y) * 180 / .pi
                    if let lastAngle {
                        var delta = angle - lastAngle
                        if delta > 180 { delta -= 360 }
                        if delta < -180 { delta += 360 }
                        exact = min(Double(Self.range.upperBound), max(Double(Self.range.lowerBound), exact + delta / 6))
                        let rounded = Int(exact.rounded())
                        if rounded != minutes { minutes = rounded }
                    } else {
                        exact = Double(minutes)
                    }
                    lastAngle = angle
                }
                .onEnded { _ in lastAngle = nil }
        )
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Length"))
        .accessibilityValue(NoopTimerCard.length(minutes))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: minutes = min(Self.range.upperBound, minutes + 1)
            case .decrement: minutes = max(Self.range.lowerBound, minutes - 1)
            @unknown default: break
            }
        }
    }
}
