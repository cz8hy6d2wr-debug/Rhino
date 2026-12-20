import SwiftUI
import UIKit

@MainActor
final class NoopBackSwipeTrack: ObservableObject {
    @Published fileprivate(set) var offset: CGFloat = 0
}

@MainActor
final class NoopBackSwipeModel: ObservableObject {
    let track = NoopBackSwipeTrack()
    private(set) var offset: CGFloat {
        get { track.offset }
        set { track.offset = newValue }
    }

    @Published private(set) var active = false

    @Published private(set) var covering = false

    private(set) var landing = false

    @Published private(set) var standIn: NoopNavigation?

    private var gliding: NoopFrameTicker?

    func began(revealing standIn: NoopNavigation?) {
        gliding?.stop()
        gliding = nil
        self.standIn = standIn
        active = true
    }

    func moved(to x: CGFloat) { offset = max(0, x) }

    func cancelled() {
        let width = UIScreen.main.bounds.width
        glide(to: 0, duration: Self.duration(for: offset, width: width)) { [self] in
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) {
                active = false
                standIn = nil
            }
        }
    }

    func slideOff(width: CGFloat, pop: @escaping () -> Void) {
        glide(to: width, duration: 0.32) { [self] in land(pop) }
    }

    func finish(width: CGFloat, pop: @escaping () -> Void) {
        glide(to: width, duration: Self.duration(for: width - offset, width: width)) { [self] in land(pop) }
    }

    private static func duration(for distance: CGFloat, width: CGFloat) -> Double {
        min(0.3, max(0.12, 0.3 * Double(distance / max(width, 1))))
    }

    private func glide(to target: CGFloat, duration: Double, done: @escaping () -> Void) {
        let from = offset, start = CACurrentMediaTime()
        gliding?.stop()
        let ticker = NoopFrameTicker()
        gliding = ticker
        ticker.start { [weak self] in
            guard let self else { return false }
            let t = min(1, (CACurrentMediaTime() - start) / duration)
            self.offset = from + (target - from) * (1 - pow(1 - t, 3))
            guard t >= 1 else { return true }
            self.gliding = nil
            done()
            return false
        }
    }

    private func land(_ pop: () -> Void) {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            landing = true
            covering = true
            offset = 0
        }

        withTransaction(quiet) { pop() }
        landing = false

        withTransaction(quiet) {
            active = false
            covering = false
            standIn = nil
        }
    }
}

struct NoopBackSwipeFollow: ViewModifier {
    @ObservedObject var track: NoopBackSwipeTrack
    let front: Bool
    let sliding: Bool
    let width: CGFloat

    func body(content: Content) -> some View {
        let progress = min(1, track.offset / max(width, 1))
        content
            .overlay {
                if !front && sliding {
                    Color.black.opacity(0.22 * (1 - progress)).ignoresSafeArea().allowsHitTesting(false)
                }
            }
            .offset(x: front ? track.offset : (sliding ? -width * 0.3 * (1 - progress) : 0))
    }
}

struct NoopBackSwipeReader<Content: View>: View {
    @ObservedObject var track: NoopBackSwipeTrack
    @ObservedObject var system: NoopSystemBackSwipe
    @ViewBuilder let content: () -> Content

    var body: some View {
        _ = (track.offset, system.progress, system.beneath)
        return content()
    }
}

@MainActor
final class NoopSystemBackSwipe: ObservableObject {
    @Published fileprivate(set) var progress: Double = 0
    @Published fileprivate(set) var beneath: NoopRoute?
}

struct NoopNavigationProbe: UIViewRepresentable {
    let swipe: NoopSystemBackSwipe

    let beneath: () -> NoopRoute?

    func makeCoordinator() -> Coordinator { Coordinator(swipe: swipe) }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) { context.coordinator.beneath = beneath }

    final class ProbeView: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var responder: UIResponder? = self
            while let next = responder?.next, !(next is UIViewController) { responder = next }
            if let controller = responder?.next as? UIViewController, let nav = controller.navigationController {
                coordinator?.attach(nav)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        let swipe: NoopSystemBackSwipe
        var beneath: () -> NoopRoute? = { nil }
        private weak var nav: UINavigationController?
        private var link: CADisplayLink?

        init(swipe: NoopSystemBackSwipe) { self.swipe = swipe }

        func attach(_ nav: UINavigationController) {
            guard self.nav !== nav else { return }
            self.nav = nav
            var pans: [UIGestureRecognizer] = [nav.interactivePopGestureRecognizer].compactMap { $0 }
            if #available(iOS 26.0, *) {
                pans += [nav.interactiveContentPopGestureRecognizer].compactMap { $0 }
            }
            for pan in pans {
                pan.addTarget(self, action: #selector(panned(_:)))

                pan.delegate = self
                pan.isEnabled = true
            }
        }

        @objc private func panned(_ pan: UIGestureRecognizer) {
            guard pan.state == .began, link == nil, let route = beneath() else { return }
            swipe.beneath = route
            swipe.progress = 0
            startedAt = CACurrentMediaTime()
            let link = CADisplayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func step() {
            guard let nav, let coordinator = nav.transitionCoordinator,
                  let leaving = coordinator.view(forKey: .from) ?? coordinator.viewController(forKey: .from)?.view else {

                if swipe.progress > 0 || CACurrentMediaTime() - startedAt > 0.25 { finish() }
                return
            }

            var moving = leaving
            while let parent = moving.superview, parent !== coordinator.containerView { moving = parent }
            let width = max(moving.bounds.width, 1)
            let x = moving.layer.presentation()?.frame.minX ?? moving.frame.minX
            swipe.progress = min(1, max(0, Double(x / width)))
        }

        private var startedAt: CFTimeInterval = 0

        private func finish() {
            link?.invalidate()
            link = nil
            swipe.beneath = nil
            swipe.progress = 0
        }
    }
}

