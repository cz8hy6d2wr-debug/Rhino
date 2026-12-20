#if os(iOS)
import SwiftUI

struct NoopWeatherPlaceSheet: View {
    let title: String
    let intro: String
    let onClose: () -> Void

    let onChange: () async -> Void

    var startsOn: DayWeather.Source? = nil

    @State private var source = DayWeather.source
    @State private var cityQuery = ""

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text(intro.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            NoopTabs(options: [("Off", DayWeather.Source.off), ("City", .city), ("Near me", .location)], selection: $source)
            switch source {
            case .off:
                EmptyView()
            case .location:
                Text("Your location, rounded to about 10 km. Nothing more precise leaves the phone.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            case .city:
                if let place = DayWeather.place, !place.name.isEmpty, cityQuery.isEmpty {
                    Label(place.name, systemImage: "mappin.and.ellipse")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                }

                NoopCitySearch(query: $cityQuery) { c in
                    guard let lat = c.lat, let lon = c.lon else { return }
                    DayWeather.place = DayWeather.Place(name: c.name, lat: lat, lon: lon)
                    DayWeather.source = .city
                    cityQuery = ""
                    Task { await changed() }
                }
            }
            Spacer()
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
        .onChange(of: source) { _, new in

            guard new != .city else { return }
            if DayWeather.source != new { DayWeather.place = nil }
            DayWeather.source = new
            Task { await changed() }
        }
        .onAppear { if let startsOn, DayWeather.source == .off { source = startsOn } }
        .noopSheetHeader { NoopSheetHeader(title: title) { onClose() } }

        .background {
            TimelineView(.everyMinute) { ctx in
                NoopJetLagSky(zone: .current, date: ctx.date, showsBody: false).overlay(Color.black.opacity(0.42))
            }
            .ignoresSafeArea()
        }
        .noopSheet()
    }

    private func changed() async {
        await onChange()
        _ = await DaySky.refresh()
        NotificationCenter.default.post(name: .noopWeatherPlaceChanged, object: nil)
    }
}

extension Notification.Name {
    static let noopWeatherPlaceChanged = Notification.Name("noop.weather.place.changed")
}

struct NoopWeatherPlaceCard: View {
    static let answeredKey = "noop.weather.placeAsked"

    static var isDue: Bool {
        DaySky.enabled && DayWeather.source == .off && !UserDefaults.standard.bool(forKey: answeredKey)
    }

    static func answer() { UserDefaults.standard.set(true, forKey: answeredKey) }

    let onPick: () -> Void
    let onLater: () -> Void

    var body: some View {
        NoopNoticeCard(tint: Color(hex: 0x7FB6E0), title: "See your weather on Today",
                       message: "Pick your city and the sky behind your rings shows its real weather: sun, rain, snow and stars. Only the city goes to Open-Meteo.",
                       decline: "Not now", accept: "Pick a city",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           Self.answer()
                           onLater()
                       },
                       onAccept: onPick,
                       onOpen: onPick) {
            Image(systemName: "cloud.sun.fill").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopWeatherPlaceRow: View {
    @State private var open = false
    @State private var value = Self.current

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 13) {
                NoopSettingsTile(symbol: "mappin.and.ellipse", tint: Color(hex: 0x7FB6E0))
                NoopSettingsTitleValue(title: "Place", value: value)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopSettingsColor.secondary)
            }
            .padding(.vertical, NoopSettingsRow.verticalPadding)
            .frame(minHeight: NoopSettingsRow.minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopSettingsRowPressStyle())
        .sheet(isPresented: $open, onDismiss: { value = Self.current }) {
            NoopWeatherPlaceSheet(
                title: "Weather place",
                intro: "Where the weather sky and Water's hot days read the weather. Open-Meteo gets only this place.",
                onClose: { open = false },
                onChange: { value = Self.current })
        }
    }

    private static var current: String {
        switch DayWeather.source {
        case .off: String(localized: "Off")
        case .location: String(localized: "Near me")
        case .city: DayWeather.place?.name ?? String(localized: "Off")
        }
    }
}
#endif
