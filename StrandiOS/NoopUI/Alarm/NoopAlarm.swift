import SwiftUI

enum NoopAlarmTarget: Identifiable, Equatable {
    case main, extra(UUID), newAlarm, oneOff
    var id: String {
        switch self {
        case .main: "main"
        case .extra(let id): id.uuidString
        case .newAlarm: "new"
        case .oneOff: "oneOff"
        }
    }
}

enum NoopAlarmText {
    static func minutes(of date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func days(_ weekdays: Set<Int>) -> String {
        let valid = weekdays.filter { (1...7).contains($0) }
        if valid.isEmpty || valid.count == 7 { return String(localized: "Every day") }
        if valid == [2, 3, 4, 5, 6] { return String(localized: "Weekdays") }
        if valid == [1, 7] { return String(localized: "Weekends") }
        let symbols = Calendar.current.shortWeekdaySymbols
        return NoopAlarmDays.order.filter(valid.contains).map { symbols[$0 - 1] }.formatted(.list(type: .and, width: .narrow))
    }

    static func day(_ date: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return String(localized: "Today") }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: t) {
            return String(localized: "Tomorrow")
        }
        return date.formatted(.dateTime.weekday(.wide))
    }

    static func until(_ date: Date, now: Date = Date()) -> String {
        let total = max(0, Int(date.timeIntervalSince(now) / 60))
        let d = total / 1440, h = total % 1440 / 60, m = total % 60
        if d > 0 { return String(localized: "\(d) d \(h) h") }
        return h == 0 ? String(localized: "\(m) min") : String(localized: "\(h) h \(m) min")
    }
}

struct NoopAlarmClock: View {
    let date: Date
    let size: CGFloat
    var color: Color = NoopHTMLColor.ink

    var body: some View {
        let (digits, period) = Self.parts(date)
        HStack(alignment: .firstTextBaseline, spacing: size * 0.08) {
            Text(digits)
                .font(NoopHTMLFont.outfit200(size))
                .tracking(-size * 0.045)
                .monospacedDigit()
            if let period {
                Text(period)
                    .font(NoopHTMLFont.sans(max(NoopType.caption, size * 0.3), weight: .medium))
                    .foregroundStyle(color.opacity(0.7))
            }
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppClock.hourMinute(date))
    }

    static func parts(_ date: Date) -> (String, String?) {
        guard !AppClock.uses24Hour else { return (AppClock.hourMinute(date), nil) }
        let f = DateFormatter()
        f.locale = AppClock.activeLocale
        f.dateFormat = "h:mm"
        let digits = f.string(from: date)
        f.dateFormat = "a"
        return (digits, f.string(from: date))
    }

    init(date: Date, size: CGFloat, color: Color = NoopHTMLColor.ink) {
        self.date = date; self.size = size; self.color = color
    }

    init(minutes: Int, size: CGFloat, color: Color = NoopHTMLColor.ink) {
        let m = ((minutes % 1440) + 1440) % 1440
        self.init(date: Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date(),
                  size: size, color: color)
    }
}

enum NoopAlarmDays {

    static let order = [2, 3, 4, 5, 6, 7, 1]
}

struct NoopAlarmHero: View {
    @EnvironmentObject private var behavior: BehaviorStore
    @Environment(AppModel.self) private var model
    @AppStorage("alarm.skippedWake") private var skippedRaw: Double = 0
    @AppStorage("alarm.oneOff") private var oneOffRaw: Double = 0
    @AppStorage("alarm.extraSchedules") private var extrasRaw: Data = Data()
    let edit: (NoopAlarmTarget) -> Void

    private static let height: CGFloat = 214

