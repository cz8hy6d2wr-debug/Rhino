import SwiftUI

struct NoopDayPill: View {
    @Binding var offset: Int
    var maxBack = 365
    let openCalendar: () -> Void

    private var date: Date { Calendar.current.date(byAdding: .day, value: -offset, to: Calendar.current.startOfDay(for: Date())) ?? Date() }

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", enabled: offset < maxBack) { offset += 1 }
            Button(action: openCalendar) {
                Text(Self.label(date, offset: offset))
                    .font(NoopHTMLFont.sans(11, weight: .bold)).noopCapsTracking(1.6)
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .contentTransition(.numericText(countsDown: offset > 0))
                    .padding(.horizontal, 10)
                    .frame(minWidth: 110, minHeight: 28)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("\(Self.label(date, offset: offset)), open the calendar")
            arrow("chevron.right", enabled: offset > 0) { offset -= 1 }
        }
        .padding(.vertical, 0.5)
        .background(Color.white.opacity(0.05), in: Capsule())
        .noopAnimation(NoopMotion.snappyShort, value: offset)
    }

    static func label(_ date: Date, offset: Int) -> String {
        offset == 0 ? String(localized: "Today").uppercased() : dayFormatter.string(from: date).uppercased()
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE MMM d"); return f
    }()

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            NoopHaptics.play(.tick)
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .heavy))
                .foregroundStyle(enabled ? NoopHTMLColor.ink : NoopHTMLColor.chevronDim)
                .frame(minWidth: 28, minHeight: 28)
                .noopHitTarget()
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(symbol == "chevron.left" ? "Previous day" : "Next day")
    }
}

struct NoopDaySwipe: ViewModifier {
    @Binding var offset: Int
    var maxBack = 365

    @GestureState private var drag: (x: CGFloat, horizontal: Bool?) = (0, nil)

    @State private var settle: CGFloat = 0

    private func reach(_ width: CGFloat) -> CGFloat {
        let next = offset + (width > 0 ? 1 : -1)
        return width * (next >= 0 && next <= maxBack ? 0.9 : 0.22)
    }

    func body(content: Content) -> some View {
        let x = drag.x + settle
        content
            .offset(x: x)
            .opacity(1 - min(0.6, abs(x) / 500))
            .simultaneousGesture(DragGesture(minimumDistance: 14)
                .updating($drag) { g, state, _ in
                    if state.horizontal == nil {
                        state.horizontal = abs(g.translation.width) > abs(g.translation.height) * 1.4
                    }
                    state.x = state.horizontal == true ? reach(g.translation.width) : 0
                }
                .onEnded { g in
                    guard abs(g.translation.width) > abs(g.translation.height) * 1.4 else { return }

                    settle = reach(g.translation.width)
                    let w = g.predictedEndTranslation.width
                    let next = offset + (w > 0 ? 1 : -1)
                    guard abs(w) > 90, next >= 0, next <= maxBack else {
                        noopWithAnimation(NoopMotion.pop) { settle = 0 }
                        return
                    }
                    let away: CGFloat = w > 0 ? 260 : -260
                    NoopHaptics.play(.tick)
                    noopWithAnimation(.easeIn(duration: 0.13)) { settle = away } completion: {
                        offset = next
                        settle = -away
                        noopWithAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { settle = 0 }
                    }
                })
    }
}

typealias NoopDayRing = (fill: Double, color: Color)

struct NoopMonthSheetMeasure: Identifiable {
    let id: String
    let title: String
    let ring: (Date) -> NoopDayRing?
}

struct NoopDayCalendarSheet: View {
    @Binding var offset: Int
    var maxBack = 365
    let metrics: [NoopMonthSheetMeasure]

    init(offset: Binding<Int>, maxBack: Int = 365, ring: @escaping (Date) -> NoopDayRing?) {
        _offset = offset
        self.maxBack = maxBack
        metrics = [NoopMonthSheetMeasure(id: "ring", title: "", ring: ring)]
    }

    init(offset: Binding<Int>, maxBack: Int = 365, metrics: [NoopMonthSheetMeasure]) {
        _offset = offset
        self.maxBack = maxBack
        self.metrics = metrics
    }

    static let height: CGFloat = 640
    private static let rowHeight: CGFloat = 66
    private static let rowGap: CGFloat = 8

