#if os(iOS)
import SwiftUI
import Charts
import StrandAnalytics

struct AgesFactor: Identifiable {
    let key: String
    let name: String
    let years: Double
    let sixMonth: Double?
    let thirtyDay: Double?
    let low: Double, high: Double

    let higherBetter: Bool
    let unit: String

    let zero: Double?
    let perStep: String
    var id: String { key }

    func show(_ v: Double) -> String {
        switch key {
        case "sleep":
            let m = Int((v * 60).rounded())
            return "\(m / 60):\(String(format: "%02d", m % 60))"
        case "steps": return (v * 1000).formatted(.number.precision(.fractionLength(0)))
        case "rhr", "hrv", "consistency": return "\(Int(v.rounded()))"
        case "waist": return v.formatted(.number.precision(.fractionLength(2)))
        case "exercise", "strength": return "\(Int(v.rounded()))"
        case "alcohol": return (v / 14).formatted(.number.precision(.fractionLength(0...1)))
        case "nutrition": return "\(Int(v.rounded()))"
        default: return v.formatted(.number.precision(.fractionLength(1)))
        }
    }

    func parts(_ v: Double) -> (String, String) {
        switch key {
        case "consistency": ("\(show(v))%", "")
        case "bodyfat": ("\(show(v))%", "")
        case "sleep": (show(v), String(localized: "h"))
        case "steps": (show(v), String(localized: "steps"))
        case "vo2max": (show(v), String(localized: "ml/kg/min"))
        case "rhr": (show(v), String(localized: "bpm"))
        case "hrv": (show(v), String(localized: "ms"))
        case "exercise", "strength": (show(v), String(localized: "min a week"))
        case "alcohol": (show(v), String(localized: "drinks a week"))
        case "nutrition": (show(v), String(localized: "food score"))
        default: (show(v), unit)
        }
    }
    func spoken(_ v: Double) -> String { let (n, u) = parts(v); return u.isEmpty ? n : "\(n) \(u)" }

    func endLabel(_ v: Double) -> String {
        switch key {
        case "consistency": "\(Int(v))%"
        case "waist": v.formatted(.number.precision(.fractionLength(2)))
        case "bodyfat": "\(Int(v))%"
        case "sleep": "\(Int(v))h"
        case "steps": "\(Int(v))K"
        case "rhr": "\(Int(v)) bpm"
        case "hrv": "\(Int(v)) ms"
        case "alcohol": "\(Int((v / 14).rounded()))"
        default: "\(Int(v))"
        }
    }
    func at(_ v: Double) -> CGFloat { CGFloat(min(max((v - low) / (high - low), 0), 1)) }
}

enum AgesData {

    static func factors(_ r: NoopAgesRecord, ago: Int = 0) -> [AgesFactor] {
        r.drivers.compactMap { now in
            let all = r.weeklyInputs[now.key] ?? []
            let weeks = Array(all.dropLast(min(ago, all.count)))
            let six = mean(Array(weeks.suffix(26)))
            let thirty = mean(Array(weeks.suffix(4)))
            let d = NoopAgesRecord.Driver(key: now.key, name: now.name,

                                          years: (Array((r.weeklyYears[now.key] ?? []).dropLast(ago)).last ?? nil) ?? now.years)
            switch d.key {
            case "rhr": return .init(key: d.key, name: "Resting heart rate", years: d.years, sixMonth: six, thirtyDay: thirty,
                                     low: 42, high: 78, higherBetter: false, unit: "bpm", zero: r.currentInputs?.restingHRNorm,
                                     perStep: "Each 10 bpm lower takes about 0.9 yr off.")
            case "vo2max": return .init(key: d.key, name: "Cardio fitness", years: d.years, sixMonth: six, thirtyDay: thirty,
                                        low: 30, high: 55, higherBetter: true, unit: "ml/kg/min", zero: thirty.map { $0 + d.years / 0.322 },
                                        perStep: "Each 1 ml/kg/min more takes about 0.3 yr off.")
            case "consistency": return .init(key: d.key, name: "Sleep regularity", years: d.years, sixMonth: six, thirtyDay: thirty,
                                             low: 40, high: 100, higherBetter: true, unit: "%", zero: 75,
                                             perStep: "Each 10 points more regular takes about 0.4 yr off.")
            case "steps": return .init(key: d.key, name: "Daily movement", years: d.years, sixMonth: six, thirtyDay: thirty,
                                       low: 2, high: 14, higherBetter: true, unit: "steps", zero: 7,
                                       perStep: "Each 1,000 steps more takes about 0.6 yr off, up to 11,000.")
            case "hrv": return .init(key: d.key, name: "HRV for your age", years: d.years, sixMonth: six, thirtyDay: thirty,
                                     low: 30, high: 110, higherBetter: true, unit: "ms", zero: thirty.map { $0 / max(0.2, 1 - d.years / 1.386) },
                                     perStep: "Each 10% above the norm for your age takes about 0.1 yr off.")
            case "waist": return .init(key: d.key, name: "Waist to height", years: d.years, sixMonth: six, thirtyDay: thirty,
                                       low: 0.40, high: 0.65, higherBetter: false, unit: "", zero: 0.5,
                                       perStep: "Up to 0.5 it adds nothing; each 0.1 above adds about 1.9 yr.")
            case "bodyfat":
                let ref = r.currentInputs?.bodyFatReference ?? 25
                return .init(key: d.key, name: "Body fat", years: d.years, sixMonth: six, thirtyDay: thirty,
                             low: ref - 15, high: ref + 20, higherBetter: false, unit: "%", zero: ref,
                             perStep: "Up to \(Int(ref))% it adds nothing; each 10 points above adds about 0.9 yr. From your scale, averaged over recent weigh-ins.")
            case "sleep": return .init(key: d.key, name: "Hours of sleep", years: d.years, sixMonth: six, thirtyDay: thirty,
                                       low: 5, high: 9, higherBetter: true, unit: "h", zero: 7.5,
                                       perStep: "Anywhere from 7:00 to 8:00 adds nothing.")
            case "exercise": return .init(key: d.key, name: "Exercise minutes", years: d.years, sixMonth: six, thirtyDay: thirty,
                                          low: 0, high: 450, higherBetter: true, unit: "min", zero: 150,
                                          perStep: "From your workouts; hard minutes count double. 150 a week adds nothing, none adds about 2 yr, 450 takes about 0.7 yr off.")
            case "strength": return .init(key: d.key, name: "Strength training", years: d.years, sixMonth: six, thirtyDay: thirty,
                                          low: 0, high: 240, higherBetter: true, unit: "min", zero: 0,
                                          perStep: "From your workouts. 30 to 130 minutes a week takes about 1.4 yr off; it never adds years.")
            case "alcohol": return .init(key: d.key, name: "Alcohol", years: d.years, sixMonth: six, thirtyDay: thirty,
                                         low: 0, high: 420, higherBetter: false, unit: "g", zero: 100,
                                         perStep: "From your logged drinks, 14 g each. Up to 7 a week adds nothing; 14 adds about 0.7 yr, 21 about 1.5 yr.")
            case "nutrition": return .init(key: d.key, name: "Nutrition", years: d.years, sixMonth: six, thirtyDay: thirty,
                                           low: 0, high: 100, higherBetter: true, unit: "", zero: 50,
                                           perStep: "Your food score from logged meals, 7 days in 4 weeks at least. 50 adds nothing; 90 takes about 0.7 yr off, 10 adds about 0.7 yr.")
            default: return nil
            }
        }
    }

    static func mean(_ values: [Double?]) -> Double? {
        let v = values.compactMap { $0 }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
}

struct NoopAgesPage<Footer: View>: View {
    let record: NoopAgesRecord

    var openTrend: (String) -> Void

    var openBody: (() -> Void)? = nil

    @ViewBuilder var footer: Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scroll = AgesScroll()
    @State private var week = AgesWeek()
    @State private var whatIf = AgesWhatIf()
    @State private var planOpen = false
    @State private var open: String?
    @State private var shown = false

    @State private var groupsOpen: Set<String> = []
    @StateObject private var bloodBook = NoopLabBook()
    @State private var labSheet: NoopMetricSheetRequest?

    @AppStorage(NoopAgesRecord.smokingKey) private var smokingRaw = ""

    @AppStorage(AgesSetupAnswers.doneKey) private var setupDone = false
    @State private var setupOpen = false
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile

    private var r: NoopAgesRecord { record }

    private var weeksAgo: Int {
        week.index.flatMap { i -> Int? in
            guard r.history.indices.contains(i), let at = r.weeklyInputDates.lastIndex(of: r.history[i].end) else { return nil }
            return r.weeklyInputDates.count - 1 - at
        } ?? 0
    }

    private var factors: [AgesFactor] { AgesData.factors(r, ago: weeksAgo) }

    private func weekChange(_ keys: [String]) -> Double? {
        func total(_ back: Int) -> Double? {
            let values = keys.compactMap { k -> Double? in
                guard let w = r.weeklyYears[k], w.count > back else { return nil }
                return w[w.count - 1 - back]
            }
            return values.isEmpty ? nil : values.reduce(0, +)
        }
        guard let now = total(weeksAgo), let before = total(weeksAgo + 1) else { return nil }
        let change = ((now - before) * 10).rounded() / 10
        return abs(change) >= 0.1 ? change : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {

                AgesHero(record: r, scroll: scroll, selection: week, whatIf: whatIf).zIndex(1)
                factorGroups
                trendCard
                footer
                    .padding(.bottom, 40)
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .modifier(AgesDockTracking(scroll: scroll))
        .sheet(isPresented: $planOpen) {
            if let inputs = r.currentInputs {
                AgesPlanSheet(factors: factors, inputs: inputs, chronoAge: r.chronoAge) { planOpen = false }
                    .noopSheet()
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0), value: AgesTargets.shared.all)

        .onChange(of: AgesTargets.shared.all) { AgesTargets.shared.refresh(from: record) }
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(.spring(duration: 0.7, bounce: 0).delay(0.15)) { shown = true } }
        }

        .onChange(of: open) { _, key in
            guard let key, let group = AgesGroups.all.first(where: { $0.keys.contains(key) }) else { return }
            groupsOpen.insert(group.title)
        }
        .task(id: "\(repo.deviceId)-\(repo.refreshSeq)") {
            await bloodBook.load(store: await repo.storeHandle(), deviceId: repo.deviceId)
        }
        .task {

            guard !setupDone else { return }
            try? await Task.sleep(for: .milliseconds(450))
            setupOpen = true
        }
        .fullScreenCover(isPresented: $setupOpen) {
            AgesSetupFlow(bodyAge: { record.bodyAge }, chronoAge: record.chronoAge) { setupOpen = false }
        }
    }

    private var factorGroups: some View {
        VStack(alignment: .leading, spacing: 14) {

            if let inputs = r.currentInputs {
                if !AgesTargets.shared.all.isEmpty {
                    AgesTargetCard(factors: factors, inputs: inputs, targets: AgesTargets.shared, change: { planOpen = true }) { key in
                        NoopHaptics.play(.tick)
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0)) { open = key }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                } else if week.index == nil || week.index == r.history.count - 1 {
                    AgesPlanEntry(factors: factors, inputs: inputs) { planOpen = true }
                        .transition(.opacity)
                }
            }
            VStack(spacing: 10) {
                ForEach(AgesGroups.all, id: \.title) { group in
                    let rows = group.keys.compactMap { k in factors.first { $0.key == k } }

                    if !rows.isEmpty || group.title == "Lifestyle" {
                        groupCard(group.title, symbol: group.symbol, keys: group.keys, rows: rows)
                    }
                }
                bloodGroup
            }
        }
    }

    private func groupCard(_ title: String, symbol: String, keys: [String], rows: [AgesFactor]) -> some View {
        let isOpen = groupsOpen.contains(title)

        let smoking = keys.contains("smoking") ? r.drivers.first { $0.key == "smoking" }?.years : nil
        let sum = rows.reduce(0) { $0 + $1.years } + (smoking ?? 0)
        let tone = AgesGroupRing.tone(sum)

        let segments = keys.compactMap { k -> Color? in
            if let f = rows.first(where: { $0.key == k }) { return AgesGroupRing.tone(f.years) }
            if k == "smoking", let smoking { return smoking < 0.05 ? NoopHTMLColor.green : AgesGroupRing.tone(smoking) }
            return k == "waist" ? nil : NoopHTMLColor.faint.opacity(0.5)
        }
        return NoopHTMLCard(radius: 22, padding: 0) {
            VStack(spacing: 0) {
                Button { toggle(title) } label: {
                    groupHeader(title, symbol: symbol, segments: segments, tone: tone, isOpen: isOpen, change: weekChange(keys),
                                line: abs(sum) < 0.05 ? String(localized: "No effect on body age")
                                    : String(localized: "\(AgesFormat.plain(abs(sum))) years \(sum < 0 ? String(localized: "younger") : String(localized: "older"))"))
                }
                .buttonStyle(NoopHTMLPressStyle())
                if isOpen {
                    Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16)

                    VStack(spacing: 0) {
                        if !rows.isEmpty { legend.padding(.horizontal, 16).padding(.top, 10) }
                        rowsStack(rows) { f, i in valueRow(f, index: i) }
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                    if keys.contains("smoking") {
                        if !rows.isEmpty { Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16) }
                        smokingRow(years: smoking)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func smokingRow(years: Double?) -> some View {
        let answer = VitalityEngine.Smoking(rawValue: smokingRaw)
        let words: (VitalityEngine.Smoking) -> String = {
            switch $0 {
            case .never: String(localized: "Never smoked")
            case .quitBefore35: String(localized: "Quit before 35")
            case .quit35to44: String(localized: "Quit at 35–44")
            case .quit45to54: String(localized: "Quit at 45–54")
            case .quit55Plus: String(localized: "Quit at 55 or later")
            case .current: String(localized: "Smoke now")
            case .vapeOnly: String(localized: "Vape only")
            }
        }
        return HStack(spacing: 12) {
            NoopSectionLabel("Smoking", color: NoopHTMLColor.inkSoft)
            Spacer(minLength: 8)
            Menu {
                ForEach(VitalityEngine.Smoking.allCases, id: \.self) { s in
                    Button(words(s)) { smokingRaw = s.rawValue }
                }
                Button(String(localized: "Answer the questions again")) { setupOpen = true }
                if answer != nil { Button(String(localized: "Leave it out"), role: .destructive) { smokingRaw = "" } }
            } label: {
                HStack(spacing: 6) {
                    Text(answer.map(words) ?? String(localized: "Answer"))
                        .font(NoopHTMLFont.sans(14, weight: .semibold))
                        .foregroundStyle(answer == nil ? NoopHTMLColor.green : NoopHTMLColor.ink)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.chevronDim)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            if let years, answer != nil {
                Text(AgesFormat.years(years)).font(NoopHTMLFont.outfit(17))
                    .foregroundStyle(years <= 0.05 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                    .monospacedDigit()
                    .frame(width: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func toggle(_ title: String) {
        NoopHaptics.play(.tick)
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0)) {
            if groupsOpen.contains(title) { groupsOpen.remove(title) } else { groupsOpen.insert(title) }
        }
    }

    private func groupHeader(_ title: String, symbol: String, segments: [Color], tone: Color, isOpen: Bool,
                             change: Double? = nil, line: String) -> some View {
        HStack(spacing: 14) {
            AgesGroupRing(symbol: symbol, segments: segments, tone: tone, shown: shown)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.noopLocalized).font(NoopHTMLFont.outfit(20, weight: .light)).foregroundStyle(NoopHTMLColor.ink)
                Text(line).font(NoopHTMLFont.sans(14, weight: .medium)).foregroundStyle(tone).monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 8)

            if let change {
                HStack(spacing: 3) {
                    Image(systemName: change < 0 ? "arrow.down" : "arrow.up").font(.system(size: 10, weight: .bold))
                    Text(AgesFormat.plain(abs(change))).monospacedDigit()
                }
                .font(NoopHTMLFont.sans(12, weight: .semibold))
                .foregroundStyle(change < 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill((change < 0 ? NoopHTMLColor.green : NoopHTMLColor.warm).opacity(0.12)))
                .accessibilityLabel(Text("\(AgesFormat.plain(abs(change))) years \(change < 0 ? "younger" : "older") than last week"))
                .transition(.opacity)
            }
            Image(systemName: "chevron.down")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.chevronDim)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background { AgesGroupWash(tone: tone) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(isOpen ? "Hides its measures" : "Shows its measures"))
    }

    @ViewBuilder private var bloodGroup: some View {
        let states = Dictionary(bloodBook.markers.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let result = NoopBloodAge.compute(states: states, dateOfBirth: profile.dateOfBirth)
        let tests = NoopBloodAge.history(states: states, dateOfBirth: profile.dateOfBirth)
        let isOpen = groupsOpen.contains("Blood")
        let (line, tone): (String, Color) = {

            if case let .ready(_, _, tested) = result, tested > NoopAgesRecord.weekEnd(Date()) {
                return (String(localized: "New test · counts from Monday"), NoopHTMLColor.copy)
            }
            switch result {
            case .ready where abs(r.bloodYears) >= 0.05:

                return (String(localized: "\(AgesFormat.plain(abs(r.bloodYears))) years \(r.bloodYears < 0 ? String(localized: "younger") : String(localized: "older"))"),
                        AgesGroupRing.tone(r.bloodYears))
            case let .ready(years, realAge, _):
                let gap = years - realAge
                if abs(gap) < 0.05 { return (String(localized: "About your real age"), NoopHTMLColor.copy) }
                return (String(localized: "\(AgesFormat.plain(abs(gap))) years \(gap < 0 ? String(localized: "younger") : String(localized: "older"))"),
                        AgesGroupRing.tone(gap))
            case let .missing(names):
                return names.count >= NoopBloodAge.keys.count ? (String(localized: "No results yet"), NoopHTMLColor.muted)
                    : (String(localized: "\(NoopBloodAge.keys.count - names.count) of \(NoopBloodAge.keys.count) markers"), NoopHTMLColor.copy)
            case .noProfile:
                return (String(localized: "Confirm your date of birth"), NoopHTMLColor.muted)
            }
        }()

        let missing: Set<String> = { if case let .missing(names) = result { return Set(names) }; return [] }()
        let segments = NoopBloodAge.keys.map { key -> Color in
            let name = NoopBloodAge.name(key)
            if case .noProfile = result { return NoopHTMLColor.faint.opacity(0.5) }
            return missing.contains(name) ? NoopHTMLColor.faint.opacity(0.5) : tone == NoopHTMLColor.muted ? NoopHTMLColor.faint.opacity(0.5) : tone
        }
        NoopHTMLCard(radius: 22, padding: 0) {
            VStack(spacing: 0) {
                Button { toggle("Blood") } label: {
                    groupHeader("Blood", symbol: "drop.fill", segments: segments, tone: tone, isOpen: isOpen, line: line)
                }
                .buttonStyle(NoopHTMLPressStyle())
                if isOpen {
                    VStack(alignment: .leading, spacing: 0) {
                        Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16)

                        if case .ready = result {
                            NoopBloodAgeCard(result: result, tests: tests, bare: true).padding(16)
                            Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16)
                        }
                        ForEach(Array(NoopBloodAge.keys.enumerated()), id: \.element) { i, key in
                            bloodMarkerRow(key, state: states[key])
                            if i < NoopBloodAge.keys.count - 1 {
                                Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16)
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sheet(item: $labSheet) { request in
            NoopMetricSheet(metrics: request.metrics, selectedID: request.selectedID)
                .environment(repo)
                .noopSheet()
        }
    }

    private func bloodMarkerRow(_ key: String, state: NoopLabMarkerState?) -> some View {
        let recorded = state?.isRecorded == true
        let zone = state.flatMap { s -> NoopMetric.Zone? in
            guard let v = s.latest?.value, let band = s.referenceText.flatMap(NoopLabBand.init) else { return nil }
            return band.zones.first { $0.range.contains(v) }
        }
        let unit = NoopLabUnit.pretty(state?.unit ?? "")
        return Button {
            guard recorded else { return }
            NoopLabSheetData.shared.states = Dictionary(bloodBook.markers.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            let peers = NoopBloodAge.keys.filter { k in bloodBook.markers.first(where: { $0.key == k })?.isRecorded == true }
            labSheet = NoopMetricSheetRequest(metricID: NoopMetric.labID(key), group: "lab", peers: peers)
        } label: {
            HStack(spacing: 12) {
                Circle().fill(zone?.color ?? (recorded ? NoopHTMLColor.copy : NoopHTMLColor.faint.opacity(0.5)))
                    .frame(width: 7, height: 7)
                Text(NoopBloodAge.name(key).noopLocalized)
                    .font(NoopHTMLFont.sans(14, weight: .medium))
                    .foregroundStyle(recorded ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if recorded, let state {
                    Text(unit.isEmpty ? state.valueText : "\(state.valueText) \(unit)")
                        .font(NoopHTMLFont.sans(14, weight: .semibold)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                    if let zone {
                        Text(zone.label.noopLocalized).font(NoopHTMLFont.sans(12, weight: .medium)).foregroundStyle(zone.color)
                    }
                } else {
                    Text("Not recorded").font(NoopHTMLFont.sans(13)).foregroundStyle(NoopHTMLColor.faint)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!recorded)
        .accessibilityElement(children: .combine)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            Spacer()
            Label { Text("6-month avg") } icon: { AgesTriangle(down: true).frame(width: 8, height: 6) }
            Label { Text("Last 30 days") } icon: { AgesTriangle(down: false).frame(width: 8, height: 6) }
        }
        .labelStyle(AgesLegendStyle())
        .font(NoopHTMLFont.sans(11))
        .foregroundStyle(NoopHTMLColor.faint)
    }

    private func rowsStack<Row: View>(_ rows: [AgesFactor], @ViewBuilder row: @escaping (AgesFactor, Int) -> Row) -> some View {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, f in
                    Button {
                        NoopHaptics.play(.tick)
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0)) {
                            open = open == f.key ? nil : f.key
                        }
                    } label: { row(f, i) }
                    .buttonStyle(NoopHTMLPressStyle())

                    if open == f.key {
                        detail(f)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -6)), removal: .opacity))
                    }
                    if i < rows.count - 1 { Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.horizontal, 16) }
                }
            }
    }

    private func header(_ f: AgesFactor) -> some View {
        HStack {
            NoopSectionLabel(f.name, color: NoopHTMLColor.inkSoft)
            Spacer()
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.chevronDim)
                .rotationEffect(.degrees(open == f.key ? 180 : 0))
        }
    }

    private func valueRow(_ f: AgesFactor, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(f)
            HStack(alignment: .center, spacing: 12) {
                AgesRangeBar(factor: f, shown: shown, delay: Double(index) * 0.05, expanded: open == f.key)
                yearsTag(f.years)
            }
        }
        .padding(16)
        .contentShape(Rectangle())
    }

    private func yearsTag(_ y: Double) -> some View {
        VStack(spacing: 0) {
            Text(AgesFormat.years(y)).font(NoopHTMLFont.outfit(17))
                .foregroundStyle(y <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                .contentTransition(.numericText(value: y))
            Text("years").font(NoopHTMLFont.sans(10)).foregroundStyle(NoopHTMLColor.faint)
        }
        .frame(width: 44)
        .monospacedDigit()
    }

    private func detail(_ f: AgesFactor) -> some View {
        let better: Bool? = {
            guard let s = f.sixMonth, let t = f.thirtyDay, abs(t - s) > (f.high - f.low) * 0.01 else { return nil }
            return f.higherBetter ? t > s : t < s
        }()
        let (title, color): (String, Color) = f.years <= -0.05 ? ("Taking years off", NoopHTMLColor.green)
            : better == true ? ("Moving the right way", NoopHTMLColor.green)
            : ("Room to gain", NoopHTMLColor.warm)
        let trendLine: String = switch better {
        case true?: "Your last 30 days are better than your six-month average."
        case false?: "Your last 30 days are behind your six-month average."
        case nil: "Your last 30 days match your six-month average."
        }
        let zeroLine = f.key == "sleep" ? "" : f.zero.map { "Adds nothing at \(f.spoken($0)). " } ?? ""
        let thisWeek = week.index == nil || week.index == r.history.count - 1

        var advice = (thisWeek ? r.currentInputs.flatMap { AgesAdvice.text(for: f, inputs: $0) } : nil)
            ?? (zeroLine + f.perStep)

        if f.key == "vo2max", let fa = r.fitnessAge {
            advice += " On its own, your cardio fitness matches a typical \(Int(fa.rounded()))-year-old."
        }
        return VStack(alignment: .leading, spacing: 8) {

            if thisWeek, let inputs = r.currentInputs,
               AgesWhatIfControl.value(f.key, in: inputs) != nil {
                AgesWhatIfControl(factor: f, inputs: inputs, whatIf: whatIf)
                    .padding(.bottom, 6)
            }
            Text(title).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(color)
            Text(trendLine + " " + advice)
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if AgesTargets.shared.all.contains(where: { $0.key == f.key }), let expect = AgesCoach.expect(f.key) {
                Label(expect, systemImage: "hourglass")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            let levers = AgesPace.levers(f.key)
            if !levers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("HOW TO MOVE IT").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.3)
                        .foregroundStyle(NoopHTMLColor.copy)
                    ForEach(levers, id: \.self) { lever in
                        HStack(alignment: .top, spacing: 10) {
                            Circle().fill(lever.evidenced ? NoopHTMLColor.green : NoopHTMLColor.chevronDim)
                                .frame(width: 6, height: 6).padding(.top, 7)
                            Text(lever.text).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
                                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if levers.contains(where: \.evidenced) {
                        Text("Green: shown in studies. Grey: sound practice without a firm number.")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .padding(.top, 6)
            }
            if let link = trendLink(f) {
            Button(action: link.action) {
                HStack(spacing: 6) {
                    Text(link.title).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.1)
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .frame(minHeight: 44)
            }
            .buttonStyle(NoopHTMLPressStyle())
            }
        }
    }

    private func trendLink(_ f: AgesFactor) -> (title: String, action: () -> Void)? {
        if NoopAgesRecord.metricID(for: f.key) != nil { return ("VIEW TREND", { openTrend(f.key) }) }
        if f.key == "waist", let openBody { return ("VIEW IN BODY", openBody) }
        return nil
    }

    private var trendCard: some View {
        Group {
            if r.history.count > 1 {
                NoopHTMLCard(radius: 22, padding: 16) {
                    AgesTrend(history: r.history, chronoAge: r.chronoAge, shown: shown)
                }
            }
            if let age = r.bodyAge, r.chronoAge > 0 {
                NoopHTMLCard(radius: 22, padding: 16) {
                    AgesProjection(bodyAge: age, whatIfAge: whatIf.age, chronoAge: Double(r.chronoAge), pace: r.pace)
                }
            }
            NoopHTMLCard(radius: 22, padding: 16) {
                AgesPaceTrend(history: r.paceHistory, weeks: r.paceWeeks, shown: shown)
            }
        }
    }
}

struct AgesTarget: Codable, Equatable, Identifiable {
    let key: String
    let target: Double
    let start: Double
    let setOn: Date
    var id: String { key }
}

@Observable final class AgesTargets {
    static let shared = AgesTargets()

    static let most = 6
    private static let storeKey = "noop.ages.targets.v1"
    private(set) var all: [AgesTarget]

    private init() {
        all = (UserDefaults.standard.data(forKey: Self.storeKey))
            .flatMap { try? JSONDecoder().decode([AgesTarget].self, from: $0) } ?? []
    }
    func set(_ t: AgesTarget, record: NoopAgesRecord? = nil) {
        all.removeAll { $0.key == t.key }
        if all.count >= Self.most { all.removeFirst() }
        all.append(t)
        save()
        if let record { refresh(from: record) }
    }
    func remove(_ key: String) {
        all.removeAll { $0.key == key }; snapshot.removeAll { $0.key == key }; daily[key] = nil
        save(); saveDaily()
    }

    private static let dailyKey = "noop.ages.targets.daily.v1"
    private(set) var daily: [String: [String: Double]] = (UserDefaults.standard.data(forKey: dailyKey))
        .flatMap { try? JSONDecoder().decode([String: [String: Double]].self, from: $0) } ?? [:]

    func note(_ key: String, value: Double, day: String) {
        var days = daily[key] ?? [:]
        guard days[day] != value else { return }
        days[day] = value
        for old in days.keys.sorted().dropLast(21) { days[old] = nil }
        daily[key] = days
        saveDaily()
    }

    func previous(_ key: String, before day: String) -> (day: String, value: Double)? {
        daily[key]?.filter { $0.key < day }.max { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private func saveDaily() { UserDefaults.standard.set(try? JSONEncoder().encode(daily), forKey: Self.dailyKey) }

    struct Reading: Codable, Equatable, Identifiable {
        let key: String
        let name: String
        let nowText: String
        let targetText: String
        let progress: Double
        let worth: Double

        var aimText: String? = nil
        var onPace: Bool? = nil
        var id: String { key }
        var reached: Bool { progress >= 1 }
    }
    private(set) var snapshot: [Reading] = (UserDefaults.standard.data(forKey: "noop.ages.targets.snapshot"))
        .flatMap { try? JSONDecoder().decode([Reading].self, from: $0) } ?? []

    func refresh(from record: NoopAgesRecord) {
        guard let inputs = record.currentInputs else { return }
        let factors = AgesData.factors(record)
        let base = VitalityEngine.compute(inputs)?.bodyAge
        snapshot = all.compactMap { t in
            guard let f = factors.first(where: { $0.key == t.key }) else { return nil }
            let now = AgesWhatIfControl.value(t.key, in: inputs) ?? t.start
            let span = t.target - t.start
            let progress = span == 0 ? 1 : min(max((now - t.start) / span, 0), 1)
            let at = VitalityEngine.compute(AgesWhatIfControl.setting(t.key, to: t.target, in: inputs))?.bodyAge
            let weeksIn = max(0, Date().timeIntervalSince(t.setOn) / (7 * 86_400))
            let aim = AgesPace.expected(t.key, start: t.start, target: t.target, weeks: weeksIn.rounded(.down) + 1)
            let paced = AgesPace.expected(t.key, start: t.start, target: t.target, weeks: weeksIn)
            let expected = span == 0 ? 1 : min(max((paced - t.start) / span, 0), 1)
            return Reading(key: t.key, name: f.name, nowText: f.spoken(now), targetText: f.spoken(t.target),
                           progress: progress, worth: max(0, (base ?? 0) - (at ?? base ?? 0)),
                           aimText: f.spoken(aim), onPace: progress >= 1 || progress >= expected - 1e-9 || weeksIn < 1)
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(snapshot), forKey: "noop.ages.targets.snapshot")
    }
    func target(for key: String) -> AgesTarget? { all.first { $0.key == key } }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.storeKey) }
}

private struct AgesTargetCard: View {
    let factors: [AgesFactor]
    let inputs: VitalityEngine.Inputs
    let targets: AgesTargets
    var change: (() -> Void)? = nil
    let open: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("noop.ages.plan.folded") private var folded = false

    private struct Line {
        let t: AgesTarget
        let f: AgesFactor
        let now: Double
        let progress: Double
        let expected: Double
        let worth: Double
        let weeksIn: Double
        let total: Int?

        let delta: Double?
        let since: String?
        var reached: Bool { progress >= 1 }

        var toward: Bool { (delta ?? 0) * (t.target - t.start) > 0 }
        var weeksLeft: Int? { total.map { max(1, $0 - Int(weeksIn.rounded(.down))) } }
        var onPace: Bool { reached || progress >= expected - 1e-9 }
    }

    private func line(_ t: AgesTarget, _ f: AgesFactor, base: Double?) -> Line {
        let now = AgesWhatIfControl.value(t.key, in: inputs) ?? t.start
        let span = t.target - t.start
        let progress = span == 0 ? 1 : min(max((now - t.start) / span, 0), 1)
        let at = VitalityEngine.compute(AgesWhatIfControl.setting(t.key, to: t.target, in: inputs))?.bodyAge
        let weeksIn = max(0, Date().timeIntervalSince(t.setOn) / (7 * 86_400))
        let paced = AgesPace.expected(t.key, start: t.start, target: t.target, weeks: weeksIn)
        let expected = span == 0 ? 1 : min(max((paced - t.start) / span, 0), 1)
        let prior = targets.previous(t.key, before: Repository.localDayKey(Date()))
        return Line(t: t, f: f, now: now, progress: progress, expected: expected,
                    worth: max(0, (base ?? 0) - (at ?? base ?? 0)), weeksIn: weeksIn,
                    total: AgesPace.weeks(t.key, from: t.start, to: t.target),
                    delta: prior.map { now - $0.value }, since: prior?.day)
    }

    var body: some View {
        let base = VitalityEngine.compute(inputs)?.bodyAge
        let lines = targets.all.compactMap { t in factors.first(where: { $0.key == t.key }).map { line(t, $0, base: base) } }
        var all = inputs
        for t in targets.all { all = AgesWhatIfControl.setting(t.key, to: t.target, in: all) }
        let after = VitalityEngine.compute(all)?.bodyAge
        let overall = lines.isEmpty ? 0 : lines.map(\.progress).reduce(0, +) / Double(lines.count)
        let toGo = lines.compactMap { $0.reached ? nil : $0.weeksLeft }.max()
        let week = Int((lines.map(\.weeksIn).max() ?? 0).rounded(.down)) + 1

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                ring(overall)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("YOUR PLAN").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.2)
                            .foregroundStyle(NoopHTMLColor.green)
                        Spacer()
                        if let change {
                            Button("Change", action: change)
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                                .buttonStyle(NoopHTMLPressStyle())
                                .frame(minHeight: 32)
                        }
                    }
                    if let base, let after, base - after > 0.05 {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(AgesFormat.plain(base)).font(NoopHTMLFont.outfit(NoopType.body, weight: .light)).foregroundStyle(NoopHTMLColor.copy)
                            Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
                            Text(AgesFormat.plain(after)).font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).foregroundStyle(NoopHTMLColor.ink)
                            Text("body age").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        }
                        .monospacedDigit()
                    }
                    HStack {
                        Text(toGo.map { String(localized: "Week \(week) \u{00B7} about \($0) week\($0 == 1 ? "" : "s") to go") }
                             ?? String(localized: "Every target reached"))
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(toGo == nil ? NoopHTMLColor.green : NoopHTMLColor.inkSoft)
                        Spacer(minLength: 4)
                        Button {
                            NoopHaptics.play(.tick)
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { folded.toggle() }
                        } label: {
                            Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                                .rotationEffect(.degrees(folded ? 0 : 180))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityLabel(folded ? "Show targets" : "Fold targets")
                    }
                }
            }
            if folded {
                VStack(spacing: 10) { ForEach(lines, id: \.t.key) { compact($0) } }
                    .transition(.opacity)
            } else {
                ForEach(lines, id: \.t.key) { row($0) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: [NoopHTMLColor.green.opacity(0.16), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(NoopHTMLColor.green.opacity(0.25), lineWidth: 0.5))
        .task(id: lines.map { "\($0.t.key)=\($0.now)" }.joined(separator: ",")) {
            let today = Repository.localDayKey(Date())

            if glowDay != today, lines.contains(where: { $0.toward && Self.moved($0) != nil }) {
                glowDay = today
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(400))
                    withAnimation(.easeOut(duration: 0.5)) { glow = true }
                    try? await Task.sleep(for: .milliseconds(1400))
                    withAnimation(.easeInOut(duration: 0.9)) { glow = false }
                }
            }
            for l in lines { targets.note(l.t.key, value: l.now, day: today) }
        }
    }

    @AppStorage("noop.ages.plan.glowDay") private var glowDay = ""
    @State private var glow = false

    private static func moved(_ l: Line) -> String? {
        guard let d = l.delta else { return nil }
        let m = abs(d)
        let text: String
        switch l.f.key {
        case "sleep":
            let min = Int((m * 60).rounded())
            guard min > 0 else { return nil }
            text = String(localized: "\(min) min")
        default:
            let (n, u) = l.f.parts(m)
            guard Double(n.filter { $0.isNumber || $0 == "." }) ?? 0 > 0 else { return nil }
            text = u.isEmpty ? n : "\(n) \(u)"
        }
        return (d > 0 ? "+" : "\u{2212}") + text
    }

    static func sinceText(_ day: String?) -> String {
        guard let day, let date = Repository.dayKeyDate(day) else { return "" }
        if Calendar.current.isDateInYesterday(date) { return String(localized: "since yesterday") }
        return String(localized: "since \(date.formatted(.dateTime.weekday(.wide)))")
    }

    private func ring(_ value: Double) -> some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 6)
            Circle().trim(from: 0, to: max(0.02, value))
                .stroke(AngularGradient(colors: [NoopHTMLColor.aqua, NoopHTMLColor.green], center: .center),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: NoopHTMLColor.green.opacity(glow ? 0.95 : 0.5), radius: glow ? 14 : 4)
            Text("\(Int((value * 100).rounded()))%").font(NoopHTMLFont.outfit(NoopType.footnote, weight: .medium)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.ink)
        }
        .frame(width: 58, height: 58)
        .scaleEffect(glow ? 1.08 : 1)
        .animation(reduceMotion ? nil : .spring(duration: 0.8, bounce: 0), value: value)
    }

    private func row(_ l: Line) -> some View {
        let hue = l.f.hue
        let perWeek = l.total.map { abs(l.t.target - l.t.start) / Double(max(1, $0)) }
        let status: (text: String, color: Color, symbol: String) = l.reached ? ("Reached", NoopHTMLColor.green, "checkmark.circle.fill")
            : l.weeksIn < 1 ? ("Week 1", hue, "flag.fill")
            : l.onPace ? ("On pace", NoopHTMLColor.green, "arrow.up.right.circle.fill")
            : ("Behind pace", NoopHTMLColor.warm, "exclamationmark.circle.fill")
        return Button { open(l.t.key) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: l.f.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(hue)
                        .frame(width: 30, height: 30).background(Circle().fill(hue.opacity(0.16)))
                    Text(l.f.name).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    if !l.reached, l.worth > 0.05 {
                        Text("\u{2212}\(AgesFormat.plain(l.worth)) yr").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(hue)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(hue.opacity(0.14)))
                    }
                }
                bar(l, hue: hue)
                HStack {
                    Text("\(l.f.spoken(l.now)) now").foregroundStyle(NoopHTMLColor.inkSoft)
                    Spacer()
                    Text("target \(l.f.spoken(l.t.target))").foregroundStyle(NoopHTMLColor.copy)
                }
                .font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit()
                if let moved = Self.moved(l) {
                    HStack(spacing: 5) {
                        Image(systemName: l.toward ? "arrow.up.right" : "arrow.down.right").font(.system(size: 10, weight: .bold))
                        Text("\(moved) \(Self.sinceText(l.since))")
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(l.toward ? NoopHTMLColor.green : NoopHTMLColor.warm)
                }
                HStack(spacing: 8) {
                    Label(status.text.noopLocalized, systemImage: status.symbol)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(status.color)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(status.color.opacity(0.14)))
                    if !l.reached, let perWeek {
                        Text(AgesPlan.weekly(l.f, perWeek).prefix(1).uppercased() + AgesPlan.weekly(l.f, perWeek).dropFirst())
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !l.reached { thisWeek(l, hue: hue) }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [hue.opacity(0.10), Color.white.opacity(0.02)], startPoint: .leading, endPoint: .trailing)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(hue.opacity(0.2), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel("\(l.f.name) target \(l.f.spoken(l.t.target)), now \(l.f.spoken(l.now)), \(status.text)")
    }

    private func thisWeek(_ l: Line, hue: Color) -> some View {
        let week = l.weeksIn.rounded(.down) + 1
        let aim = AgesPace.expected(l.t.key, start: l.t.start, target: l.t.target, weeks: week)

        let onPace = l.onPace || l.weeksIn < 1
        let habits = AgesCoach.thisWeek(l.t.key, weeksIn: l.weeksIn, onPace: onPace)
        let next = AgesCoach.weeksToNext(l.t.key, weeksIn: l.weeksIn, onPace: onPace)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("THIS WEEK").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.2).foregroundStyle(hue)
                Spacer()
                Text("Aim for \(l.f.spoken(aim))").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
            }
            ForEach(habits, id: \.self) { habit in
                HStack(alignment: .top, spacing: 9) {
                    Circle().fill(hue).frame(width: 5, height: 5).padding(.top, 7)
                    Text(habit).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let next {
                Text(next == 1 ? "A new habit joins next week" : "A new habit joins in \(next) weeks")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            } else if !onPace {
                Text("Behind pace: keep these habits going. The next one waits until you catch up.")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).fill(NoopHTMLColor.border))
    }

    private func compact(_ l: Line) -> some View {
        let hue = l.f.hue
        return Button { open(l.t.key) } label: {
            HStack(spacing: 10) {
                Image(systemName: l.f.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(hue)
                    .frame(width: 24, height: 24).background(Circle().fill(hue.opacity(0.16)))
                Text(l.f.name).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1).frame(width: 118, alignment: .leading)
                bar(l, hue: hue)
                if Self.moved(l) != nil {
                    Image(systemName: l.toward ? "arrow.up.right" : "arrow.down.right").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(l.toward ? NoopHTMLColor.green : NoopHTMLColor.warm)
                }
                Text(l.reached ? "Done" : "\(Int((l.progress * 100).rounded()))%")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(l.reached ? NoopHTMLColor.green : NoopHTMLColor.inkSoft)
                    .frame(width: 40, alignment: .trailing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func bar(_ l: Line, hue: Color) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule().fill(LinearGradient(colors: [hue.opacity(0.55), hue], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(8, g.size.width * l.progress))
                    .shadow(color: hue.opacity(0.5), radius: 4)
                if !l.reached, l.weeksIn >= 1 {
                    Capsule().fill(Color.white.opacity(0.75)).frame(width: 2, height: 14)
                        .offset(x: max(0, g.size.width * l.expected - 1))
                }
            }
        }
        .frame(height: 8)
        .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0), value: l.progress)
    }
}

