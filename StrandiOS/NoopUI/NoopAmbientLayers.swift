#if os(iOS)
import SwiftUI
import QuartzCore

struct NoopAmbientLayer {
    struct Motion {
        let keyPath: String
        let values: [Double]
        var keyTimes: [Double]? = nil
        var timing: [CAMediaTimingFunction]? = nil
        let duration: Double

        let still: Double
    }

    let side: CGFloat

    var sharpness: CGFloat = 1

    var blend: String? = nil
    var motions: [Motion] = []
    let content: AnyView

    init<V: View>(side: CGFloat, sharpness: CGFloat = 1, blend: String? = nil, motions: [Motion] = [], @ViewBuilder content: () -> V) {
        self.side = side
        self.sharpness = sharpness
        self.blend = blend
        self.motions = motions
        self.content = AnyView(content())
    }
}

struct NoopAmbientLayers: UIViewRepresentable {

    static let clockStart = Date(timeIntervalSinceReferenceDate: 0)

    let layers: [NoopAmbientLayer]
    let started: Date
    let still: Bool
    @Environment(\.displayScale) private var displayScale

    func makeUIView(context: Context) -> NoopAmbientLayerView {
        let view = NoopAmbientLayerView()
        view.build(layers, scale: displayScale)
        return view
    }

    func updateUIView(_ view: NoopAmbientLayerView, context: Context) {
        view.started = started
        view.still = still
    }
}

final class NoopAmbientLayerView: UIView {
    var started = Date()
    var still = false { didSet { if still != oldValue { play() } } }
    private var entries: [(layer: CALayer, side: CGFloat, motions: [NoopAmbientLayer.Motion])] = []
    private var observer: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        observer = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.play() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    @MainActor
    func build(_ layers: [NoopAmbientLayer], scale: CGFloat) {
        entries = layers.map { spec in
            let renderer = ImageRenderer(content: spec.content.frame(width: spec.side, height: spec.side))
            renderer.scale = scale * spec.sharpness
            let layer = CALayer()
            layer.contents = renderer.cgImage
            layer.contentsGravity = .resizeAspect
            layer.contentsScale = scale * spec.sharpness
            if let blend = spec.blend { layer.compositingFilter = blend }
            self.layer.addSublayer(layer)
            return (layer, spec.side, spec.motions)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in entries {
            entry.layer.bounds = CGRect(x: 0, y: 0, width: entry.side, height: entry.side)
            entry.layer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { play() }
    }

    private func play() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let now = CACurrentMediaTime()
        let elapsed = max(0, Date().timeIntervalSince(started))
        for entry in entries {
            entry.layer.removeAllAnimations()
            for motion in entry.motions {
                entry.layer.setValue(still ? motion.still : motion.values[0], forKeyPath: motion.keyPath)
                guard !still else { continue }
                let animation = CAKeyframeAnimation(keyPath: motion.keyPath)
                animation.values = motion.values
                animation.keyTimes = motion.keyTimes?.map { NSNumber(value: $0) }
                animation.timingFunctions = motion.timing
                animation.duration = motion.duration
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false

                animation.beginTime = now - elapsed.truncatingRemainder(dividingBy: motion.duration)
                entry.layer.add(animation, forKey: motion.keyPath)
            }
        }
        CATransaction.commit()
    }
}
#endif
