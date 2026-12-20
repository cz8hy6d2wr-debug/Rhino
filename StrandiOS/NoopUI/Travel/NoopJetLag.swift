#if os(iOS)
import SwiftUI
import MapKit
import UserNotifications
import StrandAnalytics
import WhoopStore

extension Notification.Name {

    static let noopOpenJetLag = Notification.Name("noop.jetlag.open")
}

enum NoopJetLagTone {
    static let tint = Color(hex: 0x7FA8E8)
}

struct NoopJetLagPresenter: ViewModifier {
    let repo: Repository
    @State private var open = false

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $open) {
                NoopJetLagSheet { open = false }
                    .environment(repo)
                    .noopSheet()
            }
            .onReceive(NotificationCenter.default.publisher(for: .noopOpenJetLag)) { _ in open = true }
            #if DEBUG

            .task {
                guard CommandLine.arguments.contains("--noop-jetlag") else { return }
                try? await Task.sleep(for: .seconds(2))
                open = true
            }
            #endif
    }
}

enum NoopJetLagText {
    static func title(_ kind: JetLagCoach.CueKind) -> String {
        switch kind {
        case .seekLight: String(localized: "Seek bright light")
        case .avoidLight: String(localized: "Keep light dim")
        case .sleep: String(localized: "Sleep")
        case .caffeine: String(localized: "Coffee window")
        case .meal: String(localized: "Meals")
        case .workout: String(localized: "Training")
        }
    }

    static func symbol(_ kind: JetLagCoach.CueKind) -> String {
        switch kind {
        case .seekLight: "sun.max.fill"
        case .avoidLight: "sunglasses.fill"
        case .sleep: "moon.zzz.fill"
        case .caffeine: "cup.and.saucer.fill"
        case .meal: "fork.knife"
        case .workout: "figure.run"
        }
    }

    static func tint(_ kind: JetLagCoach.CueKind) -> Color {
        switch kind {
        case .seekLight: NoopHTMLColor.warm
        case .avoidLight: Color(hex: 0x8C96A8)
        case .sleep: NoopHTMLColor.night
        case .caffeine: Color(hex: 0xC99A6B)
        case .meal: Color(hex: 0xFFB454)
        case .workout: NoopHTMLColor.green
        }
    }

    static func why(_ cue: JetLagCoach.Cue, direction: JetLagCoach.Direction, dest: String) -> String {
        if cue.inFlight {
            switch cue.kind {
            case .seekLight: return String(localized: "On the plane: a bright screen or your seat light, as close as you can get.")
            case .avoidLight: return String(localized: "On the plane: an eye mask, or sunglasses with the blind open.")
            case .sleep: return String(localized: "Sleep on the plane if you can; an eye mask and earplugs help.")
            default: break
            }
        }
        switch cue.kind {
        case .seekLight:
            return direction == .delay
                ? String(localized: "Light before your body clock's low point moves it later, toward \(dest) time.")
                : String(localized: "Light after your body clock's low point moves it earlier, toward \(dest) time.")
        case .avoidLight:
            return String(localized: "Light now would push your clock the wrong way: dim lights inside, sunglasses outside.")
        case .sleep:
            return String(localized: "Moved a little each night, as far as your clock can follow.")
        case .caffeine:
            return String(localized: "Coffee helps you stay up while your clock catches up; stop six hours before bed.")
        case .meal:
            return String(localized: "Eating on the new day's times helps your body follow; the last meal three hours before bed.")
        case .workout:
            return String(localized: "Train in the first half of your day; nothing hard close to bed.")
        }
    }

    static func range(_ cue: JetLagCoach.Cue, zone: String) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: zone)
        f.dateFormat = AppClock.uses24Hour ? "HH:mm" : "h:mm a"
        return "\(f.string(from: cue.start)) – \(f.string(from: cue.end))"
    }

    static func clock(_ date: Date, zone: String) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: zone)
        f.dateFormat = AppClock.uses24Hour ? "HH:mm" : "h:mm a"
        return f.string(from: date)
    }

    static func hours(_ h: Double) -> String {
        let r = (h * 2).rounded() / 2
        return r == r.rounded() ? "\(Int(r))" : String(format: "%.1f", r)
    }
}

enum NoopJetLagPlaces {
    struct Place: Hashable {
        let name: String
        let zone: String

        var lat: Double? = nil
        var lon: Double? = nil
    }

    static func search(_ text: String) async -> [Place] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return [] }
        async let apple = applePlaces(q)
        async let towns = openMeteoPlaces(q)
        var seen = Set<String>()
        return (await apple + towns).filter { seen.insert($0.name).inserted }.prefix(8).map { $0 }
    }

    private static func applePlaces(_ q: String) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q

        request.resultTypes = [.address]
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.compactMap { item in
            guard let zone = item.timeZone?.identifier else { return nil }
            let label = label(item)
            let at: CLLocationCoordinate2D
            if #available(iOS 26.0, *) { at = item.location.coordinate } else { at = item.placemark.coordinate }
            return label.isEmpty ? nil : Place(name: label, zone: zone, lat: at.latitude, lon: at.longitude)
        }
    }

    private static func openMeteoPlaces(_ q: String) async -> [Place] {
        guard var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return [] }
        url.queryItems = [.init(name: "name", value: q), .init(name: "count", value: "8"), .init(name: "format", value: "json")]
        guard let u = url.url, let (data, _) = try? await URLSession.shared.data(from: u),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = obj["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { r in
            guard let name = r["name"] as? String, let zone = r["timezone"] as? String, TimeZone(identifier: zone) != nil else { return nil }
            let label = ([name] + [r["country"] as? String].compactMap { $0 }.filter { $0 != name }).joined(separator: ", ")
            return Place(name: label, zone: zone, lat: r["latitude"] as? Double, lon: r["longitude"] as? Double)
        }
    }

    private static func label(_ item: MKMapItem) -> String {
        let name = item.name ?? ""
        let country: String?
        if #available(iOS 26.0, *) {
            country = item.addressRepresentations?.regionName
        } else {
            country = item.placemark.country
        }
        return ([name] + [country].compactMap { $0 }.filter { !name.contains($0) }).joined(separator: ", ")
    }
}

