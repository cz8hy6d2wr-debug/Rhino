import SwiftUI
import Charts
import StrandAnalytics
import WhoopStore

struct NoopActivityConfirmSheet: View {
    let row: WorkoutRow

    var justFinished = false
    var onDone: () -> Void = {}

    @Environment(Repository.self) private var repo
    @Environment(\.openURL) private var openURL
    @Environment(AppModel.self) private var model
    @Environment(ProfileStore.self) private var profile
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coach: AICoachEngine
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    @State private var suggestions: [PersonalActivityModel.Suggestion] = []
    @State private var changing = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var confirmRemove = false
    @State private var working = false

    @State private var feel: Double?
    @State private var rating = 6.0
    @State private var ratingOpen = false
    @State private var route: (points: [RouteMath.LatLng], meters: Double, splits: [RouteSplits.Split])?

    @State private var routeEffort: [RouteEffort.Run] = []
    @State private var compare: (count: Int, lines: [NoopCompareCard.Line])?
    @State private var chartsOpen = false
    @State private var elevation: NoopElevation?
    @State private var elevationScrubM: Double?
    @State private var selectedHill: Int?
    @ObservedObject private var strava = StravaSync.shared
    @State private var stravaActivity: Int?
    @State private var routeHistory: NoopRouteHistory?
    @State private var segments: [NoopSegmentPass] = []

    @State private var selectedSegment: String?
    @State private var segmentOpen: String?
    @ObservedObject private var intervals = IntervalsSync.shared
    @State private var intervalsActivity: String?
    @State private var weather: SessionWeather.Reading?
    @AppStorage(UnitPrefs.temperatureKey) private var temperatureRaw = ""
    @State private var exportOpen = false
    @State private var exportNote: String?

    @State private var exportHidden: String?

    static let common = ["Strength", "Running", "Walking", "Cycling", "Swimming", "HIIT", "Yoga", "Dancing",
                         "Pilates", "Core training"]

    private var detected: Bool { WorkoutSource.classify(row.source) == .detected }

    private var imported: Bool {
        let kind = WorkoutSource.classify(row.source)
        return kind != .detected && kind != .manual
    }
    private var unnamed: Bool { row.sport.isEmpty || row.sport.lowercased() == "detected" }
    private var title: String { stravaName ?? (unnamed ? "Activity" : row.sport) }
    private var fromStrava: Bool { row.source == WorkoutSource.stravaSource }

    private var stravaName: String? {
        guard fromStrava, let note = row.notes, note.hasPrefix("Strava · ") else { return nil }
        let name = note.dropFirst("Strava · ".count).components(separatedBy: " · ").first ?? ""
        return name.isEmpty ? nil : name
    }

