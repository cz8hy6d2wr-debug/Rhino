import SwiftUI
import UIKit
import StrandDesign

struct NoopBeat<Content: View>: View {

    let bpm: Int?

    private let swell: CGFloat = 1.16
    private let echo: CGFloat = 1.08

    private let marks: [Double] = [0.12, 0.26, 0.36, 0.52]
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noopPageHidden) private var pageHidden
    @Environment(\.noopDrawFinished) private var drawFinished
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var motion = NoopMotionState.shared

    var body: some View {

        if drawFinished {
            content()
        } else {
            let resting = pageHidden || motion.poseStill(reduceMotion)
            NoopBeatHost(root: NoopBeatRoot(content: content(), locale: locale, typeSize: typeSize),
                         bpm: resting ? nil : bpm.flatMap { $0 > 0 ? min(200, max(30, $0)) : nil },
                         swell: swell, echo: echo, marks: marks)
        }
    }
}

private struct NoopBeatRoot<Content: View>: View {
    let content: Content
    let locale: Locale
    let typeSize: DynamicTypeSize

    var body: some View {
        content
            .environment(\.locale, locale)
            .environment(\.dynamicTypeSize, typeSize)
    }
}

private struct NoopBeatHost<Root: View>: UIViewRepresentable {
    let root: Root
    let bpm: Int?
    let swell: CGFloat
    let echo: CGFloat
    let marks: [Double]

    func makeUIView(context: Context) -> NoopBeatView<Root> {
        NoopBeatView(root: root)
    }

    func updateUIView(_ view: NoopBeatView<Root>, context: Context) {
        view.host.rootView = root
        view.set(bpm: bpm, swell: swell, echo: echo, marks: marks)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NoopBeatView<Root>, context: Context) -> CGSize? {
        uiView.host.sizeThatFits(in: CGSize(width: proposal.width ?? .greatestFiniteMagnitude,
                                            height: proposal.height ?? .greatestFiniteMagnitude))
    }
}

final class NoopBeatView<Root: View>: UIView {
    let host: UIHostingController<Root>
    private var bpm: Int?
    private var shape: [CGFloat] = []
    private var marks: [Double] = []

    init(root: Root) {
        host = UIHostingController(rootView: root)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        host.view.backgroundColor = .clear
        host.safeAreaRegions = []
        addSubview(host.view)

        NotificationCenter.default.addObserver(self, selector: #selector(restart),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()

        host.view.bounds = CGRect(origin: .zero, size: bounds.size)
        host.view.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    func set(bpm: Int?, swell: CGFloat, echo: CGFloat, marks: [Double]) {
        let shape = [swell, echo]
        let layer = host.view.layer
        if bpm != nil, self.bpm != nil, shape == self.shape, marks == self.marks, layer.animation(forKey: Self.key) != nil {

            self.bpm = bpm
            pace()
            return
        }
        self.bpm = bpm
        self.shape = shape
        self.marks = marks
        restart()
    }

    private static var key: String { "beat" }

    @objc private func restart() {
        let layer = host.view.layer
        layer.removeAnimation(forKey: Self.key)
        layer.speed = 1
        layer.timeOffset = 0
        layer.beginTime = 0
        guard bpm != nil, window != nil, shape.count == 2, marks.count == 4 else { return }
        let beat = CAKeyframeAnimation(keyPath: "transform.scale")
        beat.values = [1, shape[0], 1, shape[1], 1, 1]
        beat.keyTimes = ([0] + marks + [1]).map { NSNumber(value: $0) }
        beat.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 5)
        beat.duration = 1
        beat.repeatCount = .infinity
        beat.isRemovedOnCompletion = false
        layer.add(beat, forKey: Self.key)
        pace()
    }

    private func pace() {
        guard let bpm else { return }
        let layer = host.view.layer
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.beginTime = CACurrentMediaTime()
        layer.timeOffset = now
        layer.speed = Float(bpm) / 60
    }
}

struct NoopLiveDot: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noopPageHidden) private var pageHidden
    @ObservedObject private var motion = NoopMotionState.shared

    var body: some View {
        NoopLiveDotHost(color: UIColor(color), breathing: !(pageHidden || motion.poseStill(reduceMotion)))
            .frame(width: 16, height: 16)
    }
}

private struct NoopLiveDotHost: UIViewRepresentable {
    let color: UIColor
    let breathing: Bool

    func makeUIView(context: Context) -> NoopLiveDotView { NoopLiveDotView() }

    func updateUIView(_ view: NoopLiveDotView, context: Context) {
        view.set(color: color, breathing: breathing)
    }
}

final class NoopLiveDotView: UIView {
    private let halo = CALayer()
    private let dot = CALayer()
    private var breathing = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.addSublayer(halo)
        layer.addSublayer(dot)
        NotificationCenter.default.addObserver(self, selector: #selector(restart),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        halo.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
        halo.cornerRadius = 7
        halo.position = centre
        dot.bounds = CGRect(x: 0, y: 0, width: 7, height: 7)
        dot.cornerRadius = 3.5
        dot.position = centre
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    func set(color: UIColor, breathing: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        halo.backgroundColor = color.withAlphaComponent(color.cgColor.alpha * 0.28).cgColor
        dot.backgroundColor = color.cgColor
        CATransaction.commit()
        guard breathing != self.breathing || (breathing && halo.animation(forKey: "breathe") == nil) else { return }
        self.breathing = breathing
        restart()
    }

    @objc private func restart() {
        halo.removeAnimation(forKey: "breathe")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        halo.transform = CATransform3DMakeScale(0.5, 0.5, 1)
        halo.opacity = 1
        CATransaction.commit()
        guard breathing, window != nil else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.5
        grow.toValue = 1
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let breathe = CAAnimationGroup()
        breathe.animations = [grow, fade]
        breathe.duration = 1.4
        breathe.timingFunction = CAMediaTimingFunction(name: .easeOut)
        breathe.repeatCount = .infinity
        breathe.isRemovedOnCompletion = false
        halo.add(breathe, forKey: "breathe")
    }
}
