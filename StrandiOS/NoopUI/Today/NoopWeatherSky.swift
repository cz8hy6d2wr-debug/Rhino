#if os(iOS)
import SwiftUI
import simd
import StrandDesign

struct NoopWeatherSky: View {
    let now: DaySky.Now
    let light: DaySky.Light
    let land: DaySky.Land

    var depth: CGFloat = 400

    var pageTop: CGFloat = 58

    static let above: CGFloat = 160

    static func height(depth: CGFloat) -> CGFloat { above + depth + 300 }

    @State private var size: CGSize = .zero

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noopPageHidden) private var pageHidden
    @Environment(\.scenePhase) private var scenePhase

    @State private var inView = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var live: Bool { inView && !pageHidden && scenePhase == .active && !reduceMotion && !lowPower }

    private var condition: DaySky.Condition { now.condition }
    private var nightLike: Bool { light == .night || light == .blue }

    private var sun: (altitude: Double, azimuth: Double) { now.sun() }

    private var duskBands: Double {
        let a = sun.altitude
        return min(1, max(0, min((a + 9) / 3, (2 - a) / 4)))
    }

    private var moonNow: DaySky.Moon { now.moon() }

    private var facingSource: (azimuth: Double, lead: Double) {

        if rainbowOn { return ((sun.azimuth + 180).truncatingRemainder(dividingBy: 360), 0) }
        if sun.altitude > -8 { return (sun.azimuth, 20) }

        if auroraStrength > 0 { return (DaySky.magneticLatitude(lat: place.lat, lon: place.lon) >= 0 ? 0 : 180, 0) }
        if moonNow.altitude > 0 { return (moonNow.azimuth, 20) }
        return ((now.lat ?? 38) < 0 ? 0 : 180, 0)
    }

    private var window: NoopSkyWindow {
        let h = max(size.height, 1), w = max(size.width, 1)
        let zenithY = Self.above - pageTop + 14
        let horizonY = Self.above + depth * 0.95
        let perDegree = max(0.5, (horizonY - zenithY) / 90)
        let spread = max(30, Double(w / perDegree) / 2).rounded()
        let source = facingSource
        return NoopSkyWindow(facing: (source.azimuth - source.lead).rounded(), spread: spread,
                             zenith: Double(zenithY / h), horizon: Double(horizonY / h))
    }

    private var shownMoon: (moon: DaySky.Moon, point: CGPoint, clear: Double)? {
        let m = moonNow
        let p = window.point(altitude: m.altitude, azimuth: m.azimuth)
        guard m.altitude > -0.5, m.illumination > 0.02, (0.04...0.96).contains(p.x) else { return nil }
        let c = now.layers
        let clear = 1 - 0.75 * min(1, max(c.low, c.mid) * max(c.low, c.mid) + (condition == .fog ? 0.6 : 0))
        guard clear > 0.2 else { return nil }
        return (m, p, clear)
    }

    private var look: NoopSkyLook {
        let s = sun
        let alt = s.altitude.rounded(), az = s.azimuth.rounded()
        var l = NoopSkyLook.sunLight(altitude: alt)
        let win = window
        var source = win.point(altitude: alt, azimuth: az)
        let m = moonNow
        if alt < -6, m.altitude > 0 {
            let fullness = (m.illumination * 20).rounded() / 20
            l.color = Self.mix(0x8E9CBC, 0xDCE2EE, fullness)
            l.lit = 0.2 + 0.6 * fullness * min(1, (m.altitude.rounded() + 5) / 20)
            source = win.point(altitude: m.altitude.rounded(), azimuth: m.azimuth.rounded())
        }

        if condition == .snow {
            let day = 1 - darkness
            l.lit *= 1 - 0.45 * day
            l.shade = Self.mix(l.shade, 0xAEB6C2, 0.55 * day)
            l.color = Self.mix(l.color, 0xEEF1F6, 0.5 * day)
        }
        let w = (wetness * 20).rounded() / 20
        if w > 0 {
            l.lit *= 1 - 0.75 * w
            l.shade = Self.mix(l.shade, 0x1C2129, w)
            l.color = Self.mix(l.color, 0x7A838F, 0.7 * w)
        }
        return NoopSkyLook(clouds: now.layers, sun: source, zenith: win.zenith, horizon: win.horizon,
                           sunColor: l.color, shadeColor: l.shade, lit: l.lit, darkness: dark,
                           windKmh: now.windKmh ?? 8, drift: sin((now.windFrom ?? 270) * .pi / 180),
                           variant: (now.at.timeIntervalSince1970 / 1800).rounded().truncatingRemainder(dividingBy: 97) * 3.7)
    }

    var body: some View {
        ZStack {

            ZStack {
                let win = window
                LinearGradient(stops: [.init(color: palette[0], location: win.zenith),
                                       .init(color: palette[1], location: (win.zenith + win.horizon) / 2),
                                       .init(color: palette[2], location: win.horizon)], startPoint: .top, endPoint: .bottom)
                if now.hot && !nightLike { heat }
                if light == .blue { blueBand }
                sunGlow
                if rays > 0 { sunRays }
                if darkness > 0 { milkyWay; stars }
                if auroraStrength > 0 { aurora }
                if shownMoon != nil { moon }
                if land != .none { landscape }
            }
            .drawingGroup()

            if live, let shower = meteorShower {
                NoopOwnGraph {
                    NoopAnimatedTimeline(minimumInterval: 1 / 30) { timeline in
                        meteors(shower, t: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
                .frame(width: size.width, height: size.height)
            }

            if rainbowOn { rainbow }

            if size.height > 1 {
                NoopOwnGraph { NoopSkyClouds(look: look, live: live) }
                    .frame(width: size.width, height: size.height)

                    .opacity(max(0.55 + 0.3 * wetness, 0.55 + 0.45 * NoopSkyClouds.overcast(now.layers), 0.55 + 0.3 * duskBands))
            }

            if haloAround != nil { halo }

            if [.fog, .drizzle, .rain, .downpour, .storm, .snow].contains(condition) {
                NoopOwnGraph {
                    NoopAnimatedTimeline(minimumInterval: 1 / 20, paused: !live) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
                        ZStack {
                            if condition == .fog { fog(t) }
                            if [.drizzle, .rain, .downpour, .storm, .snow].contains(condition) { weather(t) }
                            if condition == .storm && live { flash(t) }
                        }
                    }
                }
                .frame(width: size.width, height: size.height)
            }

            if size.height > 1 {
                if [.drizzle, .rain, .downpour, .storm].contains(condition) {
                    NoopOwnGraph { NoopGlassDrops(now: now, live: live) }
                        .frame(width: size.width, height: size.height)
                }
                let frost = NoopGlassFrost.amount(tempC: now.tempC)
                if frost > 0 {

                    NoopGlassFrost(amount: frost)

                        .opacity(nightLike ? 1 : 0.65)
                        .frame(width: size.width, height: max(0, size.height - (Self.above - pageTop)))
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                }
            }

            if paleTop > 0 {
                LinearGradient(stops: [.init(color: .black.opacity(0.26 * paleTop), location: 0),
                                       .init(color: .black.opacity(0.18 * paleTop), location: window.horizon * 0.55),
                                       .init(color: .clear, location: window.horizon)],
                               startPoint: .top, endPoint: .bottom)
            }

            ZStack {
                Color.white.opacity(nightLike ? 0.015 : 0.035)
                grain
            }
            .drawingGroup()
        }
        .saturation(0.85)

        .mask(LinearGradient(stops: skyFade, startPoint: .top, endPoint: .bottom))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }

        .background(alignment: .top) {
            ZStack {
                (palette.first ?? .clear).saturation(0.85)
                Color.white.opacity(nightLike ? 0.015 : 0.035)
            }
            .frame(height: 800)
            .offset(y: -799)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }

        .onGeometryChange(for: Bool.self) { [pageTop, depth] proxy in
            (pageTop - Self.above) - proxy.frame(in: .global).minY < depth * 0.9
        } action: { inView = $0 }

        .visualEffect { [pageTop, depth] content, proxy in
            let rest = pageTop - Self.above
            let scrolled = rest - proxy.frame(in: .global).minY
            return content
                .offset(y: scrolled < 0 ? scrolled : scrolled * 0.5)
                .opacity(scrolled <= 0 ? 1 : max(0, 1 - Double(scrolled / max(200, depth * 1.1))))
        }
        .accessibilityHidden(true)
    }

    private var skyFade: [Gradient.Stop] {
        let h = max(size.height, 1)
        func at(_ y: CGFloat) -> CGFloat { min(1, max(0, (Self.above + y) / h)) }

        return [.init(color: .black, location: 0), .init(color: .black, location: at(depth * 0.45)),
                .init(color: .black.opacity(0.82), location: at(depth * 0.72)),
                .init(color: .black.opacity(0.5), location: at(depth * 0.98)),
                .init(color: .black.opacity(0.22), location: at(depth + 110)),
                .init(color: .black.opacity(0.07), location: at(depth + 200)),
                .init(color: .clear, location: at(depth + 280))]
    }

    static func glow(_ now: DaySky.Now) -> Color {
        NoopWeatherSky(now: now, light: now.light(), land: .none).palette[1]
    }

    private var clearSky: [UInt32] {
        let a = sun.altitude
        let low = sun.azimuth < 180 ? Self.lightSky(.dawn) : Self.lightSky(.golden)
        let mid = sun.azimuth < 180 ? Self.lightSky(.morning) : Self.lightSky(.evening)

        let dawnSide = sun.azimuth < 180
        let twilight7: [UInt32] = dawnSide ? [0x1E2450, 0x564C78, 0x946C84] : [0x172248, 0x5A4A6A, 0xA06A58]
        let twilight35: [UInt32] = dawnSide ? [0x2C3264, 0x946A88, 0xD8967C] : [0x252A52, 0xB0705A, 0xD88A4E]

        let stops: [(Double, [UInt32])] = [(-18, Self.lightSky(.night)), (-10, Self.lightSky(.blue)),
                                           (-7, twilight7), (-3.5, twilight35),
                                           (1, low), (12, mid), (35, Self.lightSky(.noon))]
        guard a > stops[0].0 else { return stops[0].1 }
        for (lo, hi) in zip(stops, stops.dropFirst()) where a <= hi.0 {
            let f = (a - lo.0) / (hi.0 - lo.0)
            return (0..<3).map { Self.mix(lo.1[$0], hi.1[$0], f) }
        }
        return stops[stops.count - 1].1
    }

    private static func lightSky(_ light: DaySky.Light) -> [UInt32] {
        switch light {
        case .dawn: [0x2B3A63, 0x76688A, 0xC98A6C]
        case .morning: [0x2E4A6E, 0x5D6F86, 0x8A7466]
        case .noon: [0x24548F, 0x41709F, 0x5F86A8]
        case .evening: [0x22264A, 0x4D3C5C, 0x86574A]
        case .golden: [0x262650, 0x75475C, 0xC27548]
        case .blue: [0x101C44, 0x1E3063, 0x34477A]
        case .night: [0x070A18, 0x0E1430, 0x182241]
        }
    }

    private var greySky: [UInt32] {
        switch light {
        case .night, .blue: [0x0D1019, 0x161B28, 0x202634]
        case .dawn, .evening, .golden: [0x2B2C3C, 0x46424F, 0x655652]
        default: [0x3E4E63, 0x5A6A7E, 0x76848F]
        }
    }

    private var cover: Double {
        switch condition {
        case .clear: 0
        case .partly: 0.3
        case .cloudy, .snow: 0.78
        case .drizzle: 0.82
        case .fog: 0.85
        case .rain: 0.9
        case .downpour, .storm: 1
        }
    }

    private var wetness: Double {
        let base: Double
        switch condition {
        case .drizzle: base = 0.3
        case .rain: base = 0.55
        case .downpour: base = 0.75
        case .storm: base = 0.9
        default: return 0
        }
        guard let perHour = now.rainPerHour, perHour > 0 else { return base }
        return min(1, max(0.2, base + 0.3 * (pow(min(1, perHour / 8), 0.6) - 0.5)))
    }

    private var dark: Double {
        let base: Double
        switch condition {
        case .drizzle: base = 0.1
        case .rain: base = 0.2
        case .downpour: base = 0.35
        case .storm: base = 0.5
        default: return 0
        }

        guard condition != .drizzle, let perHour = now.rainPerHour, perHour > 2 else { return base }
        return min(0.8, base + 0.25 * min(1, (perHour - 2) / 6))
    }

    private var palette: [Color] { paletteHex.map { Color(hex: $0) } }

    private var paletteHex: [UInt32] {
        (0..<3).map { i in
            var c = Self.mix(clearSky[i], greySky[i], cover)
            if dark > 0 { c = Self.mix(c, 0x0A0C0B, dark) }
            if !nightLike && condition == .fog { c = Self.mix(c, 0x8A9096, 0.35) }
            if !nightLike && condition == .snow { c = Self.mix(c, 0x9AA6B6, 0.3) }
            return c
        }
    }

    private var paleTop: Double {
        if !nightLike && (condition == .snow || condition == .fog) { return 1 }
        let c = paletteHex[0]
        let lum = (0.299 * Double((c >> 16) & 0xFF) + 0.587 * Double((c >> 8) & 0xFF) + 0.114 * Double(c & 0xFF)) / 255
        return min(1, max(0, (lum - 0.38) / 0.2))
    }

    private var horizon: UInt32 {
        var c = Self.mix(clearSky[2], greySky[2], cover)
        if dark > 0 { c = Self.mix(c, 0x0A0C0B, dark) }
        return c
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ f: Double) -> UInt32 {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
        func m(_ s: UInt32) -> UInt32 { UInt32((ch(a, s) + (ch(b, s) - ch(a, s)) * f).rounded()) << s }
        return m(16) | m(8) | m(0)
    }

    private var sunAt: (x: CGFloat, y: CGFloat) {
        let p = window.point(altitude: sun.altitude, azimuth: sun.azimuth)
        return (p.x, p.y)
    }

    @ViewBuilder private var sunGlow: some View {
        if sun.altitude > -1 && [.clear, .partly, .cloudy].contains(condition) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let strength = condition == .clear ? 1 : condition == .partly ? 0.75 : 0.35
                let low = light == .dawn || light == .golden
                let radius = w * (low ? 0.55 : 0.42)
                RadialGradient(stops: [.init(color: Color.white.opacity(0.5 * strength), location: 0),
                                       .init(color: sunTint.opacity(0.42 * strength), location: 0.25),
                                       .init(color: sunTint.opacity(0), location: 1)],
                               center: .center, startRadius: 0, endRadius: radius)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(x: w * sunAt.x, y: h * sunAt.y)
            }
        }
    }

    private var sunTint: Color {
        switch light {
        case .dawn: Color(hex: 0xFFB08F)
        case .morning: Color(hex: 0xFFC98A)
        case .evening: Color(hex: 0xFF9466)
        case .golden: Color(hex: 0xFF8A4C)
        default: Color(hex: 0xCFE8FF)
        }
    }

    private var rays: Double {
        let alt = sun.altitude
        guard (-1...12).contains(alt), ![.fog, .downpour, .storm, .snow].contains(condition) else { return 0 }
        let p = window.point(altitude: alt, azimuth: sun.azimuth)
        guard (0.05...0.95).contains(p.x) else { return 0 }
        let c = now.layers, broken = max(c.low, c.mid)
        guard (0.3...0.88).contains(broken), NoopSkyClouds.overcast(c) < 0.5 else { return 0 }
        let low = alt < 4 ? (alt + 1) / 5 : 1 - (alt - 4) / 8
        return max(0, low) * (1 - abs(broken - 0.6) / 0.35)
    }

    private var sunRays: some View {
        let p = window.point(altitude: sun.altitude, azimuth: sun.azimuth)
        let tint = Color(hex: NoopSkyLook.sunLight(altitude: sun.altitude.rounded()).color)
        let strength = rays
        return Canvas { context, size in
            let o = CGPoint(x: p.x * size.width, y: p.y * size.height)
            let reach = size.height * 1.1
            var soft = context
            soft.addFilter(.blur(radius: 6))
            for k in 0..<9 {
                let fk = Self.unit(Double(k) * 3.7 + 1.3)

                let angle = (200 + 140 * Double(k) / 8 + (fk - 0.5) * 9) * .pi / 180
                let spread = (1.4 + 2.6 * fk) * .pi / 180
                var wedge = Path()
                wedge.move(to: o)
                wedge.addLine(to: CGPoint(x: o.x + cos(angle - spread) * reach, y: o.y + sin(angle - spread) * reach))
                wedge.addLine(to: CGPoint(x: o.x + cos(angle + spread) * reach, y: o.y + sin(angle + spread) * reach))
                wedge.closeSubpath()
                soft.fill(wedge, with: .radialGradient(Gradient(colors: [tint.opacity((0.09 + 0.08 * fk) * strength), .clear]),
                                                       center: o, startRadius: 0, endRadius: reach))
            }
        }
        .allowsHitTesting(false)
    }

    private var blueBand: some View {
        let y = window.horizon
        return LinearGradient(stops: [.init(color: .clear, location: y - 0.22), .init(color: Color(hex: 0x8A6A9A).opacity(0.35), location: y - 0.05),
                                      .init(color: .clear, location: y + 0.08)], startPoint: .top, endPoint: .bottom)
    }

    private var heat: some View {
        let y = window.horizon
        return LinearGradient(stops: [.init(color: .clear, location: y - 0.3), .init(color: Color(hex: 0xFF9A5A).opacity(0.14), location: y - 0.04),
                                      .init(color: .clear, location: y + 0.12)], startPoint: .top, endPoint: .bottom)
    }

    private var moon: some View {
        GeometryReader { geo in
            if let shown = shownMoon {
                let w = geo.size.width, h = geo.size.height
                let m = shown.moon
                let at = CGPoint(x: w * shown.point.x, y: h * shown.point.y)

                let sp = window.point(altitude: sun.altitude, azimuth: sun.azimuth)
                let toSun = CGPoint(x: w * sp.x - at.x, y: h * sp.y - at.y)
                let day = min(1, max(0, (sun.altitude + 2) / 6))
                Rectangle().fill(.black)
                    .frame(width: 120, height: 120)
                    .colorEffect(ShaderLibrary.noopSkyMoon(
                        .float2(CGSize(width: 120, height: 120)), .float(12),
                        .float2(toSun), .float(Float(m.elongation * .pi / 180)),
                        .float(Float(shown.clear)), .float(Float(day)), .color(Color(hex: 0xEDE9DE))))

                    .opacity(shown.clear * (day > 0.5 ? 0.8 : 1) * (1 - 0.5 * pow(DaySky.eclipseShadow(at: Date()), 2)))
                    .position(at)

                let shadow = DaySky.eclipseShadow(at: Date())
                if shadow > 0.01, day < 0.5 {
                    let r: CGFloat = 12, big: CGFloat = 31
                    let d = (big + r) - 2 * r * CGFloat(shadow)
                    Circle().fill(Color(hex: 0x8A3A1C).opacity(0.55 + 0.25 * shadow))
                        .frame(width: r * 2, height: r * 2)
                        .mask(Circle().frame(width: big * 2, height: big * 2).offset(x: -d, y: d * 0.25))
                        .blendMode(.multiply)
                        .opacity(shown.clear)
                        .position(at)
                }
            }
        }
    }

    private var darkness: Double { min(1, max(0, (-sun.altitude - 4) / 10)) }

    private var starClear: Double {
        let c = now.layers
        return (1 - 0.92 * max(c.low, c.mid)) * (1 - 0.4 * c.high)
    }

    private var moonBright: Double { moonNow.altitude > 0 ? moonNow.illumination : 0 }

    private var place: (lat: Double, lon: Double) { (now.lat ?? 37.98, now.lon ?? 23.73) }

    private struct SkyStar {
        let point: CGPoint
        let radius: CGFloat
        let alpha: Double
        let color: UInt32
        let bright: Bool
    }

    private var skyStars: [SkyStar] {
        let dark = darkness, clear = starClear
        guard dark > 0, clear > 0.05 else { return [] }
        let limit = 4.5 - 1.6 * moonBright - 2.6 * (1 - dark)
        let date = Date(), at = place, win = window
        return DaySkyStars.all.compactMap { s in
            guard s.mag < limit + 0.5 else { return nil }
            let h = DaySky.horizontal(ra: s.ra, dec: s.dec, at: date, lat: at.lat, lon: at.lon)
            guard h.altitude > 1 else { return nil }
            let p = win.point(altitude: h.altitude, azimuth: h.azimuth)
            guard (-0.02...1.02).contains(p.x) else { return nil }
            let fade = min(1, limit - s.mag + 0.5)
            let haze = 0.35 + 0.65 * min(1, h.altitude / 15)
            let alpha = min(1, max(0.12, 0.95 - 0.13 * s.mag)) * fade * clear * dark * haze
            let color: UInt32 = s.bv < 0 ? 0xC4D6FF : s.bv < 0.4 ? 0xF0F3FF : s.bv < 0.9 ? 0xFFF2DC : s.bv < 1.3 ? 0xFFDDB0 : 0xFFC690
            return SkyStar(point: p, radius: CGFloat(max(0.45, 1.6 - 0.28 * s.mag)), alpha: alpha, color: color,
                           bright: s.mag < 1.3)
        }
    }

    private var stars: some View {
        let all = skyStars
        return Canvas { context, size in
            for s in all {
                let c = CGPoint(x: s.point.x * size.width, y: s.point.y * size.height)
                if s.bright {
                    let g = s.radius * 4
                    context.fill(Path(ellipseIn: CGRect(x: c.x - g, y: c.y - g, width: g * 2, height: g * 2)),
                                 with: .radialGradient(Gradient(colors: [Color(hex: s.color).opacity(s.alpha * 0.25), .clear]),
                                                       center: c, startRadius: 0, endRadius: g))
                }
                context.fill(Path(ellipseIn: CGRect(x: c.x - s.radius, y: c.y - s.radius, width: s.radius * 2, height: s.radius * 2)),
                             with: .color(Color(hex: s.color).opacity(s.alpha)))
            }
        }
    }

    @ViewBuilder private var milkyWay: some View {
        let clear = starClear
        if darkness > 0.85, moonBright < 0.3, clear > 0.6 {
            let date = Date(), at = place, win = window
            let strength = (darkness - 0.85) / 0.15 * clear * (1 - moonBright / 0.3)
            let points: [(CGPoint, Double)] = stride(from: 0.0, to: 360, by: 2).flatMap { l -> [(CGPoint, Double)] in
                let core = pow((1 + cos(l * .pi / 180)) / 2, 2)
                return [-4.0, 0, 4.0].compactMap { b in
                    let e = DaySky.equatorial(galacticL: l, b: b)
                    let h = DaySky.horizontal(ra: e.ra, dec: e.dec, at: date, lat: at.lat, lon: at.lon)
                    guard h.altitude > 0 else { return nil }
                    let haze = min(1, h.altitude / 25)
                    return (win.point(altitude: h.altitude, azimuth: h.azimuth), (0.4 + 0.6 * core) * (b == 0 ? 1 : 0.6) * haze)
                }
            }
            Canvas { context, size in
                context.addFilter(.blur(radius: 9))
                for (p, w) in points {
                    let c = CGPoint(x: p.x * size.width, y: p.y * size.height)
                    let r: CGFloat = 9 + 7 * w
                    context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                 with: .color(Color(hex: 0xC9D2EE).opacity(0.05 * w * strength)))
                }
            }
        }
    }

    private var meteorShower: DaySky.Shower? {
        guard darkness > 0.7, starClear > 0.4, let s = DaySky.shower(on: Date()) else { return nil }
        let h = DaySky.horizontal(ra: s.ra, dec: s.dec, at: Date(), lat: place.lat, lon: place.lon)
        return h.altitude > 0 ? s : nil
    }

    private func meteors(_ shower: DaySky.Shower, t: Double) -> some View {
        let h = DaySky.horizontal(ra: shower.ra, dec: shower.dec, at: Date(), lat: place.lat, lon: place.lon)
        let win = window
        let radiant = win.point(altitude: h.altitude, azimuth: h.azimuth)
        let every = max(5, 900 / shower.rate)
        let fade = starClear * (1 - 0.5 * moonBright)
        return Canvas { context, size in
            let k = floor(t / every)
            let age = t - k * every
            guard age < 0.7 else { return }
            func rnd(_ i: Double) -> Double { let x = sin(k * 12.9898 + i * 78.233) * 43_758.5453; return x - floor(x) }

            let span = win.horizon - win.zenith
            let start = CGPoint(x: (0.1 + 0.8 * rnd(1)) * size.width,
                                y: (win.zenith + span * (0.1 + 0.5 * rnd(2))) * size.height)
            let r = CGPoint(x: radiant.x * size.width, y: radiant.y * size.height)
            var dir = CGPoint(x: start.x - r.x, y: start.y - r.y)
            let len = max(1, hypot(dir.x, dir.y))
            dir = CGPoint(x: dir.x / len, y: dir.y / len)
            let travel = CGFloat(age / 0.7) * (60 + 50 * rnd(3))
            let head = CGPoint(x: start.x + dir.x * travel, y: start.y + dir.y * travel)
            let tail = CGPoint(x: head.x - dir.x * min(travel, 34), y: head.y - dir.y * min(travel, 34))
            var path = Path()
            path.move(to: tail)
            path.addLine(to: head)
            let alpha = sin(age / 0.7 * .pi) * 0.85 * fade
            context.stroke(path, with: .linearGradient(Gradient(colors: [.clear, Color.white.opacity(alpha)]),
                                                       startPoint: tail, endPoint: head), lineWidth: 1.2)
        }
        .allowsHitTesting(false)
    }

    private var rainbowOn: Bool {
        #if DEBUG
        if CommandLine.arguments.contains("--noop-rainbow") { return sun.altitude > 0 }
        #endif

        return [.drizzle, .rain].contains(condition) && (0.5...40).contains(sun.altitude)
            && NoopSkyClouds.overcast(now.layers) < 0.5
    }

    private var haloAround: (altitude: Double, azimuth: Double, strength: Double)? {
        let c = now.layers
        var veiled = c.high >= 0.35 && max(c.low, c.mid) < 0.5
        #if DEBUG
        if CommandLine.arguments.contains("--noop-halo") { veiled = true }
        #endif
        guard veiled else { return nil }
        if sun.altitude > 3 { return (sun.altitude, sun.azimuth, 1) }
        let m = moonNow
        if sun.altitude < -6, m.altitude > 3, m.illumination > 0.4 { return (m.altitude, m.azimuth, m.illumination * 0.8) }
        return nil
    }

    private var auroraStrength: Double {
        guard darkness > 0.5, starClear > 0.3, let kp = DaySky.kp else { return 0 }
        let reach = DaySky.auroraReach(kp: kp, lat: place.lat, lon: place.lon)
        return min(1, max(0, (reach + 1) / 10))
    }

    private struct RingPoint {
        let at: CGPoint
        let altitude: Double
    }

    private func ring(altitude: Double, azimuth: Double, radius: Double, steps: Int = 160) -> [RingPoint?] {
        let rad = Double.pi / 180
        func vec(_ alt: Double, _ az: Double) -> SIMD3<Double> {
            SIMD3(cos(alt * rad) * sin(az * rad), cos(alt * rad) * cos(az * rad), sin(alt * rad))
        }
        let c = vec(altitude, azimuth)
        var u = simd_cross(c, SIMD3(0, 0, 1))
        if simd_length(u) < 1e-6 { u = SIMD3(1, 0, 0) }
        u = simd_normalize(u)
        let v = simd_cross(c, u)
        let win = window
        return (0...steps).map { i in
            let t = Double(i) / Double(steps) * 2 * .pi
            let p = cos(radius * rad) * c + sin(radius * rad) * (cos(t) * u + sin(t) * v)
            let alt = asin(max(-1, min(1, p.z))) / rad
            guard alt > -0.5 else { return nil }
            return RingPoint(at: win.point(altitude: alt, azimuth: atan2(p.x, p.y) / rad), altitude: alt)
        }
    }

    private static func stroke(_ ring: [RingPoint?], in context: GraphicsContext, size: CGSize, color: Color,
                               width: CGFloat, alpha: (Double) -> Double) {
        for (a, b) in zip(ring, ring.dropFirst()) {
            guard let a, let b else { continue }
            let o = alpha((a.altitude + b.altitude) / 2)
            guard o > 0.002 else { continue }
            var path = Path()
            path.move(to: CGPoint(x: a.at.x * size.width, y: a.at.y * size.height))
            path.addLine(to: CGPoint(x: b.at.x * size.width, y: b.at.y * size.height))
            context.stroke(path, with: .color(color.opacity(o)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    private var perDegree: CGFloat { CGFloat(window.horizon - window.zenith) * size.height / 90 }

    private var rainbow: some View {
        let win = window
        let anti = win.point(altitude: -sun.altitude, azimuth: (sun.azimuth + 180).truncatingRemainder(dividingBy: 360))
        let radius = max(42 * perDegree, size.width * 0.8)
        let center = CGPoint(x: size.width * 0.12, y: anti.y * size.height)
        return Rectangle().fill(.black)
            .colorEffect(ShaderLibrary.noopSkyRainbow(.float2(center), .float(Float(radius)), .float(1),
                                                      .float(Float(win.horizon * size.height)), .float(1)))
            .allowsHitTesting(false)
    }

    private var halo: some View {
        let h = haloAround ?? (0, 0, 0)
        func r(_ radius: Double) -> [RingPoint?] { ring(altitude: h.altitude, azimuth: h.azimuth, radius: radius) }
        let red = r(21.9), gold = r(22.25), white = r(23.1)

        let out = h.altitude < 45 ? 22 / cos(h.altitude * .pi / 180) : 0
        let dogs: [(CGPoint, Double)] = out > 0 ? [-1.0, 1.0].map { side in
            (window.point(altitude: h.altitude, azimuth: h.azimuth + side * out), side)
        } : []
        let d = perDegree
        return Canvas { context, size in
            var soft = context
            soft.addFilter(.blur(radius: d * 1.4))
            Self.stroke(white, in: soft, size: size, color: Color(hex: 0xE8EEFF), width: d * 2.2) { _ in 0.13 * h.strength }
            var crisp = context
            crisp.addFilter(.blur(radius: d * 0.3))
            Self.stroke(gold, in: crisp, size: size, color: Color(hex: 0xFFE0A0), width: d * 0.5) { _ in 0.13 * h.strength }
            Self.stroke(red, in: crisp, size: size, color: Color(hex: 0xFF7A5C), width: d * 0.35) { _ in 0.17 * h.strength }
            for (p, side) in dogs where (-0.05...1.05).contains(p.x) {
                let c = CGPoint(x: p.x * size.width, y: p.y * size.height)
                var dog = context
                dog.addFilter(.blur(radius: d * 0.6))

                let tail = CGRect(x: side > 0 ? c.x : c.x - d * 9, y: c.y - d * 0.5, width: d * 9, height: d)
                dog.fill(Path(roundedRect: tail, cornerRadius: d * 0.5),
                         with: .linearGradient(Gradient(colors: side > 0 ? [.white.opacity(0.2 * h.strength), .clear]
                                                                         : [.clear, .white.opacity(0.2 * h.strength)]),
                                               startPoint: CGPoint(x: tail.minX, y: c.y), endPoint: CGPoint(x: tail.maxX, y: c.y)))

                for (k, col) in [(0.0, Color(hex: 0xFF6A4A)), (0.6, Color(hex: 0xFFD27A)), (1.2, Color.white)] {
                    let x = c.x + CGFloat(side * k) * d * 0.6
                    dog.fill(Path(ellipseIn: CGRect(x: x - d * 0.9, y: c.y - d * 1.3, width: d * 1.8, height: d * 2.6)),
                             with: .color(col.opacity(0.28 * h.strength)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var aurora: some View {
        let win = window
        return Rectangle().fill(.black)
            .colorEffect(ShaderLibrary.noopSkyAurora(.float2(size), .float(Float(win.horizon)), .float(Float(win.zenith)),
                                                     .float(Float(auroraStrength)),
                                                     .float(Float((now.at.timeIntervalSince1970 / 3600).rounded().truncatingRemainder(dividingBy: 50)))))
            .opacity(starClear)
    }

    private var landscape: some View {
        Canvas { context, size in
            let w = size.width, base = size.height * window.horizon
            let tone = { (f: Double) in Color(hex: Self.mix(horizon, 0x0A0C0B, f)) }
            func fill(_ path: Path, _ f: Double) {
                context.fill(path, with: .linearGradient(Gradient(colors: [tone(f), tone(min(1, f + 0.2))]),
                                                         startPoint: CGPoint(x: 0, y: base - 60), endPoint: CGPoint(x: 0, y: size.height)))
            }

            func ridge(_ y: CGFloat, _ height: (CGFloat) -> CGFloat) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height))
                for x in stride(from: CGFloat(0), through: w, by: 4) { p.addLine(to: CGPoint(x: x, y: y - height(x))) }
                p.addLine(to: CGPoint(x: w, y: size.height))
                p.closeSubpath()
                return p
            }
            func wave(_ x: CGFloat, _ k: CGFloat, _ phase: CGFloat) -> CGFloat { sin(x / w * .pi * 2 * k + phase) }
            var seed: UInt64 = 0x6A09E667F3BCC909
            func next() -> CGFloat {
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                return CGFloat(seed % 10_000) / 10_000
            }

            switch land {
            case .mountains:
                fill(ridge(base - 6) { x in 34 + 26 * (1 - abs(wave(x, 1.6, 0.4))) + 10 * wave(x, 5, 1) }, 0.3)
                fill(ridge(base + 12) { x in 22 + 30 * (1 - abs(wave(x, 1.1, 2))) + 6 * wave(x, 7, 2) }, 0.55)
                fill(ridge(base + 34) { x in 10 + 18 * (1 - abs(wave(x, 0.8, 4))) + 4 * wave(x, 9, 3) }, 0.8)
            case .hills:
                fill(ridge(base) { x in 18 + 12 * wave(x, 1.3, 0.8) + 5 * wave(x, 3, 2) }, 0.35)
                fill(ridge(base + 20) { x in 14 + 14 * wave(x, 0.9, 2.4) }, 0.6)
                fill(ridge(base + 40) { x in 8 + 10 * wave(x, 0.7, 4.1) }, 0.82)
            case .sea:

                fill(ridge(base) { x in max(0, 16 * (1 - x / (w * 0.35))) + 3 * wave(x, 6, 1) * max(0, 1 - x / (w * 0.35)) }, 0.35)
                fill(Path(CGRect(x: 0, y: base, width: w, height: size.height - base)), 0.5)
                let glintX = nightLike ? w * (shownMoon?.point.x ?? 0.86) : w * sunAt.x
                let glint = nightLike ? Color(hex: 0xE9E6DC) : Color.white
                let bright = nightLike ? (shownMoon.map { 0.45 * $0.moon.illumination } ?? 0) : (condition == .clear ? 0.5 : condition == .partly ? 0.35 : 0.12)
                for row in 0..<22 {
                    let y = base + 3 + CGFloat(row) * 4.5
                    let spread = 10 + CGFloat(row) * 4
                    let len = 6 + next() * 14
                    let x = glintX + (next() - 0.5) * spread * 2
                    context.fill(Path(CGRect(x: x - len / 2, y: y, width: len, height: 1)),
                                 with: .color(glint.opacity(bright * (1 - Double(row) / 24))))

                    context.fill(Path(CGRect(x: next() * w, y: y + 2, width: 20 + next() * 50, height: 0.6)),
                                 with: .color(.white.opacity(0.04)))
                }
            case .city:
                fill(ridge(base + 4) { x in 8 + 6 * wave(x, 1, 1) }, 0.35)
                for layer in 0..<2 {
                    var x: CGFloat = -10
                    let f = layer == 0 ? 0.45 : 0.78
                    let floor = base + (layer == 0 ? 6 : 26)
                    while x < w {
                        let bw = 14 + next() * 26
                        let bh = (layer == 0 ? 16 : 10) + next() * (layer == 0 ? 40 : 34)
                        fill(Path(CGRect(x: x, y: floor - bh, width: bw, height: size.height - floor + bh)), f)
                        if next() > 0.82 {
                            fill(Path(CGRect(x: x + bw / 2 - 0.75, y: floor - bh - 10, width: 1.5, height: 10)), f)
                        }

                        if layer == 1 && (nightLike || light == .golden) {
                            var wy = floor - bh + 4
                            while wy < floor + 20 {
                                var wx = x + 3
                                while wx < x + bw - 3 {
                                    if next() > 0.72 {
                                        context.fill(Path(CGRect(x: wx, y: wy, width: 1.6, height: 2)),
                                                     with: .color(Color(hex: 0xFFD59A).opacity(0.35 + Double(next()) * 0.3)))
                                    }
                                    wx += 4
                                }
                                wy += 5
                            }
                        }
                        x += bw + 1 + next() * 3
                    }
                }
            case .forest:
                fill(ridge(base - 2) { x in 20 + 12 * wave(x, 1.2, 1.5) }, 0.35)
                for layer in 0..<2 {
                    let f = layer == 0 ? 0.58 : 0.85
                    let floor = base + (layer == 0 ? 16 : 38)
                    var trees = Path()
                    var x: CGFloat = -8
                    while x < w + 8 {
                        let th = (layer == 0 ? 12 : 20) + next() * (layer == 0 ? 12 : 22)
                        let tw = th * (0.32 + next() * 0.1)
                        let ground = floor - 4 * wave(x, 1.5, CGFloat(layer))
                        trees.move(to: CGPoint(x: x - tw / 2, y: ground))
                        trees.addLine(to: CGPoint(x: x, y: ground - th))
                        trees.addLine(to: CGPoint(x: x + tw / 2, y: ground))
                        trees.closeSubpath()
                        x += tw * (0.45 + next() * 0.4)
                    }
                    trees.addRect(CGRect(x: 0, y: floor - 2, width: w, height: size.height - floor + 2))
                    fill(trees, f)
                }
            case .daily, .none:
                break
            }
        }
    }

    private func fog(_ t: Double) -> some View {
        VStack(spacing: 30) {
            ForEach(0..<3, id: \.self) { i in
                Capsule().fill(LinearGradient(colors: [.clear, Color.white.opacity(0.14 - Double(i) * 0.035), .clear],
                                              startPoint: .top, endPoint: .bottom)).frame(height: 60)
                    .offset(x: CGFloat(20 - i * 15) * sin(t / 16 + Double(i)))
            }
        }
        .padding(.top, max(0, size.height * window.horizon - 220))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func weather(_ t: Double) -> some View {
        Canvas { context, size in
            let depth = Double(size.height) * 0.6
            if condition == .snow {

                let more = Self.snowStrength(perHour: now.snowPerHour)
                let lean = now.windy ? 0.35 : 0.05
                for layer in SnowLayer.all {
                    for i in 0..<Int((Double(layer.count) * more).rounded()) {
                        let seed = i * 37 + layer.seed
                        let fx = Double((seed * 7919) % 1000) / 1000, fy = Double((seed * 104_729) % 1000) / 1000
                        let y = (fy * depth + t * layer.speed * (0.8 + fx * 0.4)).truncatingRemainder(dividingBy: depth)
                        let sway = sin(t * (0.5 + fy * 0.6) + Double(seed)) * layer.sway
                        let x = fx * Double(size.width) + sway - y * lean
                        let fade = min(1, y / 18) * (1 - y / depth)
                        let r = layer.radius * (0.75 + fy * 0.5)
                        if layer.soft {
                            context.fill(Path(ellipseIn: CGRect(x: x - r * 2, y: y - r * 2, width: r * 4, height: r * 4)),
                                         with: .color(.white.opacity(layer.alpha * 0.22 * fade)))
                        }
                        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                     with: .color(.white.opacity(layer.alpha * fade)))
                    }
                }
                return
            }

            let heavy = condition == .downpour || condition == .storm
            let fine = condition == .drizzle
            let lean = now.windy ? 0.22 : 0
            let (more, faster) = Self.rainStrength(perHour: now.rainPerHour, fine: fine, heavy: heavy)

            let wet = wetness
            if wet > 0.4 && !fine {
                let w = Double(size.width)
                for k in 0..<3 {
                    let fk = Double((k * 7919 + 13) % 1000) / 1000
                    let width = w * (0.14 + 0.12 * fk)
                    let travel = w * 1.4
                    let cx = (fk * travel + t * (now.windy ? 9 : 3)).truncatingRemainder(dividingBy: travel) - w * 0.2
                    for slice in 0..<6 {
                        let y0 = depth * (0.05 + 0.15 * Double(slice)), y1 = y0 + depth * 0.15
                        let alpha = (0.12 + 0.18 * (wet - 0.4) / 0.6) * (slice == 0 ? 0.5 : 1 - Double(slice - 1) * 0.18)
                        let x = cx - y0 * lean * 2
                        let rect = CGRect(x: x - width / 2, y: y0, width: width, height: y1 - y0 + 1)
                        context.fill(Path(rect), with: .linearGradient(
                            Gradient(colors: [.black.opacity(0), .black.opacity(alpha), .black.opacity(0)]),
                            startPoint: CGPoint(x: rect.minX, y: rect.midY), endPoint: CGPoint(x: rect.maxX, y: rect.midY)))
                    }
                }
            }
            for layer in RainLayer.all {
                let count = Int((Double(layer.count) * more).rounded())
                for i in 0..<count {
                    let seed = i * 31 + layer.seed
                    let fx = Double((seed * 7919) % 1000) / 1000, fy = Double((seed * 104_729) % 1000) / 1000
                    let speed = layer.speed * faster * (0.85 + fy * 0.3)
                    let y = (fy * depth + t * speed).truncatingRemainder(dividingBy: depth)
                    let fade = min(1, y / 24) * (1 - y / depth)
                    let x = fx * Double(size.width) - y * lean
                    let length = layer.length * (fine ? 0.6 : heavy ? 1.2 : 1) * (0.8 + fx * 0.4)
                    let head = CGPoint(x: x, y: y), tail = CGPoint(x: x + length * lean, y: y - length)
                    let alpha = layer.alpha * fade
                    var streak = Path()
                    streak.move(to: tail)
                    streak.addLine(to: head)
                    context.stroke(streak, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(alpha)]),
                                                                 startPoint: tail, endPoint: head),
                                   style: StrokeStyle(lineWidth: layer.width, lineCap: .round))
                    let r = layer.width * 0.75
                    context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 1.4, width: r * 2, height: r * 2.4)),
                                 with: .color(.white.opacity(min(1, alpha * 1.5))))
                }
            }
        }
    }

    static func rainStrength(perHour: Double?, fine: Bool, heavy: Bool) -> (count: Double, speed: Double) {
        guard let perHour, perHour > 0 else { return fine ? (0.5, 0.7) : heavy ? (1.5, 1.25) : (1, 1) }
        let f = pow(min(1, perHour / 8), 0.6)
        return (0.45 + 1.55 * f, 0.75 + 0.55 * f)
    }

    static func snowStrength(perHour: Double?) -> Double {
        guard let perHour, perHour > 0 else { return 1 }
        return 0.45 + 1.55 * pow(min(1, perHour / 3), 0.6)
    }

    private struct SnowLayer {
        let count: Int, seed: Int, speed: Double, sway: Double, radius: Double, alpha: Double, soft: Bool
        static let all = [
            SnowLayer(count: 34, seed: 4, speed: 11, sway: 5, radius: 0.8, alpha: 0.45, soft: false),
            SnowLayer(count: 20, seed: 5, speed: 18, sway: 9, radius: 1.4, alpha: 0.6, soft: false),
            SnowLayer(count: 9, seed: 6, speed: 28, sway: 15, radius: 2.2, alpha: 0.72, soft: true),
        ]
    }

    private struct RainLayer {
        let count: Int, seed: Int, speed: Double, length: Double, width: CGFloat, alpha: Double
        static let all = [
            RainLayer(count: 26, seed: 1, speed: 150, length: 7, width: 0.9, alpha: 0.22),
            RainLayer(count: 16, seed: 2, speed: 230, length: 11, width: 1.3, alpha: 0.34),
            RainLayer(count: 8, seed: 3, speed: 330, length: 17, width: 1.8, alpha: 0.5),
        ]
    }

    static func flashStrength(_ t: Double) -> Double {
        let slot = (t / 6).rounded(.down), phase = t - slot * 6
        guard unit(slot) < 0.38 else { return 0 }
        return phase < 0.12 ? 1 : phase > 0.2 && phase < 0.28 ? 0.6 : 0
    }

    @ViewBuilder private func flash(_ t: Double) -> some View {
        let slot = (t / 6).rounded(.down)
        let strength = Self.flashStrength(t)
        if strength > 0 {
            ZStack {
                LinearGradient(colors: [Color.white.opacity(0.16 * strength), .clear], startPoint: .top, endPoint: .center)
                if Self.unit(slot + 0.5) < 0.42 {
                    Canvas { context, size in Self.bolt(in: &context, size: size, seed: slot, strength: strength) }
                }
            }
        }
    }

    static func unit(_ x: Double) -> Double {
        let v = sin(x * 12.9898 + 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    static func bolt(in context: inout GraphicsContext, size: CGSize, seed: Double, strength: Double) {
        func r(_ i: Double) -> Double { unit(seed * 7.31 + i * 1.913) }
        let w = Double(size.width), h = Double(size.height)
        var x = w * (0.18 + 0.64 * r(0)), y = 0.0
        let fall = h * (0.24 + 0.12 * r(1)), steps = 14, drift = (r(2) - 0.5) * 6
        var main = Path(), branches = Path()
        main.move(to: CGPoint(x: x, y: y))
        for i in 1...steps {
            x += (r(Double(i) + 3) - 0.5) * 22 + drift
            y = fall * Double(i) / Double(steps)
            main.addLine(to: CGPoint(x: x, y: y))
            if (i == 5 || i == 9), r(Double(i) + 40) < 0.6 {
                var bx = x, by = y
                let side = r(Double(i) + 60) < 0.5 ? -1.0 : 1.0
                branches.move(to: CGPoint(x: bx, y: by))
                for j in 1...5 {
                    bx += side * (6 + 10 * r(Double(i * 10 + j) + 80))
                    by += fall / Double(steps) * (0.6 + 0.5 * r(Double(i * 10 + j) + 90))
                    branches.addLine(to: CGPoint(x: bx, y: by))
                }
            }
        }
        let round = StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round)
        for (path, scale) in [(main, 1.0), (branches, 0.55)] {
            var glow = round; glow.lineWidth = 7 * scale
            var halo = round; halo.lineWidth = 2.6 * scale
            var core = round; core.lineWidth = 1.1 * scale
            context.stroke(path, with: .color(Color(hex: 0xC9D6FF).opacity(0.12 * strength)), style: glow)
            context.stroke(path, with: .color(.white.opacity(0.45 * strength)), style: halo)
            context.stroke(path, with: .color(.white.opacity(0.95 * strength)), style: core)
        }
    }

    private var grain: some View {
        Canvas { context, size in
            var seed: UInt64 = 0x2545F4914F6CDD1D
            func next() -> CGFloat {
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                return CGFloat(seed % 10_000) / 10_000
            }
            for _ in 0..<2200 {
                let p = CGPoint(x: next() * size.width, y: next() * size.height)
                context.fill(Path(CGRect(x: p.x, y: p.y, width: 1, height: 1)),
                             with: .color(.white.opacity(0.012 + Double(next()) * 0.025)))
            }
        }
    }
}

struct NoopSkyLandRow: View {
    @AppStorage(DaySky.landKey) private var raw = DaySky.Land.none.rawValue

    var body: some View {
        let current = DaySky.Land(rawValue: raw) ?? .none
        Menu {
            Picker("Landscape", selection: $raw) {
                ForEach(DaySky.Land.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
        } label: {
            HStack(spacing: 13) {
                NoopSettingsTile(symbol: "mountain.2.fill", tint: Color(hex: 0x7FB6E0))
                NoopSettingsTitleValue(title: "Landscape", value: current.title)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopSettingsColor.secondary)
            }
            .padding(.vertical, NoopSettingsRow.verticalPadding)
            .frame(minHeight: NoopSettingsRow.minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopSettingsRowPressStyle())
    }
}
#endif