enum NoopJetLagReminders {
    static let prefix = "jetlag-"

    static func schedule(_ plan: JetLagCoach.Plan?, now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            guard let plan else { return }
            let soon = now.addingTimeInterval(48 * 3600)
            for day in plan.days {
                for cue in day.cues {
                    let (at, title, body): (Date, String, String)
                    switch cue.kind {
                    case .seekLight:
                        (at, title, body) = (cue.start.addingTimeInterval(-15 * 60), String(localized: "Seek light in 15 min"),
                                             String(localized: "Bright light until \(NoopJetLagText.clock(cue.end, zone: day.zone)) moves your clock."))
                    case .avoidLight:
                        (at, title, body) = (cue.start, String(localized: "Keep light dim now"),
                                             String(localized: "Until \(NoopJetLagText.clock(cue.end, zone: day.zone)). Sunglasses outside."))
                    case .sleep:
                        (at, title, body) = (cue.start.addingTimeInterval(-30 * 60), String(localized: "Bed in 30 min"),
                                             String(localized: "Tonight's plan: sleep at \(NoopJetLagText.clock(cue.start, zone: day.zone))."))
                    case .caffeine:
                        (at, title, body) = (cue.end, String(localized: "Last coffee now"), String(localized: "Caffeine after this keeps you up tonight."))
                    case .meal, .workout:
                        continue
                    }
                    guard at > now, at < soon else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = title
                    content.body = body
                    content.sound = .default
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: at.timeIntervalSince(now), repeats: false)
                    center.add(UNNotificationRequest(identifier: prefix + cue.id, content: content, trigger: trigger))
                }
            }
        }
    }
}

@MainActor
final class NoopJetLagModel: ObservableObject {
    static let shared = NoopJetLagModel()
    @Published private(set) var record: JetLagTripRecord?
    @Published private(set) var plan: JetLagCoach.Plan?

    func reload(repo: Repository) async {
        record = JetLagTrips.load()
        guard let record else { plan = nil; NoopJetLagReminders.schedule(nil); return }
        let level = AppModel.shared?.illnessSignal?.level
        let next = await repo.jetLagPlan(record, illnessNow: level == .raised || level == .alreadyUnwell)
        if next != plan { plan = next }
        NoopJetLagReminders.schedule(JetLagTrips.isCurrent(next) ? next : nil)
    }

    func toggle(day: Int, kind: JetLagCoach.CueKind, repo: Repository) {
        guard var r = record else { return }
        let key = JetLagTrips.doneKey(day: day, kind: kind)
        if r.done.contains(key) { r.done.remove(key) } else { r.done.insert(key) }
        JetLagTrips.save(r)
        Task { await reload(repo: repo) }
    }

    func addDays(_ n: Int, repo: Repository) {
        guard var r = record else { return }
        r.trip.extraDays += n
        JetLagTrips.save(r)
        Task { await reload(repo: repo) }
    }

    func end(repo: Repository) {
        JetLagTrips.save(nil)
        Task { await reload(repo: repo) }
    }

    func now(_ at: Date = Date()) -> (day: JetLagCoach.Day, cue: JetLagCoach.Cue, running: Bool)? {
        guard let plan else { return nil }
        let all = plan.days.flatMap { d in d.cues.filter { $0.kind != .meal && $0.kind != .workout }.map { (d, $0) } }
        if let running = all.first(where: { $0.1.start <= at && at < $0.1.end && $0.1.kind != .sleep }) {
            return (running.0, running.1, true)
        }
        return all.filter { $0.1.start > at }.min { $0.1.start < $1.1.start }.map { ($0.0, $0.1, false) }
    }
}

struct NoopJetLagStackCard: View {
    @ObservedObject var model: NoopJetLagModel
    let open: () -> Void
    @Environment(Repository.self) private var repo

    static let hiddenKey = "noop.jetlag.hiddenDay"

    static func shows(_ model: NoopJetLagModel, now: Date = Date()) -> Bool {
        guard let plan = model.plan, JetLagTrips.isCurrent(plan, now: now) else { return false }
        return UserDefaults.standard.string(forKey: hiddenKey) != Repository.localDayKey(now)
    }

    var body: some View {
        if let plan = model.plan, let record = model.record {

            TimelineView(.everyMinute) { ctx in
                let advice = NoopJetLagAdvice.now(plan, at: ctx.date)
                let current = model.now(ctx.date)
                let dayIndex = (current?.day.index ?? 0) + 1
                let lightNow = current.flatMap { c in c.running && (c.cue.kind == .seekLight || c.cue.kind == .avoidLight) ? c : nil }
                let first = plan.days.first
                let starts = first.map { d -> String in
                    let f = DateFormatter(); f.timeZone = TimeZone(identifier: d.zone); f.dateFormat = "EEE d MMM"
                    return f.string(from: d.start)
                } ?? ""
                let dest = record.trip.destName.components(separatedBy: ",").first ?? record.trip.destName
                NoopNoticeCard(tint: advice.kind.map(NoopJetLagText.tint) ?? NoopJetLagTone.tint,
                               eyebrow: plan.adaptedNight != nil ? String(localized: "Jet lag · adapted")
                                      : (first.map { ctx.date < $0.start } ?? false) ? String(localized: "Jet lag · starts \(starts)")
                                      : String(localized: "Jet lag · day \(dayIndex) of \(plan.days.count)"),
                               title: advice.title,
                               message: advice.detail + ". " + String(localized: "\(NoopJetLagText.hours(plan.moved)) of \(NoopJetLagText.hours(plan.shift)) h toward \(dest) time."),
                               decline: lightNow != nil ? String(localized: "Done") : String(localized: "Hide"),
                               accept: String(localized: "Open"),
                               onDecline: {
                                   if let l = lightNow {
                                       NoopHaptics.play(.save)
                                       model.toggle(day: l.day.index, kind: l.cue.kind, repo: repo)
                                   } else {
                                       NoopHaptics.play(.cancel)
                                       UserDefaults.standard.set(Repository.localDayKey(Date()), forKey: Self.hiddenKey)
                                   }
                               },
                               onAccept: open, onOpen: open) {
                    Image(systemName: advice.kind.map(NoopJetLagText.symbol) ?? "airplane")
                }
            }
        }
    }
}

