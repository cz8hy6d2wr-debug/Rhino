import SwiftUI
import Charts
import StrandAnalytics
import WhoopStore

struct NoopTileSheetFrame<Picture: View>: View {
    let tile: NoopTodayTile
    var tint: (Color, Color)? = nil
    let figure: String
    var unit: String? = nil
    let caption: String
    var facts: [(label: String, value: String)] = []
    var beat: Int? = nil

    var openTitle: String?
    var primary = false
    var open: (() -> Void)?
    @ViewBuilder var picture: Picture

    @Environment(\.dismiss) private var dismiss
    @Environment(\.noopSheetStack) private var stack

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NoopSheetHeader(title: tile.section.title) { dismiss() }
                .padding(.top, 22).padding(.bottom, 22)

            HStack(alignment: .center, spacing: 14) {
                NoopGlossTile(symbol: tile.symbol, tint: tint ?? tile.tint, side: 52, beat: beat)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(figure.noopLocalized)
                            .font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium))
                            .tracking(-0.8)
                            .foregroundStyle(NoopHTMLColor.ink)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .lineLimit(1).minimumScaleFactor(0.6)
                        if let unit {
                            Text(unit.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                                .foregroundStyle(NoopHTMLColor.copy)
                        }
                    }
                    Text(caption.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 20)

            picture
                .frame(maxWidth: .infinity)
                .padding(.bottom, 16)

            if facts.contains(where: { $0.value != "—" }) {
                HStack(spacing: 0) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                        if index > 0 {
                            Rectangle().fill(NoopHTMLColor.border).frame(width: 0.5).padding(.vertical, 12)
                        }
                        VStack(spacing: 3) {
                            Text(fact.value.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.75)
                            Text(fact.label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.copy).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                }
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                    .strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                .padding(.bottom, 18)
            }

            if let openTitle, let open {
                NoopActionButton(title: openTitle, variant: primary ? .primary : .secondary) {
                    NoopHaptics.play(.tick)

                    let stacked = stack?.navigation.stackedSheets.count ?? 0
                    open()
                    if (stack?.navigation.stackedSheets.count ?? 0) > stacked { return }
                    dismiss()
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }
}

struct NoopTodayTileSheet: View {
    let tile: NoopTodayTile
    var navigation: NoopNavigation
    let day: NoopDayRecord?
    let liveBPM: Int?

    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var app
    @EnvironmentObject private var fitness: NoopFitnessSettings
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    private var seeded: Bool { day == nil }

    var body: some View {
        switch tile {
        case .heart: heartSheet
        case .effort: effortSheet
        case .calories: caloriesSheet
        case .stress: stressSheet
        case .bedtime: bedtimeSheet
        case .workout: workoutSheet

        case .recovery, .sleep, .stacks, .food, .rhythm, .debt, .steps, .weight: EmptyView()
        case .cycle: cycleSheet
        case .breathe: breatheSheet
        }
    }

    private var heartPoints: [(time: Date, bpm: Double)] {
        if seeded { return Self.demoHeart }
        return (day?.dayHRPoints ?? []).map { (Date(timeIntervalSince1970: TimeInterval($0.ts)), $0.bpm) }
    }

    private var heartSheet: some View {
        let points = heartPoints
        let bpms = points.map(\.bpm)
        let now: Int? = seeded ? 64 : (liveBPM.flatMap { $0 > 0 ? $0 : nil } ?? bpms.last.map { Int($0.rounded()) })
        let live = seeded || (liveBPM ?? 0) > 0
        return NoopTileSheetFrame(
            tile: tile, figure: now.map(String.init) ?? "—", unit: now == nil ? nil : "bpm",
            caption: now == nil ? "No heart rate since the strap came off." : live ? "Live from your strap." : "Your last reading today.",
            facts: bpms.isEmpty ? [] : [("Lowest", "\(Int(bpms.min()!.rounded()))"),
                                       ("Average", String(localized: "\(Int((bpms.reduce(0, +) / Double(bpms.count)).rounded()))")),
                                       ("Highest", "\(Int(bpms.max()!.rounded()))")],
            beat: live ? now : nil,
            openTitle: "Open heart rate", open: { navigation.push(.heart) }
        ) {
            if points.count > 1 {
                Self.lineChart(points.map { ($0.time, $0.bpm) }, tint: tile.tint, height: 120,
                               labels: (Self.time.string(from: points.first!.time), "Now"), scrub: true, unit: "bpm")
            } else {
                Self.emptyPicture("Today's line fills in as the strap records.")
            }
        }
    }