enum AgesPace {
    struct Lever: Hashable { let text: String; let evidenced: Bool }

    static func perWeek(_ key: String, now: Double) -> Double? {
        switch key {
        case "rhr": 0.25
        case "vo2max": now * 0.007
        case "hrv": now * 0.01
        case "steps": 0.15
        case "consistency": 1.25
        case "sleep": 0.125
        case "waist": 0.0014
        case "bodyfat": 0.18
        case "exercise": 15
        case "strength": 10
        case "alcohol": 14
        case "nutrition": 2
        default: nil
        }
    }

    static func weeks(_ key: String, from: Double, to: Double) -> Int? {
        guard let rate = perWeek(key, now: from), rate > 0 else { return nil }
        return max(1, Int((abs(to - from) / rate).rounded(.up)))
    }

    static func expected(_ key: String, start: Double, target: Double, weeks: Double) -> Double {
        guard let rate = perWeek(key, now: start) else { return target }
        let step = min(abs(target - start), rate * weeks)
        return start + (target >= start ? step : -step)
    }

    static func isEstimate(_ key: String) -> Bool { ["consistency", "sleep", "waist", "bodyfat"].contains(key) }

    static func levers(_ key: String) -> [Lever] {
        switch key {
        case "hrv": [
            .init(text: "Keep alcohol away from the evening. Even a drink or two lowers overnight HRV, more with each one.", evidenced: true),
            .init(text: "Three or more easy aerobic sessions a week. HRV rises over months, not days.", evidenced: true),
            .init(text: "Keep hard training and late meals out of the last hours before bed.", evidenced: false),
        ]
        case "rhr": [
            .init(text: "Easy endurance work, 30 to 45 minutes, three to five times a week.", evidenced: true),
            .init(text: "Skip alcohol on nights you want a low reading; it raises overnight heart rate.", evidenced: true),
            .init(text: "Sleep enough: short nights push resting heart rate up the next day.", evidenced: false),
        ]
        case "vo2max": [
            .init(text: "Two interval sessions a week, such as four hard four-minute efforts with easy recovery between.", evidenced: true),
            .init(text: "Keep some easy volume around them; most gains come in the first 8 to 12 weeks.", evidenced: true),
            .init(text: "Some people respond slowly. Keep going for 12 weeks before judging it.", evidenced: true),
        ]
        case "steps": [
            .init(text: "Set a daily step target a little above your average and check it; counting alone raises steps.", evidenced: true),
            .init(text: "A 10-minute walk after each meal adds about 3,000 steps a day.", evidenced: false),
            .init(text: "Raise it in small steps; big jumps tend to fade after a few weeks.", evidenced: true),
        ]
        case "consistency": [
            .init(text: "Wake at the same time every day, weekends included, within half an hour.", evidenced: false),
            .init(text: "Get daylight soon after waking; it anchors the body clock.", evidenced: false),
            .init(text: "Go to bed around the same time instead of catching up at weekends.", evidenced: false),
        ]
        case "sleep": [
            .init(text: "Move lights-out 15 minutes earlier, then hold it for a week before the next 15.", evidenced: false),
            .init(text: "No caffeine in the 8 hours before bed.", evidenced: false),
            .init(text: "Keep the same wake time, so the extra sleep lands at night.", evidenced: false),
        ]
        case "exercise": [
            .init(text: "Add one 30-minute session a week at a pace where talking is hard but possible.", evidenced: false),
            .init(text: "Hard minutes count double: two 10-minute hard efforts equal 40 easy ones.", evidenced: true),
            .init(text: "Record your workouts, so they count here.", evidenced: false),
        ]
        case "strength": [
            .init(text: "Two short sessions a week of the big lifts or bodyweight moves are enough.", evidenced: true),
            .init(text: "The benefit peaks around 30 to 60 minutes a week; more adds little.", evidenced: true),
            .init(text: "Record them as strength workouts, so they count here.", evidenced: false),
        ]
        case "nutrition": [
            .init(text: "Add a portion of vegetables or legumes to one meal a day.", evidenced: true),
            .init(text: "Swap processed meat for fish, beans or nuts a few times a week.", evidenced: true),
            .init(text: "Log your meals on most days, so the score reads your diet.", evidenced: false),
        ]
        case "alcohol": [
            .init(text: "Keep it to 7 drinks a week or fewer; below that, body age counts nothing.", evidenced: true),
            .init(text: "Choose drink-free days rather than smaller drinks every day.", evidenced: false),
            .init(text: "Log each drink, so this stays accurate.", evidenced: false),
        ]
        case "waist", "bodyfat": [
            .init(text: "A steady, small calorie deficit with enough protein; slow changes last.", evidenced: false),
            .init(text: "Daily walking plus two strength sessions a week.", evidenced: false),
            .init(text: "Measure the same way each time (morning, same spot), and judge by the monthly trend.", evidenced: false),
        ]
        default: []
        }
    }
}