    private var choices: [String] {
        var out: [String] = []
        func add(_ s: String) { if !out.contains(where: { $0.caseInsensitiveCompare(s) == .orderedSame }) { out.append(s) } }
        suggestions.prefix(3).forEach { add($0.sport) }
        if !unnamed { add(row.sport) }
        Self.common.forEach(add)
        return Array(out.prefix(9))
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NoopSessionHero(symbol: NoopFitnessCardioLive.symbol(for: row.sport),
                                kind: detected ? "Detected activity" : kindLine, title: title, when: when,
                                source: detected ? "Rhino · detected from heart rate" : imported ? importedSource : "Rhino",
                                badge: detected ? String(localized: "unconfirmed") : nil,
                                tint: accent, ink: isStrength ? NoopHTMLColor.voltInk : NoopHTMLColor.blueInk,
                                celebrate: justFinished, share: detected ? nil : shareContent,
                                weather: weatherLine)
                if detected || changing { picker } else if !imported { changeRow }
                NoopSessionHeading(title: "Workout details") {
                    NoopChip(title: "Charts", systemImage: "chart.xyaxis.line", isOn: false) { chartsOpen = true }
                }
                if let strain = row.strain, strain > 0 {
                    let e = NoopSessionEffort.describe(strain)
                    NoopSessionRingRow(value: e.value, fraction: e.fraction, title: "Strain", line: e.line)
                }
                if !detected && !imported { feelRow }
                NoopSessionFigures(items: figures)
                sveaNote
                if !detected { NoopSportDetailsCard(row: row) }
                NoopSessionGearRow(row: row)

                if let routeHistory {
                    NoopRouteHistoryCard(history: routeHistory)
                        .transition(.opacity)
                } else if let compare, !compare.lines.isEmpty {
                    NoopCompareCard(sport: row.sport, count: compare.count, lines: compare.lines)
                        .transition(.opacity)
                }
                if let route {
                    NoopRouteCard(points: route.points, distanceM: route.meters, effort: routeEffort,
                                  marker: elevationScrubM.flatMap { elevation?.coordinate(at: $0) },
                                  highlight: selectedSegment.flatMap { NoopSegmentsStore.shared.item($0)?.coordinates }
                                      ?? selectedHill.flatMap { i in
                                      elevation.flatMap { e in e.hills.indices.contains(i)
                                          ? e.coordinates(from: e.hills[i].startM, to: e.hills[i].endM) : nil }
                                  } ?? [],
                                  highlightColor: selectedSegment != nil ? NoopHTMLColor.warm : selectedHill.flatMap { i in
                                      elevation.flatMap { e in e.hills.indices.contains(i) ? NoopGradeTone.color(e.hills[i].grade) : nil }
                                  } ?? NoopHTMLColor.warm)
                        .id("route")
                        .transition(.opacity)
                    if !segments.isEmpty {
                        NoopSessionSegmentsCard(passes: segments, selected: selectedSegment) { id in
                            noopWithAnimation(NoopMotion.swap) { selectedSegment = id; selectedHill = nil }
                            segmentOpen = id
                        }
                        .transition(.opacity)
                    }
                    if let elevation {
                        NoopElevationCard(elevation: elevation, scrubM: $elevationScrubM, selectedHill: $selectedHill)
                            .id("elevation")
                            .transition(.opacity)
                    }
                    if route.splits.count >= 2 { NoopSplitsCard(splits: route.splits).transition(.opacity) }
                    NoopSessionBestEfforts(row: row)
                }
                NoopSessionHeart(start: row.startTs, end: row.endTs, source: row.source, sourceAvgHr: row.avgHr, sourcePeakHr: row.maxHr)
                    .id("heart")
                NoopSessionPower(row: row)
                if !unnamed, let shares = NoopCardioMuscles.shares(for: row.sport) {
                    NoopSessionHeading(title: "Muscles")
                        .id("muscles")
                    NoopSessionMuscles(shares: shares, note: String(localized: "Typical split for \(row.sport.lowercased()), not measured"))
                        .id("muscles-card")
                }
                if !detected { NoopSessionLoad(row: row).id("load") }
                if fromStrava, strava.receivedActivityId(startTs: row.startTs, sport: row.sport) != nil { stravaButton }
                if imported {
                    Text("Imported, so it is changed where it came from. The heart rate and zones are the strap's for the same window.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        .fixedSize(horizontal: false, vertical: true)

                    Button(role: .destructive) { confirmRemove = true } label: {
                        Text("Remove from Aura").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .foregroundStyle(NoopHTMLColor.red)
                    .buttonStyle(NoopPlainHitStyle())
                } else {
                    actions
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .noopSheetHeader(top: 8) {
            NoopSheetHeader(title: detected ? "Detected activity" : "Workout") { dismiss() }
        }
        .background { NoopActivityBackdrop(tint: accent) }
        .task {
            suggestions = await repo.personalActivitySuggestions(start: row.startTs, end: row.endTs)
        }
        .task {
            guard let store = await repo.storeHandle() else { return }
            feel = (try? await store.workoutFeel(deviceId: repo.deviceId, startTs: row.startTs))?.rating
        }
        .task(id: "\(row.startTs)|\(row.sport)") {
            if let w = await SessionWeather.reading(for: row) { noopWithAnimation(NoopMotion.fade) { weather = w } }
        }
        .task(id: "\(row.startTs)|\(row.sport)|extras") {
            await loadExtras()
            #if DEBUG

            if ProcessInfo.processInfo.arguments.contains("--noop-scroll-elevation"), elevation != nil {
                try? await Task.sleep(nanoseconds: 400_000_000)
                proxy.scrollTo("elevation", anchor: .top)
            }

            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "--noop-scroll-session"), i + 1 < args.count {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                proxy.scrollTo(args[i + 1], anchor: args.contains("--noop-scroll-bottom") ? .bottom : .top)
            }
            #endif
        }
        }
        .sheet(item: Binding(get: { segmentOpen.map(NoopSegmentSheetID.init) }, set: { segmentOpen = $0?.id })) { s in
            NoopSegmentSheet(id: s.id, sessionStart: row.startTs).noopSheet()
        }
        .onChange(of: segmentOpen) { _, open in

            if open == nil { segments = NoopSegmentsStore.shared.passes(sessionStart: row.startTs) }
        }
        .onChange(of: selectedHill) { _, hill in
            if hill != nil { noopWithAnimation(NoopMotion.swap) { selectedSegment = nil } }
        }
        .sheet(isPresented: $chartsOpen) {
            NoopSessionChartsSheet(row: row).noopSheet()
        }
        .sheet(isPresented: $ratingOpen) {
            NoopLiftEffortSheet(rating: $rating, cardio: true) {
                let value = rating.rounded()
                ratingOpen = false
                noopWithAnimation(NoopMotion.swap) { feel = value }
                Task { await NoopCardioFeel.save(value, startTs: row.startTs, repo: repo) }
            }
            .noopSheet()
        }
        .confirmationDialog(detected ? "Delete this detected activity?" : "Delete this session?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    if detected {
                        NoopActivityStudy.shared.add(.init(kind: .offerRejected, label: "Not an activity",
                                                           startTs: row.startTs, endTs: row.endTs,
                                                           detectedStartTs: row.startTs, detectedEndTs: row.endTs))
                    }
                    await repo.deleteWorkout(row)
                    await finish()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text(detected ? "It will not be detected again." : "This removes it from your record.") }
        .confirmationDialog("Remove this session from Aura?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                repo.removeImported(row)
                Task { await finish() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It stays in \(importedSource). Aura won't bring it back on the next sync.") }
        .sheet(isPresented: $editing) {
            NoopSessionEditSheet(row: row, choices: choices) { edited in
                Task {
                    await repo.saveManualWorkout(edited, replacing: row)
                    await finish()
                    await rescoreAfterClose()
                }
            }
            .noopSheet()
        }
        .sensoryFeedback(.success, trigger: working)
    }

    private var picker: some View {
        NoopHTMLCard(radius: 20, padding: 16, tint: NoopHTMLColor.volt) {
            VStack(alignment: .leading, spacing: 12) {
                Text(detected ? "What was it?" : "Change activity")
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(detected
                     ? "Tap what you did to confirm it. Each answer teaches Noop how your sessions look."
                     : suggestions.isEmpty
                     ? "Pick what you did. Each answer teaches Noop how your sessions look."
                     : "Ranked by how much this looks like your past sessions.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)

                if detected, let top = suggestions.first?.sport {
                    NoopActionButton(title: String(localized: "Confirm \(top)"), systemImage: "checkmark") { pick(top) }
                }
                NoopFlowLayout(spacing: 8) {
                    ForEach(choices, id: \.self) { item in chip(item) }
                }
            }
        }
        .disabled(working)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func chip(_ item: String) -> some View {
        let top = item.caseInsensitiveCompare(suggestions.first?.sport ?? "") == .orderedSame
        let current = !unnamed && item.caseInsensitiveCompare(row.sport) == .orderedSame
        let lit = detected ? top : current
        return NoopChip(title: item, systemImage: NoopFitnessCardioLive.symbol(for: item), isOn: lit) { pick(item) }
    }

    private var changeRow: some View {
        Button { noopWithAnimation(NoopMotion.swap) { changing = true } } label: {
            HStack {
                Text("Activity").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                Text("Change").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(accent)
            }
            .padding(.horizontal, NoopSpace.cardPadding).frame(minHeight: 48)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var feelRow: some View {
        Button {
            rating = feel ?? 6
            ratingOpen = true
        } label: {
            if let feel {
                let v = Int(feel)
                NoopSessionRingRow(value: "\(v)", fraction: feel / 10, title: "How it felt",
                                   line: String(localized: "\(NoopLiftEffortSheet.cardioWord(v)) · your own read, out of 10"),
                                   colors: [NoopHTMLColor.blueLight, feel < 4 ? NoopHTMLColor.blueLight : feel < 7 ? NoopHTMLColor.warm
                                            : feel < 9 ? NoopHTMLColor.amber : NoopHTMLColor.red], chevron: true)
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.blueLight)
                        .frame(width: 40, height: 40).background(NoopHTMLColor.blueLight.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("How hard was it?").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text("Rate it 1–10, beside what the strap measured").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    }
                    Spacer(minLength: 0)
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                .padding(14)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var shareContent: NoopShareContent {
        let seconds = row.durationS ?? Double(row.endTs - row.startTs)
        var figures: [(value: String, label: String)] = [(NoopFitnessHome.duration(seconds), String(localized: "time"))]

        if let d = row.distanceM, d > 100 {
            let units = UnitPrefs.resolveDistance(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric, override: distanceSystemRaw)
            let dist = Self.split("Distance", UnitFormatter.distanceFromMeters(d, system: units))
            figures.append((dist.value, dist.unit ?? String(localized: "distance")))
            if seconds > 0 {
                let pace = Self.split("Pace", UnitFormatter.paceFromSecPerKm(seconds / (d / 1000), system: units))
                figures.append((pace.value, pace.unit.map { String(localized: "pace \($0)") } ?? String(localized: "pace")))
            }
        }
        if let strain = row.strain, strain > 0 { figures.append((String(format: "%.1f", locale: AppLanguage.activeLocale, strain), "Strain")) }
        if let hr = row.avgHr { figures.append(("\(hr)", "avg bpm")) }
        if let kcal = row.energyKcal, kcal > 0 { figures.append(("\(Int(kcal.rounded()))", "kcal")) }
        figures = Array(figures.prefix(4))
        return NoopShareContent(symbol: NoopFitnessCardioLive.symbol(for: row.sport), tint: accent,
                                ink: isStrength ? NoopHTMLColor.voltInk : NoopHTMLColor.blueInk,
                                kind: kindLine, title: title, when: when, figures: figures,
                                route: RoutePrivacyStore.shareable(route?.points ?? [], sessionStart: row.startTs))
    }

    private var weatherLine: (symbol: String, text: String)? {
        guard let w = weather else { return nil }
        let system = UnitSystem(rawValue: unitSystemRaw) ?? .metric
        let unit = UnitPrefs.resolveTemperature(system: system, override: temperatureRaw)
        func t(_ c: Double) -> String { UnitFormatter.temperatureFromCelsius(c, unit: unit, decimals: 0) }
        var text = t(w.tempC)
        if let f = w.feelsC, abs(f - w.tempC) >= 2 { text += String(localized: ", feels \(t(f))") }
        if let k = w.windKmh, k >= 5 {
            let imperial = UnitPrefs.resolveDistance(system: system, override: distanceSystemRaw) == .imperial
            text += imperial ? String(localized: " · wind \(Int((k / 1.609).rounded())) mph") : String(localized: " · wind \(Int(k.rounded())) km/h")
        }
        return (SessionWeather.sky(w.code).symbol, SessionWeather.sky(w.code).word + " · " + text)
    }

    private var isStrength: Bool { kindLine == "Strength training" }
    private var accent: Color { isStrength ? NoopHTMLColor.volt : NoopHTMLColor.blueLight }

    private var kindLine: String {
        let t = row.sport.lowercased()
        if t.contains("strength") || t.contains("lift") || t.contains("weight") { return "Strength training" }
        if t.contains("run") || t.contains("walk") || t.contains("cycl") || t.contains("swim") || t.contains("row") { return "Cardio" }
        return "Activity"
    }

    @ViewBuilder private var sveaNote: some View {
        if !detected, NoopAISwitches.companionOn, coach.proactiveLevel != .off, NoopSveaSheetFloat.canWrite(coach),
           SveaDataGrants.load().allows(.effort) {
            let text = "\(title), \(when)\n" + figures.map { "\($0.label): \($0.value)" }.joined(separator: "; ")
            NoopSveaSheetFloat(key: "workout.\(row.startTs)", label: title, reading: String(localized: "workout"),
                               figures: text, folded: false, fallback: nil,
                               open: { note in
                                   dismiss()
                                   NotificationCenter.default.post(name: .noopOpenSveaNote, object: note, userInfo: ["origin": title])
                               }, ask: { _ in })
        }
    }

    private var figures: [NoopSessionFigures.Item] {
        var items: [NoopSessionFigures.Item] = [.init(label: "Duration", value: NoopFitnessHome.duration(row.durationS ?? Double(row.endTs - row.startTs)))]
        if let hr = row.avgHr { items.append(.init(label: "Avg HR", value: "\(hr)", unit: "bpm")) }
        if let hr = row.maxHr { items.append(.init(label: "Peak HR", value: "\(hr)", unit: "bpm")) }
        if let kcal = row.energyKcal, kcal > 0 { items.append(.init(label: "Energy", value: "\(Int(kcal.rounded()))", unit: "kcal")) }
        if let d = row.distanceM, d > 0 {
            let units = UnitPrefs.resolveDistance(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric, override: distanceSystemRaw)
            items.append(Self.split("Distance", UnitFormatter.distanceFromMeters(d, system: units)))
            let seconds = row.durationS ?? Double(row.endTs - row.startTs)
            if seconds > 0 {
                items.append(Self.split("Avg pace", UnitFormatter.paceFromSecPerKm(seconds / (d / 1000), system: units)))
            }
        }
        if let steps = row.steps, steps > 0 { items.append(.init(label: "Steps", value: steps.formatted())) }
        if elevation?.gainM == nil, let climb = stravaClimbM {
            let units = UnitPrefs.resolveDistance(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric, override: distanceSystemRaw)
            items.append(units == .imperial
                         ? .init(label: String(localized: "Climb"), value: String(localized: "\(Int((Double(climb) * 3.28084).rounded()))"), unit: "ft")
                         : .init(label: "Climb", value: "\(climb)", unit: "m"))
        }
        return items
    }

    private var stravaClimbM: Int? {
        guard fromStrava, let note = row.notes,
              let range = note.range(of: #"\d+ m climbed"#, options: .regularExpression) else { return nil }
        return Int(note[range].split(separator: " ").first ?? "")
    }

    private static func split(_ label: String, _ text: String) -> NoopSessionFigures.Item {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        return .init(label: label, value: parts.first ?? text, unit: parts.count > 1 ? parts[1] : nil)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if !detected && !unnamed && strava.isConnected { stravaButton }
            if !detected && !unnamed && intervals.isConnected { intervalsButton }
            if !detected && !unnamed { exportButton }
            Button { editing = true } label: {
                Text("Edit time or activity").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(NoopHTMLPressStyle())
            Button(role: .destructive) { confirmDelete = true } label: {
                Text(detected ? "Not an activity — delete" : "Delete session").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .foregroundStyle(NoopHTMLColor.red)
            .buttonStyle(NoopPlainHitStyle())
        }
    }

    @ViewBuilder private var stravaButton: some View {
        let sent = stravaActivity ?? strava.activityId(startTs: row.startTs, sport: row.sport)
            ?? strava.receivedActivityId(startTs: row.startTs, sport: row.sport)
        Button {
            if let sent {
                if let url = URL(string: "https://www.strava.com/activities/\(sent)") { openURL(url) }
            } else {
                Task { stravaActivity = await strava.sendOne(row, repo: repo) }
            }
        } label: {
            HStack(spacing: 8) {
                if strava.isBusy && sent == nil { ProgressView().controlSize(.small).tint(NoopHTMLColor.amber) }
                Text(sent != nil ? "View in Strava" : strava.isBusy ? "Sending to Strava…" : "Send to Strava")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                if sent != nil { Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)) }
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(NoopHTMLColor.amber)
            .background(NoopHTMLColor.amber.opacity(0.14), in: Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(strava.isBusy && sent == nil)
        if sent == nil, case .failed(let line) = strava.phase {
            Text(line.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var intervalsButton: some View {
        let sent = intervalsActivity ?? intervals.activityId(startTs: row.startTs, sport: row.sport)
        let tint = NoopHTMLColor.blue
        Button {
            if let sent {
                if !sent.isEmpty, let url = URL(string: "https://intervals.icu/activities/\(sent)") { openURL(url) }
            } else {
                Task { intervalsActivity = await intervals.sendOne(row, repo: repo) }
            }
        } label: {
            HStack(spacing: 8) {
                if intervals.isBusy && sent == nil { ProgressView().controlSize(.small).tint(tint) }
                Text(sent.map { $0.isEmpty ? "On Intervals.icu" : "View in Intervals.icu" }
                     ?? (intervals.isBusy ? "Sending to Intervals.icu…" : "Send to Intervals.icu"))
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                if let sent, !sent.isEmpty { Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)) }
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled((intervals.isBusy && sent == nil) || sent == "")
        if sent == nil, case .failed(let line) = intervals.phase {
            Text(line.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var exportButton: some View {
        Button { exportOpen = true } label: {
            Text("Export file").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(NoopHTMLColor.ink)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .confirmationDialog("Export this session", isPresented: $exportOpen, titleVisibility: .visible) {
            ForEach(SessionExport.Format.allCases.filter { $0 != .gpx || (route != nil && !RoutePrivacyStore.rule().hideAll) }) { format in
                Button(format.label) { export(format) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("FIT works with Garmin Connect and Intervals.icu. TCX and GPX work with most apps.")
        }
        if let exportNote {
            Text(exportNote.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if let exportHidden {
            Text("Hidden for privacy: \(exportHidden) of the route at its start and finish, so other apps show a shorter distance. Change it in Settings › Fitness › Route privacy.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func export(_ format: SessionExport.Format) {
        exportNote = nil
        exportHidden = nil
        let row = row, repo = repo
        Task {
            guard let data = await SessionExport.file(row, format: format, repo: repo) else {
                exportNote = "This session has no heart rate or route to export."
                return
            }
            let name = "aura-\(row.startTs).\(format.rawValue)"
            let url = NoopScratch.file(name)
            do { try data.write(to: url) } catch {
                exportNote = "Could not write the file."
                return
            }
            FileExport.exportFile(at: url, suggestedName: name)
            let hidden = SessionExport.hiddenMeters(row)
            if hidden >= 50 {
                let d = UserDefaults.standard
                let imperial = UnitPrefs.resolveDistance(system: UnitSystem(rawValue: d.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric,
                                                         override: d.string(forKey: UnitPrefs.distanceSystemKey) ?? "") == .imperial
                exportHidden = NoopGearText.distance(hidden, imperial: imperial)
            }
        }
    }

    private var importedSource: String {
        if fromStrava { return "Strava" }
        return switch WorkoutSource.classify(row.source) {
        case .apple: "Apple Health"
        case .activityFile: "Activity file"
        case .lifting: "Imported lifting"
        case .whoop: "WHOOP import"
        default: "Imported"
        }
    }

    private var when: String {
        let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
        let end = Date(timeIntervalSince1970: TimeInterval(row.endTs))
        let day = Calendar.current.isDateInToday(start) ? "Today"
            : Calendar.current.isDateInYesterday(start) ? "Yesterday"
            : start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return "\(day), \(AppClock.hourMinuteFormatter().string(from: start))–\(AppClock.hourMinuteFormatter().string(from: end))"
    }

    private func pick(_ sport: String) {
        guard !working else { return }
        if !detected, sport.caseInsensitiveCompare(row.sport) == .orderedSame {
            noopWithAnimation(NoopMotion.swap) { changing = false }
            return
        }
        working = true
        Task {
            if detected {
                await repo.relabelDetected(row, sport: sport)
            } else {
                let renamed = WorkoutRow(startTs: row.startTs, endTs: row.endTs, sport: sport, source: row.source,
                                         durationS: row.durationS, energyKcal: row.energyKcal, avgHr: row.avgHr,
                                         maxHr: row.maxHr, strain: row.strain, distanceM: row.distanceM,
                                         zonesJSON: row.zonesJSON, notes: row.notes, steps: row.steps)
                await repo.saveManualWorkout(renamed, replacing: row)
            }
            await finish()
            await rescoreAfterClose()
        }
    }

    @MainActor private func loadExtras() async {
        let key = RouteStore.key(startTs: row.startTs, sport: row.sport)
        if let stored = RouteStore.load(startTs: row.startTs, sport: row.sport) {
            let line = RouteMath.decode(stored.polyline)
            if line.count >= 2 {
                let points = RoutePointStore.load(for: key) ?? []
                let profile = NoopElevation.make(points: points, row: row)
                noopWithAnimation(NoopMotion.swap) {
                    route = (line, stored.distanceM, RouteSplits.splits(points))
                    elevation = profile
                }
                if points.count >= 2 {
                    let ids = Repository.workoutHrReadIds(source: row.source, activeStrapId: repo.deviceId,
                                                          importedIds: repo.importedReadIds)
                    let hr = await repo.hrSamples(deviceIds: ids, from: row.startTs, to: row.endTs, limit: 20_000)
                    let timed = points.map { (lat: $0.lat, lon: $0.lon, ts: Int($0.tMs / 1000)) }
                    let runs = RouteEffort.runs(points: timed, hr: hr, zones: self.profile.hrZoneSet)
                    noopWithAnimation(NoopMotion.swap) { routeEffort = runs }
                }
            }
        }
        guard !detected, !unnamed else { return }
        let recent = (await repo.workoutRows(days: 180))
            .filter { $0.sport.caseInsensitiveCompare(row.sport) == .orderedSame && $0.startTs < row.startTs }
            .sorted { $0.startTs > $1.startTs }
            .prefix(5)
        let lines = NoopCompareCard.lines(for: row, recent: Array(recent))
        noopWithAnimation(NoopMotion.swap) { compare = (recent.count, lines) }
        if let route {
            #if DEBUG
            NoopSegmentsStore.shared.loadSample(along: route.points, sessionStart: row.startTs)
            #endif
            await NoopSegmentsStore.shared.refresh(repo: repo)
            let passes = NoopSegmentsStore.shared.passes(sessionStart: row.startTs)
            if !passes.isEmpty { noopWithAnimation(NoopMotion.swap) { segments = passes } }
        }
        let history = await NoopRouteHistory.load(for: row, repo: repo)
        if let history {
            noopWithAnimation(NoopMotion.swap) { routeHistory = history }
            history.feelNewBest(row: row)
        }
    }

    @MainActor private func rescoreAfterClose() async {
        await model.intelligence.analyzeRecent()
        NoopFitnessModel.markChanged()
    }

    @MainActor private func finish() async {
        NoopFitnessModel.markChanged()
        await repo.refresh()
        onDone()
        dismiss()
    }
}

private struct NoopSegmentSheetID: Identifiable { let id: String }

struct NoopSessionEditSheet: View {
    let row: WorkoutRow
    let choices: [String]
    let onSave: (WorkoutRow) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sport: String
    @State private var start: Date
    @State private var end: Date

    init(row: WorkoutRow, choices: [String], onSave: @escaping (WorkoutRow) -> Void) {
        self.row = row
        self.choices = choices
        self.onSave = onSave
        let named = !(row.sport.isEmpty || row.sport.lowercased() == "detected")
        _sport = State(initialValue: named ? row.sport : "")
        _start = State(initialValue: Date(timeIntervalSince1970: TimeInterval(row.startTs)))
        _end = State(initialValue: Date(timeIntervalSince1970: TimeInterval(row.endTs)))
    }

    private var timesChanged: Bool {
        Int(start.timeIntervalSince1970) != row.startTs || Int(end.timeIntervalSince1970) != row.endTs
    }

    private var draft: WorkoutRow? {
        guard let built = WorkoutSource.buildManualRowFromSpan(
            start: start, end: end, sport: sport,
            avgHr: timesChanged ? nil : row.avgHr, energyKcal: timesChanged ? nil : row.energyKcal,
            distanceM: row.distanceM) else { return nil }
        return built
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    NoopSectionLabel("Activity")
                    TextField("What did you do?", text: $sport)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .padding(.horizontal, 14).frame(minHeight: 48)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    NoopFlowLayout(spacing: 8) {
                        ForEach(choices, id: \.self) { item in
                            let on = item.caseInsensitiveCompare(sport) == .orderedSame
                            NoopChip(title: item, isOn: on) { sport = item }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    timeRow("Started", $start)
                    Divider().overlay(NoopHTMLColor.border)
                    timeRow("Ended", $end)
                }
                .padding(.horizontal, 14)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))

                HStack {
                    Text("Duration").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    Spacer()
                    Text(end > start ? NoopFitnessHome.duration(end.timeIntervalSince(start)) : "—")
                        .font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                }
                Text("Heart rate, strain and energy come from the strap for the window you save.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    guard let draft else { return }
                    onSave(draft)
                    dismiss()
                } label: {
                    Text("Save").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(NoopHTMLColor.voltInk)
                        .background(NoopHTMLColor.volt.opacity(draft == nil ? 0.35 : 1), in: Capsule())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .disabled(draft == nil)
            }
            .padding(.horizontal, 20)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, 24)
        }
        .noopSheetHeader(top: 8) {
            NoopSheetHeader(title: "Edit session", closeLabel: "Cancel") { dismiss() }
        }
    }

    private func timeRow(_ label: String, _ date: Binding<Date>) -> some View {
        HStack {
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
            Spacer()
            DatePicker("", selection: date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .tint(NoopHTMLColor.volt)
        }
        .frame(minHeight: 52)
    }
}

enum NoopCardioFeel {
    @MainActor static func save(_ rating: Double, startTs: Int, repo: Repository) async {
        guard let store = await repo.storeHandle() else { return }
        try? await store.upsertWorkoutFeel(.init(deviceId: repo.deviceId, startTs: startTs, rating: rating,
                                                 ts: Int(Date().timeIntervalSince1970)))
    }
}

struct NoopCardioFinishSheet: View {
    let row: WorkoutRow
    @Environment(Repository.self) private var repo
    @State private var rating = 6.0
    @State private var rated = false

    var body: some View {
        ZStack {
            if rated {
                NoopActivityConfirmSheet(row: row, justFinished: true)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                NoopLiftEffortSheet(rating: $rating, cardio: true) {
                    let value = rating.rounded()
                    Task {
                        await NoopCardioFeel.save(value, startTs: row.startTs, repo: repo)
                        noopWithAnimation(NoopMotion.swap) { rated = true }
                    }
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }

        .background(NoopCanvasFill())
    }
}