    private var effortSheet: some View {
        let rings = seeded ? NoopAct2Screens.demoRings : (day?.rings ?? NoopRingValues())
        let strain = rings.strain
        let target = rings.strainTarget
        let sessions = seeded ? 1 : (day?.ribbonSessions.count ?? 0)
        let caption: String = {
            guard let strain else { return "Strain builds from your heart rate as the day goes." }
            guard let target else { return "Today's strain so far." }
            let s = strain / 100
            if s < target.lowerBound { return String(localized: "Below today's target. \(noopStrainShort((target.lowerBound - s) * 100)) to go.") }
            if s > target.upperBound { return "Past today's target. Recovery will ask for more tonight." }
            return "Inside today's target. A good place to stop or to hold."
        }()
        return NoopTileSheetFrame(
            tile: tile, figure: strain.map { noopStrainShort($0) } ?? "—", caption: caption,
            facts: [("Target", target.map { "\(noopStrainShort($0.lowerBound * 100))–\(noopStrainShort($0.upperBound * 100))" } ?? "—"),
                    ("Recovery", rings.recovery.map { "\(Int($0.rounded()))%" } ?? "—"),
                    ("Sessions", "\(sessions)")],
            openTitle: "Open strain", open: { navigation.push(.strain) }
        ) {
            NoopTargetRing(value: (strain ?? 0) / 100, band: target, tint: tile.tint)
                .frame(width: 150, height: 150)
                .padding(.vertical, 4)
        }
    }

    private var stepsDays: [(day: Date, steps: Int)] {
        if seeded {
            return Self.demoSteps.enumerated().map { index, value in
                (Calendar.current.date(byAdding: .day, value: index - Self.demoSteps.count + 1, to: Date()) ?? Date(), value)
            }
        }
        return repo.days.suffix(14).compactMap { d in
            guard let steps = d.steps, let date = Self.dayKey.date(from: d.day) else { return nil }
            return (date, steps)
        }
    }

    private var caloriesSheet: some View {
        let energy = day?.energy
        let resting = seeded ? 1080.0 : energy?.basalBurnedSoFar
        let active = seeded ? 340.0 : energy?.activeBurnedSoFar
        let total = seeded ? 1420.0 : energy?.totalBurnedSoFar
        let projected = seeded ? 2380.0 : energy?.projectedTotalBurn
        return NoopTileSheetFrame(
            tile: tile, figure: total.map { Int($0.rounded()).formatted() } ?? "—", unit: total == nil ? nil : "kcal",
            caption: total == nil ? "Calories come from your heart rate and your profile." : "Burned since midnight.",
            facts: [("Resting", resting.map { Int($0.rounded()).formatted() } ?? "—"),
                    ("Active", active.map { Int($0.rounded()).formatted() } ?? "—"),
                    ("By midnight", projected.map { "~" + Int($0.rounded()).formatted() } ?? "—")],
            openTitle: "Open energy", open: { navigation.push(.energy) }
        ) {
            if let resting, let active, resting + active > 0 {
                let whole = max(projected ?? 0, resting + active)
                GeometryReader { proxy in
                    let w = proxy.size.width
                    HStack(spacing: 3) {
                        Capsule().fill(Color.white.opacity(0.28)).frame(width: max(6, w * resting / whole))
                        Capsule().fill(LinearGradient(colors: [tile.tint.0, tile.tint.1], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, w * active / whole))
                        Spacer(minLength: 0)
                    }
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                }
                .frame(height: 14)
                .padding(.vertical, 8)
            } else {
                Self.emptyPicture("Resting and active split here.")
            }
        }
    }

