#if os(iOS)
import SwiftUI
import StrandAnalytics
import WhoopStore

@MainActor
final class NoopBestEffortsStore: ObservableObject {
    static let shared = NoopBestEffortsStore()

    struct Entry: Identifiable, Equatable {
        let family: BestEfforts.Family
        let distance: BestEfforts.Distance
        let seconds: Double
        let sessionStart: Int
        let sport: String
        var id: String { "\(family.rawValue)|\(distance.name)|\(sessionStart)" }
        var date: Date { Date(timeIntervalSince1970: TimeInterval(sessionStart)) }
    }

    struct Longest: Equatable {
        let meters: Double
        let sessionStart: Int
    }

    @Published private(set) var ranked: [String: [Entry]] = [:]
    @Published private(set) var longest: [BestEfforts.Family: Longest] = [:]
    @Published private(set) var loaded = false

    private var cache: [String: (efforts: [BestEfforts.Effort], meters: Double)] = [:]
    private var refreshing = false

    private var builtSeq: Int?

    static func key(_ family: BestEfforts.Family, _ distance: BestEfforts.Distance) -> String {
        "\(family.rawValue)|\(distance.meters)"
    }

    func top(_ family: BestEfforts.Family, _ distance: BestEfforts.Distance) -> [Entry] {
        ranked[Self.key(family, distance)] ?? []
    }

    func efforts(sessionStart: Int, sport: String) -> [(entry: Entry, rank: Int)] {
        guard let family = BestEfforts.Family.of(sport: sport) else { return [] }
        return family.distances.compactMap { d in
            let list = top(family, d)
            guard let i = list.firstIndex(where: { $0.sessionStart == sessionStart }) else { return nil }
            return (list[i], i + 1)
        }
    }

    func refresh(repo: Repository) async {
        guard !refreshing, builtSeq != NoopWorkoutList.seq(repo) else { return }
        refreshing = true
        defer { refreshing = false }
        let seq = NoopWorkoutList.seq(repo)
        let rows = await NoopWorkoutList.rows(repo).filter { BestEfforts.Family.of(sport: $0.sport) != nil }
        var jobs: [(key: String, row: WorkoutRow, track: [BestEfforts.Fix])] = []
        for row in rows {
            guard let points = RouteStore.loadWithPoints(startTs: row.startTs, sport: row.sport)?.points,
                  points.count >= 2 else { continue }
            let key = "\(row.startTs)|\(row.sport)|\(points.count)"
            if cache[key] != nil { continue }
            jobs.append((key, row, points.map { BestEfforts.Fix(t: Double($0.tMs) / 1000, lat: $0.lat, lon: $0.lon) }))
        }
        let computed = await Task.detached(priority: .utility) {
            jobs.map { job -> (String, [BestEfforts.Effort], Double) in
                let family = BestEfforts.Family.of(sport: job.row.sport)!
                return (job.key, BestEfforts.efforts(job.track, family: family),
                        BestEfforts.distance(job.track, family: family))
            }
        }.value
        for (key, efforts, meters) in computed { cache[key] = (efforts, meters) }

        var byDistance: [String: [Entry]] = [:]
        var far: [BestEfforts.Family: Longest] = [:]
        for row in rows {
            guard let family = BestEfforts.Family.of(sport: row.sport),
                  let hit = cache.first(where: { $0.key.hasPrefix("\(row.startTs)|\(row.sport)|") })?.value else { continue }
            for e in hit.efforts {
                byDistance[Self.key(family, e.distance), default: []].append(
                    Entry(family: family, distance: e.distance, seconds: e.seconds, sessionStart: row.startTs, sport: row.sport))
            }

            let meters = row.distanceM.flatMap { $0 > 0 ? $0 : nil } ?? hit.meters
            if meters > (far[family]?.meters ?? 0) { far[family] = Longest(meters: meters, sessionStart: row.startTs) }
        }
        ranked = byDistance.mapValues { $0.sorted { $0.seconds < $1.seconds } }
        longest = far
        loaded = true
        builtSeq = seq
    }
}

enum NoopEffortText {
    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func pace(_ seconds: Double, meters: Double, family: BestEfforts.Family) -> String {
        switch family {
        case .run:
            let perKm = seconds / (meters / 1000)
            return clock(perKm) + " /km"
        case .ride:
            return String(format: "%.1f km/h".noopLocalized, locale: AppLanguage.activeLocale, meters / seconds * 3.6)
        }
    }

    static func distance(_ meters: Double) -> String {
        meters >= 10_000 ? String(format: "%.1f km".noopLocalized, locale: AppLanguage.activeLocale, meters / 1000) : String(format: "%.2f km".noopLocalized, locale: AppLanguage.activeLocale, meters / 1000)
    }
}

struct NoopEffortMedal: View {
    let rank: Int

    static func color(_ rank: Int) -> Color {
        switch rank {
        case 1: NoopHTMLColor.gold
        case 2: NoopHTMLColor.inkSoft
        default: NoopHTMLColor.amber
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(Self.color(rank).opacity(0.16))
            Image(systemName: rank == 1 ? "trophy.fill" : "medal.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Self.color(rank))
        }
        .frame(width: 34, height: 34)
        .accessibilityLabel(rank == 1 ? "Personal record" : rank == 2 ? "Second best" : "Third best")
    }
}

struct NoopSessionBestEfforts: View {
    let row: WorkoutRow
    @Environment(Repository.self) private var repo
    @ObservedObject private var store = NoopBestEffortsStore.shared