struct NoopJetLagSheet: View {
    let close: () -> Void
    @ObservedObject private var model = NoopJetLagModel.shared
    @Environment(Repository.self) private var repo
    @State private var confirmingEnd = false

    @State private var opened: Set<String> = []

    @State private var unfolded: Set<Int> = []

    var body: some View {
        Group {
            if let plan = model.plan, let record = model.record, !Self.forcesSetup {
                planView(plan, record)
            } else {
                NoopJetLagSetup(close: close)
            }
        }
        .task { await model.reload(repo: repo) }
    }

    private static var forcesSetup: Bool {
        #if DEBUG
        CommandLine.arguments.contains("--noop-jetlag-setup")
        #else
        false
        #endif
    }

    private func planView(_ plan: JetLagCoach.Plan, _ record: JetLagTripRecord) -> some View {
        let dest = record.trip.destName.components(separatedBy: ",").first ?? record.trip.destName
        let destZone = TimeZone(identifier: record.trip.destZone) ?? .current
        return ScrollView {

            TimelineView(.everyMinute) { ctx in
                let today = NoopJetLagAdvice.dayIndex(plan, at: ctx.date)
                VStack(alignment: .leading, spacing: NoopSpace.m) {
                    nowHero(plan, dest: dest, zone: destZone, at: ctx.date)
                    if let adapted = plan.adaptedNight { resultCard(plan, adapted: adapted, dest: dest) }
                    if let today { todayCard(plan.days[today], plan: plan, dest: dest, at: ctx.date) }
                    upcoming(plan, after: today ?? -1, dest: dest)
                    Text("Built from published sleep science and your own nights. Not medical advice, and not clinically tested.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, NoopSpace.s)
                    NoopActionButton(title: String(localized: "End this trip"), systemImage: "xmark", variant: .secondary) { confirmingEnd = true }
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader { NoopSheetHeader(title: String(localized: "Jet lag · \(dest)")) { close() } }
        .background {
            TimelineView(.everyMinute) { ctx in
                NoopJetLagSky(zone: destZone, date: ctx.date, showsBody: false).overlay(Color.black.opacity(0.4))
            }
            .ignoresSafeArea()
        }
        .confirmationDialog("End this trip?", isPresented: $confirmingEnd) {
            Button("End trip", role: .destructive) { model.end(repo: repo) }
        } message: { Text("The plan and its reminders stop. Your sleep data stays.") }
    }

    private func nowHero(_ plan: JetLagCoach.Plan, dest: String, zone: TimeZone, at now: Date) -> some View {
        let advice = NoopJetLagAdvice.now(plan, at: now)
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(dest).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("\(NoopJetLagOffset.clock(zone, at: now)) there").font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8)).monospacedDigit()
            }
            HStack(alignment: .center, spacing: NoopSpace.s) {
                if let kind = advice.kind {
                    Image(systemName: NoopJetLagText.symbol(kind))
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(NoopHTMLColor.canvas)
                        .frame(width: 40, height: 40).background(NoopJetLagText.tint(kind), in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(advice.title).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                    Text(advice.detail).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        .monospacedDigit()
                }
            }
            .padding(.top, NoopSpace.xs)
            NoopJetLagFlightArc(progress: plan.shift > 0 ? min(1, plan.moved / plan.shift) : 1,
                                from: String(localized: "Home"),
                                to: String(localized: "\(NoopJetLagText.hours(plan.moved)) of \(NoopJetLagText.hours(plan.shift)) h"))
                .padding(.top, NoopSpace.xs)
            chips(plan, zone: zone)
        }
        .padding(NoopSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            NoopJetLagSky(zone: zone, date: now, showsBody: false).clipShape(NoopJetLagGlass.shape)
        }
        .overlay(NoopJetLagGlass.shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        .accessibilityElement(children: .combine)
    }

    private func chips(_ plan: JetLagCoach.Plan, zone: TimeZone) -> some View {
        let f = DateFormatter(); f.timeZone = zone; f.dateFormat = "EEE d MMM"
        return NoopFlowLayout(spacing: NoopSpace.xs) {
            chip(String(localized: "\(Int((plan.confidence * 100).rounded())) % adapted by \(f.string(from: plan.deadline))"), symbol: "airplane.arrival")
            if !plan.adherence.isEmpty {
                let average = plan.adherence.reduce(0, +) / Double(plan.adherence.count)
                chip(String(localized: "Followed \(Int(average.rounded())) %"), symbol: "checkmark")
            }
            if let add = plan.addDays, let chance = plan.addDaysConfidence {
                Button {
                    NoopHaptics.play(.save)
                    model.addDays(add, repo: repo)
                } label: {
                    chip(add == 1 ? String(localized: "Add a day: \(Int((chance * 100).rounded())) %")
                                  : String(localized: "Add \(add) days: \(Int((chance * 100).rounded())) %"), symbol: "plus", strong: true)
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
        }
    }

    private func chip(_ text: String, symbol: String, strong: Bool = false) -> some View {
        Label(text, systemImage: symbol)
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.white.opacity(strong ? 0.28 : 0.14), in: Capsule())
    }

    private func resultCard(_ plan: JetLagCoach.Plan, adapted: Date, dest: String) -> some View {
        HStack(spacing: NoopSpace.s) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 22)).foregroundStyle(NoopHTMLColor.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.daysToAdapt.map { $0 <= 1 ? String(localized: "Adapted in \($0) day") : String(localized: "Adapted in \($0) days") }
                     ?? String(localized: "Adapted"))
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("Two nights in a row on \(dest) time, as long and as sound as usual.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NoopJetLagGlass(tint: NoopHTMLColor.green))
    }

    private func todayCard(_ day: JetLagCoach.Day, plan: JetLagCoach.Plan, dest: String, at now: Date) -> some View {
        let started = now >= day.start
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: day.zone); f.dateFormat = "EEEE d MMM"
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(started ? String(localized: "Today") : String(localized: "Starts \(f.string(from: day.start))"))
                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text("Day \(day.index + 1) of \(plan.days.count)").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
            }
            NoopJetLagDayStrip(day: day)
            if let change = day.change {
                Label(change, systemImage: "arrow.triangle.2.circlepath")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.warm)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 2) {
                ForEach(day.cues) { cue in cueRow(cue, day: day, plan: plan, dest: dest, at: now, canTick: started) }
            }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NoopJetLagGlass(tint: NoopJetLagTone.tint))
    }

    @ViewBuilder
    private func upcoming(_ plan: JetLagCoach.Plan, after today: Int, dest: String) -> some View {
        let later = plan.days.filter { $0.index > today }
        if !later.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                NoopSectionLabel("Coming up").padding(.horizontal, NoopSpace.m).padding(.top, NoopSpace.m).padding(.bottom, NoopSpace.xs)
                ForEach(Array(later.enumerated()), id: \.element.id) { i, day in
                    if i > 0 { Divider().overlay(Color.white.opacity(0.08)).padding(.leading, NoopSpace.m) }
                    laterDay(day, plan: plan, dest: dest)
                }
            }
            .padding(.bottom, NoopSpace.xs)
            .modifier(NoopJetLagGlass())
        }
    }

    private func laterDay(_ day: JetLagCoach.Day, plan: JetLagCoach.Plan, dest: String) -> some View {
        let open = unfolded.contains(day.index)
        let f = DateFormatter(); f.timeZone = TimeZone(identifier: day.zone); f.dateFormat = "EEE d MMM"
        let light = day.cues.first { $0.kind == .seekLight }
        let bed = day.cues.first { $0.kind == .sleep }
        let summary = [light.map { String(localized: "Light \(NoopJetLagText.clock($0.start, zone: day.zone))") },
                       bed.map { String(localized: "Bed \(NoopJetLagText.clock($0.start, zone: day.zone))") }]
            .compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            Button {
                withAnimation(NoopMotion.reveal) {
                    if open { unfolded.remove(day.index) } else { unfolded.insert(day.index) }
                }
            } label: {
                HStack(spacing: NoopSpace.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.string(from: day.start)).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text(summary).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                    }
                    Spacer()
                    Text("Day \(day.index + 1)").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.faint)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            if open {
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    NoopJetLagDayStrip(day: day)
                    VStack(spacing: 2) {
                        ForEach(day.cues) { cue in cueRow(cue, day: day, plan: plan, dest: dest, at: .distantPast, canTick: false) }
                    }
                }
                .padding(.bottom, NoopSpace.s)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, NoopSpace.m)
    }

    private func cueRow(_ cue: JetLagCoach.Cue, day: JetLagCoach.Day, plan: JetLagCoach.Plan, dest: String, at now: Date, canTick: Bool) -> some View {
        let isNow = cue.start <= now && now < cue.end
        let past = cue.end <= now
        let tickable = canTick && (cue.kind == .seekLight || cue.kind == .avoidLight) && (isNow || past)
        let done = model.record?.done.contains(JetLagTrips.doneKey(day: day.index, kind: cue.kind)) ?? false
        let tint = NoopJetLagText.tint(cue.kind)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: NoopJetLagText.symbol(cue.kind))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: 28, height: 28).background(tint, in: Circle())
                Text(NoopJetLagText.title(cue.kind)).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                if cue.inFlight { Image(systemName: "airplane").font(.system(size: 10)).foregroundStyle(NoopHTMLColor.faint) }
                if isNow {
                    Text("Now").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.canvas)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(tint, in: Capsule())
                }
                Spacer()
                Text(NoopJetLagText.range(cue, zone: day.zone)).font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.inkSoft)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(NoopMotion.reveal) {
                    if opened.contains(cue.id) { opened.remove(cue.id) } else { opened.insert(cue.id) }
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(Text("Shows why"))
            if opened.contains(cue.id) {
                Text(NoopJetLagText.why(cue, direction: plan.direction, dest: dest))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 40)
                    .transition(.opacity)
            }
            if tickable {
                Button {
                    NoopHaptics.play(done ? .cancel : .save)
                    model.toggle(day: day.index, kind: cue.kind, repo: repo)
                } label: {
                    Label(done ? String(localized: "Done") : String(localized: "Mark done"), systemImage: done ? "checkmark.circle.fill" : "circle")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(done ? NoopHTMLColor.green : NoopHTMLColor.inkSoft)
                        .frame(minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .padding(.leading, 40)
            }
        }
        .padding(.horizontal, isNow ? NoopSpace.s : 0)
        .background(isNow ? tint.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .opacity(past ? 0.45 : 1)
    }
}

