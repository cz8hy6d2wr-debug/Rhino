import SwiftUI
import StrandDesign
#if canImport(UIKit)
import UIKit
#endif
#if canImport(CoreMotion)
import CoreMotion
#endif

extension Color {

    func liquidComponents() -> (r: Double, g: Double, b: Double, a: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) {
            return (Double(r), Double(g), Double(b), Double(a))
        }
        return (1, 1, 1, 1)
    }
    func liquidMix(_ other: Color, _ t: Double) -> Color {
        let a = liquidComponents(), b = other.liquidComponents()
        let f = max(0, min(1, t))
        return Color(.sRGB,
                     red: a.r + (b.r - a.r) * f,
                     green: a.g + (b.g - a.g) * f,
                     blue: a.b + (b.b - a.b) * f,
                     opacity: 1)
    }

    func liquidDarker(_ t: Double) -> Color {
        let c = liquidComponents()
        let f = max(0, min(1, t))
        return Color(.sRGB, red: c.r * (1 - f), green: c.g * (1 - f), blue: c.b * (1 - f), opacity: 1)
    }
    func liquidLighter(_ t: Double) -> Color { liquidMix(.white, t) }
}

final class LiquidMotion {
    static let shared = LiquidMotion()

    private(set) var tilt: Double = 0

    #if os(iOS)
    private let manager = CMMotionManager()

    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.noop.liquid.motion"
        q.qualityOfService = .userInteractive
        q.maxConcurrentOperationCount = 1
        return q
    }()
    #endif
    private var started = false
    private var refCount = 0

    private var wakeAnchor: Double = 0

    static let tiltWakeThreshold = 0.01

    private init() {
        #if os(iOS) && !targetEnvironment(macCatalyst)

        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                       object: nil, queue: .main) { [weak self] _ in self?.stop() }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification,
                       object: nil, queue: .main) { [weak self] _ in self?.startIfWanted() }

        nc.addObserver(forName: .NSProcessInfoPowerStateDidChange,
                       object: nil, queue: .main) { [weak self] _ in self?.syncToPolicy() }
        nc.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
                       object: nil, queue: .main) { [weak self] _ in self?.syncToPolicy() }
        nc.addObserver(forName: UserDefaults.didChangeNotification,
                       object: UserDefaults.standard, queue: .main) { [weak self] _ in self?.syncToPolicy() }
        #endif
    }

    static var quietNow: Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        if UserDefaults.standard.bool(forKey: QuietMotionPrefs.enabledKey) { return true }
        #if canImport(UIKit) && !os(watchOS)
        if UIAccessibility.isReduceMotionEnabled { return true }
        #endif
        return false
    }

    func acquire() {
        refCount += 1
        startIfWanted()
    }

    private func startIfWanted() {
        guard !started, refCount > 0, !LiquidMotion.quietNow else { return }
        started = true
        #if os(iOS) && !targetEnvironment(macCatalyst)
        guard manager.isDeviceMotionAvailable else { started = false; return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: motionQueue) { [weak self] motion, _ in
            guard let self, let m = motion else { return }

            let upright = LiquidMotion.uprightAttenuation(-m.gravity.y)
            let raw = max(-0.62, min(0.62, m.attitude.roll)) * upright
            self.tilt += (raw - self.tilt) * 0.18

            if abs(self.tilt - self.wakeAnchor) > LiquidMotion.tiltWakeThreshold {
                self.wakeAnchor = self.tilt
                LiquidWake.shared.bump()
            }
        }
        #endif
    }

    static func uprightAttenuation(_ uprightness: Double) -> Double {
        let t = max(0, min(1, (uprightness - 0.25) / 0.40))
        return t * t * (3 - 2 * t)
    }

    func release() {
        refCount = max(0, refCount - 1)
        guard refCount == 0 else { return }
        stop()
    }

    private func stop() {
        guard started else { return }
        started = false
        #if os(iOS) && !targetEnvironment(macCatalyst)
        manager.stopDeviceMotionUpdates()
        #endif
        tilt = 0

        wakeAnchor = 0
    }

    private func syncToPolicy() {
        if LiquidMotion.quietNow { stop() } else { startIfWanted() }
    }
}

final class LiquidWake: ObservableObject {
    static let shared = LiquidWake()

    @Published private(set) var tiltEpoch: Int = 0

    private init() {}

    fileprivate func bump() {
        DispatchQueue.main.async { self.tiltEpoch &+= 1 }
    }
}

final class LiquidSim {

    var level: Double = 0
    var target: Double

    var a = 0.0, av = 0.0
    var ab = 0.0, abv = 0.0

    var energy: Double
    var p1: Double
    var p2: Double

    struct Fleck { var x, y, z, ph, sp: Double; var kind: Int }
    var flecks: [Fleck] = []

    struct Drop { var x, y, vy, r, w, life: Double }
    var drops: [Drop] = []

    private var nudge: Double
    private var lastTime: Double?
    let reduceMotion: Bool