    private var stressSheet: some View {
        let hours: [(start: Date, step: Int?)] = seeded ? Self.demoStress : (day?.stressHours ?? [])
        let level: Double? = seeded ? 0.6 : day?.stressLevel
        let step = level.map(NoopDayRecord.stressStep)
        let counts = (0..<3).map { s in hours.filter { $0.step == s }.count }
        return NoopTileSheetFrame(
            tile: tile, tint: step.map { Self.stressTints[$0] }, figure: step.map { NoopDayRecord.stressNames[$0] } ?? "—",
            caption: step == nil ? "Stress is read hour by hour once there is enough signal." : "Where your last scored hour sat.",
            facts: [("Low", "\(counts[0])h"), ("Medium", "\(counts[1])h"), ("High", "\(counts[2])h")],
            openTitle: "Open stress", open: { navigation.push(.stress) }
        ) {
            if hours.contains(where: { $0.step != nil }) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(hours.enumerated()), id: \.offset) { _, hour in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(hour.step.map { Self.stressTints[$0].0 } ?? Color.white.opacity(0.08))
                            .frame(height: CGFloat(18 + (hour.step ?? 0) * 22))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 90, alignment: .bottom)
                Self.axisLabels(hours.first.map { Self.time.string(from: $0.start) } ?? "", "Now")
                    .padding(.top, 6)
            } else {
                Self.emptyPicture("Each hour of today appears here.")
            }
        }
    }

    static func bedtimePlan(day: NoopDayRecord?) -> (bed: Int, wake: Int, need: Double, nights: [(start: Date, end: Date)])? {
        let need = day == nil ? 425.0 : (day?.rest.needMin ?? 0)
        let nights: [(start: Date, end: Date)] = day == nil ? demoNights
            : (day?.rest.slots.compactMap { night in night.map { ($0.span?.lowerBound ?? $0.endDate.addingTimeInterval(-$0.asleepMin * 60), $0.span?.upperBound ?? $0.endDate) } } ?? [])
        guard need > 0, !nights.isEmpty else { return nil }
        let wakes = nights.map { minuteOfDay($0.end) }.sorted()
        let wake = wakes[wakes.count / 2]
        return (((wake - Int(need.rounded())) % 1440 + 1440) % 1440, wake, need, nights)
    }

    private var bedtimeSheet: some View {
        let plan = Self.bedtimePlan(day: day)
        let debt = seeded ? 80.0 : day?.rest.debt.last?.minutes
        let need = plan?.need ?? (day?.rest.needMin ?? 0)
        return NoopTileSheetFrame(
            tile: tile, figure: plan.map { Self.clock($0.bed) } ?? "—",
            caption: plan.map { String(localized: "Asleep by then, you wake at your usual \(Self.clock($0.wake)) with your need met.") }
                ?? String(localized: "Your bedtime appears after the first night the strap records."),
            facts: [("Usual wake", plan.map { Self.clock($0.wake) } ?? "—"), ("Your need", need > 0 ? Self.duration(need) : "—"),
                    ("Debt", debt.map { $0 < 10 ? "None" : Self.duration($0) } ?? "—")],
            openTitle: String(localized: "Open alarm"), open: { navigation.push(.alarm) }
        ) {
            if let plan {
                NoopNightsStrip(nights: plan.nights, bed: plan.bed, tint: tile.tint)
            } else {
                Self.emptyPicture("Your last week of nights lines up here.")
            }
        }
    }

    private var workoutSheet: some View {
        let calendar = Calendar.current
        let week: [(day: Date, names: [String])] = (0..<7).compactMap { offset in
            let start = seeded ? calendar.startOfDay(for: Date()) : (NoopCycleDay.date(NoopCycleDay.today(repo)) ?? calendar.startOfDay(for: Date()))
            guard let d = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            if seeded { return (d, [0, 2, 4].contains(offset) ? [["Upper body", "Lower body", "Full body"][offset / 2]] : []) }
            return (d, fitness.plans(on: d).map(\.routineName))
        }
        let today = week.first?.names.first
        let planned = week.filter { !$0.names.isEmpty }.count
        return NoopTileSheetFrame(
            tile: tile, figure: today ?? "Rest day",
            caption: today == nil ? (planned == 0 ? "Nothing planned this week. Plan routines in Fitness." : "Nothing today. Your next one is below.")
                : "Planned for today.",
            facts: [], openTitle: "Open Fitness", open: { navigation.reset(to: .fitness) }
        ) {
            VStack(spacing: 0) {
                ForEach(Array(week.enumerated()), id: \.offset) { index, entry in
                    HStack(spacing: 12) {
                        Text(index == 0 ? "Today" : Self.weekday.string(from: entry.day))
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: index == 0 ? .semibold : .regular))
                            .foregroundStyle(index == 0 ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                            .frame(width: 58, alignment: .leading)
                        Circle().fill(entry.names.isEmpty ? Color.white.opacity(0.12) : tile.tint.0).frame(width: 7, height: 7)
                        Text(entry.names.isEmpty ? "Rest" : entry.names.joined(separator: ", "))
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: entry.names.isEmpty ? .regular : .semibold))
                            .foregroundStyle(entry.names.isEmpty ? NoopHTMLColor.faint : NoopHTMLColor.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    if index < week.count - 1 { Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5) }
                }
            }
        }
    }

    private var cycleSheet: some View {
        let result = seeded ? nil : app.cyclePhase
        let enabled = seeded || app.cycleAwarenessEnabled
        let phase: String = {
            if seeded { return "Follicular" }
            guard enabled else { return "Off" }
            switch result?.phase {
            case .follicular: return "Follicular"
            case .periOvulatory: return "Ovulation"
            case .luteal: return "Luteal"
            case .unknown: return "Unclear"
            case .learning, nil: return "Learning"
            }
        }()
        let dayText: String = {
            if seeded { return "8–10" }
            guard let low = result?.cycleDayLow, let high = result?.cycleDayHigh else { return "—" }
            return low == high ? "\(low)" : "\(low)–\(high)"
        }()
        let length = seeded ? String(localized: "29 days") : result?.cycleLengthDays.map { String(localized: "\($0) days") } ?? "—"
        let confidence = seeded ? "Building" : result.map { $0.confidence.rawValue.prefix(1).uppercased() + $0.confidence.rawValue.dropFirst() } ?? "—"
        let next: String = {
            if seeded { return "Nov 12–15" }
            guard let window = result?.nextPeriodWindow,
                  let a = Self.dayKey.date(from: window.earliestDay), let b = Self.dayKey.date(from: window.latestDay) else { return "—" }
            return Self.shortDate.string(from: a) + "–" + Self.shortDate.string(from: b)
        }()
        return NoopTileSheetFrame(
            tile: tile, figure: phase,
            caption: !enabled ? String(localized: "Cycle awareness reads your phase from skin temperature. Turn it on in Settings.")
                : seeded ? String(localized: "Read from your skin temperature.") : (result?.note ?? String(localized: "Read from your skin temperature, night by night.")),
            facts: enabled ? [("Length", length), ("Next period", next), ("Confidence", confidence)] : [],
            openTitle: enabled ? "Open Settings" : "Set up in Settings", primary: !enabled, open: { navigation.settingsQuery = ""; navigation.reset(to: .settings) }
        ) {
            VStack(spacing: 14) {
                if enabled {
                    NoopCycleArc(day: seeded ? 9 : result?.cycleDayLow, length: seeded ? 29 : result?.cycleLengthDays, tint: tile.tint)
                        .frame(height: 120)
                        .overlay(alignment: .bottom) {
                            VStack(spacing: 2) {
                                Text(dayText == "—" ? "—" : "Day \(dayText)")
                                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                                    .foregroundStyle(NoopHTMLColor.ink)
                                Text(length == "—" ? "Cycle length still learning" : "of about \(length)")
                                    .font(NoopHTMLFont.sans(NoopType.caption))
                                    .foregroundStyle(NoopHTMLColor.copy)
                            }
                            .padding(.bottom, 6)
                        }
                }
                Text(CyclePhaseEngine.awarenessLine.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var breatheSheet: some View {
        NoopTileSheetFrame(
            tile: tile, figure: "One minute",
            caption: "In for four, out for six. A minute is enough to settle your pulse.",
            facts: [], openTitle: "Begin", primary: true, open: { navigation.push(.breathe) }
        ) {
            NoopBreathePreview(tint: tile.tint).frame(height: 150)
        }
    }

    static func lineChart(_ points: [(Date, Double)], tint: (Color, Color), height: CGFloat,
                          labels: (String, String)? = nil, scrub: Bool = false, unit: String = "") -> some View {
        NoopTileLineChart(points: points, tint: tint, height: height, labels: labels, scrub: scrub, unit: unit)
    }

    static func axisLabels(_ start: String, _ end: String) -> some View {
        HStack {
            Text(start.noopLocalized)
            Spacer()
            Text(end.noopLocalized)
        }
        .font(NoopHTMLFont.sans(NoopType.eyebrow))
        .foregroundStyle(NoopHTMLColor.faint)
    }

    static func emptyPicture(_ text: String) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.footnote))
            .foregroundStyle(NoopHTMLColor.faint)
            .frame(maxWidth: .infinity, minHeight: 80)
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(NoopHTMLColor.border, style: StrokeStyle(lineWidth: 0.5, dash: [4, 3])))
    }

    static let stressTints: [(Color, Color)] = [
        (Color(hex: 0x8FC2FF), Color(hex: 0x2F6FD6)),
        (Color(hex: 0x8FE8B8), Color(hex: 0x2E9E6A)),
        (Color(hex: 0xFFC48A), Color(hex: 0xD9781A))
    ]

    static func minuteOfDay(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func clock(_ minuteOfDay: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: Date()) ?? Date()
        return time.string(from: date)
    }

    static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return NoopDurationText.short(minutes: m)
    }

    static func relative(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "today" }
        if Calendar.current.isDateInYesterday(date) { return "yesterday" }
        return "on " + shortDate.string(from: date)
    }

    static let time: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("jj:mm"); return f }()
    static let hour: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("j"); return f }()
    static let weekday: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE d"); return f }()
    static let shortDate: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("MMM d"); return f }()
    static let dayKey: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"; return f
    }()

    static let demoHeart: [(time: Date, bpm: Double)] = {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(6.5 * 3600)
        let shape: [Double] = [54, 56, 62, 71, 68, 66, 74, 92, 118, 104, 82, 72, 69, 67, 70, 76, 73, 68, 66, 64]
        return shape.enumerated().map { (start.addingTimeInterval(Double($0.offset) * 2400), $0.element) }
    }()
    static let demoSteps = [8120, 6400, 9850, 7300, 5100, 11240, 7900, 8800, 6900, 7400, 10100, 7600, 7020, 6240]
    static let demoDebt: [Double] = [150, 132, 140, 118, 104, 96, 110, 98, 92, 88, 95, 84, 82, 80]
    static let demoWeight: [(time: Date, kg: Double)] = {
        let values = [79.4, 79.1, 79.3, 78.9, 79.0, 78.7, 78.8, 78.5, 78.6, 78.4]
        return values.enumerated().map { (Date().addingTimeInterval(Double($0.offset - values.count + 1) * 6 * 86_400), $0.element) }
    }()
    static let demoStress: [(start: Date, step: Int?)] = {
        let steps: [Int?] = [0, 0, 1, 1, 2, 1, 0, nil, 1, 2, 1, 1]
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(7 * 3600)
        return steps.enumerated().map { (start.addingTimeInterval(Double($0.offset) * 3600), $0.element) }
    }()
    static let demoNights: [(start: Date, end: Date)] = {
        let starts = [23.2, 22.9, 23.6, 23.1, 22.8, 23.4, 23.2]
        let ends = [6.7, 6.6, 7.1, 6.8, 6.5, 6.9, 6.7]
        let today = Calendar.current.startOfDay(for: Date())
        return zip(starts, ends).enumerated().map { index, pair in
            let day = today.addingTimeInterval(Double(index - 7) * 86_400)
            return (day.addingTimeInterval(pair.0 * 3600), day.addingTimeInterval((24 + pair.1) * 3600))
        }
    }()
}