enum NoopJetLagAdvice {
    struct Line: Equatable {
        let title: String; let detail: String; let kind: JetLagCoach.CueKind?

        var step = ""
    }

    static func dayIndex(_ plan: JetLagCoach.Plan, at t: Date) -> Int? {
        guard let first = plan.days.first else { return nil }
        if t < first.start { return 0 }
        guard let i = plan.days.lastIndex(where: { $0.start <= t }) else { return 0 }
        return t < plan.days[i].start.addingTimeInterval(86_400) ? i : nil
    }

    static func now(_ plan: JetLagCoach.Plan, at t: Date) -> Line {
        let cues = plan.days.flatMap { d in d.cues.map { (zone: d.zone, cue: $0) } }
        let order: [JetLagCoach.CueKind] = [.sleep, .seekLight, .avoidLight]
        let running = cues.filter { $0.cue.start <= t && t < $0.cue.end }
        if let pick = order.lazy.compactMap({ k in running.first { $0.cue.kind == k } }).first {
            var l = line(pick.cue, zone: pick.zone, at: t, plan: plan, cues: cues); l.step = pick.cue.id; return l
        }

        if let coffee = running.first(where: { $0.cue.kind == .caffeine }), coffee.cue.end.timeIntervalSince(t) < 3 * 3600 {
            return Line(title: String(localized: "Last coffee by \(NoopJetLagText.clock(coffee.cue.end, zone: coffee.zone))"),
                        detail: String(localized: "\(span(coffee.cue.end.timeIntervalSince(t))) left, then none until morning"), kind: .caffeine,
                        step: coffee.cue.id + "-last")
        }
        if let next = cues.filter({ order.contains($0.cue.kind) && $0.cue.start > t }).min(by: { $0.cue.start < $1.cue.start }) {
            let coffee = running.first { $0.cue.kind == .caffeine }
            let extra = coffee.map { String(localized: " · coffee until \(NoopJetLagText.clock($0.cue.end, zone: $0.zone))") } ?? ""
            return Line(title: String(localized: "Next: \(NoopJetLagText.title(next.cue.kind))"),
                        detail: String(localized: "\(when(next.cue.start, zone: next.zone, at: t)) · in \(span(next.cue.start.timeIntervalSince(t)))") + extra,
                        kind: next.cue.kind, step: "next-" + next.cue.id)
        }
        return Line(title: String(localized: "Your plan is done"), detail: String(localized: "Sleep on local time from here."), kind: nil, step: "done")
    }