    var body: some View {
        let _ = (skippedRaw, oneOffRaw, extrasRaw)
        TimelineView(.everyMinute) { context in
            let next = model.nextWakeAlarm
            VStack(spacing: 0) {
                Text(topLine(next: next, now: context.date))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .noopCapsTracking(1.25)
                    .textCase(.uppercase)
                    .monospacedDigit()
                    .foregroundStyle(next == nil ? NoopHTMLColor.muted : NoopHTMLColor.night)
                    .contentTransition(.numericText())
                Button { edit(next.map(source(of:)) ?? .main) } label: {
                    NoopAlarmClock(date: next ?? mainAlarmDate, size: 82,
                                   color: next == nil ? NoopHTMLColor.faint : NoopHTMLColor.ink)
                        .contentTransition(.numericText())
                        .frame(minHeight: 77)
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityHint("Change this alarm")
                .padding(.top, NoopSpace.s)
                Spacer(minLength: 0)
                action(next: next)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .animation(NoopMotion.reveal, value: next)
            .sensoryFeedback(.impact(weight: .light), trigger: next == nil)
        }
    }

    private func topLine(next: Date?, now: Date) -> String {
        guard let next else { return String(localized: "Off") }
        return NoopAlarmText.day(next, now: now) + " · " + String(localized: "in \(NoopAlarmText.until(next, now: now))")
    }

    private var mainAlarmDate: Date {
        Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(behavior.smartAlarmMinutes * 60))
    }

    @ViewBuilder private func action(next: Date?) -> some View {
        if next == nil {
            NoopActionButton(title: "Turn on", variant: .primary, size: .large, fullWidth: false) {
                behavior.smartAlarmEnabled = true
                model.applySmartAlarm()
                Task { await WakeAlarm.requestAccess(); model.applySmartAlarm() }
            }
        } else if WakeSchedules.skipped != nil {
            NoopActionButton(title: "Undo skip", variant: .secondary, size: .large, fullWidth: false) {
                model.unskipWake()
            }
        } else {
            NoopActionButton(title: "Skip this one", variant: .secondary, size: .large, fullWidth: false) {
                model.skipNextWake()
            }
            .accessibilityHint("The next alarm will not ring. The ones after it still do.")
        }
    }

    private func source(of next: Date) -> NoopAlarmTarget {
        if let oneOff = WakeSchedules.oneOff, abs(oneOff.timeIntervalSince(next)) < 30 { return .oneOff }
        let m = NoopAlarmText.minutes(of: next)
        if behavior.smartAlarmEnabled, behavior.smartAlarmMinutes == m { return .main }
        if let extra = WakeSchedules.extras.first(where: { $0.enabled && $0.minutes == m }) { return .extra(extra.id) }
        return .main
    }
}

struct NoopAlarmList: View {
    @EnvironmentObject private var behavior: BehaviorStore
    @Environment(AppModel.self) private var model
    @AppStorage("alarm.oneOff") private var oneOffRaw: Double = 0
    @AppStorage("alarm.extraSchedules") private var extrasRaw: Data = Data()
    let edit: (NoopAlarmTarget) -> Void

    var body: some View {
        let _ = (oneOffRaw, extrasRaw)
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopAlarmLabel("Alarms")
            VStack(spacing: 0) {
                row(minutes: behavior.smartAlarmMinutes, detail: NoopAlarmText.days(behavior.smartAlarmWeekdays),
                    on: behavior.smartAlarmEnabled, target: .main) {
                    behavior.smartAlarmEnabled.toggle()
                    turnedOn(behavior.smartAlarmEnabled)
                }
                ForEach(WakeSchedules.extras) { extra in
                    divider
                    row(minutes: extra.minutes, detail: NoopAlarmText.days(extra.weekdays),
                        on: extra.enabled, target: .extra(extra.id)) {
                        var list = WakeSchedules.extras
                        guard let i = list.firstIndex(where: { $0.id == extra.id }) else { return }
                        list[i].enabled.toggle()
                        WakeSchedules.extras = list
                        turnedOn(list[i].enabled)
                    }
                }
                if let oneOff = WakeSchedules.oneOff {
                    divider
                    oneOffRow(oneOff)
                }
                divider
                Button { edit(.newAlarm) } label: {
                    HStack(spacing: NoopSpace.s) {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.night)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(NoopHTMLColor.night.opacity(0.16)))
                        Text("Add an alarm")
                            .font(NoopHTMLFont.sans(NoopType.subhead))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .background(NoopAlarmCard())
        }
    }

