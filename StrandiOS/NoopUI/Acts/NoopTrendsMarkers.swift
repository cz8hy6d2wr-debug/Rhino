import SwiftUI

enum NoopMarkers {
    static let storageKey = "noop.trends.pinnedMarkers"
    static let defaults = [
        "apple-health:weight", "my-whoop:hrv", "my-whoop:rhr", "apple-health:body_fat",
        "apple-health:lean_mass", "my-whoop:vo2max_est", "my-whoop:sleep_total_min"
    ]

    static func decode(_ raw: String) -> [String] {
        let ids = raw.isEmpty ? defaults : raw.split(separator: ",").map(String.init)
        var seen = Set<String>()
        return ids.map { NoopBodySeries.canonical[$0] ?? $0 }.filter { seen.insert($0).inserted }
    }
    static func encode(_ ids: [String]) -> String { ids.isEmpty ? "none" : ids.joined(separator: ",") }
    static func descriptor(_ id: String) -> MetricDescriptor? { MetricCatalog.all.first { $0.id == id } }

    static func bodyAgeFactor(_ id: String) -> String? {
        switch id {
        case "my-whoop:rhr": "rhr"
        case "my-whoop:hrv": "hrv"
        case "my-whoop:vo2max_est": "vo2max"
        case "my-whoop:sleep_total_min": "sleep"
        case "my-whoop:steps", "my-whoop:steps_est": "steps"
        default: nil
        }
    }

    static func sourceLabel(_ d: MetricDescriptor) -> String {

        let combined = d.source == Repository.whoopSource
            && (DeviceMatch.kind(forKey: d.key) != nil || NoopMetricSheetRequest.joinedKeys.contains(d.key))
        return NoopBodySeries.measures[d.id] == nil && !combined ? d.sourceLabel : String(localized: "Every source")
    }
}

struct NoopMarkerReading {
    enum Direction { case increasing, decreasing, stabilizing }
    let latest: Double?
    let direction: Direction?

    let line: [Double]
    let trend: [Double]

    let normal: NoopMetricNormal?

    let lastMonth: [(value: Double, low: Double?, high: Double?)]

    init(_ points: [NoopMetricPoint]) {
        latest = points.last?.value
        func usual(upTo p: NoopMetricPoint) -> NoopMetricNormal? {
            let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: p.date) ?? p.date
            return NoopMetricNormal(points.filter { $0.date > cutoff && $0.date <= p.date }.map(\.value))
        }
        normal = points.last.flatMap(usual)
        lastMonth = points.suffix(30).map { p in
            let n = usual(upTo: p)
            return (p.value, n?.low, n?.high)
        }
        let recent = points.suffix(90)
        line = recent.map(\.value)
        trend = recent.indices.compactMap { i in
            let window = recent[max(recent.startIndex, i - 6)...i].map(\.value)
            return window.count >= 3 ? window.reduce(0, +) / Double(window.count) : nil
        }
        guard let last = points.last?.date, points.count >= 5 else { direction = nil; return }
        let cal = Calendar.current
        func mean(endingDaysAgo d: Int) -> Double? {
            guard let end = cal.date(byAdding: .day, value: -d, to: last),
                  let start = cal.date(byAdding: .day, value: -7, to: end) else { return nil }
            let vs = points.filter { $0.date > start && $0.date <= end }.map(\.value)
            return vs.isEmpty ? nil : vs.reduce(0, +) / Double(vs.count)
        }
        guard let now = mean(endingDaysAgo: 0), let then = mean(endingDaysAgo: 14) else { direction = nil; return }
        let vs = points.suffix(60).map(\.value)
        let m = vs.reduce(0, +) / Double(vs.count)
        let sd = (vs.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(max(1, vs.count - 1))).squareRoot()
        let move = now - then
        direction = abs(move) <= max(sd * 0.5, abs(m) * 0.003) ? .stabilizing : move > 0 ? .increasing : .decreasing
    }
}

@MainActor
final class NoopMarkerStore: ObservableObject {
    @Published private(set) var readings: [String: NoopMarkerReading] = [:]
    @Published private(set) var withData: Set<String> = []
    @Published private(set) var loaded = false

    func load(ids: [String], repo: Repository) async {
        var next: [String: NoopMarkerReading] = [:]
        for id in ids {
            guard let d = NoopMarkers.descriptor(id) else { continue }
            next[id] = NoopMarkerReading(await Self.points(d, repo: repo, days: 400))
        }
        readings = next
        loaded = true
    }

    func loadAvailability(repo: Repository) async {
        guard let all = await repo.exploreAllSeries() else { return }
        var ids = Set(all.filter { !$0.value.isEmpty }.map(\.key))

        for (alias, id) in NoopBodySeries.canonical {
            if ids.remove(alias) != nil { ids.insert(id) }
            if !ids.contains(id), let kind = NoopBodySeries.measures[id], !(await NoopBodySeries.daily(kind, repo: repo)).isEmpty {
                ids.insert(id)
            }
        }

        for key in NoopMetricSheetRequest.joinedKeys {
            let strapID = Repository.whoopSource + ":" + key
            guard NoopMarkers.descriptor(strapID) != nil else { continue }
            let copies = ids.filter { $0.hasSuffix(":" + key) || (key == "steps" && $0 == strapID + "_est") }
            guard !copies.isEmpty else { continue }
            ids.subtract(copies)
            ids.insert(strapID)
        }

        ids.remove("smart-scale:scale_standard_weight")
        withData = ids
    }

    static func points(_ d: MetricDescriptor, repo: Repository, days: Int) async -> [NoopMetricPoint] {
        let metric = NoopMetric(marker: d)
        if let kind = NoopBodySeries.measures[d.id] {
            return await NoopBodySeries.daily(kind, repo: repo).compactMap { r in
                day(r.day).map { NoopMetricPoint(date: $0, value: metric.series?.transform(r.value) ?? r.value, source: r.source) }
            }
        }

        if d.source == Repository.whoopSource, DeviceMatch.kind(forKey: d.key) != nil {
            let combined = await repo.combinedSeries(key: d.key, days: days, dropUnmatched: true)
            if !combined.points.isEmpty {
                let strap = await repo.activeDeviceBrand() ?? String(localized: "Strap")
                return combined.points.compactMap { p in
                    day(p.day).map {
                        NoopMetricPoint(date: $0, value: metric.series?.transform(p.value) ?? p.value,
                                        source: Self.readingSource(p, strap: strap), ownScale: p.ownScale)
                    }
                }
            }
        }
        let rows = await repo.exploreSeries(key: d.key, source: d.source, days: days)

        if rows.isEmpty, d.source == "my-whoop", let derived = await NoopRestRecord.derivedPoints(key: d.key, repo: repo) {
            return derived.map { NoopMetricPoint(date: $0.date, value: metric.series?.transform($0.value) ?? $0.value) }
        }
        return rows.compactMap { r in
            day(r.day).map { NoopMetricPoint(date: $0, value: metric.series?.transform(r.value) ?? r.value) }
        }
    }

    static func readingSource(_ p: Repository.CombinedPoint, strap: String) -> String {
        guard Repository.deviceGroup(p.source) != "strap" else { return strap }
        let name = NoopTrendDailyHistory.sourceLabel(p.source)
        guard let measured = p.measured else { return name }
        return String(localized: "\(name) · measured \(Int(measured.rounded()))")
    }

    private static var parsedDays: [String: Date?] = [:]
    private static func day(_ key: String) -> Date? {
        if let hit = parsedDays[key] { return hit }
        let date = NoopMetricSheet.dayFormatter.date(from: key)
        parsedDays[key] = date
        return date
    }
}

struct NoopTrendsMarkersSection: View {
    var navigation: NoopNavigation

    var tiles = false

    var bodyAgeYears: [String: Double] = [:]
    @Environment(Repository.self) private var repo
    @StateObject private var store = NoopMarkerStore()
    @AppStorage(NoopMarkers.storageKey) private var pinnedRaw = ""
    @State private var editing = false
    @State private var browsing = false

    private var pinned: [String] { NoopMarkers.decode(pinnedRaw).filter { NoopMarkers.descriptor($0) != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Markers")
                    .font(NoopHTMLFont.outfit(NoopType.title3))
                    .tracking(-0.4)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Edit") { editing = true }
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .underline()
                    .noopHitTarget()
            }
            .padding(.horizontal, 2)

            if tiles {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: NoopSpace.cardGap), GridItem(.flexible(), spacing: NoopSpace.cardGap)], spacing: NoopSpace.cardGap) {
                    ForEach(Array(pinned.enumerated()), id: \.element) { index, id in
                        if let d = NoopMarkers.descriptor(id) {
                            Button { navigation.metricSheet = NoopMetricSheetRequest(metricID: id, group: "marker") } label: {
                                NoopMarkerTile(row: NoopMarkerRow(descriptor: d, reading: store.readings[id], loaded: store.loaded,
                                                                  ageYears: NoopMarkers.bodyAgeFactor(id).flatMap { bodyAgeYears[$0] }),
                                               delay: Double(index) * 0.07)
                            }
                            .buttonStyle(NoopHTMLPressStyle())
                        }
                    }
                }
            } else {
            ForEach(pinned, id: \.self) { id in
                if let d = NoopMarkers.descriptor(id) {
                    Button { navigation.metricSheet = NoopMetricSheetRequest(metricID: id, group: "marker") } label: {
                        NoopMarkerRow(descriptor: d, reading: store.readings[id], loaded: store.loaded,
                                      ageYears: NoopMarkers.bodyAgeFactor(id).flatMap { bodyAgeYears[$0] })
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
            }
            }

            if pinned.isEmpty {
                Text("No markers pinned. Edit to choose the ones you want here.")
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .padding(.vertical, NoopSpace.s)
            }

            Button { browsing = true } label: {
                HStack(spacing: 6) {
                    Text("See all")
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                }
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                .foregroundStyle(NoopHTMLColor.copy)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
        .task(id: "\(repo.refreshSeq)|\(pinnedRaw)") { await store.load(ids: pinned, repo: repo) }
        .sheet(isPresented: $editing) {
            NoopMarkersEditSheet(pinnedRaw: $pinnedRaw, store: store)
                .environment(repo)
                .noopSheet()
        }
        .sheet(isPresented: $browsing) {
            NoopMarkersBrowseSheet(store: store)
                .environment(repo)
                .noopSheet()
        }
    }
}

struct NoopMarkerRow: View {
    let descriptor: MetricDescriptor
    let reading: NoopMarkerReading?
    let loaded: Bool

    var ageYears: Double? = nil

    private var metric: NoopMetric { NoopMetric(marker: descriptor) }
    private var tint: Color { NoopMarkerHue.of(descriptor) }

    var body: some View {
        HStack(spacing: NoopSpace.m) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Image(systemName: descriptor.icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                        .frame(width: 24, height: 24).background(tint.opacity(0.16), in: Circle())
                    Text(descriptor.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let ageYears { NoopAgeYearsTag(years: ageYears) }
                }
                HStack(spacing: 6) {
                    status
                    Text("\u{2022}").font(.system(size: 9)).foregroundStyle(NoopHTMLColor.muted)
                    Text(value.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(reading?.latest == nil ? NoopHTMLColor.muted : NoopHTMLColor.ink)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            Spacer(minLength: NoopSpace.s)

            NoopScoreTrendSpark(points: reading?.lastMonth ?? [], tint: tint)
                .frame(width: 100, height: 50)
        }
        .padding(.horizontal, NoopSpace.m)
        .padding(.vertical, 18)
        .modifier(NoopMarkerRowCard(tint: tint))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    fileprivate var value: String {
        guard let v = reading?.latest else { return "\u{2014}" }
        let unit = metric.shownUnit.noopLocalized
        return metric.format(v) + (unit.isEmpty ? "" : (unit == "%" ? "%" : " \(unit)"))
    }

    @ViewBuilder fileprivate var status: some View {
        if let v = reading?.latest, let zone = metric.zones.first(where: { $0.range.contains(v) }) {
            Text(zone.label.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(zone.color)
        } else if let v = reading?.latest, let n = reading?.normal {
            normalStatus(v, n)
        } else {
            direction
        }
    }

    private func normalStatus(_ v: Double, _ n: NoopMetricNormal) -> some View {
        let above = v > n.high, below = v < n.low
        let good: Bool? = (above || below) ? metric.higherIsBetter.map { $0 == above } : nil
        let color = good.map { $0 ? NoopHTMLColor.green : NoopHTMLColor.warm } ?? NoopHTMLColor.copy
        let word = above ? "Above normal" : below ? "Below normal" : "Normal"
        return Text(word.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(color)
    }

    @ViewBuilder private var direction: some View {
        let (word, symbol): (String, String) = {
            switch reading?.direction {
            case .increasing: ("Increasing", "arrow.up.circle.fill")
            case .decreasing: ("Decreasing", "arrow.down.circle.fill")
            case .stabilizing: ("Stabilizing", "arrow.right.circle.fill")
            case nil: (loaded ? "No trend yet" : "Loading", "xmark.circle.fill")
            }
        }()
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 14))
            Text(word.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead))
        }
        .foregroundStyle(reading?.direction == nil ? NoopHTMLColor.muted : NoopHTMLColor.copy)
    }
}

struct NoopScoreTrendRow: View {
    let descriptor: MetricDescriptor
    let reading: NoopMarkerReading?
    let loaded: Bool

    private var metric: NoopMetric { NoopMetric(marker: descriptor) }

    private var tint: Color { NoopMarkerHue.of(descriptor) }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: 8) {
                Image(systemName: descriptor.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(0.16), in: Circle())
                Text(descriptor.title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                Spacer(minLength: NoopSpace.xs)
                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.muted)
            }
            HStack(alignment: .bottom, spacing: NoopSpace.m) {
                VStack(alignment: .leading, spacing: 6) {
                    value
                    status
                }
                Spacer(minLength: 0)
                NoopScoreTrendSpark(points: reading?.lastMonth ?? [], tint: tint)
                    .frame(width: 128, height: 56)
            }
        }
        .padding(NoopSpace.m)
        .modifier(NoopMarkerRowCard(tint: tint))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var value: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(reading?.latest.map(metric.format) ?? (loaded ? "\u{2014}" : " "))
                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if reading?.latest != nil, !metric.shownUnit.isEmpty {
                Text(metric.shownUnit.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.copy)
            }
        }
    }

    private var status: some View {
        let (word, symbol, color): (String, String, Color) = {
            guard let v = reading?.latest else { return (loaded ? "No readings yet" : "Loading", "clock", NoopHTMLColor.muted) }
            if let zone = metric.zones.first(where: { $0.range.contains(v) }) {
                return (zone.label, "circle.fill", zone.color)
            }
            guard let normal = reading?.normal else { return ("Learning your range", "clock", NoopHTMLColor.muted) }
            func tone(up: Bool) -> Color {
                guard let better = metric.higherIsBetter else { return NoopHTMLColor.blueLight }
                return up == better ? NoopHTMLColor.green : NoopHTMLColor.warm
            }
            switch normal.status(v) {
            case .within: return ("Normal range", "checkmark.circle.fill", NoopHTMLColor.green)
            case .below: return ("Below normal", "arrow.down.circle.fill", tone(up: false))
            case .above: return ("Above normal", "arrow.up.circle.fill", tone(up: true))
            }
        }()
        return HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
            Text(word.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
        }
        .foregroundStyle(color)
        .lineLimit(1)
    }
}

struct NoopScoreTrendSpark: View {
    let points: [(value: Double, low: Double?, high: Double?)]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let values = points.map(\.value) + points.compactMap(\.low) + points.compactMap(\.high)
            guard points.count >= 2, let lo = values.min(), let hi = values.max() else {
                var flat = Path()
                flat.move(to: CGPoint(x: 4, y: size.height / 2)); flat.addLine(to: CGPoint(x: size.width - 4, y: size.height / 2))
                context.stroke(flat, with: .color(NoopHTMLColor.muted.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                return
            }
            let span = max(hi - lo, 0.0001)
            let inset: CGFloat = 7
            func x(_ i: Int) -> CGFloat { inset + (size.width - inset * 2) * CGFloat(i) / CGFloat(points.count - 1) }
            func y(_ v: Double) -> CGFloat { inset + (size.height - inset * 2) * (1 - CGFloat((v - lo) / span)) }

            let banded = points.indices.filter { points[$0].low != nil && points[$0].high != nil }
            if banded.count >= 2 {
                var band = Path()
                band.move(to: CGPoint(x: x(banded[0]), y: y(points[banded[0]].high!)))
                for i in banded.dropFirst() { band.addLine(to: CGPoint(x: x(i), y: y(points[i].high!))) }
                for i in banded.reversed() { band.addLine(to: CGPoint(x: x(i), y: y(points[i].low!))) }
                band.closeSubpath()
                context.fill(band, with: .color(tint.opacity(0.22)))
            }

            var line = Path()
            line.move(to: CGPoint(x: x(0), y: y(points[0].value)))
            for i in points.indices.dropFirst() { line.addLine(to: CGPoint(x: x(i), y: y(points[i].value))) }
            context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

            let end = CGPoint(x: x(points.count - 1), y: y(points[points.count - 1].value))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 9, y: end.y - 9, width: 18, height: 18)), with: .color(tint.opacity(0.25)))
            context.fill(Path(ellipseIn: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10)), with: .color(NoopHTMLColor.canvas))
            context.stroke(Path(ellipseIn: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10)), with: .color(NoopHTMLColor.ink), lineWidth: 2)
        }
        .accessibilityHidden(true)
    }
}

struct NoopMarkersEditSheet: View {
    @Binding var pinnedRaw: String
    @ObservedObject var store: NoopMarkerStore
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @State private var pinned: [String] = []
    @State private var query = ""

    private var addable: [MetricDescriptor] {
        MetricCatalog.all.filter { d in
            !pinned.contains(d.id) && store.withData.contains(d.id)
                && (query.isEmpty || d.title.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(pinned, id: \.self) { id in
                    if let d = NoopMarkers.descriptor(id) {
                        row(d, pinned: true)
                    }
                }
                .onMove { pinned.move(fromOffsets: $0, toOffset: $1) }
            } header: { header("Pinned") }

            Section {
                ForEach(addable) { d in row(d, pinned: false) }
                if addable.isEmpty {
                    Text(store.withData.isEmpty ? "Checking which measures have data\u{2026}" : "Nothing else with data to add.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .listRowBackground(NoopHTMLColor.card)
                }
            } header: { header("Add") }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))

        .noopSheetHeader(top: NoopSpace.m) {
            VStack(spacing: NoopSpace.m) {
                NoopSheetHeader(title: "Edit markers", closeLabel: "Cancel", close: { dismiss() }) {
                    NoopSheetAction(title: "Done") { pinnedRaw = NoopMarkers.encode(pinned); dismiss() }
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(NoopHTMLColor.muted)
                    TextField("Search measures", text: $query)
                        .font(NoopHTMLFont.sans(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .textInputAutocapitalization(.never)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            }
        }
        .background(NoopCanvasFill())
        .onAppear { pinned = NoopMarkers.decode(pinnedRaw).filter { NoopMarkers.descriptor($0) != nil } }
        .task { await store.loadAvailability(repo: repo) }
    }

    private func header(_ title: String) -> some View {
        Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
    }

    private func row(_ d: MetricDescriptor, pinned isPinned: Bool) -> some View {
        HStack(spacing: NoopSpace.s) {
            Button {
                withAnimation(NoopMotion.arrive) {
                    if isPinned { pinned.removeAll { $0 == d.id } } else { pinned.append(d.id) }
                }
            } label: {
                Image(systemName: isPinned ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(isPinned ? NoopHTMLColor.red : NoopHTMLColor.green)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPinned ? "Unpin \(d.title)" : "Pin \(d.title)")
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Text(NoopMarkers.sourceLabel(d).noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .frame(minHeight: 44)
        .listRowBackground(NoopHTMLColor.card)
    }
}

struct NoopMarkersBrowseSheet: View {
    @ObservedObject var store: NoopMarkerStore
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.noopAccent) private var accent
    @State private var query = ""
    @State private var open: NoopMetricSheetRequest?

    private var groups: [(String, [MetricDescriptor])] {
        let shown = MetricCatalog.all.filter {
            store.withData.contains($0.id) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
        let order = ["Health", "Body composition", "Heart", "Charge", "Rest", "Effort", "Nutrition", "Mind"]
        return Dictionary(grouping: shown, by: \.category)
            .sorted { (order.firstIndex(of: $0.key) ?? 99) < (order.firstIndex(of: $1.key) ?? 99) }
            .map { ($0.key, $0.value) }
    }

    var body: some View {

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(groups, id: \.0) { group in
                    NoopSectionLabel(MetricCatalog.categoryDisplayName(group.0))
                        .padding(.horizontal, 4)
                        .padding(.top, NoopSpace.m)
                    ForEach(group.1) { d in
                        let tint = NoopMarkerHue.of(d)
                        Button { open = NoopMetricSheetRequest(metricID: d.id, group: "marker") } label: {
                            HStack(spacing: 12) {
                                Image(systemName: d.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                                    .frame(width: 30, height: 30).background(tint.opacity(0.16), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                    Text(NoopMarkers.sourceLabel(d).noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(NoopHTMLColor.muted)
                            }
                            .padding(.horizontal, NoopSpace.m)
                            .frame(minHeight: 60)
                            .modifier(NoopMarkerRowCard(tint: tint))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityElement(children: .combine)
                    }
                }
                if groups.isEmpty {
                    Text(store.withData.isEmpty ? "Checking which measures have data\u{2026}" : "No measures match.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .frame(maxWidth: .infinity)
                        .padding(.top, NoopSpace.xl)
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.l)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .noopSheetHeader {
            NoopSheetHeader(title: "All markers") { dismiss() }
        }

        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(NoopHTMLColor.muted)
                TextField("Search measures", text: $query)
                    .font(NoopHTMLFont.sans(NoopType.subhead))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(NoopHTMLColor.muted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Clear search"))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.s)
        }
        .background(NoopCanvasFill())
        .task { await store.loadAvailability(repo: repo) }
        .sheet(item: $open) { request in
            NoopMetricSheet(metrics: request.metrics, selectedID: request.selectedID)
                .environment(repo)
                .environment(\.noopAccent, accent)
                .noopSheet()
        }
    }
}

private struct NoopMarkerTile: View {
    let row: NoopMarkerRow
    let delay: Double

    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(row.descriptor.title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .lineLimit(1)
                if let y = row.ageYears { NoopAgeYearsTag(years: y) }
            }
            Text(row.value.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3))
                .monospacedDigit()
                .foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            spark.frame(height: 34)
            row.status.font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .onAppear {
            guard drawn == 0 else { return }
            if reduceMotion { drawn = 1; return }
            withAnimation(.spring(response: 1.0, dampingFraction: 0.95).delay(delay)) { drawn = 1 }
        }
    }

    private var spark: some View {
        let line = row.reading?.line ?? []
        return GeometryReader { g in
            if line.count >= 2, let lo = line.min(), let hi = line.max() {
                let span = max(hi - lo, 0.0001)
                let path = Path { p in
                    for (i, v) in line.enumerated() {
                        let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(line.count - 1),
                                         y: g.size.height * (1 - CGFloat((v - lo) / span)) * 0.9 + 2)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                ZStack {
                    path.trimmedPath(from: 0, to: drawn)
                        .stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    if drawn > 0.98, let last = line.last {
                        let y = g.size.height * (1 - CGFloat((last - lo) / span)) * 0.9 + 2
                        Circle().fill(Color.white).frame(width: 5, height: 5).position(x: g.size.width, y: y)
                    }
                }
            } else {
                Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).frame(maxHeight: .infinity)
            }
        }
    }
}

struct NoopAgeYearsTag: View {
    let years: Double
    var body: some View {
        let off = years < 0
        Text((off ? "\u{2212}" : "+") + abs(years).formatted(.number.precision(.fractionLength(1))) + " yr")
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(off ? NoopHTMLColor.green : NoopHTMLColor.warm)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill((off ? NoopHTMLColor.green : NoopHTMLColor.warm).opacity(0.12)))
            .fixedSize()
            .accessibilityLabel(String(localized: "\(off ? "takes" : "adds") \(abs(years).formatted(.number.precision(.fractionLength(1)))) years of body age"))
    }
}

private struct NoopMarkerRowCard: ViewModifier {
    var tint: Color

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.11), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(tint.opacity(0.2), lineWidth: 0.5))
    }
}

enum NoopMarkerHue {

    private static let byKey: [String: Color] = [
        "recovery": NoopHTMLColor.green, "hrv": NoopHTMLColor.aqua, "rhr": NoopHTMLColor.blush,
        "resp_rate": NoopHTMLColor.blue, "spo2": NoopHTMLColor.red, "skin_temp": NoopHTMLColor.amber,
        "strain": NoopHTMLColor.amber, "hr_zones_all_min": NoopHTMLColor.blush, "avg_hr": NoopHTMLColor.red,
        "energy_kcal": NoopHTMLColor.warm, "steps": NoopHTMLColor.volt, "hr_zones45_min": Color(hex: 0xFF7A59),
        "strength_min": Color(hex: 0x9A86FF),
        "sleep_consistency": NoopHTMLColor.aqua, "sleep_performance": NoopHTMLColor.night,
        "sleep_total_min": NoopHTMLColor.night, "sleep_rem_min": Color(hex: 0x58C4E8),
        "sleep_deep_min": Color(hex: 0x6F7FE8), "sleep_efficiency": NoopHTMLColor.green,
        "restorative_pct": Color(hex: 0x9A86FF), "sleep_debt_min": NoopHTMLColor.blush,
        "in_bed_min": NoopHTMLColor.nightLight,
    ]

    static func of(_ d: MetricDescriptor) -> Color {
        if let c = byKey[d.key] { return c }
        let k = d.key.lowercased()
        if k.contains("hrv") { return NoopHTMLColor.aqua }
        if k.contains("resting") || k.contains("rhr") || k.contains("heart") { return NoopHTMLColor.blush }
        if k.contains("vo2") || k.contains("lean") || k.contains("muscle") { return NoopHTMLColor.green }
        if k.contains("fat") { return NoopHTMLColor.warm }
        if k.contains("weight") || k.contains("bmi") || k.contains("mass") { return NoopHTMLColor.blue }
        if k.contains("sleep") || k.contains("asleep") || k.contains("rem") || k.contains("deep") { return NoopHTMLColor.night }
        if k.contains("step") { return NoopHTMLColor.volt }
        if k.contains("resp") || k.contains("spo2") || k.contains("oxygen") { return NoopHTMLColor.aqua }
        if k.contains("temp") { return NoopHTMLColor.amber }
        switch d.category {
        case "Heart", "Mind": return NoopHTMLColor.blush
        case "Charge": return NoopHTMLColor.green
        case "Rest": return NoopHTMLColor.night
        case "Effort": return NoopHTMLColor.amber
        case "Nutrition": return NoopHTMLColor.warm
        case "Body composition": return NoopHTMLColor.blue
        default: return NoopHTMLColor.aqua
        }
    }
}