    private static func line(_ cue: JetLagCoach.Cue, zone: String, at t: Date, plan: JetLagCoach.Plan,
                             cues: [(zone: String, cue: JetLagCoach.Cue)]) -> Line {
        let left = span(cue.end.timeIntervalSince(t))
        let end = NoopJetLagText.clock(cue.end, zone: zone)
        switch cue.kind {
        case .sleep:
            return Line(title: cue.inFlight ? String(localized: "Sleep on the plane") : String(localized: "Sleep now"),
                        detail: String(localized: "Wake at \(end)"), kind: .sleep)
        case .seekLight:
            return Line(title: cue.inFlight ? String(localized: "Bright screen or seat light now") : String(localized: "Get bright light now"),
                        detail: String(localized: "\(left) left · until \(end)"), kind: .seekLight)
        default:
            let bed = cues.filter { $0.cue.kind == .sleep && $0.cue.start >= t }.min { $0.cue.start < $1.cue.start }
            return Line(title: cue.inFlight ? String(localized: "Eye mask on") : String(localized: "Keep the lights dim"),
                        detail: bed.map { String(localized: "Bed at \(NoopJetLagText.clock($0.cue.start, zone: $0.zone))") }
                            ?? String(localized: "Until \(end)"), kind: .avoidLight)
        }
    }

    private static func when(_ d: Date, zone: String, at t: Date) -> String {
        var cal = Calendar.current; cal.timeZone = TimeZone(identifier: zone) ?? .current
        if cal.isDate(d, inSameDayAs: t) { return NoopJetLagText.clock(d, zone: zone) }
        let f = DateFormatter(); f.timeZone = cal.timeZone; f.dateFormat = "EEE"
        return f.string(from: d) + " " + NoopJetLagText.clock(d, zone: zone)
    }

    static func span(_ seconds: TimeInterval) -> String {
        let m = max(1, Int(seconds / 60))
        if m < 60 { return String(localized: "\(m) min") }
        if m >= 48 * 60 { return String(localized: "\(m / 1440) days") }
        return m % 60 == 0 ? String(localized: "\(m / 60) h") : String(localized: "\(m / 60) h \(m % 60) min")
    }
}

struct NoopCitySearch: View {
    @Binding var query: String
    var prompt = String(localized: "City or region")
    var autofocus = false
    let onPick: (NoopJetLagPlaces.Place) -> Void
    @State private var places: [NoopJetLagPlaces.Place] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: NoopSpace.xs) {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                TextField(prompt, text: $query)
                    .font(NoopHTMLFont.sans(NoopType.body)).foregroundStyle(.white)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.search)
            }
            .padding(.horizontal, NoopSpace.m)
            .frame(minHeight: 56)
            .modifier(NoopJetLagGlass())
            ForEach(Array(places.enumerated()), id: \.element) { i, p in
                row(p)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                    .animation(NoopMotion.reveal.delay(Double(i) * 0.03), value: places)
            }
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = await NoopJetLagPlaces.search(query)
            withAnimation(NoopMotion.reveal) { places = found }
        }
        .onAppear { if autofocus { focused = true } }
    }

    private func row(_ p: NoopJetLagPlaces.Place) -> some View {
        let zone = TimeZone(identifier: p.zone) ?? .current
        return Button {
            focused = false
            places = []
            onPick(p)
        } label: {
            HStack(spacing: NoopSpace.s) {
                NoopJetLagSky(zone: zone, date: Date())
                    .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(.white)
                    Text(NoopJetLagOffset.text(zone)).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Text(NoopJetLagOffset.clock(zone)).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9)).monospacedDigit()
            }
            .padding(.horizontal, NoopSpace.s)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
            .modifier(NoopJetLagGlass())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopJetLagGlass: ViewModifier {
    var tint: Color? = nil
    static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.clear.tint(tint.map { $0.opacity(0.2) } ?? .black.opacity(0.24)), in: Self.shape)
        } else {
            content.background(.ultraThinMaterial, in: Self.shape)
        }
    }
}

struct NoopJetLagSky: View {
    let zone: TimeZone
    let date: Date

    var showsBody = true

