#if os(iOS)
import Foundation
import WhoopStore

struct NoopYouRecord: Equatable {

    var usualOnsetHour: Double?
    var usualWakeHour: Double?

    var windowNights = 0
    var needMin: Double = 0
    var needNights = 0
    var loaded = false

    static let windowSpan = 30

    static func build(days: [DailyMetric], sessions: [CachedSleepSession],
                      calendar: Calendar = .current) -> NoopYouRecord {
        var record = NoopYouRecord()
        let recent = sessions.sorted { $0.endTs > $1.endTs }.prefix(windowSpan)
        func hour(_ ts: Int) -> Double {
            let d = Date(timeIntervalSince1970: TimeInterval(ts))
            let c = calendar.dateComponents([.hour, .minute], from: d)
            return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        }
        func circularMean(_ hours: [Double]) -> Double? {
            guard !hours.isEmpty else { return nil }
            let angles = hours.map { $0 / 24 * 2 * .pi }
            let x = angles.map(cos).reduce(0, +), y = angles.map(sin).reduce(0, +)
            guard abs(x) + abs(y) > 1e-9 else { return nil }
            var mean = atan2(y, x) / (2 * .pi) * 24
            if mean < 0 { mean += 24 }
            return mean
        }
        record.usualOnsetHour = circularMean(recent.map { hour($0.effectiveStartTs) })
        record.usualWakeHour = circularMean(recent.map { hour($0.endTs) })
        record.windowNights = recent.count
        record.needMin = SleepModel.debtNeedMin(days: days)
        record.needNights = days.filter { ($0.totalSleepMin ?? 0) > 0 }.count
        record.loaded = true
        return record
    }

    static func clock(_ hour: Double) -> String {
        let minutes = Int((hour * 60).rounded()) % (24 * 60)
        var c = DateComponents(); c.hour = minutes / 60; c.minute = minutes % 60
        let date = Calendar.current.date(from: c) ?? Date()
        return AppClock.hourMinuteFormatter().string(from: date)
    }

    static func initials(_ name: String?) -> String? {
        guard let words = name?.split(whereSeparator: \.isWhitespace), let first = words.first?.first else {
            return nil
        }
        guard words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
        return (String(first) + String(last)).uppercased()
    }
}

@MainActor
final class NoopYouStore: ObservableObject {
    @Published private(set) var record = NoopYouRecord()

    func load(from repo: Repository) async {
        guard repo.loaded else { return }
        let sessions = await repo.allSleepSessions()
        record = NoopYouRecord.build(days: repo.days, sessions: sessions.isEmpty ? repo.sleeps : sessions)
    }
}
#endif

#if os(iOS)
import SwiftUI

extension EnvironmentValues {

    @Entry var noopCompactRows = false
}

struct NoopRowTitle: View {
    let text: String
    @Environment(\.noopCompactRows) private var compact

    var body: some View {
        Text(text.noopLocalized)
            .font(.body)
            .foregroundStyle(.white)
    }
}

struct NoopSettingsTitleValue: View {
    let title: String
    var value: String? = nil

    var body: some View {
        if let value {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    NoopRowTitle(text: title)
                    Spacer(minLength: 8)
                    valueText(value)
                }
                VStack(alignment: .leading, spacing: 2) {
                    NoopRowTitle(text: title)
                    valueText(value)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            NoopRowTitle(text: title)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func valueText(_ value: String) -> some View {
        Text(value.noopLocalized).font(.body).foregroundStyle(NoopSettingsColor.secondary)
    }
}

struct NoopRowInfo: View {
    let title: String
    let text: String
    @Environment(\.noopSettingsSurface) private var settingsSurface
    @State private var showing = false

    var body: some View {
        if settingsSurface && !text.isEmpty {
            Button { showing = true } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(NoopSettingsColor.secondary)
                    .frame(width: 30, height: 22)
                    .contentShape(Rectangle().inset(by: -11))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("About \(title)")
            .popover(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title.noopLocalized).font(.body.weight(.semibold)).foregroundStyle(.white)
                    Text(text.noopLocalized).font(.subheadline).foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(width: 280, alignment: .leading)
                .presentationCompactAdaptation(.popover)
            }
        }
    }
}

struct NoopRowDetail: View {
    let text: String
    @Environment(\.noopCompactRows) private var compact
    @Environment(\.noopSettingsSurface) private var settingsSurface