private extension AgesFactor {
    var hue: Color { AgesLook.hue(key) }
    var symbol: String { AgesLook.symbol(key) }
}

enum AgesLook {
    static func hue(_ key: String) -> Color {
        switch key {
        case "vo2max": NoopHTMLColor.green
        case "steps": NoopHTMLColor.volt
        case "consistency": NoopHTMLColor.night
        case "sleep": Color(hex: 0x6F7FE8)
        case "waist": NoopHTMLColor.blue
        case "bodyfat": NoopHTMLColor.warm
        case "rhr": NoopHTMLColor.blush
        case "hrv": NoopHTMLColor.aqua
        case "exercise": NoopHTMLColor.amber
        case "strength": NoopHTMLColor.blue
        case "alcohol": NoopHTMLColor.red
        case "nutrition": NoopHTMLColor.green
        default: NoopHTMLColor.green
        }
    }
    static func symbol(_ key: String) -> String {
        switch key {
        case "vo2max": "lungs.fill"
        case "steps": "figure.walk"
        case "consistency": "clock.arrow.circlepath"
        case "sleep": "moon.fill"
        case "waist": "ruler"
        case "bodyfat": "percent"
        case "rhr": "heart.fill"
        case "hrv": "waveform.path.ecg"
        case "exercise": "figure.run"
        case "strength": "dumbbell.fill"
        case "alcohol": "wineglass.fill"
        case "nutrition": "fork.knife"
        default: "sparkles"
        }
    }
}

enum AgesPlan: String, CaseIterable, Identifiable {
    case easy, steady, hard, goal
    var id: String { rawValue }
    var title: String {
        switch self { case .easy: "Easy"; case .steady: "Steady"; case .hard: "Hard"; case .goal: "My age goal" }
    }
    var spec: (factors: Int, weeks: Int)? {
        switch self { case .easy: (2, 8); case .steady: (3, 12); case .hard: (8, 16); case .goal: nil }
    }

    var hue: Color {
        switch self {
        case .easy: NoopHTMLColor.aqua
        case .steady: NoopHTMLColor.green
        case .hard: NoopHTMLColor.amber
        case .goal: Color(hex: 0x9A86FF)
        }
    }
    var symbol: String {
        switch self { case .easy: "leaf.fill"; case .steady: "figure.walk"; case .hard: "flame.fill"; case .goal: "target" }
    }

    struct Move: Identifiable { let factor: AgesFactor; let from: Double; let to: Double; let years: Double; var id: String { factor.key } }

    static func moved(_ f: AgesFactor, from v: Double, weeks: Int) -> Double {
        let better: Double = f.key == "sleep" ? (v < 7 || v > 8 ? 7.5 : v) : (f.higherBetter ? f.high : f.low)
        return AgesPace.expected(f.key, start: v, target: better, weeks: Double(weeks))
    }

    static func candidates(_ factors: [AgesFactor], inputs: VitalityEngine.Inputs, weeks: Int) -> [Move] {
        guard let base = VitalityEngine.compute(inputs)?.bodyAge else { return [] }
        return factors.compactMap { f in
            guard let v = AgesWhatIfControl.value(f.key, in: inputs) else { return nil }
            let to = moved(f, from: v, weeks: weeks)
            guard abs(to - v) > 1e-9,
                  let age = VitalityEngine.compute(AgesWhatIfControl.setting(f.key, to: to, in: inputs))?.bodyAge,
                  base - age > 0.05 else { return nil }
            return Move(factor: f, from: v, to: to, years: base - age)
        }
        .sorted { $0.years > $1.years }
    }

    static func age(_ moves: [Move], inputs: VitalityEngine.Inputs) -> Double? {
        var all = inputs
        for m in moves { all = AgesWhatIfControl.setting(m.factor.key, to: m.to, in: all) }
        return VitalityEngine.compute(all)?.bodyAge
    }

    static func weeks(toward goal: Double, _ factors: [AgesFactor], inputs: VitalityEngine.Inputs) -> (weeks: Int, reached: Bool) {
        for w in stride(from: 2, through: 52, by: 2) {
            let moves = candidates(factors, inputs: inputs, weeks: w)
            if let a = age(moves, inputs: inputs), a <= goal + 0.05 { return (w, true) }
        }
        return (52, false)
    }