    var body: some View {
        let hour = Self.hour(date, zone)
        ZStack {
            LinearGradient(colors: Self.colors(hour), startPoint: .top, endPoint: .bottom)
            if hour < 6 || hour >= 20 {
                Canvas { ctx, size in
                    for i in 0..<28 {
                        let x = CGFloat((i * 73 + 11) % 100) / 100 * size.width
                        let y = CGFloat((i * 37 + 5) % 62) / 100 * size.height
                        let r: CGFloat = i % 5 == 0 ? 1.8 : 1.1
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                                 with: .color(.white.opacity(0.35 + Double(i % 3) * 0.2)))
                    }
                }
            }

            if showsBody { GeometryReader { geo in
                let day = hour >= 6 && hour < 20
                let t = day ? (hour - 6) / 14 : ((hour + 4).truncatingRemainder(dividingBy: 24)) / 10

                let side = min(day ? 34 : 22, min(geo.size.width, geo.size.height) * (day ? 0.24 : 0.18))
                Circle()
                    .fill(day ? Color(hex: 0xFFE7A8) : Color(hex: 0xE8ECF7))
                    .frame(width: side, height: side)
                    .shadow(color: (day ? Color(hex: 0xFFD27A) : .white).opacity(0.6), radius: side * 0.7)
                    .position(x: geo.size.width * (0.12 + 0.76 * t), y: geo.size.height * (0.42 - 0.3 * sin(.pi * t)))
            } }
        }
    }

    static func hour(_ d: Date, _ z: TimeZone) -> Double {
        var c = Calendar(identifier: .gregorian); c.timeZone = z
        let k = c.dateComponents([.hour, .minute], from: d)
        return Double(k.hour ?? 0) + Double(k.minute ?? 0) / 60
    }

    static func colors(_ h: Double) -> [Color] {
        switch h {
        case ..<5: [Color(hex: 0x0A0F26), Color(hex: 0x1C2452)]
        case ..<8: [Color(hex: 0x2C3266), Color(hex: 0xD98A78)]
        case ..<17: [Color(hex: 0x2D69B0), Color(hex: 0x86BFE6)]
        case ..<20: [Color(hex: 0x473877), Color(hex: 0xE8935A)]
        default: [Color(hex: 0x0A0F26), Color(hex: 0x1C2452)]
        }
    }
}

enum NoopJetLagOffset {
    static func minutes(_ zone: TimeZone, at date: Date = Date()) -> Int {
        (zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)) / 60
    }

    static func text(_ zone: TimeZone, at date: Date = Date()) -> String {
        let m = minutes(zone, at: date)
        guard m != 0 else { return String(localized: "Same time as you") }
        let a = abs(m), h = a / 60, r = a % 60
        let span = r == 0 ? String(localized: "\(h) h") : h == 0 ? String(localized: "\(r) min") : String(localized: "\(h) h \(r) min")
        return m > 0 ? String(localized: "\(span) ahead of you") : String(localized: "\(span) behind you")
    }

    static func clock(_ zone: TimeZone, at date: Date = Date()) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened); style.timeZone = zone
        return date.formatted(style)
    }
}

struct NoopJetLagFlightArc: View {
    let progress: Double
    let from: String
    let to: String

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let p0 = CGPoint(x: 6, y: h - 4), p1 = CGPoint(x: w - 6, y: h - 4), c = CGPoint(x: w / 2, y: -h * 0.55)
                let t = min(1, max(0, progress))
                let path = Path { $0.move(to: p0); $0.addQuadCurve(to: p1, control: c) }
                let point = CGPoint(x: (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * c.x + t * t * p1.x,
                                    y: (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * c.y + t * t * p1.y)
                let tangent = CGPoint(x: 2 * (1 - t) * (c.x - p0.x) + 2 * t * (p1.x - c.x),
                                      y: 2 * (1 - t) * (c.y - p0.y) + 2 * t * (p1.y - c.y))
                ZStack {
                    path.stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
                    path.trim(from: 0, to: t).stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    Circle().fill(.white).frame(width: 7, height: 7).position(p0)
                    Circle().strokeBorder(.white, lineWidth: 1.5).frame(width: 9, height: 9).position(p1)
                    Image(systemName: "airplane")
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                        .rotationEffect(.radians(atan2(tangent.y, tangent.x)))
                        .position(point)
                }
            }
            .frame(height: 46)
            HStack {
                Text(from); Spacer(); Text(to)
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
        }
        .accessibilityHidden(true)
    }
}

struct NoopJetLagHero<Accessory: View>: View {
    let name: String
    let zone: TimeZone

    var progress: Double = 0
    let line: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(NoopJetLagOffset.clock(zone, at: ctx.date)) there · \(NoopJetLagOffset.text(zone, at: ctx.date))")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    accessory
                }
                NoopJetLagFlightArc(progress: progress, from: String(localized: "Home"), to: name)
                    .padding(.top, NoopSpace.xs)
                Text(line).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(NoopSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { NoopJetLagSky(zone: zone, date: ctx.date).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)) }
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NoopJetLagDayStrip: View {
    let day: JetLagCoach.Day

    var body: some View {
        let start = day.start, span: TimeInterval = 86_400
        let now = Date()
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    ForEach(day.cues.filter { $0.kind != .meal && $0.kind != .workout }) { cue in
                        let a = max(0, cue.start.timeIntervalSince(start)) / span
                        let b = min(span, cue.end.timeIntervalSince(start)) / span
                        if b > a {
                            Capsule().fill(NoopJetLagText.tint(cue.kind).opacity(cue.kind == .caffeine ? 0.55 : 0.9))
                                .frame(width: max(4, w * (b - a)), height: cue.kind == .caffeine ? 4 : 10)
                                .offset(x: w * a)
                        }
                    }
                    if now >= start, now < start.addingTimeInterval(span) {
                        Capsule().fill(.white).frame(width: 2, height: 16)
                            .offset(x: w * now.timeIntervalSince(start) / span - 1)
                    }
                }
                .frame(height: 16)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)
            HStack {
                Text(Self.clock(start, day.zone)); Spacer()
                Text(Self.clock(start.addingTimeInterval(span / 2), day.zone)); Spacer()
                Text(Self.clock(start.addingTimeInterval(span), day.zone))
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).monospacedDigit()
        }
        .accessibilityHidden(true)
    }

    private static func clock(_ d: Date, _ zone: String) -> String {
        var style = Date.FormatStyle().hour(.defaultDigits(amPM: .abbreviated)); style.timeZone = TimeZone(identifier: zone) ?? .current
        return d.formatted(style)
    }
}

