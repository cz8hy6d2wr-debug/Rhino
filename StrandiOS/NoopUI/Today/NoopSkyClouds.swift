#if os(iOS)
import SwiftUI
import StrandDesign

struct NoopSkyWindow: Equatable {
    var facing: Double
    var spread: Double
    var zenith: Double
    var horizon: Double

    func point(altitude: Double, azimuth: Double) -> CGPoint {
        var d = (azimuth - facing).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        let y = horizon - (horizon - zenith) * altitude / 90
        guard abs(d) <= 100 else { return CGPoint(x: d < 0 ? -0.5 : 1.5, y: y) }
        return CGPoint(x: 0.5 + 0.5 * tanh(d / spread), y: y)
    }
}

struct NoopSkyLook: Equatable {
    var clouds: DaySky.Clouds

    var sun: CGPoint

    var zenith: Double
    var horizon: Double
    var sunColor: UInt32
    var shadeColor: UInt32

    var lit: Double
    var darkness: Double
    var windKmh: Double

    var drift: Double

    var variant: Double = 0

    static func sunLight(altitude a: Double) -> (color: UInt32, shade: UInt32, lit: Double) {
        let stops: [(alt: Double, color: UInt32, shade: UInt32, lit: Double)] = [
            (-12, 0x8E9CBC, 0x1A2030, 0.32),

            (-6, 0x9A86A8, 0x262438, 0.35),
            (-2, 0xE89A80, 0x3A3448, 0.55),
            (1, 0xFF9466, 0x4E4560, 1),
            (6, 0xFFBE86, 0x5A5470, 1),
            (15, 0xFFE2B8, 0x66708A, 1),
            (30, 0xFFF4E6, 0x6E7E94, 1),
        ]
        guard a > stops[0].alt else { return (stops[0].color, stops[0].shade, stops[0].lit) }
        for (lo, hi) in zip(stops, stops.dropFirst()) where a <= hi.alt {
            let f = (a - lo.alt) / (hi.alt - lo.alt)
            return (NoopWeatherSky.mix(lo.color, hi.color, f), NoopWeatherSky.mix(lo.shade, hi.shade, f),
                    lo.lit + (hi.lit - lo.lit) * f)
        }
        let top = stops[stops.count - 1]
        return (top.color, top.shade, top.lit)
    }
}

struct NoopSkyClouds: View {
    let look: NoopSkyLook
    let live: Bool

    @State private var layers: [Layer] = []
    @State private var drawnFor: NoopSkyLook?
    @State private var start = Date()

    @State private var pausedAt: Date?

    struct Layer: Identifiable {
        let id: Int
        let image: Image

        let speed: Double
    }

    private static let spare: CGFloat = 0.8

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height

            NoopAnimatedTimeline(minimumInterval: 1 / 5, paused: !live || layers.isEmpty) { timeline in
                let t = timeline.date.timeIntervalSince(start)
                ZStack(alignment: .topLeading) {
                    ForEach(layers) { layer in
                        let reach = w * Self.spare / 2

                        let slide = Self.slide(drift: look.drift * layer.speed * t, reach: Double(reach), speed: layer.speed)
                        layer.image.resizable().interpolation(.high)
                            .frame(width: w * (1 + Self.spare), height: h)
                            .offset(x: -reach + CGFloat(slide.offset))

                            .opacity(layer.id == 3 ? 1 : slide.fade)
                    }
                }
                .frame(width: w, height: h, alignment: .topLeading)
            }
            .task(id: look) {
                guard drawnFor != look, w > 0 else { return }
                let drawn = Self.draw(look, size: CGSize(width: w * (1 + Self.spare), height: h), screenWidth: w)
                withAnimation(.easeInOut(duration: 0.8)) { layers = drawn }
                drawnFor = look
            }
        }
        .onChange(of: live) { _, now in
            if now {
                if let pausedAt { start = start.addingTimeInterval(Date().timeIntervalSince(pausedAt)) }
                pausedAt = nil
            } else {
                pausedAt = Date()
            }
        }
        .allowsHitTesting(false)
    }

    static func overcast(_ c: DaySky.Clouds) -> Double {
        let x = min(1, max(0, (max(c.low, c.mid) - 0.75) / 0.2))
        return x * x * (3 - 2 * x)
    }

    static func slide(drift: Double, reach: Double, speed: Double) -> (offset: Double, fade: Double) {
        let cycle = max(1, 2 * reach)
        var m = (drift + reach).truncatingRemainder(dividingBy: cycle)
        if m < 0 { m += cycle }
        return (m - reach, min(1, min(m, cycle - m) / max(1, speed * 4)))
    }

    @MainActor private static func draw(_ look: NoopSkyLook, size: CGSize, screenWidth: CGFloat) -> [Layer] {
        let c = look.clouds
        let wind = look.windKmh

        let sun = CGPoint(x: (look.sun.x * screenWidth + screenWidth * spare / 2) / size.width, y: look.sun.y)

        let gentle = 0.8 + wind * 0.07

        let span = look.horizon - look.zenith
        func band(_ at: Double, _ half: Double) -> CGPoint { CGPoint(x: look.zenith + span * at, y: span * half) }
        let specs: [(id: Int, kind: Float, cover: Double, seed: Float, stretch: Double, band: CGPoint,
                     lit: Double, opacity: Float, speed: Double)] = [

            (3, 3, Self.overcast(c), 17 + Float(look.variant), 2 + wind / 30, band(0.5, 1), look.lit * 0.8, 0.97, gentle * 0.35),
            (2, 2, c.high, 11 + Float(look.variant), 3 + wind / 20, band(0.22, 0.14), look.lit, 0.75, gentle * 0.5),
            (1, 1, c.mid, 5 + Float(look.variant), 1.6 + wind / 40, band(0.42, 0.2), look.lit * (1 - 0.4 * c.high), 0.85, gentle * 0.8),

            (0, 0, c.low, 2 + Float(look.variant), c.low < 0.5 ? 0.95 + wind / 60 : 1.1 + wind / 50,
             c.low < 0.5 ? band(0.58, 0.32) : band(0.66, 0.22), look.lit * (1 - 0.6 * c.mid), 0.92, gentle * 1.2),
        ]
        return specs.compactMap { s in
            guard s.cover > 0.03 else { return nil }
            let shader = ShaderLibrary.noopSkyCloud(
                .float2(size), .float(s.kind), .float(Float(s.cover)), .float(s.seed), .float(Float(s.stretch)),
                .float2(s.band), .float2(sun), .float(Float(s.lit)),
                .color(Color(hex: look.sunColor)), .color(Color(hex: look.shadeColor)),
                .float(s.opacity), .float(Float(look.darkness)))
            let view = Rectangle().fill(.black).frame(width: size.width, height: size.height).colorEffect(shader)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1.5
            guard let image = renderer.uiImage else { return nil }

            return Layer(id: s.id, image: Image(uiImage: image), speed: s.speed)
        }
    }
}
#endif
