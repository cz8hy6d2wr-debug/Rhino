import CoreGraphics
import Foundation

public enum BiscuitReaction: Sendable {

    case pat

    case giggle

    case startle

    case wince
    case wink, bounce

    case eyeRoll

    case angry

    case ignore

    case squish
}

enum BiscuitTouchZone {
    case head, eyes, belly
    case side(sign: Double)

    init(u: Double, v: Double) {
        if abs(u) < 0.5, abs(v + 0.22) < 0.24 { self = .eyes }
        else if v < -0.42 { self = .head }
        else if abs(u) > 0.5 { self = .side(sign: u < 0 ? -1 : 1) }
        else { self = .belly }
    }
}

struct BiscuitSpring {
    var value: Double
    var velocity = 0.0
    var target: Double

    init(_ rest: Double) { value = rest; target = rest }

    mutating func step(_ dt: Double, stiffness: Double, damping: Double) {
        let force = -stiffness * (value - target) - damping * velocity
        velocity += force * dt
        value += velocity * dt
    }
}

struct BiscuitTouchLayer {

    var gazeX = BiscuitSpring(0), gazeY = BiscuitSpring(0)
    var leanX = BiscuitSpring(0), leanY = BiscuitSpring(0), tilt = BiscuitSpring(0)
    var squashX = BiscuitSpring(1), squashY = BiscuitSpring(1), lids = BiscuitSpring(1)

    private(set) var finger: (u: Double, v: Double)?
    private var pressStart = Date.distantPast
    private var pressOrigin = (u: 0.0, v: 0.0)
    private var squishAnnounced = false
    private var streak = 0, lastTap = Date.distantPast
    private var contentUntil = Date.distantPast, winceUntil = Date.distantPast
    private(set) var annoyedUntil = Date.distantPast, angryUntil = Date.distantPast
    private(set) var sulkUntil = Date.distantPast

    var temper = BiscuitTemper.usual
    private var sulkSide = 1.0
    private var lastFrame: Date?

    func moodOverride(at date: Date) -> BiscuitMood? {
        if date < angryUntil { return .angry }
        if date < sulkUntil || date < annoyedUntil { return .annoyed }
        return nil
    }

    var isActive: Bool { finger != nil }

    var isSettled: Bool {
        guard finger == nil else { return false }
        return [gazeX, gazeY, leanX, leanY, tilt, squashX, squashY, lids].allSatisfy {
            abs($0.value - $0.target) < 0.002 && abs($0.velocity) < 0.02
        }
    }

    func nextChange(after date: Date) -> Date? {
        [contentUntil, winceUntil, annoyedUntil, angryUntil, sulkUntil].filter { $0 > date }.min()
    }

    mutating func began(u: Double, v: Double, at date: Date) {
        finger = (u, v)
        pressOrigin = (u, v)
        pressStart = date
        squishAnnounced = false

        squashY.velocity -= 0.6
        leanX.velocity -= u * 40
        leanY.velocity -= v * 30
    }

    mutating func moved(u: Double, v: Double) {
        finger = (u, v)
    }

    mutating func ended(at date: Date, tapped isTap: Bool) -> (BiscuitReaction?, BiscuitAnimation?) {
        guard let finger else { return (nil, nil) }
        self.finger = nil
        let held = date.timeIntervalSince(pressStart)
        let travel = hypot(finger.u - pressOrigin.u, finger.v - pressOrigin.v)

        let depth = min(1, held / 0.6)
        squashY.velocity += 1.2 + 2.4 * depth
        squashX.velocity -= 0.8 + 1.6 * depth
        guard isTap, held < 0.35, travel < 0.15 else { return (nil, nil) }
        return tapped(u: finger.u, v: finger.v, at: date)
    }

