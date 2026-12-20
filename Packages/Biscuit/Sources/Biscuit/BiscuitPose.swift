import Foundation
public enum BiscuitMood: String, CaseIterable, Identifiable, Sendable {
    case happy, proud, calm, neutral, focused, curious, worried, sleepy, sad, asleep, radiant, playful, surprised, listening, delighted, angry, opinionated, skeptical, scared, confident, annoyed, affectionate, embarrassed, overwhelmed
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}
public enum BiscuitOutfit: String, CaseIterable, Identifiable, Sendable {
    case coach, glasses, nightcap, crown, scarf, headphones, cap, witch, santa, flower
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .witch: "Witch hat"
        case .santa: "Santa hat"
        default: rawValue.capitalized
        }
    }

    public static let hats: Set<BiscuitOutfit> = [.coach, .nightcap, .crown, .cap, .witch, .santa]
}
public enum BiscuitAnimation: String, CaseIterable, Identifiable, Sendable {
    case appear = "aura_arrive"
    case idle = "aura_attention_idle"
    case blink = "aura_lid_pulse"
    case lookAround = "aura_gaze_drift"
    case tap = "aura_delight"
    case think = "aura_consider"
    case bounce = "aura_spring"
    case scrollUp = "aura_scroll_rise"
    case scrollDown = "aura_scroll_fall"
    case hide = "aura_depart"
    case wave = "aura_sway"
    case lookLeft = "aura_gaze_west"
    case lookRight = "aura_gaze_east"
    case lookUp = "aura_gaze_north"
    case lookDown = "aura_gaze_south"
    case doubleBlink = "aura_lid_double"
    case nod = "aura_acknowledge"
    case shake = "aura_decline"
    case stretch = "aura_stretch"
    case celebrate = "aura_celebrate"
    case wink = "aura_wink"
    case startle = "aura_startle"
    case sigh = "aura_sigh"
    case eyeRoll = "aura_eye_roll"
    case shrug = "aura_shrug"
    case yawn = "aura_yawn"

    case peek = "aura_peek"
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .appear: "Appear"
        case .idle: "Idle float"
        case .blink: "Blink"
        case .lookAround: "Look around"
        case .tap: "Tap / giggle"
        case .think: "Think"
        case .bounce: "Bounce"
        case .scrollUp: "Scroll up"
        case .scrollDown: "Scroll down"
        case .hide: "Hide"
        case .wave: "Wave"
        case .lookLeft: "Look left"
        case .lookRight: "Look right"
        case .lookUp: "Look up"
        case .lookDown: "Look down"
        case .doubleBlink: "Double blink"
        case .nod: "Nod"
        case .shake: "Shake"
        case .stretch: "Stretch"
        case .celebrate: "Celebrate"
        case .wink: "Wink"
        case .startle: "Startle"
        case .sigh: "Sigh"
        case .eyeRoll: "Eye roll"
        case .shrug: "Shrug"
        case .yawn: "Yawn"
        case .peek: "Peek"
        }
    }
}

public enum BiscuitFraming: Sendable {
    case body, head

    var zoom: Double { self == .head ? 1.28 : 1 }

    var eyeScale: Double { self == .head ? 1.38 : 1 }

    var eyeDrop: Double { self == .head ? 7 : 0 }
}
public struct BiscuitColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public init(red: Double, green: Double, blue: Double) {
        self.red = red; self.green = green; self.blue = blue
    }
    public init(hex: UInt32) {
        red = Double((hex >> 16) & 255) / 255
        green = Double((hex >> 8) & 255) / 255
        blue = Double(hex & 255) / 255
    }

    public static let goodRecovery = BiscuitColor(hex: 0x4DB872)
    public static let resting = BiscuitColor(hex: 0x26A68F)
    public static let lowRecovery = BiscuitColor(hex: 0xE39A3B)

    public static let toasted = BiscuitColor(hex: 0xC98945)
    var argb: Double {
        func channel(_ x: Double) -> UInt32 { UInt32((min(1, max(0, x.isFinite ? x : 0)) * 255).rounded()) }
        return Double(0xFF000000 | channel(red) << 16 | channel(green) << 8 | channel(blue))
    }
}

struct BiscuitBindings: Decodable, Sendable {
    let nameToObject: [String: [String: Int]]
    let bodyColorTargets: [Int]
}

public enum BiscuitEyeStyle: String, CaseIterable, Sendable {
    case biscuit, oval, wide, sharp
    public var title: String {
        switch self {
        case .biscuit: "Biscuit"
        case .oval: "Oval"
        case .wide: "Wide"
        case .sharp: "Sharp"
        }
    }

    static let smilingMoods: Set<BiscuitMood> = [.happy, .delighted, .playful, .radiant, .affectionate]
}