    private static let window: CGFloat = 6 * (rowHeight + rowGap) + 40
    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMMM y"); return f
    }()
    private static let fullFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .full; return f
    }()

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var shown: Date?
    @State private var metricID: String?

    private var calendar: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }
    private var today: Date { calendar.startOfDay(for: Date()) }
    private var selected: Date { calendar.date(byAdding: .day, value: -offset, to: today) ?? today }
    private var metric: NoopMonthSheetMeasure { metrics.first { $0.id == metricID } ?? metrics[0] }
    private var oldest: Date { calendar.date(byAdding: .day, value: -maxBack, to: today) ?? today }

    private func firstOfMonth(_ d: Date) -> Date { calendar.date(from: calendar.dateComponents([.year, .month], from: d)) ?? d }

    private var months: [Date] {
        var out: [Date] = []
        var m = firstOfMonth(oldest)
        let last = firstOfMonth(today)
        while m <= last {
            out.append(m)
            guard let next = calendar.date(byAdding: .month, value: 1, to: m) else { break }
            m = next
        }
        return out
    }

    private var current: Date { shown ?? firstOfMonth(selected) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NoopSpace.xs) {
                Menu {
                    ForEach(months.reversed(), id: \.self) { m in
                        Button(Self.monthFormatter.string(from: m)) { go(to: m) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(Self.monthFormatter.string(from: current))
                            .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).tracking(-0.4)
                            .foregroundStyle(NoopHTMLColor.ink)
                            .contentTransition(.numericText())
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(NoopHTMLColor.faint)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "\(Self.monthFormatter.string(from: current)), go to another month"))
                Spacer()
                monthArrow("chevron.left", enabled: current > months.first ?? current) { step(-1) }
                monthArrow("chevron.right", enabled: current < months.last ?? current) { step(1) }
            }
            .padding(.top, 24).padding(.bottom, metrics.count > 1 ? 14 : 16)

            if metrics.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoopSpace.xs) {
                        ForEach(metrics) { m in
                            NoopChip(title: m.title, isOn: m.id == metric.id) { metricID = m.id }
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .padding(.horizontal, -18)
                .padding(.bottom, 14)
            }

            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, d in
                    Text(d.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.faint).frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 10)
            Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(months, id: \.self) { m in monthBlock(m).id(m) }
                }
                .scrollTargetLayout()
                .padding(.vertical, 12)
            }
            .scrollPosition(id: $shown, anchor: .top)
            .frame(height: Self.window)

            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.95), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))

            NoopSheetAction(title: "Today", enabled: offset != 0) {
                NoopHaptics.play(.tick)
                offset = 0
                dismiss()
            }
            .padding(.top, 10).padding(.bottom, 12)
        }
        .padding(.horizontal, 18)
        .onAppear { shown = firstOfMonth(selected) }
    }

    private func monthBlock(_ m: Date) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: Self.rowGap) {
            ForEach(Array(cells(m).enumerated()), id: \.offset) { _, day in
                if let day { cell(day) } else { Color.clear.frame(height: Self.rowHeight) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.monthFormatter.string(from: m))
    }

    private var weekdaySymbols: [String] {
        let s = calendar.shortWeekdaySymbols
        return Array(s[(calendar.firstWeekday - 1)...] + s[..<(calendar.firstWeekday - 1)])
    }

    private func cells(_ month: Date) -> [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    private func go(to m: Date) {
        NoopHaptics.play(.tick)
        if reduceMotion { shown = m } else { withAnimation(NoopMotion.reveal) { shown = m } }
    }

    private func step(_ by: Int) {
        guard let i = months.firstIndex(of: current), months.indices.contains(i + by) else { return }
        go(to: months[i + by])
    }

    private func monthArrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NoopIconDiscShape(size: .small) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(enabled ? NoopHTMLColor.ink : NoopHTMLColor.chevronDim)
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(symbol == "chevron.left" ? "Previous month" : "Next month")
    }

    @ViewBuilder
    private func cell(_ day: Date) -> some View {
        let closed = day > today || day < oldest
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let r = closed ? nil : metric.ring(day)
        let pill = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button {
            offset = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            NoopHaptics.play(.pass)
            dismiss()
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle().stroke(Color.white.opacity(closed ? 0.04 : 0.08), lineWidth: 3.5)
                    if let r {
                        Circle().trim(from: 0, to: max(0.03, min(1, r.fill)))
                            .stroke(r.color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: 26, height: 26)
                Text("\(calendar.component(.day, from: day))")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: isSelected || isToday ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(closed ? NoopHTMLColor.faint.opacity(0.6)
                                     : isToday ? NoopHTMLColor.blueLight : NoopHTMLColor.inkSoft)
            }
            .frame(maxWidth: .infinity).frame(height: Self.rowHeight)
            .background { if isSelected { pill.fill(Color.white.opacity(0.10)) } }
            .overlay { pill.strokeBorder(Color.white.opacity(closed ? 0.03 : 0.06), lineWidth: 1) }
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(closed)
        .accessibilityLabel(dayLabel(day, r))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func dayLabel(_ day: Date, _ r: NoopDayRing?) -> String {
        Self.fullFormatter.string(from: day) + (r.map { String(localized: ", \(Int(($0.fill * 100).rounded())) percent") } ?? String(localized: ", no reading"))
    }
}