    static func weekly(_ f: AgesFactor, _ perWeek: Double) -> String {
        switch f.key {
        case "steps": "add about \(f.show(perWeek)) steps a day each week"
        case "consistency": "about \(AgesFormat.plain(perWeek)) points more regular each week"
        case "sleep": "about \(Int((perWeek * 60).rounded())) more minutes a night each week"
        case "waist": "about \(AgesFormat.plain(perWeek * 178)) cm of waist a week"
        case "exercise", "strength": "about \(Int(perWeek.rounded())) more minutes a week, each week"
        case "alcohol": "one drink fewer a week, each week"
        case "nutrition": "about \(Int(perWeek.rounded())) food score points more each week"

        default: f.show(perWeek) == "0" ? "about \(f.spoken(perWeek * 4)) every 4 weeks" : "about \(f.spoken(perWeek)) a week"
        }
    }
}

private struct AgesPlanEntry: View {
    let factors: [AgesFactor]
    let inputs: VitalityEngine.Inputs
    let open: () -> Void

    var body: some View {
        let moves = Array(AgesPlan.candidates(factors, inputs: inputs, weeks: 12).prefix(3))
        let base = VitalityEngine.compute(inputs)?.bodyAge
        let after = AgesPlan.age(moves, inputs: inputs)
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: "flag.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(LinearGradient(colors: [NoopHTMLColor.green.opacity(0.30), NoopHTMLColor.aqua.opacity(0.14)],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Get younger").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Group {
                        if let base, let after, !moves.isEmpty {
                            Text("A plan could take about \(AgesFormat.plain(base - after)) years off in 12 weeks")
                        } else {
                            Text("Choose a plan, or build your own")
                        }
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [NoopHTMLColor.green.opacity(0.14), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(NoopHTMLColor.green.opacity(0.25), lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

private struct AgesPlanSheet: View {
    let factors: [AgesFactor]
    let inputs: VitalityEngine.Inputs
    let chronoAge: Int
    let close: () -> Void
    @AppStorage("noop.ages.plan.choice") private var choiceRaw = AgesPlan.steady.rawValue
    @State private var goal: Double = 0

    @State private var added: Set<String> = []
    @State private var dropped: Set<String> = []

    @State private var started: [AgesPlan.Move]?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var choice: AgesPlan { AgesPlan(rawValue: choiceRaw) ?? .steady }
    private var base: Double { VitalityEngine.compute(inputs)?.bodyAge ?? 0 }

    var body: some View {
        let (weeks, reached): (Int, Bool) = choice.spec.map { ($0.weeks, true) }
            ?? AgesPlan.weeks(toward: goal, factors, inputs: inputs)
        let candidates = AgesPlan.candidates(factors, inputs: inputs, weeks: weeks)
        let preset = Set(candidates.prefix(choice.spec?.factors ?? candidates.count).map(\.id))
        let picked = candidates.filter { (preset.contains($0.id) || added.contains($0.id)) && !dropped.contains($0.id) }
        let after = AgesPlan.age(picked, inputs: inputs)

        ScrollView {
            if let started {
                firstWeek(started)
            } else {
            VStack(alignment: .leading, spacing: 18) {
                Text("Pick how hard to push. Aura picks the changes worth the most to you, at a pace people really manage. Tick or untick any of them.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(AgesPlan.allCases) { p in planTile(p) }
                }
                if choice == .goal {
                    HStack {
                        Text("Body age I want").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                        Spacer()
                        Stepper(value: $goal, in: max(20, base - 10)...max(20, base - 0.5), step: 0.5) {
                            Text(AgesFormat.plain(goal)).font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).monospacedDigit()
                                .contentTransition(.numericText(value: goal))
                        }
                        .fixedSize()
                    }
                }

                if candidates.isEmpty {
                    Text("Nothing here would take years off right now: every factor is already where it adds nothing.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                } else {
                    resultCard(after: picked.isEmpty ? nil : after, weeks: weeks, reached: reached)

                    Text("YOUR CHANGES").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.2)
                        .foregroundStyle(NoopHTMLColor.copy).padding(.top, 4)
                    VStack(spacing: 8) {
                            ForEach(Array(candidates.enumerated()), id: \.element.id) { i, m in
                                let on = picked.contains { $0.id == m.id }
                                Button {
                                    NoopHaptics.play(.tick)
                                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                                        if on {
                                            added.remove(m.id); if preset.contains(m.id) { dropped.insert(m.id) }
                                        } else {
                                            dropped.remove(m.id); if !preset.contains(m.id) { added.insert(m.id) }
                                        }
                                    }
                                } label: {
                                    changeRow(m, on: on, weeks: weeks)
                                }
                                .buttonStyle(NoopHTMLPressStyle())
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                    }
                    Text("Changes overlap, so the plan's total is less than the rows added up. Paces are typical; people differ.")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    NoopActionButton(title: "Start this plan", systemImage: "flag.fill", enabled: !picked.isEmpty) {
                        for t in AgesTargets.shared.all { AgesTargets.shared.remove(t.key) }
                        for m in picked {
                            AgesTargets.shared.set(AgesTarget(key: m.factor.key, target: m.to, start: m.from, setOn: Date()))
                        }
                        NoopHaptics.play(.save)
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { started = picked }
                    }
                    .environment(\.noopAccent, NoopAccent(fill: choice.hue))
                    if !AgesTargets.shared.all.isEmpty {
                        NoopActionButton(title: "Clear my plan", variant: .plain) {
                            for t in AgesTargets.shared.all { AgesTargets.shared.remove(t.key) }
                            close()
                        }
                    }
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
            }
        }
        .noopSheetHeader { NoopSheetHeader(title: "Get younger", close: close) }
        .onAppear { if goal == 0 { goal = max(20, (base - 2).rounded()) } }
    }

    private func firstWeek(_ moves: [AgesPlan.Move]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your first week").font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).foregroundStyle(NoopHTMLColor.ink)
            Text("One habit for each change. A new one joins every four weeks while you keep pace. Your plan card here and on Today shows it each week.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(moves) { m in
                let hue = m.factor.hue
                let aim = AgesPace.expected(m.factor.key, start: m.from, target: m.to, weeks: 1)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: m.factor.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(hue)
                            .frame(width: 30, height: 30).background(Circle().fill(hue.opacity(0.16)))
                        Text(m.factor.name).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                        Text("Aim for \(m.factor.spoken(aim))").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(hue).monospacedDigit()
                    }
                    if let habit = AgesCoach.habits(m.factor.key).first {
                        Text(habit).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(hue.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(hue.opacity(0.2), lineWidth: 0.5))
            }
            NoopActionButton(title: "Got it", systemImage: "checkmark", action: close)
                .environment(\.noopAccent, NoopAccent(fill: choice.hue))
                .padding(.top, 4)
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
        .padding(.bottom, NoopSpace.xxl)
        .transition(.opacity)
    }

    private func planTile(_ p: AgesPlan) -> some View {
        let on = choice == p
        let detail: String = p.spec.map { String(localized: "\($0.weeks) weeks \u{00B7} \($0.factors >= 8 ? String(localized: "every change") : String(localized: "\($0.factors) changes"))") }
            ?? String(localized: "Pick a body age")
        return Button {
            NoopHaptics.play(.tick)
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                choiceRaw = p.rawValue; added = []; dropped = []
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: p.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(on ? NoopHTMLColor.canvas : p.hue)
                    .frame(width: 30, height: 30).background(Circle().fill(on ? p.hue : p.hue.opacity(0.16)))
                Text(p.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(detail).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(on ? NoopHTMLColor.inkSoft : NoopHTMLColor.copy)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(on ? AnyShapeStyle(LinearGradient(colors: [p.hue.opacity(0.32), p.hue.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing))
                         : AnyShapeStyle(NoopHTMLColor.card)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(on ? p.hue.opacity(0.6) : NoopHTMLColor.border, lineWidth: on ? 1 : 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func resultCard(after: Double?, weeks: Int, reached: Bool) -> some View {
        let tone = reached ? choice.hue : NoopHTMLColor.warm
        VStack(alignment: .leading, spacing: 10) {
            if let after {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(AgesFormat.plain(base)).font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.copy)
                    Image(systemName: "arrow.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(tone)
                    Text(AgesFormat.plain(after)).font(NoopHTMLFont.outfit(NoopType.title2, weight: .light)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.ink)
                        .contentTransition(.numericText(value: after))
                    Text("body age").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Text(reached ? String(localized: "In \(weeks) weeks: \(AgesFormat.plain(base - after)) years younger than now\(chronoAge > 0 ? String(localized: ", \(AgesFormat.plain(Double(chronoAge) - after)) under your age") : "").")
                             : String(localized: "Not within a year at a realistic pace. This is the closest."))
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(reached ? NoopHTMLColor.inkSoft : NoopHTMLColor.warm)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Tick at least one change.").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: [tone.opacity(0.22), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(tone.opacity(0.3), lineWidth: 0.5))
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: choiceRaw)
    }

    private func changeRow(_ m: AgesPlan.Move, on: Bool, weeks: Int) -> some View {
        let hue = m.factor.hue
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: m.factor.symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? hue : NoopHTMLColor.faint)
                .frame(width: 32, height: 32).background(Circle().fill((on ? hue : NoopHTMLColor.faint).opacity(0.16)))
            VStack(alignment: .leading, spacing: 4) {
                Text(m.factor.name).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.copy)

                Text("\(m.factor.parts(m.from).0) \u{2192} \(m.factor.spoken(m.to))")
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).monospacedDigit()
                    .foregroundStyle(on ? hue : NoopHTMLColor.faint)
                Text(AgesPlan.weekly(m.factor, abs(m.to - m.from) / Double(weeks)).noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(on ? hue : NoopHTMLColor.chevronDim)
                    .contentTransition(.symbolEffect(.replace))
                Text("\u{2212}\(AgesFormat.plain(m.years)) yr").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(on ? hue : NoopHTMLColor.faint)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill((on ? hue : NoopHTMLColor.faint).opacity(0.14)))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(on ? AnyShapeStyle(LinearGradient(colors: [hue.opacity(0.12), NoopHTMLColor.card], startPoint: .leading, endPoint: .trailing))
                     : AnyShapeStyle(NoopHTMLColor.card.opacity(0.6))))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? hue.opacity(0.25) : NoopHTMLColor.border, lineWidth: 0.5))
        .contentShape(Rectangle())
    }
}

@Observable private final class AgesWhatIf {
    var age: Double?
    var key: String?
}

private enum AgesAdvice {
    static func text(for f: AgesFactor, inputs: VitalityEngine.Inputs) -> String? {
        guard let now = AgesWhatIfControl.value(f.key, in: inputs),
              let base = VitalityEngine.compute(inputs)?.bodyAge else { return nil }
        func gain(at v: Double) -> Double? {
            VitalityEngine.compute(AgesWhatIfControl.setting(f.key, to: v, in: inputs)).map { base - $0.bodyAge }
        }
        func yr(_ y: Double) -> String { "\(AgesFormat.plain(abs(y))) year\(abs(y) >= 0.95 && abs(y) < 1.05 ? "" : "s")" }

        let zero: Double? = switch f.key {
        case "rhr": inputs.restingHRNorm
        case "consistency": 75
        case "steps": 7
        case "sleep": now < 7 ? 7 : (now > 8 ? 8 : nil)
        case "vo2max": inputs.expectedVO2max
        case "hrv": inputs.rmssdNorm
        case "waist": 0.5
        case "bodyfat": inputs.bodyFatReference
        case "exercise": 150
        case "alcohol": 100
        case "nutrition": 50
        default: nil
        }
        var parts: [String] = []
        if f.key == "sleep" && zero == nil {
            parts.append("You sleep between 7 and 8 hours, where sleep length adds nothing.")
        } else if let zero {
            let past = f.higherBetter ? now > zero : now < zero
            if past, let g = gain(at: zero), g < -0.05 {
                parts.append("At \(f.spoken(zero)) it adds nothing; you are \(f.higherBetter ? "above" : "below") that, so it is taking \(yr(g)) off.")
            } else if let g = gain(at: zero), g > 0.05 {
                parts.append("Reaching \(f.spoken(zero)), where it adds nothing, takes \(yr(g)) off.")
            }
        }

        let step: (Double, String)? = switch f.key {
        case "rhr": (now - 3, "3 bpm lower")
        case "steps": now < 11 ? (now + 1, "1,000 more steps a day") : nil
        case "consistency": now < 100 ? (min(100, now + 5), "5 points more regular") : nil
        case "sleep": now < 7.5 ? (now + 0.5, "30 more minutes a night") : (now > 8 ? (now - 0.5, "30 minutes less a night") : nil)
        case "vo2max": (now + 2, "2 ml/kg/min more")
        case "hrv": (now + 5, "5 ms more")
        case "waist": now > 0.5 ? (now - 0.03, "about 5 cm off your waist") : nil
        case "bodyfat": (inputs.bodyFatReference ?? 0) < now ? (now - 2, "2 points less body fat") : nil
        case "exercise": now < 450 ? (now + 30, "30 more minutes a week") : nil
        case "strength": now < 30 ? (30, "30 minutes of strength a week") : nil
        case "alcohol": now > 100 ? (max(100, now - 28), "2 fewer drinks a week") : nil
        case "nutrition": now < 90 ? (min(90, now + 10), "10 points more on your food score") : nil
        default: nil
        }

        let zeroGain = zero.flatMap { gain(at: $0) }
        if let (target, words) = step, let g = gain(at: target), g > 0.05,
           zeroGain.map({ abs($0 - g) >= 0.05 }) ?? true {
            parts.append("One step: \(words) takes \(yr(g)) off.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

private struct AgesWhatIfControl: View {
    let factor: AgesFactor
    let inputs: VitalityEngine.Inputs
    let whatIf: AgesWhatIf
    var targets = AgesTargets.shared
    @State private var value: Double = 0
    @State private var ready = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func value(_ key: String, in i: VitalityEngine.Inputs) -> Double? {
        switch key {
        case "rhr": i.restingHR
        case "vo2max": i.expectedVO2max == nil ? nil : i.vo2max
        case "consistency": i.sleepConsistency.map { $0 * 100 }
        case "steps": i.steps.map { $0 / 1000 }
        case "hrv": i.rmssdNorm == nil ? nil : i.rmssd
        case "sleep": i.sleepHours
        case "waist": i.waistToHeight
        case "bodyfat": i.bodyFatPercent
        case "exercise": i.exerciseMinutesPerWeek
        case "strength": i.strengthMinutesPerWeek
        case "alcohol": i.alcoholGramsPerWeek
        case "nutrition": i.foodScore
        default: nil
        }
    }

    static func setting(_ key: String, to v: Double, in i: VitalityEngine.Inputs) -> VitalityEngine.Inputs {
        var o = i
        switch key {
        case "rhr": o.restingHR = v
        case "vo2max": o.vo2max = v
        case "consistency": o.sleepConsistency = v / 100
        case "steps": o.steps = v * 1000
        case "hrv": o.rmssd = v
        case "sleep": o.sleepHours = v
        case "waist": o.waistToHeight = v
        case "bodyfat": o.bodyFatPercent = v
        case "exercise": o.exerciseMinutesPerWeek = v
        case "strength": o.strengthMinutesPerWeek = v
        case "alcohol": o.alcoholGramsPerWeek = v
        case "nutrition": o.foodScore = v
        default: break
        }
        return o
    }

    private var step: Double {
        switch factor.key {
        case "steps", "sleep": 0.25
        case "vo2max": 0.5
        case "waist": 0.01
        case "bodyfat": 0.5
        case "exercise": 10
        case "strength": 5
        case "alcohol": 14
        default: 1
        }
    }

    var body: some View {
        let now = Self.value(factor.key, in: inputs) ?? factor.low
        let range = min(factor.low, now)...max(factor.high, now)
        let base = VitalityEngine.compute(inputs)?.bodyAge
        let preview = VitalityEngine.compute(Self.setting(factor.key, to: value, in: inputs))?.bodyAge
        let delta = (preview ?? 0) - (base ?? 0)
        let moved = abs(value - now) >= step / 2
        let tone = delta <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("WHAT IF").font(NoopHTMLFont.sans(11, weight: .semibold)).tracking(1.4)
                    .foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                if moved {
                    Button("Back to now") { set(now) }
                        .font(NoopHTMLFont.sans(12, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .buttonStyle(NoopHTMLPressStyle())
                        .transition(.opacity)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(factor.spoken(value))
                    .font(NoopHTMLFont.outfit(26, weight: .light))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
                Text(moved ? "instead of \(factor.spoken(now))" : "this week")
                    .font(NoopHTMLFont.sans(12)).foregroundStyle(NoopHTMLColor.faint)
            }
            Slider(value: Binding(get: { value }, set: { set($0) }), in: range, step: step)
                .tint(tone)
                .accessibilityLabel("What if \(factor.name)")
                .accessibilityValue(factor.spoken(value))
            Group {
                if let preview, moved {
                    if abs(delta) < 0.05 {
                        Text("No change to your body age.")
                    } else {
                        Text("Body age \(AgesFormat.plain(preview)), \(AgesFormat.plain(abs(delta))) years \(delta < 0 ? "younger" : "older") than now.")
                            .foregroundStyle(tone)
                    }
                } else {
                    Text("Drag to see what a different \(Self.inSentence(factor.name)) would do to your body age.")
                }
            }
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
            .foregroundStyle(NoopHTMLColor.copy)
            .contentTransition(.numericText())

            if moved, delta < -0.05, let weeks = AgesPace.weeks(factor.key, from: now, to: value) {
                let first = AgesPace.expected(factor.key, start: now, target: value, weeks: 8)
                VStack(alignment: .leading, spacing: 6) {
                    Text(weeks <= 12
                         ? "About \(weeks) week\(weeks == 1 ? "" : "s") at a steady pace\(AgesPace.isEstimate(factor.key) ? " (Aura's estimate)" : "")."
                         : "About \(weeks) weeks at a steady pace. That is a long way: start with a step you can reach in 8 weeks.")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(weeks <= 12 ? NoopHTMLColor.copy : NoopHTMLColor.warm)
                        .fixedSize(horizontal: false, vertical: true)
                    if weeks > 12 {
                        Button("Use \(factor.spoken(firstStep(first, from: now))) as the first step") { set(firstStep(first, from: now)) }
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .buttonStyle(NoopHTMLPressStyle())
                            .frame(minHeight: 44)
                    }
                }
                .transition(.opacity)
            }
            let existing = targets.target(for: factor.key)
            if moved, delta < -0.05, existing?.target != value {
                NoopActionButton(title: existing == nil ? "Set as my target" : "Change the target",
                                 systemImage: "scope", variant: .secondary, size: .medium) {
                    targets.set(AgesTarget(key: factor.key, target: value, start: now, setOn: Date()))
                    NoopHaptics.play(.tick)
                }
                .transition(.opacity.combined(with: .offset(y: 4)))
            } else if let existing {
                HStack {
                    Label("Target: \(factor.spoken(existing.target))", systemImage: "scope")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
                    Spacer()
                    Button("Remove") { withAnimation(.smooth(duration: 0.3)) { targets.remove(factor.key) } }
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .buttonStyle(NoopHTMLPressStyle())
                        .frame(minHeight: 44)
                }
                .transition(.opacity)
            }
        }
        .sensoryFeedback(.success, trigger: targets.all.count)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.04)))
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { if !ready { value = now; ready = true } }
        .onDisappear { if whatIf.key == factor.key { whatIf.age = nil; whatIf.key = nil } }
    }

    private func firstStep(_ value: Double, from now: Double) -> Double {
        ((value / step).rounded(value >= now ? .down : .up)) * step
    }

    static func inSentence(_ name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? name
        guard first.count > 1, first.dropFirst().first?.isUppercase != true else { return name }
        return name.prefix(1).lowercased() + name.dropFirst()
    }

    private func set(_ v: Double) {
        let now = Self.value(factor.key, in: inputs) ?? factor.low
        let moved = abs(v - now) >= step / 2
        let age = moved ? VitalityEngine.compute(Self.setting(factor.key, to: v, in: inputs))?.bodyAge : nil
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
            value = v
            whatIf.key = moved ? factor.key : nil
            whatIf.age = age
        }
    }
}

@Observable private final class AgesWeek {
    var index: Int?
}

@Observable private final class AgesScroll {
    struct Reading: Equatable { var pushed: CGFloat; var inset: CGFloat }
    var pushed: CGFloat = 0
    var inset: CGFloat = 0
}

private struct AgesHero: View {
    let record: NoopAgesRecord
    let scroll: AgesScroll

    let selection: AgesWeek

    let whatIf: AgesWhatIf
    @Environment(\.noopAccent) private var accent

    private var weeks: [(end: Date, age: Double)] {
        record.history.isEmpty ? [(Date(), record.bodyAge ?? 0)] : record.history
    }
    private var week: Int? { selection.index }

    @State private var changing = false

    @State private var changeCount = 0
    @State private var shownAge: Double?
    @State private var task: Task<Void, Never>?

    private static let orb: CGFloat = 264
    private static let stepper: CGFloat = 34

    private static let restY: CGFloat = stepper + 18 + orb / 2

    private static let dockY: CGFloat = 56

    private static let travel: CGFloat = 210
    private static let dockScale: CGFloat = 0.34

    private static let paceBlock: CGFloat = 122

    private var index: Int { week ?? weeks.count - 1 }
    private var age: Double { weeks[index].age }
    private var diff: Double { Double(record.chronoAge) - (whatIf.age ?? age) }

    private var pace: Double? { record.pace.flatMap { $0.isDefensible ? $0.pace : nil } }
    private var paceText: String { pace.map { $0.formatted(.number.precision(.fractionLength(1))) + "\u{00D7}" } ?? "\u{2014}" }
    private var tone: Color { diff >= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm }

    var body: some View {
        let pushed = max(0, scroll.pushed)
        let p = min(pushed / Self.travel, 1)

        let lift = pushed - (Self.restY - (Self.dockY - scroll.inset)) * p
        let scale = 1 - (1 - Self.dockScale) * p

        let side = ramp(p, from: 0.72, to: 1)

        ZStack(alignment: .top) {

            Color.black
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86),
                                             .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .frame(height: 400 + scroll.inset + Self.restY + Self.orb * 0.36)
                .padding(.horizontal, -16)
                .offset(y: -400 - scroll.inset)
                .allowsHitTesting(false)
                .zIndex(1.5)

            band
                .frame(height: Self.dockY + 30)
                .offset(y: pushed - scroll.inset)
                .zIndex(1)

            Text("YOUR AGES")
                .font(NoopHTMLFont.sans(12, weight: .semibold)).tracking(1.6)
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .frame(height: 20)
                .offset(y: 40 - 10 - scroll.inset)
                .opacity(1 - ramp(p, from: 0, to: 0.3))
                .zIndex(1.6)

            stepperRow
                .frame(height: Self.stepper)
                .opacity(1 - ramp(p, from: 0, to: 0.35))
                .zIndex(1.6)

            let reach = Self.orb * scale / 2 + 7 + 42
            ZStack {
                sideStat(AgesFormat.plain(abs(diff)), diff >= 0 ? "years younger" : "years older", tone)
                    .offset(x: -reach)
                sideStat(paceText, "pace of aging", NoopHTMLColor.ink)
                    .offset(x: reach)
            }
            .opacity(side)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .offset(y: Self.restY - 22 + lift)
            .zIndex(2)

            let paceBottom = scroll.inset + Self.restY + Self.orb / 2 + 14 + Self.paceBlock - pushed
            paceBlock
                .offset(y: Self.restY + Self.orb / 2 + 14)
                .opacity(min(max((paceBottom - Self.dockY - 30) / 70, 0), 1))

            orb
                .scaleEffect(scale)
                .offset(y: Self.restY - Self.orb / 2 + lift)
                .zIndex(2)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.restY + Self.orb / 2 + 14 + Self.paceBlock, alignment: .top)
        .onAppear { shownAge = age }

        .onChange(of: age) { _, new in if !changing { shownAge = new } }
    }

    private var orb: some View {
        let p = min(max(0, scroll.pushed) / Self.travel, 1)
        return ZStack {

            Circle()
                .fill(RadialGradient(stops: [.init(color: .black.opacity(0.85), location: 0.62),
                                             .init(color: .black.opacity(0.45), location: 0.78),
                                             .init(color: .clear, location: 1)],
                                     center: .center, startRadius: 0, endRadius: Self.orb * 0.66))
                .frame(width: Self.orb * 1.32, height: Self.orb * 1.32)

            NoopAuraOrb(shapeScore: pace.map { min(max(($0 - 0.4) / 2, 0), 1) } ?? 0.2,
                        colorScore: NoopAuraOrbModel.colorScore(yearsDifference: -diff),
                        haloOpacity: 0,
                        recolourFrom: NoopAuraOrbModel.neutralScore,
                        changeToken: changeCount)
            ZStack {
                Text((whatIf.age ?? shownAge ?? age).formatted(.number.precision(.fractionLength(1))))
                    .font(NoopHTMLFont.outfit(66, weight: .regular))
                    .tracking(-2)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: whatIf.age ?? shownAge ?? age))
                    .opacity(changing ? 0.12 : 1)

                    .scaleEffect(changing ? 0.86 : 1)
                    .offset(y: -10)
                Text(whatIf.age == nil ? "BODY AGE" : "WHAT IF").font(NoopHTMLFont.sans(12, weight: .semibold)).tracking(2)
                    .foregroundStyle(whatIf.age == nil ? NoopHTMLColor.copy : NoopHTMLColor.ink)
                    .contentTransition(.opacity)
                    .opacity(changing ? 0 : 1)
                    .offset(y: 32)

                Text(diff >= 0 ? "\(AgesFormat.plain(abs(diff))) years younger" : "\(AgesFormat.plain(abs(diff))) years older")
                    .font(NoopHTMLFont.sans(15, weight: .semibold))
                    .foregroundStyle(changing ? NoopHTMLColor.ink : tone)
                    .contentTransition(.numericText())
                    .scaleEffect(changing ? 1.12 : 1)
                    .offset(y: changing ? -10 : 56)
                    .opacity(changing ? 1 : 1 - ramp(p, from: 0.55, to: 0.9))
            }
            .shadow(color: .black.opacity(0.7), radius: 10, y: 2)
        }
        .frame(width: Self.orb, height: Self.orb)
    }

    private var paceBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PACE OF AGING").font(NoopHTMLFont.sans(11, weight: .semibold)).tracking(1.4)
                .foregroundStyle(NoopHTMLColor.inkSoft)
            ZStack {
                HStack {
                    Label("Slow", systemImage: "circle.fill").foregroundStyle(NoopHTMLColor.faint)
                    Spacer()
                    Label("Fast", systemImage: "circle.dotted").labelStyle(AgesTrailingIcon()).foregroundStyle(NoopHTMLColor.faint)
                }
                .font(NoopHTMLFont.sans(12))
                VStack(spacing: 1) {
                    Text(paceText).font(NoopHTMLFont.outfit(22, weight: .medium)).monospacedDigit()
                    if pace == nil {
                        Text("\(min(record.paceWeeks, AgingPace.minPoints)) of \(AgingPace.minPoints) weeks")
                            .font(NoopHTMLFont.sans(10.5)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
            }
            NoopAuraPaceRuler(pace: pace)
        }
        .frame(height: Self.paceBlock, alignment: .top)
    }

    private var band: some View {
        ZStack {
            NoopHTMLColor.canvas
            LinearGradient(colors: [accent.fill.opacity(0.20), accent.fill.opacity(0.186)], startPoint: .top, endPoint: .bottom)
        }
        .padding(.horizontal, -16)
        .allowsHitTesting(false)
    }

    private var stepperRow: some View {
        let fmt: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("d MMM"); return f }()
        let end = weeks[index].end
        let start = Calendar.current.date(byAdding: .day, value: -6, to: end) ?? end
        return HStack(spacing: 0) {
            stepButton("chevron.left", enabled: index > 0) { go(index - 1) }
            Text("\(fmt.string(from: start)) \u{2013} \(fmt.string(from: end))".uppercased())
                .font(NoopHTMLFont.sans(12, weight: .semibold)).tracking(1.2)
                .foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: week.map { $0 < lastIndex } ?? false))
                .fixedSize()
            stepButton("chevron.right", enabled: index < weeks.count - 1) { go(index + 1) }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .foregroundStyle(enabled ? NoopHTMLColor.ink : NoopHTMLColor.chevronDim)
        .disabled(!enabled)
    }

    @State private var lastIndex = 0

    private func go(_ next: Int) {
        NoopHaptics.play(.tick)
        task?.cancel()
        lastIndex = index
        whatIf.age = nil
        whatIf.key = nil
        changeCount += 1
        withAnimation(.smooth(duration: 0.3)) { changing = true }

        withAnimation(.spring(duration: 0.6, bounce: 0.1)) { selection.index = next }
        task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(NoopAuraOrbModel.recolourSeconds))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.15)) {
                changing = false
                shownAge = weeks[next].age
            }
        }
    }

    private func sideStat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(NoopHTMLFont.outfit(20, weight: .light)).foregroundStyle(color).monospacedDigit()
                .contentTransition(.numericText())
            Text(label.uppercased()).font(NoopHTMLFont.sans(8, weight: .semibold)).tracking(0.6).foregroundStyle(NoopHTMLColor.faint)
                .lineLimit(1).minimumScaleFactor(0.8)
        }