struct BiscuitScene: Sendable {
    let artboard: PersonalityArtboard
    let bindings: BiscuitBindings
    static let result: Result<BiscuitScene, Error> = Result {
        guard let artboard = try PersonalityLibrary.result.get().artboard(),
              let url = Bundle.module.url(forResource: "noop-aura.bindings", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
        return BiscuitScene(artboard: artboard, bindings: try JSONDecoder().decode(BiscuitBindings.self, from: Data(contentsOf: url)))
    }
    func apply(_ name: String, seconds: Double = 0, loop: Bool = false, mix: Double = 1, to objects: inout [VectorObject]) {
        PersonalityTimeline.apply(artboard.animation(named: name), at: seconds, looping: loop, mix: mix, to: &objects)
    }

    func seconds(of name: String) -> Double? {
        name == BiscuitAnimation.peek.rawValue ? BiscuitPeek.seconds : artboard.animation(named: name)?.seconds
    }
    func applyVisibility(visible: Bool, age: Double, to objects: inout [VectorObject]) {
        if visible, let clip = artboard.animation(named: "aura_arrive"), age >= clip.seconds {apply("aura_visible", to: &objects)}
        else {apply(visible ? "aura_arrive" : "aura_depart", seconds: age, to: &objects)}
    }
    func still(mood: BiscuitMood, outfits: Set<BiscuitOutfit>, color: BiscuitColor, framing: BiscuitFraming = .body, isGhost: Bool = false, cloudPhase: Double = 0, eyes: BiscuitEyeStyle = .biscuit) -> [VectorObject] {
        var objects = artboard.objects
        apply("aura_eye_base", to: &objects)
        apply("aura_visible", to: &objects)
        apply("aura_mood_" + mood.rawValue, to: &objects)
        applyEyes(eyes, mood: mood, thinkAge: nil, objects: &objects)
        apply(isGhost ? "aura_veil_on" : "aura_veil_off", seconds: .greatestFiniteMagnitude, to: &objects)
        for outfit in BiscuitOutfit.allCases { apply("aura_outfit_" + outfit.rawValue + (outfits.contains(outfit) ? "_on" : "_off"), to: &objects) }
        if cloudPhase != 0 { apply("aura_cloud_drift", seconds: cloudPhase, loop: true, to: &objects) }
        tint(color.argb, objects: &objects)
        light(coat: color.argb, breath: 0.5, bloom: 0, objects: &objects)
        frame(framing, objects: &objects)
        return objects
    }

    func applyEyes(_ style: BiscuitEyeStyle, mood: BiscuitMood, thinkAge: Double?, objects: inout [VectorObject]) {
        guard style != .biscuit, let names = bindings.nameToObject["Noop Aura"] else { return }
        for part in ["Aura pupil", "Mood catchlights", "Accent lashes"] {
            for side in ["left", "right"] {
                if let id = names["\(part) \(side)"], objects.indices.contains(id) { objects[id].values["opacity"] = 0 }
            }
        }
        for side in ["left", "right"] {
            if let id = names["Eye style \(style.rawValue) \(side)"], objects.indices.contains(id) { objects[id].values["opacity"] = 1 }
        }
        if BiscuitEyeStyle.smilingMoods.contains(mood) {
            apply("aura_eyes_\(style.rawValue)_happy", seconds: 1, to: &objects)
        }
        if let thinkAge { apply("aura_eyes_\(style.rawValue)_think", seconds: thinkAge, to: &objects) }
    }

    func breatheOutline(at t: Double, objects: inout [VectorObject]) {
        guard let names = bindings.nameToObject["Noop Aura"] else { return }
        for prefix in ["Body contour_v", "Glow contour_v"] {
            for i in 0..<8 {
                guard let id = names["\(prefix)\(i)"], objects.indices.contains(id) else { continue }
                let phase = Double(i) * 0.85
                let swell = 1 + 0.018 * sin(2 * .pi * t / 6 + phase) + 0.012 * sin(2 * .pi * t / 4.1 + phase * 1.7)
                for key in ["x", "y", "inDistance", "outDistance"] {
                    if let value = objects[id].values[key] { objects[id].values[key] = value * swell }
                }
            }
        }
    }

    func light(coat argb: Double, breath: Double, bloom: Double, objects: inout [VectorObject]) {
        guard let names = bindings.nameToObject["Noop Aura"] else { return }
        func set(_ name: String, _ key: String, _ value: (Double) -> Double) {
            if let id = names[name], objects.indices.contains(id) { objects[id].values[key] = value(objects[id].values[key] ?? 0) }
        }
        let bits = UInt32(argb)
        let rgb = [Double((bits >> 16) & 255), Double((bits >> 8) & 255), Double(bits & 255)]
        func color(_ channel: (Double) -> Double) -> Double {
            let c = rgb.map { UInt32(min(255, max(0, channel($0))).rounded()) }
            return Double(0xFF000000 | c[0] << 16 | c[1] << 8 | c[2])
        }

        for i in 0..<8 {
            guard let from = names["Body contour_v\(i)"], let to = names["Haze contour_v\(i)"],
                  objects.indices.contains(from), objects.indices.contains(to) else { continue }
            for key in ["x", "y", "inRotation", "inDistance", "outRotation", "outDistance"] {
                if let value = objects[from].values[key] { objects[to].values[key] = value }
            }
        }
        set("Mist coat clear", "colorValue") { _ in color { $0 * 0.62 } }
        set("Haze tint", "colorValue") { _ in color { $0 + (255 - $0) * 0.6 } }
        let scale = 1.02 + 0.01 * breath + 0.03 * bloom
        set("Haze", "scaleX") { _ in scale }
        set("Haze", "scaleY") { _ in scale }
        set("Haze", "opacity") { _ in min(1, 0.5 + 0.06 * breath + 0.1 * bloom) }
        guard bloom > 0 else { return }
        set("Body tintFeather", "strength") { $0 + 20 * bloom }
    }

    func frame(_ framing: BiscuitFraming, objects: inout [VectorObject]) {
        guard framing != .body, let id = bindings.nameToObject["Noop Aura"]?["Aura eyes"], objects.indices.contains(id) else { return }
        objects[id].values["scaleX", default: 1] *= framing.eyeScale
        objects[id].values["scaleY", default: 1] *= framing.eyeScale
        objects[id].values["y", default: 0] += framing.eyeDrop
    }
    func tint(_ argb: Double, objects: inout [VectorObject]) {
        for id in bindings.bodyColorTargets where objects.indices.contains(id) {objects[id].values["colorValue"] = argb}
    }
}
