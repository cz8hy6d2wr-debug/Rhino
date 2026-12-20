#if os(iOS)
import SwiftUI
import UserNotifications
import WhoopStore

enum SveaTodayMoment: String {
    case morning, midday, workout, target, summary, windDown

    init?(key: String) {
        guard let raw = key.split(separator: ".").first, let moment = SveaTodayMoment(rawValue: String(raw)) else { return nil }
        self = moment
    }
}

@MainActor
final class SveaTodayNotes: ObservableObject {
    static let shared = SveaTodayNotes()
    private static let key = "svea.todayNotes"

    @Published private(set) var notes: [SveaPageNote]

    init(defaults: UserDefaults = .standard) {
        let all = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([SveaPageNote].self, from: $0) } ?? []
        notes = all.filter { Calendar.current.isDateInToday($0.writtenAt) }
    }

    func has(_ key: String) -> Bool { notes.contains { $0.page == key } }

    static let notifyKey = "noop.svea.momentNotifications"

    static func notify(_ note: SveaPageNote, defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: notifyKey) else { return }

        if note.page == SveaTodayMoment.target.rawValue, defaults.bool(forKey: "behavior.strainTargetNudge") { return }
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.text
        content.sound = .default
        let day = Repository.localDayKey(note.writtenAt)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "svea-moment-\(day)-\(note.page)",
                                                                     content: content, trigger: nil))
    }

    func save(_ note: SveaPageNote, defaults: UserDefaults = .standard) {
        notes = notes.filter { $0.page != note.page && Calendar.current.isDateInToday($0.writtenAt) } + [note]
        if let data = try? JSONEncoder().encode(notes) { defaults.set(data, forKey: Self.key) }
    }

    func clear(defaults: UserDefaults = .standard) {
        notes = []
        defaults.removeObject(forKey: Self.key)
    }
}

extension AICoachEngine {

    func writeTodayNoteIfDue(repo: Repository, day: NoopDayRecord, now: Date = Date()) async {
        guard proactiveLevel != .off, CoachBriefScheduler.coachMasterEnabled, dataConsent, isConfigured else { return }
        let grants = SveaDataGrants.load()
        guard !grants.allowed.isEmpty, let due = await todayMomentDue(repo: repo, day: day, grants: grants, now: now),
              !SveaTodayNotes.shared.has(due.key) else { return }
        var figures = await todayFigures(repo: repo, grants: grants)
        guard !figures.isEmpty else { return }
        if due.key == "morning", let night = day.rest.latest {
            let answers = await lastNightAnswers(repo: repo, night: night, rings: day.rings, grants: grants)
            if !answers.isEmpty { figures += "\n\n" + answers }
        }
        let user = "It is \(now.formatted(date: .omitted, time: .shortened)). \(due.ask)\n\nToday so far:\n\(figures)"
        guard let raw = await sendCheap(system: Self.pageNoteSystem(emoji: allowEmoji) + "\n\n" + languageClause, user: user),
              let parsed = Self.parsePageNote(raw) else { return }
        let note = SveaPageNote(page: due.key, title: parsed.title, text: parsed.text,
                                followUps: parsed.followUps, writtenAt: now, figures: figures)
        SveaTodayNotes.shared.save(note)
        SveaTodayNotes.notify(note)
    }

