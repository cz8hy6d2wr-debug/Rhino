import SwiftUI
import WhoopStore

@MainActor
enum NoopTallyData {
    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func reps(repo: Repository) async -> [Tally.Rep] {
        var out: [Tally.Rep] = []
        let today = Repository.localDayKey(Date())
        for row in await repo.logEntries(from: "2000-01-01", to: today) {
            guard let e = Tally.exercise(itemID: row.item), let amount = row.amount, amount > 0,
                  let day = dayFormat.date(from: row.day) else { continue }
            out.append(Tally.Rep(key: e.key, day: day, ts: row.start, amount: Int(amount.rounded()), fromWorkout: false))
        }
        guard let store = await repo.storeHandle() else { return out }
        let names = (try? await store.liftSetExerciseNames(deviceId: repo.deviceId)) ?? []
        for name in names where Tally.exercise(forLiftName: name, weightKg: nil) != nil {
            for h in (try? await store.liftExerciseHistory(deviceId: repo.deviceId, exercise: name)) ?? [] {
                let s = h.set
                guard !s.isWarmup, let e = Tally.exercise(forLiftName: name, weightKg: s.weightKg) else { continue }
                let amount = e.seconds ? Int((s.endTs.flatMap { end in s.startTs.map { end - $0 } }) ?? 0) : (s.reps ?? 0)
                guard amount > 0 else { continue }
                let ts = s.endTs ?? s.startTs ?? h.sessionStartTs
                out.append(Tally.Rep(key: e.key, day: Date(timeIntervalSince1970: TimeInterval(h.sessionStartTs)),
                                     ts: ts, amount: amount, fromWorkout: true))
            }
        }
        return out
    }
}

struct NoopTallySection: View {
    @Environment(Repository.self) private var repo
    var navigation: NoopNavigation

    @Binding var choosing: Bool
    @AppStorage(NoopTallyPrefs.keysKey) private var keysRaw = Tally.defaultKeys.joined(separator: ",")
    @State private var summaries: [String: Tally.Summary] = [:]
    @State private var loaded = false
    @State private var open: Tally.Exercise?

    private var shown: [Tally.Exercise] { NoopTallyPrefs.exercises(keysRaw) }