    var body: some View {
        if !compact && !settingsSurface {
            Text(text.noopLocalized)
                .font(.subheadline)
                .foregroundStyle(NoopSettingsColor.secondary)
                .lineSpacing(2)
        }
    }
}

struct NoopLaterChip: View {
    var body: some View {
        Text("Later")
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .noopCapsTracking(0.95)
            .textCase(.uppercase)
            .foregroundStyle(Color(hex: 0x7F8A85))
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5))
    }
}
#endif

#if os(iOS)

struct NoopHistoryRecord {
    enum Kind { case session, sleep, log }
    struct Entry {
        let kind: Kind
        let date: Date
        let name: String
        let detail: String
        let value: String
        let sport: String?
    }
    struct Day { let label: String; let entries: [Entry] }

    var days: [Day] = []
    var monthName = ""
    var monthSessions = 0
    var monthMovingMin = 0
    var monthStrain: Double?
    var loaded = false

    static let span = 60

    static func logged(_ question: String) -> String {
        let said: [String: String] = [
            "Did you drink any alcohol?": "Alcohol",
            "Did you have caffeine late in the day?": "Caffeine late in the day",
            "Did you view a screen in bed?": "A screen in bed",
            "Did you eat close to bedtime?": "Ate close to bedtime",
            "Did you feel stressed?": "Felt stressed",
            "Did you use a sauna?": "Sauna",
            "Did you share your bed?": "Shared the bed",
            "Did you feel sick or ill?": "Felt sick or ill",
            "Did you take magnesium?": "Magnesium",
            "Did you read before bed?": "Read before bed",
            "Coffee after 2pm": String(localized: "Coffee after \("14:00".noopClock)"),
        ]
        return said[question.trimmingCharacters(in: .whitespacesAndNewlines)] ?? question
    }