struct NoopTargetRing: View {
    let value: Double
    let band: ClosedRange<Double>?
    let tint: (Color, Color)
    @State private var shown = 0.0

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = side * 0.09
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: line)
                if let band {
                    Circle().trim(from: band.lowerBound, to: band.upperBound)
                        .stroke(Color.white.opacity(0.2), lineWidth: line)
                        .rotationEffect(.degrees(-90))
                }
                Circle().trim(from: 0, to: max(0.001, min(1, shown)))
                    .stroke(AngularGradient(colors: [tint.1, tint.0], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.05, shown))),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.1.opacity(0.5), radius: 8)
                if let band {
                    Capsule().fill(.white).frame(width: 3, height: line)
                        .offset(y: -(side - line) / 2)
                        .rotationEffect(.degrees(360 * (band.lowerBound + band.upperBound) / 2))
                }
            }
            .padding(line / 2)
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { withAnimation(.smooth(duration: 0.9).delay(0.1)) { shown = value } }
    }
}

private struct NoopNightsStrip: View {
    let nights: [(start: Date, end: Date)]
    let bed: Int?
    let tint: (Color, Color)

    private static let from = 20.0 * 60, span = 16.0 * 60

    private func x(_ date: Date, width: CGFloat) -> CGFloat {
        var m = Double(NoopTodayTileSheet.minuteOfDay(date))
        if m < Self.from { m += 1440 }
        return CGFloat((m - Self.from) / Self.span) * width
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let w = proxy.size.width
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 6) {
                        ForEach(Array(nights.enumerated()), id: \.offset) { _, night in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.05)).frame(height: 8)
                                let a = x(night.start, width: w), b = x(night.end, width: w)
                                Capsule().fill(LinearGradient(colors: [tint.0, tint.1], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(8, b - a), height: 8)
                                    .offset(x: a)
                            }
                        }
                    }
                    if let bed {
                        let m = Double(bed) < Self.from ? Double(bed) + 1440 : Double(bed)
                        Rectangle().fill(Color.white.opacity(0.85)).frame(width: 1.5, height: CGFloat(nights.count) * 14 + 4)
                            .offset(x: CGFloat((m - Self.from) / Self.span) * w, y: -4)
                    }
                }
            }
            .frame(height: CGFloat(nights.count) * 14)

            GeometryReader { proxy in
                ForEach([22, 2, 6, 10], id: \.self) { hour in
                    let m = Double(hour * 60) < Self.from ? Double(hour * 60) + 1440 : Double(hour * 60)
                    Text(NoopTodayTileSheet.hour.string(from: Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .fixedSize()
                        .position(x: CGFloat((m - Self.from) / Self.span) * proxy.size.width, y: 7)
                }
            }
            .frame(height: 14)
        }
    }
}