    private var divider: some View {
        Divider().overlay(NoopHTMLColor.border).frame(height: 0.5)
    }

    private func row(minutes: Int, detail: String, on: Bool, target: NoopAlarmTarget,
                     toggle: @escaping () -> Void) -> some View {
        HStack(spacing: NoopSpace.s) {
            Button { edit(target) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    NoopAlarmClock(minutes: minutes, size: 36, color: on ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                    Text(detail.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(on ? NoopHTMLColor.copy : NoopHTMLColor.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
            NoopSwitch(isOn: on, action: toggle)
        }
        .padding(.vertical, NoopSpace.s)
        .animation(NoopMotion.toggle, value: on)
    }

    private func oneOffRow(_ date: Date) -> some View {
        HStack(spacing: NoopSpace.s) {
            Button { edit(.oneOff) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    NoopAlarmClock(date: date, size: 36)
                    Text("Just once · \(NoopAlarmText.day(date))")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
            Button { model.setOneOffWake(minutes: nil) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(NoopPlainHitStyle())
            .accessibilityLabel("Remove this alarm")
        }
        .padding(.vertical, NoopSpace.s)
    }

    private func turnedOn(_ on: Bool) {
        model.applySmartAlarm()
        if on { Task { await WakeAlarm.requestAccess(); model.applySmartAlarm() } }
    }
}

struct NoopAlarmWakeSettings: View {
    @EnvironmentObject private var behavior: BehaviorStore
    @Environment(AppModel.self) private var model
    @AppStorage(WakeTiming.phoneRingsKey) private var phoneRings = true
    @AppStorage(WakeTiming.strapOffsetKey) private var strapOffset = 0
    @AppStorage(WakeSchedules.snoozeMinutesKey) private var snoozeMinutes = 10
    @AppStorage("alarm.skippedWake") private var skippedRaw: Double = 0
    @AppStorage("alarm.oneOff") private var oneOffRaw: Double = 0
    @AppStorage("alarm.extraSchedules") private var extrasRaw: Data = Data()
    let strapBuzzes: Bool

    var fitbitBuzzes = false

    private var buzzes: Bool { strapBuzzes || fitbitBuzzes }

    var body: some View {
        let _ = (skippedRaw, oneOffRaw, extrasRaw)
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopAlarmLabel("How it wakes you")
            VStack(alignment: .leading, spacing: NoopSpace.m) {
                if model.nextWakeAlarm != nil { timeline }
                if buzzes {
                    choice("Phone rings", detail: phoneDetail) {
                        NoopTabs(options: [("At the alarm", true), ("Off", false)],
                                 selection: Binding(get: { phoneRings }, set: { phoneRings = $0; model.applySmartAlarm() }))
                    }
                    if phoneRings {
                        choice(fitbitBuzzes ? "Fitbit buzzes" : "Strap buzzes", detail: buzzDetail) {
                            NoopTabs(options: WakeTiming.strapOffsets.map { (Self.offsetLabel($0), $0) },
                                     selection: Binding(get: { strapOffset }, set: { strapOffset = $0; model.applySmartAlarm() }))
                        }
                    }
                    if fitbitBuzzes, !phoneRings {
                        Text("The Fitbit buzzes only if Aura is still running in the background. Keep the phone ring on as the safety net.")
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                choice("Snooze", detail: snoozeDetail) {
                    NoopTabs(options: [("Off", 0), ("5", 5), ("9", 9), ("10", 10), ("15", 15)],
                             selection: Binding(
                                get: { behavior.doubleTapSnooze ? snoozeMinutes : 0 },
                                set: { value in
                                    behavior.doubleTapSnooze = value > 0
                                    if value > 0 { snoozeMinutes = value }
                                    model.applySmartAlarm()
                                }))
                }
            }
            .padding(NoopSpace.cardPadding)
            .background(NoopAlarmCard())
        }
    }

    private var timeline: some View {
        let wake = model.nextWakeAlarm.map {
            WakeTiming.targets(alarm: $0, buzzes: buzzes, phoneRings: phoneRings, offset: strapOffset)
        }
        let buzzLabel = strapBuzzes ? String(localized: "Strap buzzes") : String(localized: "Fitbit buzzes")
        var steps: [(at: Date, symbol: String, label: String)] = []
        if let buzz = wake?.buzz { steps.append((buzz, "waveform", buzzLabel)) }
        if let phone = wake?.phone { steps.append((phone, "iphone.radiowaves.left.and.right", String(localized: "Phone rings"))) }

        steps = steps.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
        return HStack(spacing: NoopSpace.xs) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.chevronDim)
                }
                step(symbol: item.symbol, time: AppClock.hourMinute(item.at), label: item.label)
            }
        }
    }

    private static func offsetLabel(_ minutes: Int) -> String {
        minutes == 0 ? String(localized: "With it") : (minutes > 0 ? "+\(minutes)" : "−\(-minutes)")
    }

    private func step(symbol: String, time: String?, label: String) -> some View {
        HStack(spacing: NoopSpace.xs) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(NoopHTMLColor.night)
                .frame(width: 30, height: 30)
                .background(Circle().fill(NoopHTMLColor.night.opacity(0.14)))
            VStack(alignment: .leading, spacing: 0) {
                Text(time ?? "–")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(label.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                    .foregroundStyle(NoopHTMLColor.muted)
            }
        }

        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func choice<Control: View>(_ title: String, detail: String,
                                       @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text(detail)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
            }
            control()
        }
    }

    private var phoneDetail: String {
        if phoneRings { return String(localized: "At the alarm time") }
        return fitbitBuzzes ? String(localized: "Fitbit only") : String(localized: "Strap only")
    }

    private var buzzDetail: String {
        switch strapOffset {
        case 0: String(localized: "With the phone")
        case ..<0: String(localized: "\(-strapOffset) min before the phone")
        default: String(localized: "\(strapOffset) min after the phone")
        }
    }

    private var snoozeDetail: String {
        behavior.doubleTapSnooze
            ? String(localized: "Double tap snoozes \(snoozeMinutes) min")
            : String(localized: "Double tap stops it")
    }
}

struct NoopAlarmEditor: View {
    @EnvironmentObject private var behavior: BehaviorStore
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let target: NoopAlarmTarget

    @State private var time = Date()
    @State private var days: Set<Int> = []
    @State private var once = false
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: NoopSpace.l) {
                    if target == .newAlarm {
                        NoopTabs(options: [(String(localized: "Repeats"), false), (String(localized: "Just once"), true)], selection: $once)
                    }
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .tint(NoopHTMLColor.night)
                    Text(ringsLine)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.copy)
                        .frame(maxWidth: .infinity)
                        .contentTransition(.numericText())
                    if !isOnce { dayPicker }
                    if canDelete {
                        Button(role: .destructive) { delete() } label: {
                            Text("Delete alarm")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(Color(hex: 0xE5484D))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 52)
                                .background(NoopAlarmCard())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                }
                .padding(.horizontal, NoopSpace.l)
                .padding(.top, NoopSpace.s)
                .padding(.bottom, NoopSpace.xxl)
            }
        }
        .background(NoopCanvasFill())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: NoopAlarmText.minutes(of: time))
        .onAppear(perform: load)
    }

    private var header: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .font(NoopHTMLFont.sans(NoopType.subhead))
                .foregroundStyle(NoopHTMLColor.copy)
                .frame(minHeight: 44)
            Spacer()
            Text(title)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            Spacer()
            Button("Save") { save() }
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.night)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
    }

    private var title: String {
        switch target {
        case .newAlarm: String(localized: "New alarm")
        case .oneOff: String(localized: "Just once")
        default: String(localized: "Alarm")
        }
    }

    private var isOnce: Bool { target == .oneOff || (target == .newAlarm && once) }
    private var canDelete: Bool {
        if case .extra = target { return true }
        return target == .oneOff
    }

    private var ringsLine: String {
        let m = NoopAlarmText.minutes(of: time)
        let next = isOnce
            ? AppModel.nextSmartAlarmDate(minutes: m, weekdays: [])
            : AppModel.nextSmartAlarmDate(minutes: m, weekdays: days)
        guard let next else { return String(localized: "Pick at least one day") }
        return String(localized: "\(NoopAlarmText.day(next)), in \(NoopAlarmText.until(next))")
    }

    private var dayPicker: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopAlarmLabel("Days")
            HStack(spacing: 6) {
                ForEach(NoopAlarmDays.order, id: \.self) { dow in
                    let on = AlarmWeekdays.isSelected(dow, in: days)
                    Button { days = AlarmWeekdays.toggled(dow, in: days) } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[dow - 1])
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(on ? Color(hex: 0xC9CEE8) : NoopHTMLColor.muted)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(
                                Circle()
                                    .fill(on ? NoopHTMLColor.night.opacity(0.22) : NoopHTMLColor.card)
                                    .overlay(Circle().strokeBorder(on ? NoopHTMLColor.night.opacity(0.4) : NoopHTMLColor.border,
                                                                   lineWidth: 0.5))
                            )
                    }
                    .buttonStyle(NoopPlainHitStyle())
                    .accessibilityLabel(Calendar.current.weekdaySymbols[dow - 1])
                    .accessibilityValue(on ? "on" : "off")
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            HStack(spacing: NoopSpace.xs) {
                preset("Every day", [])
                preset("Weekdays", [2, 3, 4, 5, 6])
                preset("Weekends", [1, 7])
            }
        }
    }

    private func preset(_ label: String, _ value: Set<Int>) -> some View {
        let on = days == value || (value.isEmpty && days.count == 7)
        return Button { days = value } label: {
            Text(label.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(on ? NoopHTMLColor.nightLight : NoopHTMLColor.muted)
                .padding(.horizontal, NoopSpace.s)
                .frame(minHeight: 32)
                .background(Capsule().fill(on ? NoopHTMLColor.night.opacity(0.16) : NoopHTMLColor.card))
                .frame(minHeight: 44)
        }
        .buttonStyle(NoopPlainHitStyle())
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let cal = Calendar.current
        func date(_ m: Int) -> Date { cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date() }
        switch target {
        case .main:
            time = date(behavior.smartAlarmMinutes); days = behavior.smartAlarmWeekdays
        case .extra(let id):
            if let e = WakeSchedules.extras.first(where: { $0.id == id }) { time = date(e.minutes); days = e.weekdays }
        case .oneOff:
            time = WakeSchedules.oneOff ?? date(behavior.smartAlarmMinutes)
        case .newAlarm:
            time = date(behavior.smartAlarmMinutes); days = []
        }
    }

    private func save() {
        let m = NoopAlarmText.minutes(of: time)
        switch target {
        case .main:
            behavior.smartAlarmMinutes = m
            behavior.smartAlarmWeekdays = days
            behavior.smartAlarmEnabled = true
        case .extra(let id):
            var list = WakeSchedules.extras
            if let i = list.firstIndex(where: { $0.id == id }) {
                list[i].minutes = m; list[i].weekdays = days; list[i].enabled = true
            }
            WakeSchedules.extras = list
        case .oneOff:
            WakeSchedules.oneOff = AppModel.nextSmartAlarmDate(minutes: m, weekdays: [])
        case .newAlarm:
            if once {
                WakeSchedules.oneOff = AppModel.nextSmartAlarmDate(minutes: m, weekdays: [])
            } else {
                WakeSchedules.extras = WakeSchedules.extras + [WakeSchedule(minutes: m, weekdays: days)]
            }
        }
        model.applySmartAlarm()
        Task { await WakeAlarm.requestAccess(); model.applySmartAlarm() }
        dismiss()
    }

    private func delete() {
        switch target {
        case .extra(let id): WakeSchedules.extras = WakeSchedules.extras.filter { $0.id != id }
        case .oneOff: WakeSchedules.oneOff = nil
        default: break
        }
        model.applySmartAlarm()
        dismiss()
    }
}

struct NoopAlarmLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .noopCapsTracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(NoopHTMLColor.muted)
            .padding(.horizontal, 2)
    }
}

struct NoopAlarmCard: View {
    var body: some View {
        RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
            .fill(NoopHTMLColor.card)
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                .strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}