    static func build(sleeps: [CachedSleepSession], workouts: [WorkoutRow], journal: [JournalEntry],
                      needMin: Double, now: Date = Date(), calendar: Calendar = .current) -> NoopHistoryRecord {
        let clock = AppClock.hourMinuteFormatter()
        let cutoff = calendar.date(byAdding: .day, value: -span, to: calendar.startOfDay(for: now)) ?? now
        var entries: [Entry] = []

        for s in sleeps {
            let end = Date(timeIntervalSince1970: TimeInterval(s.endTs))
            guard end >= cutoff else { continue }
            let start = Date(timeIntervalSince1970: TimeInterval(s.effectiveStartTs))
            let asleep = SleepNightDecode.decodedAsleepMinutes(s.stagesJSON, effectiveStartTs: s.effectiveStartTs)
            guard asleep > 0 else { continue }

            let segments = SleepNightDecode.decodeSegments(s.stagesJSON, sessionStart: s.effectiveStartTs)?.intervals
            let bed = segments.flatMap { $0.count >= 2 ? NoopRestRecord.Bed(segments: $0, start: start, end: end) : nil }
            let diff = asleep - needMin
            let delta = needMin > 0
                ? (diff >= 0 ? String(localized: " · \(NoopRestRecord.duration(abs(diff))) over your need") : String(localized: " · \(NoopRestRecord.duration(abs(diff))) short of your need")) : ""
            entries.append(.init(kind: .sleep, date: end,
                                 name: String(localized: "Slept \(NoopRestRecord.duration(asleep))"),
                                 detail: "\(clock.string(from: bed?.fellAsleep ?? start)) \u{2192} \(clock.string(from: bed?.finalWake ?? end))\(delta)",
                                 value: "", sport: nil))
        }
        for w in workouts {
            let start = Date(timeIntervalSince1970: TimeInterval(w.startTs))
            guard start >= cutoff else { continue }
            let minutes = Int(((w.durationS ?? Double(w.endTs - w.startTs)) / 60).rounded())
            var detail = String(localized: "\(clock.string(from: start)) \u{00B7} \(minutes) min")
            if let avg = w.avgHr { detail += String(localized: " \u{00B7} avg \(avg) bpm") }
            entries.append(.init(kind: .session, date: start, name: WorkoutSource.displaySport(w.sport),
                                 detail: detail, value: w.strain.map { String(localized: "strain \(noopStrainShort($0))") } ?? "",
                                 sport: w.sport))
        }
        let dayParser = DateFormatter()
        dayParser.locale = Locale(identifier: "en_US_POSIX"); dayParser.dateFormat = "yyyy-MM-dd"

        for (key, group) in Dictionary(grouping: journal.filter { $0.answeredYes }, by: { "\($0.day)|\(Self.logged($0.question))" }) {
            guard let first = group.first, let date = dayParser.date(from: first.day), date >= cutoff else { continue }
            _ = key
            entries.append(.init(kind: .log, date: date.addingTimeInterval(12 * 3600), name: Self.logged(first.question),
                                 detail: first.notes ?? "", value: Set(group.map(\.question)).count == 1 && group.count > 1 ? "\u{00D7}\(group.count)" : "",
                                 sport: nil))
        }

        let long = DateFormatter(); long.setLocalizedDateFormatFromTemplate("EEEE d MMMM")
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        var record = NoopHistoryRecord()
        record.days = grouped.keys.sorted(by: >).map { day in
            let label = calendar.isDateInToday(day) ? "Today" : calendar.isDateInYesterday(day) ? "Yesterday" : long.string(from: day)
            return Day(label: label, entries: grouped[day]!.sorted { $0.date > $1.date })
        }
        let month = DateFormatter(); month.setLocalizedDateFormatFromTemplate("MMMM")
        record.monthName = month.string(from: now)
        let thisMonth = workouts.filter {
            calendar.isDate(Date(timeIntervalSince1970: TimeInterval($0.startTs)), equalTo: now, toGranularity: .month)
        }
        record.monthSessions = thisMonth.count
        record.monthMovingMin = Int(thisMonth.reduce(0.0) { $0 + ($1.durationS ?? Double($1.endTs - $1.startTs)) } / 60)

        let strains = thisMonth.compactMap(\.strain)
        record.monthStrain = strains.isEmpty ? nil : strains.reduce(0, +) / Double(strains.count)
        record.loaded = true
        return record
    }
}

@MainActor
final class NoopHistoryStore: ObservableObject {
    @Published private(set) var record = NoopHistoryRecord()

    func load(from repo: Repository) async {
        guard repo.loaded else { return }
        let workouts = await repo.workoutRows(days: NoopHistoryRecord.span + 1)
        let journal = await repo.journalEntries(days: NoopHistoryRecord.span + 1)
        record = NoopHistoryRecord.build(sleeps: repo.sleeps, workouts: workouts, journal: journal,
                                         needMin: SleepModel.debtNeedMin(days: repo.days))
    }
}
#endif

#if os(iOS)
import StrandAnalytics

enum NoopZoneSource: Equatable {

    case custom(maximumIsManual: Bool)

    case manualMax

    case estimated

    case unconfirmed

    @MainActor static func current(_ profile: ProfileStore) -> NoopZoneSource {
        if profile.hrMaxOverride > 0 {
            return profile.hasCustomHRZones ? .custom(maximumIsManual: true) : .manualMax
        }

        guard UserDefaults.standard.bool(forKey: "noop.energy.profileConfirmed") else { return .unconfirmed }
        return profile.hasCustomHRZones ? .custom(maximumIsManual: false) : .estimated
    }

    var trusted: Bool { self != .unconfirmed }

    var tag: String? {
        switch self {
        case .custom(let maximumIsManual): maximumIsManual ? "set by you" : "custom zones; estimated max"
        case .manualMax: "set by you"
        case .estimated: String(localized: "estimated")
        case .unconfirmed: nil
        }
    }

    static func name(_ number: Int) -> String { String(localized: "Zone \(number)") }
}
#endif