        .frame(width: 84)
    }

    private func ramp(_ x: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        let t = min(max((x - from) / (to - from), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

private struct AgesDockTracking: ViewModifier {
    let scroll: AgesScroll

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            track(content).scrollEdgeEffectHidden(true, for: .top)
        } else if #available(iOS 18.0, *) {
            track(content)
        } else {
            content
        }
    }

    @available(iOS 18.0, *)
    private func track(_ content: Content) -> some View {
        content.onScrollGeometryChange(for: AgesScroll.Reading.self) { geo in
            .init(pushed: geo.contentOffset.y + geo.contentInsets.top, inset: geo.contentInsets.top)
        } action: { _, new in

            scroll.pushed = new.pushed
            scroll.inset = new.inset
        }
    }
}

private enum AgesGroups {
    static let all: [(title: String, symbol: String, keys: [String])] = [
        ("Sleep", "moon.fill", ["consistency", "sleep"]), ("Movement", "figure.run", ["steps", "vo2max", "exercise", "strength"]),
        ("Heart", "heart.fill", ["rhr", "hrv"]), ("Body", "figure.stand", ["waist", "bodyfat"]),
        ("Lifestyle", "leaf.fill", ["nutrition", "alcohol", "smoking"])
    ]
}

private struct AgesProjection: View {
    let bodyAge: Double
    let whatIfAge: Double?
    let chronoAge: Double
    let pace: AgingPace.Result?