    private func todayMomentDue(repo: Repository, day: NoopDayRecord, grants: SveaDataGrants,
                                now: Date) async -> (key: String, ask: String)? {
        let calendar = Calendar.current
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        if grants.allows(.effort),
           let workout = await repo.workoutRows(days: 1).first(where: { row in
               let end = Date(timeIntervalSince1970: TimeInterval(row.endTs))
               return calendar.isDateInToday(end) && now.timeIntervalSince(end) < 3 * 3600 && end <= now
           }) {
            let minutes = Int(((workout.durationS ?? Double(workout.endTs - workout.startTs)) / 60).rounded())
            let effort = workout.strain.map { String(format: ", effort %.1f", $0) } ?? ""
            let hr = workout.avgHr.map { ", average heart rate \($0) bpm" } ?? ""
            return ("workout.\(workout.startTs)",
                    "They just finished a workout: \(workout.sport), \(minutes) min\(effort)\(hr). Say how it went "
                    + "against their usual and what helps next (food, rest, the rest of the day).")
        }

        if grants.allows(.effort), let strain = day.rings.strain, let target = day.rings.strainTarget,
           strain / 100 >= target.lowerBound, !SveaTodayNotes.shared.has(SveaTodayMoment.target.rawValue) {
            return (SveaTodayMoment.target.rawValue,
                    "They just reached today's effort target: effort \(Int(strain.rounded()))% against a target of "
                    + "\(Int((target.lowerBound * 100).rounded()))–\(Int((target.upperBound * 100).rounded()))%. "
                    + "Say what reaching it means for the rest of today and tonight, and whether to ease off or keep going.")
        }
        let bed = NoopTodayTileSheet.bedtimePlan(day: day)?.bed ?? 23 * 60
        let untilBed = ((bed - minute) % 1440 + 1440) % 1440
        if untilBed <= 90 || untilBed > 1440 - 120 {
            let time = calendar.date(bySettingHour: bed / 60, minute: bed % 60, second: 0, of: now)?
                .formatted(date: .omitted, time: .shortened) ?? ""
            return ("windDown", "Bedtime is about \(time). Say how today sets up tonight and one thing to do before bed.")
        }
        if minute >= 18 * 60 {
            return ("summary", "It is evening. Sum up the day so far against their usual and give one thing for the evening.")
        }
        if minute >= 12 * 60 {
            return ("midday", "It is the middle of the day. Say how the day is going so far against their usual and give one thing for the afternoon.")
        }

        if minute >= 4 * 60, minute < 12 * 60, let night = day.rest.latest, calendar.isDateInToday(night.endDate),
           UserDefaults.standard.string(forKey: NoopLastNightSheet.skippedKey) == night.dayKey
            || now.timeIntervalSince(night.endDate) >= 2 * 3600 {
            return ("morning", "It is morning. Say how last night and recovery set up today and give one thing to do today. "
                    + "If they answered about last night, use the answers as the checks below allow.")
        }
        return nil
    }

    private func lastNightAnswers(repo: Repository, night: NoopRestRecord.Night, rings: NoopRingValues,
                                  grants: SveaDataGrants) async -> String {
        guard grants.allows(.journal) else { return "" }
        let calendar = Calendar.current
        let nightDay = Repository.localDayKey(calendar.date(byAdding: .day, value: -1, to: night.endDate) ?? night.endDate)
        let rows = await repo.logEntries(from: nightDay, to: night.dayKey)
        var m = SveaAnswerCheck.Measured()
        if grants.allows(.sleep) {
            m.sleepScore = night.score
            m.interruptionsMin = night.bed?.interruptionsMin
            if let bed = night.bed?.inBed {
                let food = rows.filter { ($0.item == "meal" || $0.item == "food") && $0.answer != false }
                    .compactMap(\.start).map { Date(timeIntervalSince1970: TimeInterval($0)) }
                    .filter { $0 <= bed && bed.timeIntervalSince($0) < 12 * 3600 }
                m.lastFoodBeforeBedMin = food.max().map { bed.timeIntervalSince($0) / 60 }
            }
        }
        if grants.allows(.vitals) {
            m.recovery = rings.recovery
            m.illness = AppModel.shared?.illnessSignal?.level
        }
        let evening = rows.filter { $0.day == nightDay }
        m.loggedElsewhere = Set(evening.filter { $0.answer != false && $0.source != LogBook.Source.journal.rawValue }.map(\.item))

        var lines: [SveaAnswerCheck.Line] = []
        if let feel = MorningCheckIns.answer(for: night.dayKey)?.feel { lines.append(SveaAnswerCheck.feel(feel, m)) }
        for id in Set(evening.map(\.item)).sorted() {
            guard let item = LogCatalog.item(id: id), item.when == .night, item.kind != .scale,
                  grants.allows(.tender) || !CoachSensitiveJournalPolicy.isSensitive(label: item.name) else { continue }
            let mine = evening.filter { $0.item == id && $0.source == LogBook.Source.journal.rawValue }
            switch NoopJournalPrefs.answer(item, in: mine) {
            case .yes, .count: lines.append(SveaAnswerCheck.answer(item: id, name: item.name, yes: true, m))
            case .no: lines.append(SveaAnswerCheck.answer(item: id, name: item.name, yes: false, m))
            case .none, .score: break
            }
        }
        return SveaAnswerCheck.block(lines)
    }

