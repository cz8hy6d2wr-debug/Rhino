#if os(iOS)
import SwiftUI
import MapKit
import StrandImport

struct NoopRoutePrivacyScreen: View {
    @ObservedObject private var store = RoutePrivacyStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing: RoutePrivacy.Place?
    @State private var latest: (points: [RouteMath.LatLng], startTs: Int)?

    private let accent = NoopHTMLColor.blueLight

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                preview
                endsCard
                placesCard
                hideAllCard
                Text("Aura's own maps always show the whole route. This only changes what others see: share cards, exported files, Strava and Intervals.icu.")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader(top: 0) {
            NoopSheetHeader(title: "Route privacy") { dismiss() }
        }
        .background(NoopCanvasFill())
        .environment(\.noopAccent, .of(accent))
        .task { latest = Self.latestRoute() }
        .sheet(item: $editing) { place in
            NoopPrivacyPlaceEditor(place: place, isNew: !store.places.contains { $0.id == place.id },
                                   near: latest?.points.first)
                .noopSheet([.large])
        }
    }

    @ViewBuilder private var preview: some View {
        if let latest, latest.points.count >= 2 {
            NoopPrivacyRouteMap(points: latest.points, startTs: latest.startTs, accent: accent)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                    .strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))

                .overlay(alignment: .topLeading) { legend.padding(NoopSpace.s) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(previewLabel.noopLocalized)
        } else {
            VStack(spacing: NoopSpace.s) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 72, height: 72)
                    .background(Color.white.opacity(0.06), in: Circle())
                Text("Where your runs start and end stays yours")
                    .font(NoopHTMLFont.outfit(NoopType.title2))
                    .tracking(-0.6)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .multilineTextAlignment(.center)
                Text("Your next route with GPS shows here, as others will see it.")
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, NoopSpace.m)
        }
    }

    private var legend: some View {
        HStack(spacing: NoopSpace.s) {
            HStack(spacing: 5) {
                Capsule().fill(accent).frame(width: 14, height: 3)
                Text("Shown")
            }
            HStack(spacing: 5) {
                Capsule().fill(Color.white.opacity(0.35)).frame(width: 14, height: 3)
                Text("Hidden")
            }
        }
        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
        .foregroundStyle(NoopHTMLColor.ink)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())

        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var previewLabel: String {
        if store.hideAll { return "Your latest route, hidden completely." }
        return store.hideEnds ? String(localized: "Your latest route as others see it, with about \(Int(store.endsM)) metres hidden at the start and finish.") : String(localized: "Your latest route as others see it, with nothing hidden at the start and finish.")
    }

    private var endsCard: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopToggleRow(title: "Hide the start and finish",
                          subtitle: "A circle around where each route starts and ends, varied a little every time so the spot can't be worked out.",
                          isOn: $store.hideEnds, enabled: !store.hideAll)
            if store.hideEnds && !store.hideAll {
                HStack(spacing: NoopSpace.s) {
                    Slider(value: $store.endsM, in: RoutePrivacyStore.endsRange, step: RoutePrivacyStore.endsStep)
                        .tint(accent)
                        .accessibilityLabel("Distance hidden")
                        .accessibilityValue("about \(Int(store.endsM)) metres")
                    Text(Self.metres(store.endsM))
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .frame(minWidth: 64, alignment: .trailing)
                        .contentTransition(.numericText(value: store.endsM))
                        .noopAnimation(.snappy, value: store.endsM)
                }
                .sensoryFeedback(.selection, trigger: store.endsM)
                .transition(.opacity)
            }
        }
        .padding(NoopSpace.m)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .noopAnimation(NoopMotion.swap, value: store.hideEnds)
    }

    private var placesCard: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionLabel("Your places")
            VStack(spacing: 0) {
                ForEach(store.places) { place in
                    Button { editing = place } label: {
                        HStack(spacing: NoopSpace.s) {
                            Image(systemName: Self.symbol(for: place.name))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(accent)
                                .frame(width: 32, height: 32)
                                .background(accent.opacity(0.13), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                                    .foregroundStyle(NoopHTMLColor.ink).lineLimit(1)
                                Text("\(Self.metres(place.radiusM)) around it, anywhere on a route")
                                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.chevronDim)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NoopPlainHitStyle())
                    Divider().overlay(NoopHTMLColor.border)
                }
                Button {
                    editing = RoutePrivacy.Place(name: store.places.isEmpty ? "Home" : "", lat: 0, lon: 0, radiusM: 300)
                } label: {
                    HStack(spacing: NoopSpace.s) {
                        Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                            .frame(width: 32, height: 32)
                            .background(accent.opacity(0.13), in: Circle())
                        Text(store.places.isEmpty ? "Add a place, like home" : "Add a place")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(accent)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
                .disabled(store.hideAll)
            }
            .padding(.horizontal, NoopSpace.m)
            .padding(.vertical, 4)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
            .opacity(store.hideAll ? 0.5 : 1)
            Text("A place hides its whole circle wherever a route passes through it, not only at the start or finish.")
                .font(NoopHTMLFont.sans(NoopType.eyebrow))
                .foregroundStyle(NoopHTMLColor.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hideAllCard: some View {
        NoopToggleRow(title: "Hide all maps",
                      subtitle: "No route leaves the phone. Share cards, files, Strava and Intervals.icu get the session without its map.",
                      isOn: $store.hideAll)
            .padding(.vertical, NoopSpace.xs)
            .padding(.horizontal, NoopSpace.m)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    static func metres(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km".noopLocalized, locale: AppLanguage.activeLocale, m / 1000) : "\(Int(m)) m"
    }

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("home") { return "house.fill" }
        if n.contains("work") || n.contains("office") { return "briefcase.fill" }
        if n.contains("gym") { return "dumbbell.fill" }
        return "mappin"
    }

    private static func latestRoute() -> (points: [RouteMath.LatLng], startTs: Int)? {
        let map = RouteStore.loadMap()
        guard let key = map.keys.max(by: { (Int($0.split(separator: "|").first ?? "") ?? 0) < (Int($1.split(separator: "|").first ?? "") ?? 0) }),
              let route = map[key], let startTs = Int(key.split(separator: "|").first ?? "") else { return nil }
        let points = RouteMath.decode(route.polyline)
        return points.count >= 2 ? (points, startTs) : nil
    }
}

private struct NoopPrivacyRouteMap: View {
    let points: [RouteMath.LatLng]
    let startTs: Int
    let accent: Color
    @ObservedObject private var store = RoutePrivacyStore.shared

    var body: some View {
        let radius = store.hideEnds && !store.hideAll ? RoutePrivacy.varied(store.endsM, seed: startTs) : 0
        let keep = RoutePrivacy.visible(lats: points.map(\.lat), lons: points.map(\.lon), endsRadiusM: radius,
                                        places: store.places, hideAll: store.hideAll)
        Map(initialPosition: .automatic, interactionModes: []) {
            ForEach(Array(runs(keep).enumerated()), id: \.offset) { _, run in
                MapPolyline(coordinates: run.coords)
                    .stroke(run.shown ? accent : Color.white.opacity(0.35),
                            style: StrokeStyle(lineWidth: run.shown ? 4 : 3, lineCap: .round, lineJoin: .round,
                                               dash: run.shown ? [] : [2, 6]))
            }
            if radius > 0 {
                MapCircle(center: coord(points[0]), radius: radius)
                    .foregroundStyle(Color.white.opacity(0.10)).stroke(Color.white.opacity(0.4), lineWidth: 1)
                MapCircle(center: coord(points[points.count - 1]), radius: radius)
                    .foregroundStyle(Color.white.opacity(0.10)).stroke(Color.white.opacity(0.4), lineWidth: 1)
            }
            ForEach(store.places) { p in
                MapCircle(center: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), radius: p.radiusM)
                    .foregroundStyle(accent.opacity(0.10)).stroke(accent.opacity(0.5), lineWidth: 1)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .environment(\.colorScheme, .dark)
        .noopAnimation(NoopMotion.swap, value: radius)
    }

    private func coord(_ p: RouteMath.LatLng) -> CLLocationCoordinate2D { .init(latitude: p.lat, longitude: p.lon) }

    private func runs(_ keep: [Bool]) -> [(shown: Bool, coords: [CLLocationCoordinate2D])] {
        var out: [(shown: Bool, coords: [CLLocationCoordinate2D])] = []
        for (i, p) in points.enumerated() {
            let shown = keep[i]
            if let last = out.last, last.shown == shown {
                out[out.count - 1].coords.append(coord(p))
            } else {
                var start = [coord(p)]
                if i > 0 { start.insert(coord(points[i - 1]), at: 0) }
                out.append((shown, start))
            }
        }
        return out
    }
}

private struct NoopPrivacyPlaceEditor: View {
    @State var place: RoutePrivacy.Place
    let isNew: Bool
    let near: RouteMath.LatLng?

    @ObservedObject private var store = RoutePrivacyStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var center: CLLocationCoordinate2D?
    @FocusState private var naming: Bool

    private let accent = NoopHTMLColor.blueLight

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            ZStack {
                Map(position: $camera) {
                    if let center {
                        MapCircle(center: center, radius: place.radiusM)
                            .foregroundStyle(accent.opacity(0.14)).stroke(accent, lineWidth: 1.5)
                    }
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
                .environment(\.colorScheme, .dark)
                .onMapCameraChange(frequency: .continuous) { center = $0.region.center }
                Image(systemName: Self.pin(place.name))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.blueInk)
                    .frame(width: 34, height: 34)
                    .background(accent, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(alignment: .top) {
                Text("Move the map to put the pin on the place")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, NoopSpace.s)
                    .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                NoopSectionLabel("Name")
                TextField("Home, work, gym…", text: $place.name)
                    .font(NoopHTMLFont.sans(NoopType.subhead))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .focused($naming)
                    .submitLabel(.done)
                    .padding(.horizontal, NoopSpace.m)
                    .frame(height: 52)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                        .strokeBorder(naming ? accent.opacity(0.45) : NoopHTMLColor.border, lineWidth: 0.5))
            }

            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                NoopSectionLabel("Hidden around it")
                HStack(spacing: NoopSpace.s) {
                    Slider(value: $place.radiusM, in: 100...1000, step: 50).tint(accent)
                        .accessibilityLabel("Hidden around it")
                        .accessibilityValue("\(Int(place.radiusM)) metres")
                    Text(NoopRoutePrivacyScreen.metres(place.radiusM))
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .frame(minWidth: 64, alignment: .trailing)
                        .contentTransition(.numericText(value: place.radiusM))
                        .noopAnimation(.snappy, value: place.radiusM)
                }
                .sensoryFeedback(.selection, trigger: place.radiusM)
            }

            Spacer(minLength: 0)
            NoopActionButton(title: isNew ? "Add place" : "Save", systemImage: "checkmark",
                             enabled: center != nil && !place.name.trimmingCharacters(in: .whitespaces).isEmpty) {
                guard let center else { return }
                place.lat = center.latitude
                place.lon = center.longitude
                place.name = place.name.trimmingCharacters(in: .whitespaces)
                store.save(place)
                dismiss()
            }
            if !isNew {
                NoopActionButton(title: "Remove place", variant: .destructive, size: .medium) {
                    store.remove(place)
                    dismiss()
                }
            }
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
        .padding(.bottom, NoopSpace.l)
        .noopSheetHeader(top: 0) {
            NoopSheetHeader(title: isNew ? "New place" : place.name) { dismiss() }
        }
        .background(NoopCanvasFill())
        .environment(\.noopAccent, .of(accent))
        .onAppear {

            if !isNew {
                camera = .region(MKCoordinateRegion(center: .init(latitude: place.lat, longitude: place.lon),
                                                    latitudinalMeters: place.radiusM * 5, longitudinalMeters: place.radiusM * 5))
            } else if let near {
                camera = .region(MKCoordinateRegion(center: .init(latitude: near.lat, longitude: near.lon),
                                                    latitudinalMeters: 1500, longitudinalMeters: 1500))
            }
        }
    }

    static func pin(_ name: String) -> String { NoopRoutePrivacyScreen.symbol(for: name) }
}
#endif
