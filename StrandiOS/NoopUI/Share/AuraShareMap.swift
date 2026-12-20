#if os(iOS)
import SwiftUI
import MapKit

enum AuraShareMap {

    struct Slot {
        var x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat
        static func of(_ t: AuraShareTemplate) -> Slot {
            switch t {
            case .route: Slot(x: 0.5, y: 0.42, width: 0.64, height: 0.33)
            case .session: Slot(x: 0.5, y: 0.53, width: 0.64, height: 0.26)

            case .stack: Slot(x: 0.74, y: 0.5, width: 0.36, height: 0.42)
            default: Slot(x: 0.5, y: 0.5, width: 0.5, height: 0.3)
            }
        }
    }

    static func image(route: [RouteMath.LatLng], size: CGSize, tint: Color, slot: Slot) async -> UIImage? {
        let coords = route.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        guard coords.count >= 2 else { return nil }
        let options = MKMapSnapshotter.Options()
        options.size = size
        options.scale = 3
        options.mapType = .mutedStandard
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.mapRect = framed(coords, in: size, slot: slot)
        guard let snap = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let line = UIColor(tint)
        return UIGraphicsImageRenderer(size: size, format: format()).image { ctx in
            snap.image.draw(at: .zero)

            UIColor.black.withAlphaComponent(0.22).setFill()
            ctx.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
            let path = UIBezierPath()
            for (i, c) in coords.enumerated() {
                let p = snap.point(for: c)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            let g = ctx.cgContext
            g.saveGState()
            g.setShadow(offset: .zero, blur: 10, color: line.withAlphaComponent(0.7).cgColor)
            line.setStroke()
            path.lineWidth = 5
            path.stroke()
            g.restoreGState()
        }
    }

    private static func framed(_ coords: [CLLocationCoordinate2D], in size: CGSize, slot: Slot) -> MKMapRect {
        let r = MKPolyline(coordinates: coords, count: coords.count).boundingMapRect
        let aspect = Double(size.width / size.height)
        let w = max(r.size.width / Double(slot.width), r.size.height / Double(slot.height) * aspect, 900)
        let h = w / aspect
        return MKMapRect(x: r.midX - w * Double(slot.x), y: r.midY - h * Double(slot.y), width: w, height: h)
    }

    private static func format() -> UIGraphicsImageRendererFormat {
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 3
        f.opaque = true
        return f
    }
}

private struct AuraShareRouteOnMapKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var auraShareRouteOnMap: Bool {
        get { self[AuraShareRouteOnMapKey.self] }
        set { self[AuraShareRouteOnMapKey.self] = newValue }
    }
}
#endif