    private func todayFigures(repo: Repository, grants: SveaDataGrants) async -> String {
        var blocks: [String] = []
        blocks.append(await NoopSveaPage.sleep.figures(repo, coach: self))
        blocks.append(await NoopSveaPage.recovery.figures(repo, coach: self))
        if grants.allows(.vitals) { blocks.append(readinessBlock()) }
        if grants.allows(.effort) {
            let workouts = await recentWorkoutsBlock(limit: 3, days: 1)
            if !workouts.hasPrefix("Workout history: none") { blocks.append(workouts) }
        }
        if grants.allows(.journal) {
            let logs = await timelineTool(days: 1)
            if !logs.hasPrefix("Nothing logged") { blocks.append(logs) }
        }
        let plan = grants.allows(.ages) ? SveaAgesPlan.block() : ""
        if !plan.isEmpty { blocks.append(plan) }
        return blocks.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

struct NoopSveaTodayNoteWriter: View {
    let day: NoopDayRecord
    @EnvironmentObject private var coach: AICoachEngine
    @Environment(Repository.self) private var repo

    var body: some View {
        Color.clear.frame(height: 0)
            .task(id: repo.refreshSeq) {
                try? await Task.sleep(for: .seconds(6))
                while !Task.isCancelled {
                    await coach.writeTodayNoteIfDue(repo: repo, day: day)
                    try? await Task.sleep(for: .seconds(15 * 60))
                }
            }

            .onReceive(NotificationCenter.default.publisher(for: .noopLastNightClosed)) { _ in
                Task { await coach.writeTodayNoteIfDue(repo: repo, day: day) }
            }
    }
}

extension Notification.Name {
    static let noopLastNightClosed = Notification.Name("noop.lastNight.closed")
}

struct NoopSveaTodayCard: View {
    let note: SveaPageNote
    @ObservedObject private var store = SveaTodayNotes.shared
    @State private var listOpen = false

    @MainActor static func latest(coach: AICoachEngine) -> SveaPageNote? {
        guard UserDefaults.standard.bool(forKey: NoopAISwitches.companionKey), coach.proactiveLevel != .off else { return nil }
        return SveaTodayNotes.shared.notes.last
    }

    var body: some View {
        NoopSveaTodayNoteView(note: note, earlier: store.notes.count - 1, showEarlier: { listOpen = true }) { open(note) }
            .sheet(isPresented: $listOpen) {
                NoopSveaTodayNotesList(notes: store.notes.reversed()) { picked in
                    listOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { open(picked) }
                }
                .presentationDetents([.large])
                .presentationBackground(NoopHTMLColor.canvas)
                .presentationCornerRadius(32)
            }
    }

    private func open(_ note: SveaPageNote) {
        NotificationCenter.default.post(name: .noopOpenSveaNote, object: note,
                                        userInfo: ["origin": String(localized: "Today")])
    }
}

struct NoopSveaTodayNoteView: View {
    let note: SveaPageNote
    var earlier = 0
    var showEarlier: () -> Void = {}
    let open: () -> Void
    @Environment(\.noopInStack) private var inStack

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    NoopSveaLiveOrb(diameter: 20)
                    Text(note.title)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1)
                }
                NoopSveaReplyText(text: note.text, size: NoopType.footnote, ratio: 1.45, color: NoopHTMLColor.copy)
                    .lineLimit(4)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.62),
                                                 .init(color: .black.opacity(note.text.count > 170 ? 0.15 : 1), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                HStack {
                    Text(note.writtenAt.formatted(date: .omitted, time: .shortened))
                        .font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.faint)
                    if earlier > 0 {
                        Button(action: showEarlier) {
                            Text("· \(earlier) earlier today")
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: inStack ? NoopStackLook.height : nil, alignment: .topLeading)
            .background {

                if !inStack {
                    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                    shape.fill(NoopHTMLColor.card)
                        .overlay(shape.fill(LinearGradient(colors: [Color(hex: 0x5F6FD0).opacity(0.13), .clear],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(shape.strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                }
            }
            .modifier(NoopStackSurface(tint: Color(hex: 0x5F6FD0), on: inStack))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopSveaTodayNotesList: View {
    let notes: [SveaPageNote]
    let open: (SveaPageNote) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date().formatted(.dateTime.month(.wide).day()))
                        .font(NoopHTMLFont.sans(NoopType.title3, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text("Svea's notes today")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                }
                .padding(.bottom, 6)
                ForEach(notes, id: \.page) { note in
                    NoopSveaTodayNoteView(note: note) { open(note) }
                }
            }
            .padding(20)
        }
    }
}
#endif