    private static let years = 20.0
    private var rate: Double { pace?.isDefensible == true ? pace!.pace : 1 }
    private var spread: Double { pace?.isDefensible == true ? pace!.halfWidth : 0 }
    private var start: Double { whatIfAge ?? bodyAge }

    struct Point: Identifiable { let year: Double; let real: Double; let body: Double; let low: Double; let high: Double; var id: Double { year } }
    private var points: [Point] {
        stride(from: 0.0, through: Self.years, by: 1).map { y in
            Point(year: y, real: chronoAge + y, body: start + rate * y,
                  low: start + max(0, rate - spread) * y, high: start + (rate + spread) * y)
        }
    }

    var body: some View {
        let end = start + rate * Self.years
        let gap = end - (chronoAge + Self.years)
        VStack(alignment: .leading, spacing: 8) {
            NoopSectionLabel("In 20 years")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(AgesFormat.plain(end)).font(NoopHTMLFont.outfit(34, weight: .light)).monospacedDigit()
                    .foregroundStyle(gap <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                    .contentTransition(.numericText(value: end))
                Text("body age at \(Int(chronoAge + Self.years))").font(NoopHTMLFont.sans(14)).foregroundStyle(NoopHTMLColor.copy)
            }
            Text(abs(gap) < 0.05 ? String(localized: "Level with your age, at this pace.")
                 : String(localized: "\(AgesFormat.plain(abs(gap))) years \(gap < 0 ? String(localized: "younger") : String(localized: "older")) than your age then, if nothing changes."))
                .font(NoopHTMLFont.sans(14)).foregroundStyle(NoopHTMLColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Chart(points) { p in
                AreaMark(x: .value("Year", p.year), yStart: .value("Low", p.low), yEnd: .value("High", p.high))
                    .foregroundStyle((gap <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm).opacity(0.14))
                LineMark(x: .value("Year", p.year), y: .value("Your age", p.real), series: .value("Line", "real"))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                LineMark(x: .value("Year", p.year), y: .value("Body age", p.body), series: .value("Line", "body"))
                    .foregroundStyle(gap <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            .chartXAxis {
                AxisMarks(values: [0, 10, 20]) { v in
                    let year = v.as(Double.self) ?? 0

                    AxisValueLabel(anchor: year == 0 ? .topLeading : year == Self.years ? .topTrailing : .top) {
                        Text(year == 0 ? String(localized: "Now") : String(localized: "+\(Int(year)) yr"))
                    }
                }
            }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }

            .chartYScale(domain: (min(start, chronoAge) - 2)...(max(points.last?.high ?? end, chronoAge + Self.years) + 2))
            .frame(height: 160)
            .animation(.smooth(duration: 0.35), value: start)
            .accessibilityLabel(Text("Body age \(AgesFormat.plain(end)) in 20 years, against your age then of \(Int(chronoAge + Self.years))"))
            Text(pace?.isDefensible == true
                 ? String(localized: "At your pace of \(rate.formatted(.number.precision(.fractionLength(1))))× real time; the shading is its likely range. Move a what-if above to see the line move.")
                 : String(localized: "At real time until your pace of aging is clear. Move a what-if above to see the line move."))
                .font(NoopHTMLFont.sans(12)).foregroundStyle(NoopHTMLColor.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AgesGroupRing: View {
    let symbol: String
    let segments: [Color]
    let tone: Color
    let shown: Bool

    static func tone(_ years: Double) -> Color {
        abs(years) < 0.05 ? NoopHTMLColor.copy : years < 0 ? NoopHTMLColor.green : NoopHTMLColor.warm
    }

    var body: some View {
        let n = max(segments.count, 1)
        let gap = segments.count > 1 ? 0.035 : 0
        ZStack {
            ForEach(Array(segments.enumerated()), id: \.offset) { i, color in
                Circle()
                    .trim(from: Double(i) / Double(n) + gap, to: shown ? Double(i + 1) / Double(n) - gap : Double(i) / Double(n) + gap)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                    .shadow(color: color.opacity(0.55), radius: 5)
            }
            Circle().fill(tone.opacity(0.14)).padding(9)
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(tone)
        }
        .accessibilityHidden(true)
    }
}

private struct AgesGroupWash: View {
    let tone: Color
    var body: some View {
        RadialGradient(colors: [tone.opacity(0.16), tone.opacity(0)], center: UnitPoint(x: 0.12, y: 0.5),
                       startRadius: 0, endRadius: 220)
            .allowsHitTesting(false)
    }
}

enum AgesFormat {
    static func plain(_ y: Double) -> String { y.formatted(.number.precision(.fractionLength(1))) }
    static func years(_ y: Double) -> String {

        guard abs(y) >= 0.05 else { return "0.0" }
        return (y < 0 ? "\u{2212}" : "+") + abs(y).formatted(.number.precision(.fractionLength(1)))
    }
}

private struct AgesRangeBar: View {
    let factor: AgesFactor
    let shown: Bool
    let delay: Double
    let expanded: Bool

    private var top: CGFloat { expanded ? 40 : 24 }
    private var line: CGFloat { top + 7 }
    private var block: CGFloat { expanded ? 30 : 0 }
    private var height: CGFloat { line + 3 + block + (expanded ? 44 : 22) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let six = factor.sixMonth.map { factor.at($0) * w }
            let thirty = factor.thirtyDay.map { factor.at($0) * w }
            ZStack(alignment: .topLeading) {
                HStack(spacing: 2) {
                    ForEach(0..<10, id: \.self) { i in
                        let c = Self.segment(factor.higherBetter ? Double(i) / 9 : 1 - Double(i) / 9)
                        VStack(spacing: 0) {
                            Rectangle().fill(c).frame(height: 5)
                            Rectangle().fill(c.opacity(0.16)).frame(height: block)
                        }
                    }
                }
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2.5, bottomLeadingRadius: expanded ? 6 : 2.5,
                                                  bottomTrailingRadius: expanded ? 6 : 2.5, topTrailingRadius: 2.5,
                                                  style: .continuous))
                .frame(width: w)
                .offset(y: line - 2.5)

                if let zero = factor.zero {
                    Rectangle().fill(NoopHTMLColor.ink.opacity(0.55)).frame(width: 1, height: 11 + block)
                        .position(x: factor.at(zero) * w, y: line + block / 2)
                }

                HStack {
                    end(factor.low, at: factor.higherBetter ? 0 : 1)
                    Spacer()
                    end(factor.high, at: factor.higherBetter ? 1 : 0)
                }
                .padding(.horizontal, expanded ? 9 : 0)
                .frame(width: w)
                .offset(y: expanded ? line + 4 + block / 2 - 7 : line + 8)

                if let six, let v = factor.sixMonth {
                    VStack(spacing: 2) {
                        if expanded {
                            Text("6-month avg").font(NoopHTMLFont.sans(11)).foregroundStyle(NoopHTMLColor.copy)
                                .transition(.opacity)
                        }
                        valueLabel(v)
                        AgesTriangle(down: true).fill(NoopHTMLColor.ink).frame(width: 11, height: 7)
                    }
                    .fixedSize()
                    .position(x: shown ? six : 0, y: line - 2.5 - (expanded ? 21 : 13))
                    .animation(.spring(duration: 0.7, bounce: 0).delay(delay), value: shown)
                }
                if let thirty, let v = factor.thirtyDay {
                    VStack(spacing: 2) {
                        AgesTriangle(down: false).fill(NoopHTMLColor.inkSoft).frame(width: 9, height: 6)
                        if expanded {
                            valueLabel(v, size: 12).opacity(0.85)
                            Text("Last 30 days").font(NoopHTMLFont.sans(11)).foregroundStyle(NoopHTMLColor.copy)
                        }
                    }
                    .fixedSize()
                    .position(x: shown ? thirty : 0, y: line + 2.5 + block + 6 + (expanded ? 16 : 0))
                    .animation(.spring(duration: 0.7, bounce: 0).delay(delay + 0.06), value: shown)
                }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("\(factor.name): six-month average \(factor.sixMonth.map(factor.spoken) ?? "none"), last 30 days \(factor.thirtyDay.map(factor.spoken) ?? "none")")
    }

    private func valueLabel(_ v: Double, size: CGFloat = 13.5) -> some View {
        let (number, unit) = factor.parts(v)
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(number).font(NoopHTMLFont.sans(size, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            if !unit.isEmpty { Text(unit).font(NoopHTMLFont.sans(size - 2.5)).foregroundStyle(NoopHTMLColor.faint) }
        }
        .monospacedDigit()
    }

    private func end(_ v: Double, at t: Double) -> some View {
        Text(factor.endLabel(v)).font(NoopHTMLFont.sans(10.5, weight: .semibold)).foregroundStyle(Self.segment(t))
    }

    static func segment(_ t: Double) -> Color {
        let stops: [(Double, (Double, Double, Double))] = [
            (0.00, (0.976, 0.651, 0.243)), (0.40, (0.937, 0.616, 0.239)), (0.55, (0.490, 0.392, 0.216)),
            (0.66, (0.192, 0.345, 0.290)), (0.80, (0.333, 0.659, 0.502)), (1.00, (0.451, 0.925, 0.663))]
        let i = stops.lastIndex { $0.0 <= t } ?? 0
        guard i < stops.count - 1 else { let c = stops[i].1; return Color(red: c.0, green: c.1, blue: c.2) }
        let (t0, a) = stops[i], (t1, b) = stops[i + 1]
        let f = (t - t0) / (t1 - t0)
        return Color(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f)
    }
}

private struct AgesPaceTrend: View {
    let history: [(end: Date, pace: AgingPace.Result?)]
    let weeks: Int
    let shown: Bool
    @State private var reveal: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Point: Identifiable {
        let date: Date, pace: Double, low: Double, high: Double
        let direction: AgingPace.Direction
        var id: Date { date }
    }

    var body: some View {
        let points = history.compactMap { h in
            h.pace.flatMap { $0.isDefensible ? Point(date: h.end, pace: $0.pace, low: $0.pace - $0.halfWidth,
                                                       high: $0.pace + $0.halfWidth, direction: $0.direction) : nil }
        }
        VStack(alignment: .leading, spacing: 14) {
            NoopSectionLabel("Pace of aging")
            if let last = points.last, points.count > 1 {

                let tone = last.direction == .slower ? NoopHTMLColor.green
                    : last.direction == .faster ? NoopHTMLColor.warm : NoopHTMLColor.ink
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(AgesFormat.plain(last.pace))\u{00D7} real time")
                        .font(NoopHTMLFont.outfit(22, weight: .light)).foregroundStyle(tone)
                    Text(sentence(last)).font(NoopHTMLFont.sans(12.5)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                chart(points, tone: tone)
            } else {
                building
            }
        }
        .onChange(of: shown, initial: true) { _, now in
            guard now else { return }
            if reduceMotion { reveal = 1 } else { withAnimation(.easeOut(duration: 1.1).delay(0.3)) { reveal = 1 } }
        }
    }

    private func sentence(_ p: Point) -> String {
        let days = Int((abs(1 - p.pace) * 365.25).rounded())
        switch p.direction {
        case .slower: return "For every year that passes, your body ages about \(days) days less."
        case .faster: return "For every year that passes, your body ages about \(days) days more."
        case .inStep:
            return "In step with real time: the shading still reaches 1.0\u{00D7}, so the gap is not yet clear. More weeks narrow it."
        }
    }

    private func chart(_ points: [Point], tone: Color) -> some View {
        let lo = min(points.map(\.low).min() ?? 0, 0.6) - 0.1
        let hi = max(points.map(\.high).max() ?? 1.4, 1.4) + 0.1
        return Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Week", p.date), yStart: .value("Low", p.low), yEnd: .value("High", p.high))
                    .foregroundStyle(tone.opacity(0.12))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Week", p.date), y: .value("Pace", p.pace))
                    .foregroundStyle(tone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            RuleMark(y: .value("Real time", 1.0))
                .foregroundStyle(NoopHTMLColor.faint)
                .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 4]))
                .annotation(position: .top, alignment: .leading, spacing: 3) {
                    Text("real time 1.0\u{00D7}").font(NoopHTMLFont.sans(10)).foregroundStyle(NoopHTMLColor.faint)
                }
        }
        .chartYScale(domain: lo...hi)
        .chartXScale(range: .plotDimension(startPadding: 2, endPadding: 24))
        .chartYAxis {

            AxisMarks(position: .trailing, values: NoopChartAxis.yValues((lo + 0.1)...(hi - 0.1), count: 3)) { v in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.05))
                AxisValueLabel { if let d = v.as(Double.self) { Text("\(AgesFormat.plain(d))\u{00D7}") } }
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .chartXAxis {
            AxisMarks(values: [0, 1, 2, 3].map { points[min(points.count - 1, $0 * (points.count - 1) / 3)].date }) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .frame(height: 150)
        .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) } }
        .noopChart(x: Date.self, snap: points.map(\.date)) { date in
            guard let p = points.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }) else { return nil }
            return NoopChartReadout(value: "\(AgesFormat.plain(p.pace))\u{00D7}",
                                    detail: "Week to \(p.date.formatted(.dateTime.day().month(.abbreviated))) \u{00B7} \(AgesFormat.plain(p.low))\u{2013}\(AgesFormat.plain(p.high))\u{00D7}",
                                    y: p.pace, tint: p.pace <= 1 ? NoopHTMLColor.green : NoopHTMLColor.warm)
        }
        .accessibilityLabel("Pace of aging over 12 weeks, now \(AgesFormat.plain(points.last?.pace ?? 1)) times real time")
    }