private struct NoopCycleArc: View {
    let day: Int?
    let length: Int?
    let tint: (Color, Color)

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let radius = min(w / 2, h) - 10
            let center = CGPoint(x: w / 2, y: h - 4)
            let total = Double(max(21, length ?? 28))
            let at = day.map { min(1, Double($0) / total) }
            ZStack {
                Path { p in p.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false) }
                    .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                if let at {
                    Path { p in p.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * at), clockwise: false) }
                        .stroke(LinearGradient(colors: [tint.1, tint.0], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    let angle = Angle.degrees(180 + 180 * at).radians
                    Circle().fill(.white).frame(width: 14, height: 14)
                        .shadow(color: tint.1, radius: 6)
                        .position(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                }
            }
        }
    }
}

private struct NoopBreathePreview: View {
    let tint: (Color, Color)
    @State private var inhale = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(tint.0.opacity(0.12)).frame(width: 150, height: 150).scaleEffect(inhale ? 1 : 0.7)
            Circle()
                .fill(RadialGradient(colors: [tint.0, tint.1], center: .init(x: 0.35, y: 0.3), startRadius: 4, endRadius: 80))
                .frame(width: 104, height: 104)
                .scaleEffect(inhale ? 1.12 : 0.82)
                .shadow(color: tint.1.opacity(0.6), radius: 18)
            Text(noopOrbWord(inhale ? "In" : "Out"))
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).noopCapsTracking(1.5)
                .foregroundStyle(.white)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 4)) { inhale = true }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                withAnimation(.easeInOut(duration: 6)) { inhale = false }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            }
        }
    }
}