    private mutating func tapped(u: Double, v: Double, at date: Date) -> (BiscuitReaction?, BiscuitAnimation?) {
        if date < sulkUntil {
            squashY.velocity -= 0.8
            return (.ignore, nil)
        }
        streak = date.timeIntervalSince(lastTap) < 1.5 ? streak + 1 : 1
        lastTap = date
        let grumpy = date < annoyedUntil
        let linger = temper.linger

        let step = streak <= 3 ? streak : max(4, streak - temper.fuse)
        switch step {
        case 1 where grumpy:
            annoyedUntil = max(annoyedUntil, date + 8 * linger)
            return (.eyeRoll, .eyeRoll)
        case 1:
            return zoneReaction(BiscuitTouchZone(u: u, v: v), at: date)
        case 2:
            return (.wink, .wink)
        case 3:
            squashY.velocity -= 1.4
            return (.bounce, .bounce)
        case 4, 5:
            annoyedUntil = date + 15 * linger
            return (.eyeRoll, .eyeRoll)
        case 6:
            angryUntil = date + 2.5
            annoyedUntil = date + 20 * linger
            return (.angry, .shake)
        default:

            sulkSide = u > 0 ? -1 : 1
            sulkUntil = date + 4.5 * linger
            annoyedUntil = date + 25 * linger
            streak = 0
            return (.ignore, .sigh)
        }
    }

    private mutating func zoneReaction(_ zone: BiscuitTouchZone, at date: Date) -> (BiscuitReaction?, BiscuitAnimation?) {
        switch zone {
        case .head:
            contentUntil = date + 0.9
            squashY.velocity -= 0.9
            return (.pat, nil)
        case .side(let sign):

            tilt.velocity -= sign * 1.1
            leanX.velocity -= sign * 60
            return (.giggle, .tap)
        case .belly:
            annoyedUntil = date + 6 * temper.linger
            return (.startle, .startle)
        case .eyes:
            winceUntil = date + 0.5
            squashY.velocity -= 0.7
            return (.wince, nil)
        }
    }

    mutating func step(to date: Date) -> BiscuitReaction? {
        let dt = min(1.0 / 30, max(0, date.timeIntervalSince(lastFrame ?? date)))
        lastFrame = date
        var announce: BiscuitReaction?

        var gaze = (x: 0.0, y: 0.0), lean = (x: 0.0, y: 0.0), turn = 0.0
        var squash = (x: 1.0, y: 1.0), lid = 1.0
        if let finger {
            let u = max(-1.4, min(1.4, finger.u)), v = max(-1.4, min(1.4, finger.v))
            gaze = (u * 11, v * 8)
            lean = (-u * 5, -v * 4)
            turn = -u * 0.06
            let depth = min(1, date.timeIntervalSince(pressStart) / 0.6)
            squash = (1.015 + 0.06 * depth, 0.98 - 0.08 * depth)
            switch BiscuitTouchZone(u: pressOrigin.u, v: pressOrigin.v) {
            case .eyes: lid = 0.25
            case .head where depth > 0.4: lid = 0.35
            default: break
            }
            if depth > 0.5, !squishAnnounced { squishAnnounced = true; announce = .squish }
        } else if date < sulkUntil {
            gaze = (sulkSide * 12, -3)
            lean = (sulkSide * 4, 0)
            turn = sulkSide * 0.08
            lid = 0.8
        } else {
            if date < contentUntil { lid = 0.3 }
            if date < winceUntil { lid = 0.15 }
            if date < annoyedUntil { lid = min(lid, 0.82) }
        }
        gazeX.target = gaze.x; gazeY.target = gaze.y
        leanX.target = lean.x; leanY.target = lean.y; tilt.target = turn
        squashX.target = squash.x; squashY.target = squash.y; lids.target = lid

        gazeX.step(dt, stiffness: 320, damping: 30); gazeY.step(dt, stiffness: 320, damping: 30)
        leanX.step(dt, stiffness: 120, damping: 13); leanY.step(dt, stiffness: 120, damping: 13)
        tilt.step(dt, stiffness: 110, damping: 12)
        squashX.step(dt, stiffness: 260, damping: 11); squashY.step(dt, stiffness: 260, damping: 11)
        lids.step(dt, stiffness: 220, damping: 24)
        return announce
    }
}

public enum BiscuitTemper: String, CaseIterable, Sendable {
    case patient, usual, touchy

    var fuse: Int { switch self { case .patient: 2; case .usual: 0; case .touchy: -1 } }

    var linger: Double { switch self { case .patient: 0.5; case .usual: 1; case .touchy: 1.5 } }
}