    var body: some View {
        let efforts = store.efforts(sessionStart: row.startTs, sport: row.sport)

        VStack(spacing: 0) {
            if !efforts.isEmpty, let family = BestEfforts.Family.of(sport: row.sport) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "stopwatch.fill").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.copy)
                        Text("Best efforts").font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.copy)
                        Spacer()
                        let prs = efforts.filter { $0.rank == 1 }.count
                        if prs > 0 {
                            Text(prs == 1 ? String(localized: "1 record") : String(localized: "\(prs) records"))
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.gold)
                                .padding(.horizontal, 9).frame(minHeight: 24)
                                .background(NoopHTMLColor.gold.opacity(0.14), in: Capsule())
                        }
                    }
                    VStack(spacing: 10) {
                        ForEach(efforts, id: \.entry.id) { item in
                            HStack(spacing: 12) {
                                if item.rank <= 3 {
                                    NoopEffortMedal(rank: item.rank)
                                } else {
                                    Color.clear.frame(width: 34, height: 34)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.entry.distance.name.noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                        .foregroundStyle(NoopHTMLColor.ink)
                                    Text(rankLine(item.rank))
                                        .font(NoopHTMLFont.sans(NoopType.caption))
                                        .foregroundStyle(item.rank <= 3 ? NoopEffortMedal.color(item.rank) : NoopHTMLColor.faint)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(NoopEffortText.clock(item.entry.seconds))
                                        .font(NoopHTMLFont.outfit(NoopType.title3))
                                        .foregroundStyle(NoopHTMLColor.ink)
                                        .monospacedDigit()
                                    Text(NoopEffortText.pace(item.entry.seconds, meters: item.entry.distance.meters, family: family))
                                        .font(NoopHTMLFont.sans(NoopType.caption))
                                        .foregroundStyle(NoopHTMLColor.copy)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                .transition(.opacity)
            }
        }
        .task(id: row.startTs) {
            await store.refresh(repo: repo)
            feelRecord()
        }
    }

    private static let feltKey = "noop.haptics.recordsFelt"

    private func feelRecord() {
        guard Date().timeIntervalSince1970 - Double(row.startTs) < 3 * 86_400,
              store.efforts(sessionStart: row.startTs, sport: row.sport).contains(where: { $0.rank == 1 }) else { return }
        var felt = UserDefaults.standard.array(forKey: Self.feltKey) as? [Int] ?? []
        guard !felt.contains(row.startTs) else { return }
        felt = Array((felt + [row.startTs]).suffix(30))
        UserDefaults.standard.set(felt, forKey: Self.feltKey)
        NoopHaptics.play(.newBest)
    }

    private func rankLine(_ rank: Int) -> String {
        switch rank {
        case 1: "Personal record"
        case 2: "Second fastest ever"
        case 3: "Third fastest ever"
        default: String(localized: "\(rank)th fastest")
        }
    }
}

struct NoopFitnessBestEffortsSection: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @ObservedObject private var store = NoopBestEffortsStore.shared
    @State private var family: BestEfforts.Family = .run

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(BestEfforts.Family.allCases, id: \.self) { f in
                    NoopChip(title: f == .run ? "Running" : "Cycling", isOn: family == f) {
                        noopWithAnimation(NoopMotion.swap) { family = f }
                    }
                }
            }
            let records = family.distances.compactMap { d in store.top(family, d).first }
            let predictions = family == .run ? NoopRacePredictionsData.rows(store) : []
            let predicting = predictions.contains { $0.prediction.seconds != nil }
            if records.isEmpty {
                Text(store.loaded
                     ? (family == .run ? "Record a run with GPS and your fastest 1 km, 5 km and more appear here."
                                       : "Record a ride with GPS and your fastest 10 km, 40 km and more appear here.")
                     : "Reading your routes…")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                        .strokeBorder(NoopHTMLColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            } else {
                VStack(spacing: 0) {
                    ForEach(records) { r in
                        recordRow(title: r.distance.name, value: NoopEffortText.clock(r.seconds),
                                  detail: NoopEffortText.pace(r.seconds, meters: r.distance.meters, family: family),
                                  date: r.date) { navigation.openSession(startTs: r.sessionStart) }
                        Divider().overlay(NoopHTMLColor.border)
                    }
                    if let far = store.longest[family] {
                        recordRow(title: family == .run ? "Longest run" : "Longest ride", value: NoopEffortText.distance(far.meters),
                                  detail: nil, date: Date(timeIntervalSince1970: TimeInterval(far.sessionStart))) {
                            navigation.openSession(startTs: far.sessionStart)
                        }
                    }
                }
                .padding(.horizontal, NoopSpace.cardPadding)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                .transition(.opacity)
            }
            if predicting { NoopRacePredictionsCard(rows: predictions).transition(.opacity) }
        }
        .padding(.bottom, 22)
        .task { await store.refresh(repo: repo) }
    }

    private func recordRow(title: String, value: String, detail: String?, date: Date, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                NoopEffortMedal(rank: 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(date.formatted(.dateTime.day().month(.abbreviated).year()))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                    if let detail {
                        Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                    }
                }
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}
#endif