struct NoopTileLineChart: View {
    let points: [(Date, Double)]
    let tint: (Color, Color)
    let height: CGFloat
    var labels: (String, String)?
    var scrub = false
    var unit = ""

    var body: some View {
        let values = points.map(\.1)
        let low = (values.min() ?? 0), high = (values.max() ?? 1)
        let pad = max(1, (high - low) * 0.15)
        let span = (points.last?.0).flatMap { last in points.first.map { last.timeIntervalSince($0.0) } } ?? 0
        VStack(spacing: 6) {
            Chart {
                NoopGapAwareLine(points: points.map { (date: $0.0, value: $0.1) }, tint: tint.0, floor: low - pad)
                if let last = points.last {
                    PointMark(x: .value("Time", last.0), y: .value("Value", last.1))
                        .symbol { Circle().fill(.white).frame(width: 8, height: 8).shadow(color: tint.1, radius: 5) }
                }
            }
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .noopChart(x: Date.self, snap: points.map(\.0)) { x in
                points.first { $0.0 == x }.map { p in
                    NoopChartReadout(value: Self.value(p.1) + (unit.isEmpty ? "" : " " + unit),
                                     detail: span < 36 * 3600 ? AppClock.hourMinuteFormatter().string(from: p.0)
                                         : p.0.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)),
                                     y: p.1, tint: tint.1)
                }
            }
            .frame(height: height)
            .padding(.top, 18)
            if let labels { NoopTodayTileSheet.axisLabels(labels.0, labels.1) }
        }
    }

    private static func value(_ v: Double) -> String {
        abs(v - v.rounded()) < 0.05 || abs(v) >= 200 ? "\(Int(v.rounded()))" : String(format: "%.1f", locale: AppLanguage.activeLocale, v)
    }
}