    init(target: Double, reduceMotion: Bool = false) {
        self.target = max(0, min(1, target))
        self.reduceMotion = reduceMotion
        self.energy = reduceMotion ? 0.1 : 0.5
        self.p1 = Double.random(in: 0..<7)
        self.p2 = Double.random(in: 0..<7)
        self.nudge = 2 + Double.random(in: 0..<5)
        for _ in 0..<28 {
            let k = Double.random(in: 0..<1) < 0.2 ? 2 : (Double.random(in: 0..<1) < 0.44 ? 1 : 0)
            flecks.append(Fleck(x: .random(in: -1...1), y: .random(in: -1...1),
                                z: 0.35 + Double.random(in: 0..<0.65),
                                ph: .random(in: 0..<7), sp: 0.4 + Double.random(in: 0..<1.4), kind: k))
        }
    }

    private let kSpring = 31.0, cSpring = 5.5, kBack = 20.0, cBack = 4.3, phaseMul = 0.85

    func step(now: Double, tilt: Double, target newTarget: Double) {
        target = max(0, min(1, newTarget))
        let dt: Double
        if let last = lastTime { dt = min(0.033, now - last) } else { dt = 0 }
        lastTime = now
        guard dt > 0 else { return }

        let surfTarget = -tilt
        av += (kSpring * (surfTarget - a) - cSpring * av) * dt
        a += av * dt; a = max(-0.6, min(0.6, a))
        abv += (kBack * (surfTarget - ab) - cBack * abv) * dt
        ab += abv * dt; ab = max(-0.66, min(0.66, ab))

        energy = min(1.2, energy + (abs(av) + abs(abv)) * dt * 0.07)
        nudge -= dt
        if nudge <= 0 {
            nudge = 3.5 + Double.random(in: 0..<5)
            if !reduceMotion {
                av += (Bool.random() ? 1 : -1) * (0.05 + Double.random(in: 0..<0.08))
                energy = min(1.2, energy + 0.05)
            }
        }
        let d = target - level
        if abs(d) > Self.fillEpsilon {
            level += d * min(1, dt * 2.6)
            energy = min(1.2, energy + abs(d) * dt * 6)
        }
        let speed = (1 + energy * 2.2) * phaseMul
        p1 += dt * 2.1 * speed
        p2 += dt * 3.3 * speed
        energy *= exp(-dt * 1.5)
        if !reduceMotion && energy < 0.025 { energy = 0.025 }

        for i in drops.indices {
            drops[i].y -= drops[i].vy * dt
            drops[i].x += sin(drops[i].y * 7 + drops[i].w) * 0.12 * dt
            drops[i].life -= dt
        }
        drops.removeAll { $0.life <= 0 || $0.y <= 0.03 }

        for i in flecks.indices {
            flecks[i].x += (-av * 0.30 * flecks[i].z + sin(now * 0.35 + flecks[i].ph) * 0.015) * dt
            flecks[i].y += cos(now * 0.28 + flecks[i].ph * 1.3) * 0.012 * dt
            if flecks[i].x > 1.05 { flecks[i].x = -1.05 } else if flecks[i].x < -1.05 { flecks[i].x = 1.05 }
            if flecks[i].y > 1.05 { flecks[i].y = -1.05 } else if flecks[i].y < -1.05 { flecks[i].y = 1.05 }
        }
    }

    func splash(_ n: Int) {
        let count = reduceMotion ? min(n, 4) : n
        let depth = max(0.10, 2 * level * 0.9)
        for _ in 0..<count {
            drops.append(Drop(x: Double.random(in: -1...1) * 0.5,
                              y: depth * (0.45 + Double.random(in: 0..<0.5)),
                              vy: 0.22 + Double.random(in: 0..<0.34),
                              r: 0.012 + Double.random(in: 0..<0.03),
                              w: Double.random(in: 0..<7),
                              life: 1.2 + Double.random(in: 0..<1.4)))
        }
        if drops.count > 40 { drops.removeFirst(drops.count - 40) }
        energy = min(1.2, energy + 0.5)
    }

    var settled: Bool {
        abs(av) < 0.01 && abs(abv) < 0.01 && abs(target - level) < 0.001 && energy < 0.03
    }

    static let fillEpsilon = 0.0004

    var fillArrived: Bool { abs(target - level) <= Self.fillEpsilon }

    func restartClock() { lastTime = nil }

    static func posed(_ target: Double) -> LiquidSim {
        let s = LiquidSim(target: target, reduceMotion: true)
        let t = max(0, min(1, target))
        s.level = t; s.target = t
        s.a = 0; s.av = 0; s.ab = 0; s.abv = 0
        s.energy = 0
        return s
    }
}

@inline(__always)
func liquidWave(_ x: Double, amp: Double, R: Double, hw: Double,
                curl: Double, ph1: Double, ph2: Double, ampMul: Double) -> Double {
    let k1 = (Double.pi * 2) / (R * 1.5)
    let k2 = (Double.pi * 2) / (R * 0.95)
    let xs = x > hw ? hw : (x < -hw ? -hw : x)
    var y = amp * ampMul * sin(x * k1 + ph1) + amp * ampMul * 0.6 * sin(x * k2 - ph2)
    y += curl * xs * xs * xs / (hw * hw)
    y += -0.01 * R * pow(abs(xs) / hw, 4)
    return y
}

@inline(__always) func liquidChordHW(_ R: Double, _ sy: Double) -> Double {
    max(R * 0.3, (R * R - sy * sy > 0 ? (R * R - sy * sy).squareRoot() : R * 0.3))
}
@inline(__always) func liquidCurl(_ av: Double) -> Double { max(-0.18, min(0.18, -av * 0.12)) }

@inline(__always) func liquidSeconds(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate }
