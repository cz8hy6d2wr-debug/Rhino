#if os(iOS)
import SwiftUI
import MapKit
import WhoopStore

@MainActor
final class NoopHeatmapStore: ObservableObject {
    static let shared = NoopHeatmapStore()

    enum Sport: String, CaseIterable, Identifiable {
        case all, run, ride, walk
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All"
            case .run: "Running"
            case .ride: "Cycling"
            case .walk: "Walking"
            }
        }
        static func of(_ sport: String) -> Sport? {
            let s = sport.lowercased()
            if s.contains("run") || s.contains("jog") { return .run }
            if s.contains("cycl") || s.contains("ride") || s.contains("bik") { return .ride }
            if s.contains("walk") || s.contains("hik") { return .walk }
            return nil
        }
    }

    enum Range: String, CaseIterable, Identifiable {
        case all, year, quarter
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All time"
            case .year: "This year"
            case .quarter: "Last 90 days"
            }
        }
        func contains(_ date: Date, now: Date = Date()) -> Bool {
            switch self {
            case .all: return true
            case .year: return Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
            case .quarter: return date >= now.addingTimeInterval(-90 * 86_400)
            }
        }
    }

    struct Route: Identifiable {
        let row: WorkoutRow
        let line: [CLLocationCoordinate2D]
        let meters: Double
        var id: Int { row.startTs }
        var date: Date { Date(timeIntervalSince1970: TimeInterval(row.startTs)) }
        var sport: Sport? { Sport.of(row.sport) }

        var title: String {
            if row.source == WorkoutSource.stravaSource, let note = row.notes, note.hasPrefix("Strava · ") {
                let name = note.dropFirst("Strava · ".count).components(separatedBy: " · ").first ?? ""
                if !name.isEmpty { return name }
            }
            return WorkoutSource.displaySport(row.sport)
        }
    }

    @Published private(set) var routes: [Route] = []
    @Published private(set) var loaded = false

    private var builtSeq: Int?
    private var refreshing = false

    func filtered(_ sport: Sport, _ range: Range) -> [Route] {
        routes.filter { (sport == .all || $0.sport == sport) && range.contains($0.date) }
    }

    func refresh(repo: Repository) async {
        guard !refreshing, builtSeq != NoopWorkoutList.seq(repo) else { return }
        refreshing = true
        defer { refreshing = false }
        let seq = NoopWorkoutList.seq(repo)
        let rows = await NoopWorkoutList.rows(repo)
        let map = RouteStore.loadMap()
        let built = await Task.detached(priority: .utility) {
            rows.compactMap { row -> Route? in
                guard let stored = map[RouteStore.key(startTs: row.startTs, sport: row.sport)] else { return nil }
                let points = RouteMath.decode(stored.polyline)
                guard points.count >= 2 else { return nil }
                let thin = Self.simplify(points, toleranceM: 6)
                return Route(row: row, line: thin.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) },
                             meters: row.distanceM.flatMap { $0 > 0 ? $0 : nil } ?? stored.distanceM)
            }
            .sorted { $0.row.startTs < $1.row.startTs }
        }.value
        routes = built
        loaded = true
        builtSeq = seq
    }

    #if DEBUG

    func storeSample(repo: Repository) async {
        guard let store = await repo.storeHandle(), !UserDefaults.standard.bool(forKey: "noop.debug.heatmapSample") else { return }
        let base = CLLocationCoordinate2D(latitude: 37.9838, longitude: 23.7275)
        let loops: [(sport: String, rx: Double, ry: Double, dx: Double, dy: Double)] = [
            ("Running", 0.010, 0.007, 0, 0), ("Running", 0.006, 0.010, 0.006, 0.004),
            ("Cycling", 0.030, 0.018, -0.01, 0.01), ("Walking", 0.004, 0.003, -0.004, -0.006),
            ("Running", 0.014, 0.009, 0.012, -0.004)]
        var rows: [WorkoutRow] = []
        var routes: [(route: WorkoutRoute, startTs: Int, sport: String)] = []
        let now = Int(Date().timeIntervalSince1970)
        for n in 0..<42 {
            let loop = loops[n % loops.count]
            let start = now - (n * 5 + 1) * 86_400 + 7 * 3600
            var points: [WorkoutRoutePoint] = []
            let jitter = Double((n * 7919) % 13) * 0.00004
            for i in 0...240 {
                let t = Double(i) / 240 * 2 * .pi
                let wobble = 1 + 0.12 * sin(3 * t + Double(n % 3))
                points.append(WorkoutRoutePoint(
                    lat: base.latitude + loop.dy + loop.ry * wobble * sin(t) + jitter,
                    lon: base.longitude + loop.dx + loop.rx * wobble * cos(t) - jitter,
                    accuracyM: 5, tMs: Int64(start + i * 8) * 1000))
            }
            let line = points.map { RouteMath.LatLng($0.lat, $0.lon) }
            let meters = RouteMath.totalMeters(line)
            rows.append(WorkoutRow(startTs: start, endTs: start + 240 * 8, sport: loop.sport, source: "activity-file",
                                   durationS: Double(240 * 8), energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil,
                                   distanceM: meters, zonesJSON: nil, notes: nil, steps: nil))
            routes.append((WorkoutRoute(polyline: RouteMath.encode(line), distanceM: meters, points: points), start, loop.sport))
        }
        _ = try? await store.upsertWorkouts(rows, deviceId: "activity-file")
        RouteStore.storeAll(routes)
        UserDefaults.standard.set(true, forKey: "noop.debug.heatmapSample")
        await repo.refresh()
    }
    #endif

    nonisolated static func simplify(_ points: [RouteMath.LatLng], toleranceM: Double) -> [RouteMath.LatLng] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        let mPerLat = 111_320.0
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            let mPerLon = mPerLat * cos(points[a].lat * .pi / 180)
            let ax = points[a].lon * mPerLon, ay = points[a].lat * mPerLat
            let bx = points[b].lon * mPerLon, by = points[b].lat * mPerLat
            let dx = bx - ax, dy = by - ay, len2 = dx * dx + dy * dy
            var far = 0.0, index = a
            for i in (a + 1)..<b {
                let px = points[i].lon * mPerLon, py = points[i].lat * mPerLat
                let t = len2 > 0 ? max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / len2)) : 0
                let d = hypot(px - (ax + t * dx), py - (ay + t * dy))
                if d > far { far = d; index = i }
            }
            if far > toleranceM {
                keep[index] = true
                stack.append((a, index))
                stack.append((index, b))
            }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    static func homeRegion(_ routes: [Route]) -> MKCoordinateRegion? {
        guard !routes.isEmpty else { return nil }
        let cell = 0.22
        let groups = Dictionary(grouping: routes) { r -> String in
            guard let s = r.line.first else { return "" }
            return "\(Int((s.latitude / cell).rounded(.down)))|\(Int((s.longitude / cell).rounded(.down)))"
        }
        guard let home = groups.max(by: { $0.value.count < $1.value.count })?.value else { return nil }
        let all = home.flatMap(\.line)
        let lats = all.map(\.latitude), lons = all.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() else { return nil }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max(0.01, (maxLat - minLat) * 1.3),
                                   longitudeDelta: max(0.01, (maxLon - minLon) * 1.3)))
    }
}

struct NoopHeatLayer: MapContent {
    let routes: [NoopHeatmapStore.Route]
    var picked: Int? = nil

    var body: some MapContent {
        ForEach(routes) { r in
            MapPolyline(coordinates: r.line)
                .stroke(NoopHTMLColor.warm.opacity(0.09), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        }
        ForEach(routes) { r in
            MapPolyline(coordinates: r.line)
                .stroke(NoopHTMLColor.warm.opacity(0.5), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        if let picked, let r = routes.first(where: { $0.id == picked }) {
            MapPolyline(coordinates: r.line)
                .stroke(NoopHTMLColor.blueLight.opacity(0.35), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: r.line)
                .stroke(NoopHTMLColor.blueLight, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
        }
    }
}

enum NoopHeatText {
    static func summary(_ routes: [NoopHeatmapStore.Route]) -> (count: String, km: String, since: String?) {
        let km = routes.reduce(0) { $0 + $1.meters } / 1000
        return (routes.count == 1 ? String(localized: "1 route") : String(localized: "\(routes.count) routes"),
                km >= 100 ? String(localized: "\(Int(km.rounded())) km") : String(format: "%.1f km".noopLocalized, locale: AppLanguage.activeLocale, km),
                routes.first.map { String(localized: "since \($0.date.formatted(.dateTime.month(.wide).year()))") })
    }
}

private struct NoopMapChrome<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(NoopHTMLColor.card, in: shape)
                .overlay(shape.stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5))
        }
    }
}

struct NoopFitnessHeatmapScreen: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @ObservedObject private var store = NoopHeatmapStore.shared

    @State private var sport: NoopHeatmapStore.Sport = .all
    @State private var range: NoopHeatmapStore.Range = .all
    @State private var picked: Int?
    @State private var camera: MapCameraPosition = .automatic
    @State private var placed = false
    @State private var visibleSpan = 0.05
    @Environment(\.noopLiveBarInset) private var liveBarInset

    private var shown: [NoopHeatmapStore.Route] { store.filtered(sport, range) }
    private var pickedRoute: NoopHeatmapStore.Route? { picked.flatMap { id in shown.first { $0.id == id } } }

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                NoopHeatLayer(routes: shown, picked: picked)
            }

            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
            .mapControls { MapCompass().mapControlVisibility(.hidden) }
            .environment(\.colorScheme, .dark)
            .onMapCameraChange(frequency: .onEnd) { visibleSpan = $0.region.span.latitudeDelta }
            .onTapGesture { location in
                guard let tap = proxy.convert(location, from: .local) else { return }
                noopWithAnimation(NoopMotion.swap) { picked = nearest(to: tap) }
            }
            .opacity(store.loaded ? 1 : 0.96)
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) {

            LinearGradient(colors: [NoopHTMLColor.canvas.opacity(0.82), NoopHTMLColor.canvas.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 210)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) { topChrome }
        .overlay(alignment: .bottom) { bottomCard }
        .background(NoopCanvasFill())
        .sensoryFeedback(.selection, trigger: picked) { _, new in new != nil }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--noop-heatmap-sample") { await store.storeSample(repo: repo) }
            #endif
            await store.refresh(repo: repo)
            placeCamera(animated: false)
        }
        .onChange(of: sport) { _, _ in picked = nil; placeCamera(animated: true) }
        .onChange(of: range) { _, _ in picked = nil; placeCamera(animated: true) }
    }

    private var topChrome: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                NoopBackButton(label: "Back to Fitness") { navigation.back(or: .fitness) }
                NoopBackTitle("Your map", named: true)
                Spacer()
                Menu {
                    Picker("Period", selection: $range) {
                        ForEach(NoopHeatmapStore.Range.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(range.title.noopLocalized)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .modifier(NoopMapChrome(shape: Capsule()))
                    .noopHitTarget()
                }
                .accessibilityLabel("Period, \(range.title)")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(NoopHeatmapStore.Sport.allCases) { s in
                        NoopChip(title: s.title, isOn: sport == s) {
                            noopWithAnimation(NoopMotion.swap) { sport = s }
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, 58)
    }

    @ViewBuilder private var bottomCard: some View {
        Group {
            if let r = pickedRoute {
                Button { navigation.openSession(startTs: r.row.startTs) } label: {
                    HStack(spacing: 13) {
                        NoopSportIcon(sport: r.row.sport, size: 17, color: NoopHTMLColor.blueLight)
                            .frame(width: 44, height: 44)
                            .background(NoopHTMLColor.blueLight.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .lineLimit(1)
                            Text(r.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.copy)
                        }
                        Spacer(minLength: 8)
                        Text(String(format: "%.1f km".noopLocalized, locale: AppLanguage.activeLocale, r.meters / 1000))
                            .font(NoopHTMLFont.outfit(NoopType.title3))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .monospacedDigit()
                        NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .id(r.id)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                totals
                    .transition(.opacity)
            }
        }
        .modifier(NoopMapChrome(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
        .padding(.horizontal, NoopSpace.l)

        .padding(.bottom, 96 + liveBarInset)
        .noopAnimation(NoopMotion.swap, value: picked)
    }

    private var totals: some View {
        let s = NoopHeatText.summary(shown)
        return HStack(spacing: 14) {
            Image(systemName: "flame.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.warm)
                .frame(width: 44, height: 44)
                .background(NoopHTMLColor.warm.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                if !store.loaded {
                    Text("Reading your routes…")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                } else if shown.isEmpty {
                    Text(store.routes.isEmpty ? "No routes yet" : "Nothing here for this filter")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(store.routes.isEmpty
                         ? "Record a run, walk or ride with GPS and every one lands on this map."
                         : "Try another sport or a longer period.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 6) {
                        Text(s.count.noopLocalized)
                        Text("·").foregroundStyle(NoopHTMLColor.faint)
                        Text(s.km.noopLocalized)
                    }
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    Text((s.since.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "") + String(localized: " · tap a line to see it"))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .noopAnimation(NoopMotion.swap, value: shown.count)
    }

    private func placeCamera(animated: Bool) {
        guard let region = NoopHeatmapStore.homeRegion(shown) else { return }
        if animated, placed {
            noopWithAnimation(NoopMotion.drift) { camera = .region(region) }
        } else {
            camera = .region(region)
        }
        placed = true
        visibleSpan = region.span.latitudeDelta
    }

    private func nearest(to tap: CLLocationCoordinate2D) -> Int? {
        let threshold = visibleSpan * 111_000 * 0.035
        let mPerLon = 111_320 * cos(tap.latitude * .pi / 180)
        var best: (id: Int, d: Double)?
        for r in shown {
            for c in r.line {
                let d = hypot((c.latitude - tap.latitude) * 111_320, (c.longitude - tap.longitude) * mPerLon)
                if d < threshold, best == nil || d < best!.d { best = (r.id, d) }
            }
        }
        return best?.id
    }
}

struct NoopFitnessHeatmapCard: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @ObservedObject private var store = NoopHeatmapStore.shared

    var body: some View {
        Group {
            if store.loaded, store.routes.isEmpty {
                Text("Record a run, walk or ride with GPS and every one lands on one map, the streets you repeat glowing brightest.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                        .strokeBorder(NoopHTMLColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            } else {
                NoopOriginCard(navigation: navigation) { open in
                    Button { open(.fitnessHeatmap) } label: { preview }
                        .buttonStyle(NoopHTMLPressStyle())
                }
            }
        }
        .padding(.bottom, 22)
        .task { await store.refresh(repo: repo) }
    }

    private var preview: some View {
        let s = NoopHeatText.summary(store.routes)
        return ZStack(alignment: .bottomLeading) {
            Group {
                if let region = NoopHeatmapStore.homeRegion(store.routes) {
                    Map(initialPosition: .region(region), interactionModes: []) {
                        NoopHeatLayer(routes: store.routes)
                    }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
                    .environment(\.colorScheme, .dark)
                    .allowsHitTesting(false)
                } else {
                    NoopHTMLColor.card
                }
            }
            .frame(height: 196)
            LinearGradient(colors: [.clear, NoopHTMLColor.canvas.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.loaded ? "\(s.count) · \(s.km)" : "Reading your routes…")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                    if let since = s.since, store.loaded {
                        Text(since.prefix(1).uppercased() + since.dropFirst())
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    }
                }
                Spacer()
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.inkSoft)
            }
            .padding(16)
        }
        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .contentShape(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your map, \(s.count), \(s.km)")
        .accessibilityAddTraits(.isButton)
    }
}
#endif