struct NoopJetLagSetup: View {
    let close: () -> Void
    @Environment(Repository.self) private var repo
    @ObservedObject private var model = NoopJetLagModel.shared

    @State private var query = ""
    @State private var place: NoopJetLagPlaces.Place?
    @State private var departure = Calendar.current.date(byAdding: .day, value: 3, to: Date()).map { Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: $0) ?? $0 } ?? Date()
    @State private var arrival = Calendar.current.date(byAdding: .day, value: 3, to: Date()).map { Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: $0) ?? $0 } ?? Date()
    @State private var bed = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var wake = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var pace: JetLagCoach.Pace = .balanced
    @State private var preDays = 0
    @State private var baseline: JetLagCoach.Baseline?
    @State private var nightsSeen = 0

    private var destZone: TimeZone { place.flatMap { TimeZone(identifier: $0.zone) } ?? .current }

    private var draft: JetLagCoach.Trip? {
        guard let place else { return nil }
        var cal = Calendar.current
        func minute(_ d: Date) -> Int { cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d) }
        cal.timeZone = .current
        return JetLagCoach.Trip(homeZone: TimeZone.current.identifier, destZone: place.zone, destName: place.name,
                                departure: departure, arrival: max(arrival, departure.addingTimeInterval(1800)),
                                destBedMinute: minute(bed), destWakeMinute: minute(wake), pace: pace, preDays: preDays)
    }

    @State private var step = 0
    @State private var infoOpen: String?
    private static let stepCount = 4

    var body: some View {
        VStack(spacing: 0) {
            if baseline != nil, place != nil { dots.padding(.top, NoopSpace.xs) }
            ScrollView {
                VStack(alignment: .leading, spacing: NoopSpace.l) {
                    if let baseline {
                        switch step {
                        case 0: whereTo
                        case 1: flight
                        case 2: sleepThere
                        default: paceStep(baseline)
                        }
                    } else {
                        tooFew
                    }
                }
                .padding(.horizontal, NoopSpace.l)
                .padding(.top, NoopSpace.s)
                .padding(.bottom, NoopSpace.xxl)
                .id(step)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity.combined(with: .offset(x: -24))))
            }
            .scrollDismissesKeyboard(.interactively)
            if baseline != nil, place != nil { footer }
        }
        .noopSheetHeader { NoopSheetHeader(title: String(localized: "Plan for jet lag")) { close() } }
        .background {
            TimelineView(.everyMinute) { ctx in
                NoopJetLagSky(zone: place == nil ? .current : destZone, date: ctx.date, showsBody: false).overlay(Color.black.opacity(0.42))
            }
            .ignoresSafeArea()
            .animation(NoopMotion.reveal, value: place)
        }
        .sensoryFeedback(.selection, trigger: step)

        .task(id: repo.refreshSeq) {
            guard baseline == nil else { return }
            nightsSeen = repo.jetLagNights().filter { $0.end > Date().addingTimeInterval(-15 * 86_400) }.count
            baseline = repo.jetLagBaseline(before: Date())
            if let b = baseline {

                let wakeLocal = Date().addingTimeInterval(0)
                let cal = Calendar.current
                let tz = TimeZone.current
                let wakeHour = (b.tminUTC + b.tminToWake + Double(tz.secondsFromGMT()) / 3600).truncatingRemainder(dividingBy: 24)
                let bedHour = (wakeHour - b.usualMinutes / 60 + 24).truncatingRemainder(dividingBy: 24)
                func at(_ h: Double) -> Date {
                    let m = Int((h * 60 / 15).rounded()) * 15
                    return cal.date(bySettingHour: (m / 60) % 24, minute: m % 60, second: 0, of: wakeLocal) ?? wakeLocal
                }
                wake = at(wakeHour); bed = at(bedHour)
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.stepCount, id: \.self) { i in
                Capsule().fill(.white.opacity(i <= step ? 0.9 : 0.25)).frame(width: i == step ? 18 : 6, height: 6)
            }
        }
        .animation(NoopMotion.reveal, value: step)
        .accessibilityLabel(Text("Step \(step + 1) of \(Self.stepCount)"))
    }

    private var footer: some View {
        HStack(spacing: NoopSpace.s) {
            if step > 0 {
                NoopActionButton(title: String(localized: "Back"), variant: .secondary) { go(step - 1) }
                    .frame(maxWidth: 120)
            }
            if step < Self.stepCount - 1 {
                NoopActionButton(title: String(localized: "Next")) { go(step + 1) }
            } else if let draft, let baseline {
                NoopActionButton(title: String(localized: "Build my plan"), systemImage: "airplane") { build(draft, baseline) }
            }
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.bottom, NoopSpace.s)
    }

    private func go(_ next: Int) {
        withAnimation(NoopMotion.reveal) { step = max(0, min(Self.stepCount - 1, next)) }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func info(_ id: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Button {
                withAnimation(NoopMotion.reveal) { infoOpen = infoOpen == id ? nil : id }
            } label: {
                Label(String(localized: "Why"), systemImage: "info.circle")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    .frame(minHeight: 32)
            }
            .buttonStyle(NoopHTMLPressStyle())
            if infoOpen == id {
                Text(text).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder private var whereTo: some View {
        title(String(localized: "Where are you flying?"))
        if let place {
            NoopJetLagHero(name: place.name.components(separatedBy: ",").first ?? place.name, zone: destZone,
                           line: Self.shiftLine(destZone)) {
                Button("Change") { withAnimation(NoopMotion.reveal) { self.place = nil }; query = "" }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(minHeight: 32)
                    .background(.white.opacity(0.18), in: Capsule())
                    .frame(minHeight: 44)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else {
            NoopCitySearch(query: $query, autofocus: true) { p in
                withAnimation(NoopMotion.reveal) { place = p }
                query = p.name

                arrival = departure.addingTimeInterval(Self.guessedFlight(to: p) * 3600)
                Task { try? await Task.sleep(for: .milliseconds(450)); go(1) }
            }
            if query.isEmpty {
                Text("Your plan starts from your own nights and moves your body clock to the time there.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var flight: some View {
        title(String(localized: "When do you fly?"))
        VStack(spacing: 0) {
            DatePicker("Leaves, your time", selection: $departure, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                .frame(minHeight: 52)
            Divider().overlay(Color.white.opacity(0.1))
            DatePicker("Lands, \(destZone.abbreviation() ?? "local") time", selection: $arrival, in: departure..., displayedComponents: [.date, .hourAndMinute])
                .environment(\.timeZone, destZone)
                .frame(minHeight: 52)
        }
        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white)
        .tint(NoopJetLagTone.tint)
        .padding(.horizontal, NoopSpace.m)
        .modifier(NoopJetLagGlass())
        let hours = max(0, arrival.timeIntervalSince(departure)) / 3600
        let dest = place.map { $0.name.components(separatedBy: ",").first ?? $0.name } ?? ""
        VStack(alignment: .leading, spacing: NoopSpace.xs) {

            Text("Lands \(NoopJetLagOffset.clock(destZone, at: arrival)) in \(dest), \(NoopJetLagOffset.clock(.current, at: arrival)) your time")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
            Label(String(localized: "About \(NoopJetLagText.hours(hours)) h in the air"), systemImage: "airplane")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            if hours < 0.75 {
                Text("That's under an hour in the air. The landing time is \(dest)'s time, \(NoopJetLagOffset.text(destZone, at: arrival).lowercased()).")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var sleepThere: some View {
        title(String(localized: "Your sleep there"))
        VStack(spacing: 0) {
            DatePicker("Bed", selection: $bed, displayedComponents: .hourAndMinute).frame(minHeight: 52)
            Divider().overlay(Color.white.opacity(0.1))
            DatePicker("Wake", selection: $wake, displayedComponents: .hourAndMinute).frame(minHeight: 52)
        }
        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white)
        .tint(NoopJetLagTone.tint)
        .padding(.horizontal, NoopSpace.m)
        .modifier(NoopJetLagGlass())
        Text("From your usual nights, in local time there.")
            .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(.white.opacity(0.75))
    }

    @ViewBuilder private func paceStep(_ baseline: JetLagCoach.Baseline) -> some View {
        title(String(localized: "How fast?"))
        if let draft {
            let options = JetLagCoach.options(trip: draft, baseline: baseline)
            let shift = JetLagCoach.shift(trip: draft, baseline: baseline)
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                NoopTabs(options: options.map { o in (String(localized: "\(name(o.pace)) · \(o.days) d"), o.pace) }, selection: $pace)
                Text(shift.direction == .none ? String(localized: "Your clock is already about right for this trip.")
                     : String(localized: "Your clock moves \(NoopJetLagText.hours(shift.hours)) h \(shift.direction == .advance ? String(localized: "earlier") : String(localized: "later")).") )
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white)
                info("pace", String(localized: "Balanced is the best trade between days and how far you get; Aggressive asks more of each day."))
            }
            .padding(NoopSpace.m)
            .modifier(NoopJetLagGlass())

            let lead = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                                              to: Calendar.current.startOfDay(for: departure)).day ?? 0)
            if lead > 0 {
                VStack(alignment: .leading, spacing: NoopSpace.xs) {
                    Stepper(preDays == 0 ? String(localized: "Start on landing") : String(localized: "Start \(preDays) days before you fly"),
                            value: $preDays, in: 0...min(3, lead))
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(.white)
                        .frame(minHeight: 44)
                    info("start", String(localized: "Starting at home means you land part-way there, but your bed and wake times move while work and family still keep home time."))
                }
                .padding(NoopSpace.m)
                .modifier(NoopJetLagGlass())
            }
            Text("Not for pregnancy, a sleep disorder, or medicines that must be taken at set times: ask your doctor first.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func guessedFlight(to dest: NoopJetLagPlaces.Place) -> Double {
        guard let lat = dest.lat, let lon = dest.lon, let home = DayWeather.place else { return 12 }
        let r = Double.pi / 180
        let a = sin((lat - home.lat) * r / 2) * sin((lat - home.lat) * r / 2)
            + cos(home.lat * r) * cos(lat * r) * sin((lon - home.lon) * r / 2) * sin((lon - home.lon) * r / 2)
        let km = 6371 * 2 * atan2(sqrt(a), sqrt(1 - a))
        return ((km / 800 + 0.5) * 2).rounded() / 2
    }

    static func shiftLine(_ zone: TimeZone) -> String {
        let m = NoopJetLagOffset.minutes(zone)
        guard abs(m) >= 60 else { return String(localized: "Your body clock already fits this trip.") }
        let h = NoopJetLagText.hours(Double(abs(m)) / 60)
        return m > 0 ? String(localized: "Your body clock moves \(h) h earlier. Aura plans it from your own nights.")
                     : String(localized: "Your body clock moves \(h) h later. Aura plans it from your own nights.")
    }

    private var tooFew: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text("Aura needs a week of your sleep first").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            Text("The plan starts from your usual nights: \(JetLagCoach.minNights) are needed, \(nightsSeen) so far. Wear the strap to bed and come back.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NoopJetLagGlass())
    }

    private func name(_ pace: JetLagCoach.Pace) -> String {
        switch pace {
        case .light: String(localized: "Light")
        case .balanced: String(localized: "Balanced")
        case .aggressive: String(localized: "Aggressive")
        }
    }

    private func build(_ trip: JetLagCoach.Trip, _ baseline: JetLagCoach.Baseline) {
        NoopHaptics.play(.save)
        JetLagTrips.save(JetLagTripRecord(trip: trip, baseline: baseline, created: Date()))
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        Task { await model.reload(repo: repo) }
    }
}
#endif