    var body: some View {
        Group {
            if loaded, summaries.values.allSatisfy({ $0.total == 0 }) {
                invite
            } else {

                HStack(spacing: 8) {
                    ForEach(shown) { e in

                        Button { if (summaries[e.key]?.total ?? 0) == 0 { navigation.plus() } else { open = e } } label: {
                            NoopTallyCard(exercise: e, summary: summaries[e.key] ?? .empty(e.key))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .contextMenu { Button("Choose your three", systemImage: "pencil") { choosing = true } }
                    }
                }
            }
        }
        .padding(.bottom, NoopSpace.sectionGap)
        .task(id: navigation.logRevision) {
            summaries = Tally.summaries(await NoopTallyData.reps(repo: repo))
            loaded = true
        }
        .sheet(item: $open) { e in
            NoopTallyDetailSheet(exercise: e, summary: summaries[e.key] ?? .empty(e.key)) { open = nil }
                .noopSheet()
        }
        .sheet(isPresented: $choosing) { NoopTallyPicker { choosing = false }.noopSheet() }
    }

    private var invite: some View {
        Button { navigation.plus() } label: {
            HStack(spacing: 12) {
                HStack(spacing: -10) {
                    ForEach(shown) { e in
                        NoopLogTile(symbol: e.symbol, tint: Color(hex: UInt32(e.hue)), side: 34,
                                    picture: LogCatalog.item(id: e.itemID)?.picture)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Count the reps between everything").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text("Ten pull-ups on the way past the bar: tap + and type \u{201C}10 pull-ups\u{201D}.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(NoopSpace.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(NoopHTMLColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopTallyCard: View {
    let exercise: Tally.Exercise
    let summary: Tally.Summary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownTotal = 0

    var body: some View {
        let hue = Color(hex: UInt32(exercise.hue))
        let started = summary.total > 0
        VStack(alignment: .leading, spacing: 6) {
            NoopLogTile(symbol: exercise.symbol, tint: hue, side: 30, picture: LogCatalog.item(id: exercise.itemID)?.picture)
            Text(exercise.seconds ? Tally.holdText(shownTotal) : shownTotal.formatted())
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).monospacedDigit()
                .foregroundStyle(started ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                .contentTransition(.numericText(value: Double(shownTotal)))
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(Tally.shortHeadline(summary, of: exercise, today: Date()))
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(started ? hue : NoopHTMLColor.copy)
                .lineLimit(1).minimumScaleFactor(0.8)
            NoopTallyBars(summary: summary, hue: hue, days: 7)
                .frame(height: 14)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [hue.opacity(started ? 0.14 : 0.06), NoopHTMLColor.card], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(hue.opacity(started ? 0.22 : 0.1), lineWidth: 0.5))
        .onAppear { roll(to: summary.total) }
        .onChange(of: summary.total) { _, total in roll(to: total) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(exercise.name.noopLocalized), \(Tally.amountText(summary.total, of: exercise))"))
        .accessibilityValue(Text(Tally.headline(summary, of: exercise, today: Date())))
    }

    private func roll(to total: Int) {
        guard !reduceMotion, total > shownTotal else { shownTotal = total; return }
        withAnimation(.smooth(duration: 0.9)) { shownTotal = total }
    }

    static func since(_ day: Date) -> String {
        Calendar.current.isDate(day, equalTo: Date(), toGranularity: .year)
            ? day.formatted(.dateTime.month(.abbreviated).day())
            : day.formatted(.dateTime.month(.wide).year())
    }
}

struct NoopTallyBars: View {
    let summary: Tally.Summary
    let hue: Color
    let days: Int

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let values = (0..<days).reversed().map { i in summary.byDay[cal.date(byAdding: .day, value: -i, to: today) ?? today] ?? 0 }
        let top = max(1, values.max() ?? 1)
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(v > 0 ? hue.opacity(i == values.count - 1 ? 1 : 0.75) : NoopHTMLColor.border)
                        .frame(height: v > 0 ? max(3, g.size.height * CGFloat(v) / CGFloat(top)) : 3)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

struct NoopTallyDetailSheet: View {
    let exercise: Tally.Exercise
    let summary: Tally.Summary
    let close: () -> Void

    var body: some View {
        let hue = Color(hex: UInt32(exercise.hue))
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(exercise.seconds ? Tally.holdText(summary.total) : summary.total.formatted())
                        .font(NoopHTMLFont.outfit(56, weight: .light)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                    if let first = summary.firstDay {
                        Text("since \(NoopTallyCard.since(first))").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    }
                    if summary.workouts > 0 {
                        Text("\(Tally.amountText(summary.quick, of: exercise)) between everything \u{00B7} \(Tally.amountText(summary.workouts, of: exercise)) in workouts")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                    }
                    Text(Tally.headline(summary, of: exercise, today: Date()))
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(hue)
                }

                block("Day by day") { NoopTallyYear(summary: summary, hue: hue).frame(height: 7 * 11 + 6 * 2) }
                block("When you do them") { hours(hue) }
                block("Bests") { bests }
                block("Milestones") { milestones(hue) }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader { NoopSheetHeader(title: exercise.name.noopLocalized, close: close) }
    }

    private func block<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).textCase(.uppercase).tracking(1.2)
                .foregroundStyle(NoopHTMLColor.copy)
            content()
        }
    }

    private func hours(_ hue: Color) -> some View {
        let top = max(1, summary.hours.max() ?? 1)
        let peak = summary.hours.indices.max { summary.hours[$0] < summary.hours[$1] }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<24, id: \.self) { h in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(summary.hours[h] > 0 ? hue.opacity(h == peak ? 1 : 0.6) : NoopHTMLColor.border)
                        .frame(height: summary.hours[h] > 0 ? max(3, 56 * CGFloat(summary.hours[h]) / CGFloat(top)) : 3)
                }
            }
            .frame(height: 56, alignment: .bottom)
            if let peak, summary.hours[peak] > 0 {
                let at = Calendar.current.date(bySettingHour: peak, minute: 0, second: 0, of: Date()) ?? Date()
                Text("Most of yours happen around \(at.formatted(date: .omitted, time: .shortened))")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
    }

    private var bests: some View {
        VStack(spacing: 8) {
            row("Best set", Tally.amountText(summary.bestSet, of: exercise))
            if let day = summary.bestDay {
                row("Best day", "\(Tally.amountText(summary.bestDayAmount, of: exercise)) \u{00B7} \(day.formatted(.dateTime.month(.abbreviated).day()))")
            }
            row("Days with a set", "\(summary.byDay.count)")
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
            Spacer()
            Text(value).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
        }
        .padding(.vertical, 4)
    }

    private func milestones(_ hue: Color) -> some View {
        let reached = Tally.milestones.filter { $0 <= summary.total }
        let next = Tally.nextMilestone(after: summary.total)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(reached, id: \.self) { m in badge(m.formatted(), lit: true, hue: hue) }
                if let next { badge(next.formatted(), lit: false, hue: hue) }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let next {
                Text("\((next - summary.total).formatted()) to go").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .offset(y: 22)
            }
        }
        .padding(.bottom, next == nil ? 0 : 22)
    }

    private func badge(_ text: String, lit: Bool, hue: Color) -> some View {
        Text(text).font(NoopHTMLFont.sans(NoopType.footnote, weight: .bold)).monospacedDigit()
            .foregroundStyle(lit ? NoopHTMLColor.canvas : NoopHTMLColor.copy)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(lit ? AnyShapeStyle(hue) : AnyShapeStyle(NoopHTMLColor.border), in: Capsule())
    }
}

struct NoopTallyYear: View {
    let summary: Tally.Summary
    let hue: Color

    var body: some View {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let today = cal.startOfDay(for: Date())
        let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let top = max(1, summary.byDay.values.max() ?? 1)
        return GeometryReader { g in
            let weeks = max(1, Int((g.size.width + 2) / 13))
            HStack(alignment: .top, spacing: 2) {
                ForEach(0..<weeks, id: \.self) { w in
                    VStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { d in
                            let day = cal.date(byAdding: .day, value: d - (weeks - 1 - w) * 7, to: weekStart) ?? today
                            let v = summary.byDay[day] ?? 0
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(day > today ? Color.clear : v > 0 ? hue.opacity(0.3 + 0.7 * Double(v) / Double(top)) : NoopHTMLColor.border)
                                .frame(width: 11, height: 11)
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
