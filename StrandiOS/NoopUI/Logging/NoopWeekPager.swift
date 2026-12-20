import SwiftUI
import WhoopStore

struct NoopWeekPager: View {
    let selected: String

    let today: String

    var boardHeight: CGFloat = 0

    var reveal: CGFloat = 1
    let pick: (String) -> Void

    var open: (String) -> Void = { _ in }

    @Environment(Repository.self) private var repo
    @ObservedObject private var planner = NoopPlanStore.shared
    @State private var page: Int?
    @State private var rows: [String: [LogEntryRow]] = [:]

    @State private var sleeps: [String: Double] = [:]
    @Namespace private var pill

    private static let back = 52
    private static let ahead = 8

    private var calendar: Calendar { Calendar.current }
    private var todayDate: Date { Repository.dayKeyDate(today) ?? calendar.startOfDay(for: Date()) }

    private func weekStart(_ offset: Int) -> Date {
        let base = calendar.dateInterval(of: .weekOfYear, for: todayDate)?.start ?? todayDate
        return calendar.date(byAdding: .weekOfYear, value: offset, to: base) ?? base
    }

    private func days(_ offset: Int) -> [Date] {
        let start = weekStart(offset)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private func offset(of key: String) -> Int {
        guard let date = Repository.dayKeyDate(key) else { return 0 }
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        return calendar.dateComponents([.weekOfYear], from: weekStart(0), to: start).weekOfYear ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(-Self.back...Self.ahead, id: \.self) { offset in
                        week(offset)
                            .padding(.horizontal, NoopSpace.l)
                            .containerRelativeFrame(.horizontal)
                            .id(offset)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $page)
            .frame(height: 72 + (boardHeight > 0 ? 12 + boardHeight : 0))
        }
        .onAppear { page = offset(of: selected) }
        .onChange(of: selected) { _, key in
            let target = offset(of: key)
            if page != target { noopWithAnimation(NoopMotion.settle) { page = target } }
        }
        .task(id: page) { await load(page ?? 0) }
        .sensoryFeedback(.selection, trigger: page)
    }