extension NoopNavigationProbe.Coordinator: UIGestureRecognizerDelegate {
    nonisolated func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        MainActor.assumeIsolated {
            guard let nav else { return false }

            return beneath() != nil && nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
        }
    }
}

@MainActor
private final class NoopFrameTicker: NSObject {
    private var link: CADisplayLink?
    private var tick: (() -> Bool)?

    func start(_ tick: @escaping () -> Bool) {
        self.tick = tick
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step() {
        if tick?() != true { stop() }
    }

    func stop() {
        link?.invalidate()
        link = nil
        tick = nil
    }
}

struct NoopBackSwipeRecognizer: UIViewRepresentable {

    let canStart: (_ startX: CGFloat) -> Bool
    let began: () -> Void
    let moved: (CGFloat) -> Void

    let ended: (_ commit: Bool, _ width: CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: NoopBackSwipeRecognizer
        let pan = UIPanGestureRecognizer()
        private var touchAtStart: UITouch?
        private var touchDownAt: TimeInterval = 0

        private var touchDownX: CGFloat = 0

        private let settledPress: TimeInterval = 0.12

        private let edge: CGFloat = 24

        private let flick: CGFloat = 400

        init(_ parent: NoopBackSwipeRecognizer) {
            self.parent = parent
            super.init()
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.addTarget(self, action: #selector(handle))
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {

            guard g.view?.window?.rootViewController?.presentedViewController == nil else { return false }
            touchAtStart = touch
            touchDownAt = touch.timestamp
            touchDownX = touch.location(in: g.view).x
            return true
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === pan, let view = pan.view else { return false }
            let velocity = pan.velocity(in: view)

            guard velocity.x > 0, abs(velocity.x) > abs(velocity.y) * 1.2,
                  parent.canStart(pan.location(in: view).x - pan.translation(in: view).x) else { return false }

            if touchDownX > edge, ProcessInfo.processInfo.systemUptime - touchDownAt > settledPress,
               touchAtStart?.gestureRecognizers?.contains(where: { other in
                other !== pan && !(other.view is UIScrollView)
                    && !(other.name?.hasPrefix("Button<") ?? false)
                    && (other.state == .began || other.state == .changed)
            }) == true { return false }
            var hit = view.hitTest(pan.location(in: view), with: nil)
            while let current = hit {
                if current is UISlider || current is UISwitch { return false }
                if let list = current as? UIScrollView,
                   list.contentSize.width > list.bounds.width + 1,
                   list.contentOffset.x > -list.adjustedContentInset.left + 1 { return false }
                hit = current.superview
            }
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (other.view is UIScrollView && other is UIPanGestureRecognizer) || (g === pan && touchDownX <= edge)
        }

        @objc private func handle(_ g: UIPanGestureRecognizer) {
            guard let view = g.view else { return }
            let x = g.translation(in: view).x
            switch g.state {
            case .began:
                stopScrolling(under: g.location(in: view), in: view)
                if touchDownX <= edge { stopOthers() }
                parent.began()
                parent.moved(x)
            case .changed:
                parent.moved(x)
            case .ended:
                let velocity = g.velocity(in: view).x
                let width = view.bounds.width
                parent.ended(velocity > flick || (x > width * 0.5 && velocity > -flick), width)
            case .cancelled, .failed:
                parent.ended(false, view.bounds.width)
            default:
                break
            }
        }

        private func stopOthers() {
            for other in touchAtStart?.gestureRecognizers ?? [] where other !== pan && !(other.view is UIScrollView) {
                guard other.isEnabled else { continue }
                other.isEnabled = false
                other.isEnabled = true
            }
        }

        private func stopScrolling(under point: CGPoint, in view: UIView) {
            var hit = view.hitTest(point, with: nil)
            while let current = hit {
                if let list = current as? UIScrollView {
                    list.panGestureRecognizer.isEnabled = false
                    list.panGestureRecognizer.isEnabled = true
                }
                hit = current.superview
            }
        }
    }

    final class Anchor: UIView {
        var pan: UIPanGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let pan else { return }
            pan.view?.removeGestureRecognizer(pan)
            window?.addGestureRecognizer(pan)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        anchor.pan = context.coordinator.pan
        return anchor
    }

    func updateUIView(_ anchor: Anchor, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ anchor: Anchor, coordinator: Coordinator) {
        coordinator.pan.view?.removeGestureRecognizer(coordinator.pan)
    }
}