    private var building: some View {
        let need = AgingPace.minPoints
        let have = min(weeks, need)
        return VStack(alignment: .leading, spacing: 10) {
            Text(have < need ? "\(have) of \(need) weeks" : "Settling")
                .font(NoopHTMLFont.outfit(22, weight: .light))
            HStack(spacing: 6) {
                ForEach(0..<need, id: \.self) { i in
                    Capsule().fill(i < have ? NoopHTMLColor.green : Color.white.opacity(0.08)).frame(height: 6)
                }
            }
            Text(have < need
                 ? "Pace needs \(need) weekly body ages to tell a trend from noise. Each week you wear it adds one."
                 : "There are enough weeks, but they still disagree too much to give a pace you can trust.")
                .font(NoopHTMLFont.sans(12.5)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AgesTrend: View {
    let history: [(end: Date, age: Double)]
    let chronoAge: Int
    let shown: Bool
    @State private var reveal: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Week: Identifiable {
        let date: Date, age: Double, real: Double
        var id: Date { date }
        var gap: Double { real - age }
    }

    private var weeks: [Week] {
        let now = history.last?.end ?? Date()
        return history.map { h in

            Week(date: h.end, age: h.age, real: Double(chronoAge) - now.timeIntervalSince(h.end) / (365.25 * 86_400))
        }
    }

    var body: some View {
        let w = weeks
        let first = w.first!, last = w.last!
        let change = last.age - first.age
        let younger = last.gap >= 0
        let tone = younger ? NoopHTMLColor.green : NoopHTMLColor.warm
        let lo = (w.map { min($0.age, $0.real) }.min() ?? 0) - 0.8
        let hi = (w.map { max($0.age, $0.real) }.max() ?? 1) + 0.8

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                NoopSectionLabel("Body age, last \(w.count) weeks")
                Text(abs(change) < 0.05 ? "Holding steady" : "\(change < 0 ? "Down" : "Up") \(AgesFormat.plain(abs(change))) years")
                    .font(NoopHTMLFont.outfit(22, weight: .light))
                    .foregroundStyle(change <= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                Text(younger ? "Now \(AgesFormat.plain(last.gap)) years younger than your age."
                             : "Now \(AgesFormat.plain(-last.gap)) years older than your age.")
                    .font(NoopHTMLFont.sans(12.5)).foregroundStyle(NoopHTMLColor.copy)
            }

            Chart {
                ForEach(w) { week in

                    AreaMark(x: .value("Week", week.date), yStart: .value("Real", week.real), yEnd: .value("Body", week.age))
                        .foregroundStyle(LinearGradient(colors: [tone.opacity(0.05), tone.opacity(0.22)],
                                                        startPoint: younger ? .top : .bottom, endPoint: younger ? .bottom : .top))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Week", week.date), y: .value("Age", week.real), series: .value("Line", "Your age"))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 4]))
                    LineMark(x: .value("Week", week.date), y: .value("Age", week.age), series: .value("Line", "Body age"))
                        .foregroundStyle(tone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                PointMark(x: .value("Week", last.date), y: .value("Age", last.age))
                    .symbolSize(70).foregroundStyle(tone)
                    .annotation(position: .trailing, alignment: .center, spacing: 8) {
                        endLabel(AgesFormat.plain(last.age), "body age", tone)
                    }
                PointMark(x: .value("Week", last.date), y: .value("Age", last.real))
                    .symbolSize(28).foregroundStyle(NoopHTMLColor.inkSoft)
                    .annotation(position: .trailing, alignment: .center, spacing: 8) {
                        endLabel(AgesFormat.plain(last.real), "your age", NoopHTMLColor.inkSoft)
                    }
            }
            .chartYScale(domain: lo...hi)

            .chartXScale(range: .plotDimension(startPadding: 2, endPadding: 58))
            .chartYAxis {
                AxisMarks(values: NoopChartAxis.yValues(lo...hi, count: 3)) { _ in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.05))
                }
            }
            .chartXAxis {

                AxisMarks(values: [0, 3, 6, 9].map { w[min(w.count - 1, $0 * (w.count - 1) / 9)].date }) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: false, anchor: .top)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                }
            }
            .frame(height: 170)

            .mask(alignment: .leading) {
                GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) }
            }
            .noopChart(x: Date.self, snap: w.map(\.date)) { date in
                guard let week = w.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }) else { return nil }
                let fmt = week.date.formatted(.dateTime.day().month(.abbreviated))
                let gap = week.gap >= 0 ? "\(AgesFormat.plain(week.gap)) yr younger" : "\(AgesFormat.plain(-week.gap)) yr older"
                return NoopChartReadout(value: AgesFormat.plain(week.age), detail: "Week to \(fmt) \u{00B7} \(gap)",
                                        y: week.age, tint: week.gap >= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
            }

            HStack(spacing: 14) {
                legend(tone, dashed: false, "Body age")
                legend(NoopHTMLColor.faint, dashed: true, "Your age")
                Spacer()
            }
        }
        .onChange(of: shown, initial: true) { _, now in
            guard now else { return }
            if reduceMotion { reveal = 1 } else { withAnimation(.easeOut(duration: 1.1).delay(0.25)) { reveal = 1 } }
        }
    }

    private func endLabel(_ value: String, _ name: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(NoopHTMLFont.sans(13, weight: .semibold)).foregroundStyle(color).monospacedDigit()
            Text(name).font(NoopHTMLFont.sans(10)).foregroundStyle(NoopHTMLColor.faint)
        }
    }

    private func legend(_ color: Color, dashed: Bool, _ text: String) -> some View {
        HStack(spacing: 6) {
            Path { p in p.move(to: .init(x: 0, y: 1)); p.addLine(to: .init(x: 16, y: 1)) }
                .stroke(color, style: StrokeStyle(lineWidth: dashed ? 1.2 : 2.5, lineCap: .round, dash: dashed ? [3, 3] : []))
                .frame(width: 16, height: 2)
            Text(text).font(NoopHTMLFont.sans(11)).foregroundStyle(NoopHTMLColor.copy)
        }
    }
}

private struct AgesTriangle: Shape {
    let down: Bool
    func path(in r: CGRect) -> Path {
        Path { p in
            if down { p.move(to: .init(x: r.minX, y: r.minY)); p.addLine(to: .init(x: r.maxX, y: r.minY)); p.addLine(to: .init(x: r.midX, y: r.maxY)) }
            else { p.move(to: .init(x: r.minX, y: r.maxY)); p.addLine(to: .init(x: r.maxX, y: r.maxY)); p.addLine(to: .init(x: r.midX, y: r.minY)) }
            p.closeSubpath()
        }
    }
}

private struct AgesTrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.title; configuration.icon }
    }
}

private struct AgesLegendStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon; configuration.title }
    }
}
#endif