    private func week(_ offset: Int) -> some View {
        let dates = days(offset)
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(dates, id: \.self) { date in
                    let key = Repository.localDayKey(date)
                    dayCell(date, key: key)
                        .contentShape(Rectangle())
                        .onTapGesture { pick(key) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + summary(key))
                        .accessibilityAddTraits(key == selected ? [.isButton, .isSelected] : .isButton)
                }
            }
            if boardHeight > 0 {
                lanes(dates)
                    .frame(height: boardHeight, alignment: .top)
                    .padding(.top, 12)
                    .opacity(Double(reveal))
                    .scaleEffect(0.96 + 0.04 * reveal, anchor: .top)
            }
        }
    }

    private func dayCell(_ date: Date, key: String) -> some View {
        let isSelected = key == selected
        let isToday = key == today
        let future = key > today
        return VStack(spacing: 5) {
            Text(date.formatted(.dateTime.weekday(.narrow)))
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                .foregroundStyle(isSelected ? NoopHTMLColor.canvas.opacity(0.6) : isToday ? NoopHTMLColor.blueLight : NoopHTMLColor.muted)
            Text("\(calendar.component(.day, from: date))")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? NoopHTMLColor.canvas : future ? NoopHTMLColor.inkSoft : NoopHTMLColor.ink)
            dots(key, onInk: isSelected)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(NoopHTMLColor.ink)
                    .matchedGeometryEffect(id: "pill", in: pill)
            } else if isToday {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(NoopHTMLColor.blueLight.opacity(0.35), lineWidth: 1)
            }
        }
        .animation(NoopMotion.settle, value: selected)
    }

    private func dots(_ key: String, onInk: Bool) -> some View {
        let logged = Array(NSOrderedSet(array: (rows[key] ?? []).filter { $0.answer != false && !LogCatalog.automatic.contains($0.item) }
            .map(\.item)).compactMap { $0 as? String })
        let planned = planner.plans(on: key).filter { !$0.isDone(on: key) }.map(\.display)
        let marks = logged.prefix(3).map { (NoopLogDisplay.item($0).tint, true) } + planned.prefix(max(0, 3 - min(3, logged.count))).map { ($0.tint, false) }
        return HStack(spacing: 3) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                Group {
                    if mark.1 { Circle().fill(mark.0) } else { Circle().strokeBorder(mark.0, lineWidth: 1.2) }
                }
                .frame(width: 5, height: 5)
                .overlay { if onInk { Circle().strokeBorder(NoopHTMLColor.canvas.opacity(0.25), lineWidth: 0.5) } }
            }
        }
        .frame(height: 5)
    }

    private struct Lane: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let tint: Color
        let picture: String?

        let cells: [Cell?]
        let total: String
        var daysOn: Int { cells.compactMap { $0 }.count }
    }

    private struct Cell {

        let value: Double

        let text: String?

        var late = false
    }

    private static let caffeine: Set<String> = ["coffee", "tea", "energyDrink", "lateCaffeine"]

    private static let lateHour = 15

    private func lanes(_ dates: [Date]) -> some View {
        let keys = dates.map(Repository.localDayKey)
        let all = buildLanes(keys)
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                if all.count <= (sleeps.keys.contains(where: keys.contains) ? 1 : 0) {
                    Text("Log something this week and it shows here, one lane for each thing, across the days.")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .padding(.top, NoopSpace.xs)
                }
                ForEach(all) { lane in laneView(lane, keys: keys) }
                if let line = insight(all, keys: keys) { insightCard(line) }
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)
            .padding(.bottom, 120)
        }
        .padding(.horizontal, -10)
        .scrollIndicators(.hidden)
    }

    private func laneView(_ lane: Lane, keys: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: NoopSpace.xs) {
                NoopLogTile(symbol: lane.symbol, tint: lane.tint, side: 22, picture: lane.picture)
                Text(lane.title)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(lane.total)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
                    .monospacedDigit()
            }
            let top = lane.cells.compactMap { $0?.value }.max() ?? 1
            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { index, key in
                    cell(lane.cells[index], tint: lane.tint, top: top, isSelected: key == selected, future: key > today)
                        .contentShape(Rectangle())
                        .onTapGesture { open(key) }
                }
            }
        }
        .padding(.vertical, 10)

        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [lane.tint.opacity(0.14), NoopHTMLColor.card.opacity(0.6)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(lane.tint.opacity(0.22), lineWidth: 0.5))
                .padding(.horizontal, -10)
        }
        .accessibilityElement(children: .combine)
    }

    private func cell(_ cell: Cell?, tint: Color, top: Double, isSelected: Bool, future: Bool) -> some View {
        let depth = cell.map { 0.14 + 0.4 * min(1, $0.value / max(top, 0.0001)) } ?? 0
        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(cell == nil ? Color.white.opacity(future ? 0.015 : 0.035) : tint.opacity(depth))
            if let cell {
                if let text = cell.text {
                    Text(text)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Circle().fill(tint).frame(width: 7, height: 7)
                }
                if cell.late {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tint, lineWidth: 1.2)
                }
            }
            if isSelected {
                RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 28)
    }

    private func insightCard(_ line: (title: String, detail: String?, symbol: String, tint: Color)) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: NoopSpace.xs) {
                Image(systemName: line.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(line.tint)
                Text(line.title)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
            }
            if let detail = line.detail {
                Text(detail)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .modifier(NoopToneCard(tone: line.tint, strength: 0.16, radius: 16))
        .padding(.horizontal, -10)
    }

    private func buildLanes(_ keys: [String]) -> [Lane] {
        var out: [Lane] = []
        let nights = keys.map { sleeps[$0] }
        if nights.contains(where: { $0 != nil }) {
            let known = nights.compactMap { $0 }
            let avg = known.reduce(0, +) / Double(known.count)
            out.append(Lane(id: "sleep", title: String(localized: "Sleep"), symbol: "moon.zzz.fill", tint: NoopHTMLColor.night,
                            picture: nil,
                            cells: nights.map { $0.map { Cell(value: $0, text: $0.formatted(.number.precision(.fractionLength(1)))) } },
                            total: String(localized: "avg \(avg.formatted(.number.precision(.fractionLength(1)))) h")))
        }
        var byItem: [String: [[LogEntryRow]]] = [:]
        for (index, key) in keys.enumerated() {
            for row in rows[key] ?? [] where row.answer != false && !LogCatalog.automatic.contains(row.item) {
                var days = byItem[row.item] ?? Array(repeating: [], count: keys.count)
                days[index].append(row)
                byItem[row.item] = days
            }
        }
        var items: [Lane] = []
        for (id, days) in byItem {
            let isFood = id == FoodLog.item
            let item = NoopLogDisplay.item(id)
            let all = days.flatMap { $0 }
            let ml = all.contains { $0.unit == "ml" }
            let kg = all.contains { $0.unit == "kg" }
            let counted = item.kind == .count || isFood || days.contains { $0.count > 1 }
            let cells: [Cell?] = days.enumerated().map { index, list in
                guard !list.isEmpty else { return nil }
                let dayStart = Int((Repository.dayKeyDate(keys[index]) ?? Date()).timeIntervalSince1970)
                let late = Self.caffeine.contains(id) && list.contains { ($0.start ?? 0) >= dayStart + Self.lateHour * 3600 }
                if ml {
                    let litres = list.reduce(0) { $0 + ($1.unit == "ml" ? ($1.amount ?? 0) : 0) } / 1000
                    return Cell(value: litres, text: litres.formatted(.number.precision(.fractionLength(0...2))), late: late)
                }
                if kg, let last = list.compactMap({ $0.amount }).last {
                    return Cell(value: last, text: last.formatted(.number.precision(.fractionLength(0...1))), late: late)
                }
                let n = Double(list.count)
                return Cell(value: n, text: counted ? "\(list.count)" : nil, late: late)
            }
            let total: String
            if ml {
                let litres = cells.compactMap { $0?.value }.reduce(0, +)
                total = String(localized: "\(litres.formatted(.number.precision(.fractionLength(0...2)))) L")
            } else if kg {
                total = cells.compactMap { $0?.text }.last ?? ""
            } else if counted {
                total = String(localized: "\(all.count) this week")
            } else {
                let on = cells.compactMap { $0 }.count
                total = on == 1 ? String(localized: "1 day") : String(localized: "\(on) days")
            }
            items.append(Lane(id: id,
                              title: isFood ? String(localized: "Food") : item.name,
                              symbol: isFood ? "fork.knife" : item.symbol,
                              tint: isFood ? NoopHTMLColor.warm : item.tint,
                              picture: isFood ? "log3d-meal-plate" : item.picture,
                              cells: cells, total: total))
        }
        items.sort { ($0.daysOn, $1.title) > ($1.daysOn, $0.title) }
        return out + items
    }

    private func insight(_ lanes: [Lane], keys: [String]) -> (title: String, detail: String?, symbol: String, tint: Color)? {
        let sleep = lanes.first { $0.id == "sleep" }
        let known = sleep?.cells.compactMap { $0?.value } ?? []
        let avg = known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
        for lane in lanes where Self.caffeine.contains(lane.id) {
            guard let index = lane.cells.lastIndex(where: { $0?.late == true }),
                  let date = Repository.dayKeyDate(keys[index]) else { continue }
            let title = String(localized: "\(lane.title) after 3 PM on \(date.formatted(.dateTime.weekday(.wide)))")
            var detail: String?
            if index + 1 < keys.count, let night = sleep?.cells[index + 1]?.value, let avg {
                let diff = Int(((avg - night) * 60).rounded())
                detail = diff >= 15
                    ? String(localized: "That night you slept \(night.formatted(.number.precision(.fractionLength(1)))) h, \(diff) min under your week.")
                    : String(localized: "That night you slept \(night.formatted(.number.precision(.fractionLength(1)))) h, about your usual.")
            }
            return (title, detail, "cup.and.saucer.fill", lane.tint)
        }
        let elapsed = keys.filter { $0 <= today }.count
        guard elapsed >= 3,
              let steady = lanes.filter({ $0.id != "sleep" }).max(by: { $0.daysOn < $1.daysOn }), steady.daysOn >= 3 else { return nil }
        return (String(localized: "\(steady.title) on \(steady.daysOn) of \(elapsed) days"), nil, "checkmark.circle.fill", steady.tint)
    }

    private func summary(_ key: String) -> String {
        let n = (rows[key] ?? []).filter { $0.answer != false }.count
        let p = planner.plans(on: key).count
        return [n > 0 ? String(localized: ", \(n) logged") : "", p > 0 ? String(localized: ", \(p) planned") : ""].joined()
    }

    private func load(_ offset: Int) async {
        let from = Repository.localDayKey(weekStart(offset - 1))
        let to = Repository.localDayKey(calendar.date(byAdding: .day, value: 6, to: weekStart(offset + 1)) ?? todayDate)
        let fetched = await repo.logEntries(from: from, to: to)
        var byDay = rows
        for step in 0..<21 {
            if let date = calendar.date(byAdding: .day, value: step, to: weekStart(offset - 1)) { byDay[Repository.localDayKey(date)] = [] }
        }
        for row in fetched { byDay[row.day, default: []].append(row) }
        rows = byDay

        let start = weekStart(offset - 1)
        let back = max(2, (calendar.dateComponents([.day], from: start, to: Date()).day ?? 0) + 2)
        var nights = sleeps
        for session in await repo.allSleepSessions(days: back) {
            let key = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(session.endTs)))
            let stages = LogTimeline.stages(json: session.stagesJSON)
            let asleep = stages.isEmpty ? Double(session.endTs - session.effectiveStartTs)
                : Double(stages.filter { $0.stage != "awake" }.reduce(0) { $0 + ($1.end - $1.start) })
            nights[key] = max(nights[key] ?? 0, asleep / 3600)
        }
        sleeps = nights
    }
}
