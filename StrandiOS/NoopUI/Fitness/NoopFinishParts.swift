#if os(iOS)
import SwiftUI

struct NoopCelebrationRing: View {
    let tint: Color
    var diameter: CGFloat = 88

    @State private var drawn = false
    @State private var burst = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(AngularGradient(colors: [tint.opacity(0.2), tint, tint], center: .center),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: diameter, height: diameter)
                .shadow(color: tint.opacity(drawn ? 0.6 : 0), radius: 8)
            ForEach(0..<8, id: \.self) { i in
                let angle = Angle.degrees(Double(i) * 45 + 22.5)
                Capsule()
                    .fill(tint)
                    .frame(width: 3, height: i.isMultiple(of: 2) ? 9 : 6)
                    .offset(y: -(diameter / 2 + (burst ? 20 : 6)))
                    .rotationEffect(angle)
                    .opacity(burst ? 0 : (drawn ? 1 : 0))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            NoopHaptics.play(.sessionDone)
            if reduceMotion { drawn = true; return }
            withAnimation(.easeOut(duration: 0.85).delay(0.15)) { drawn = true }
            withAnimation(.easeOut(duration: 0.7).delay(0.9)) { burst = true }
        }
    }
}

struct NoopShareContent {
    let symbol: String
    let tint: Color
    let ink: Color
    let kind: String
    let title: String
    let when: String

    let figures: [(value: String, label: String)]

    var route: [RouteMath.LatLng] = []
}

struct NoopRouteShape: Shape {
    let points: [RouteMath.LatLng]

    func path(in rect: CGRect) -> Path {
        guard points.count >= 2 else { return Path() }
        let midLat = (points.map(\.lat).min()! + points.map(\.lat).max()!) / 2
        let k = cos(midLat * .pi / 180)
        let xs = points.map { $0.lon * k }, ys = points.map(\.lat)
        let w = max(1e-9, xs.max()! - xs.min()!), h = max(1e-9, ys.max()! - ys.min()!)
        let scale = min(rect.width / w, rect.height / h)
        let ox = rect.minX + (rect.width - w * scale) / 2, oy = rect.minY + (rect.height - h * scale) / 2
        var p = Path()
        for (i, pt) in points.enumerated() {
            let x = ox + (pt.lon * k - xs.min()!) * scale
            let y = oy + (ys.max()! - pt.lat) * scale
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

struct NoopShareButton: View {
    let content: NoopShareContent
    @Environment(\.auraDayStore) private var dayStore
    @Environment(Repository.self) private var repo
    @State private var open = false

    var body: some View {
        Button { open = true } label: { label }
            .buttonStyle(NoopHTMLPressStyle())
            .auraShareSheet(isPresented: $open) {
                .build(origin: .session, record: dayStore?.record, session: content, week: AuraShareWeek.from(repo.days))
            }
    }

    private var label: some View {
        Label("Share", systemImage: "square.and.arrow.up")
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.ink)
            .padding(.horizontal, 14).frame(height: 36)
            .background(Color.white.opacity(0.09), in: Capsule())
            .noopHitTarget()
    }
}
#endif
