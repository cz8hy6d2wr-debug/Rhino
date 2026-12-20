import Foundation
import UIKit

struct CoachIdentity: Codable, Equatable {

    var name: String

    var avatar: CoachAvatar

    var voice: CoachVoice

    init(name: String, avatar: CoachAvatar, voice: CoachVoice) {
        self.name = name
        self.avatar = avatar
        self.voice = voice
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? CoachIdentity.svea.name
        self.avatar = try c.decodeIfPresent(CoachAvatar.self, forKey: .avatar) ?? CoachIdentity.svea.avatar
        self.voice = (try c.decodeIfPresent(String.self, forKey: .voice)
            .flatMap(CoachVoice.init(rawValue:))) ?? CoachIdentity.svea.voice
    }

    private enum CodingKeys: String, CodingKey { case name, avatar, voice }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(avatar, forKey: .avatar)
        try c.encode(voice.rawValue, forKey: .voice)
    }

    static let svea = CoachIdentity(name: "Svea", avatar: .bundled("svea-avatar"), voice: .warm)

    static let marv = CoachIdentity(name: "Marv", avatar: .bundled("marv-avatar"), voice: .grounded)

    static let `default` = svea

    var identityPreamble: String {
        let named = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let who = named.isEmpty ? "the user's coach" : "\(named), the user's coach"
        let lean = voice.nuance.isEmpty ? "" : " " + voice.nuance
        return "You are \(who).\(lean)"
    }
}

enum CoachAvatar: Codable, Equatable {
    case preset(String)
    case bundled(String)
    case photo(String)

    static let presetSymbols: [String] = [
        "figure.mind.and.body",
        "figure.strengthtraining.traditional",
        "figure.run",
        "figure.cooldown",
        "sparkles",
        "leaf.fill",
        "flame.fill",
        "bolt.heart.fill",
        "person.crop.circle.fill",
    ]

    private enum CodingKeys: String, CodingKey { case kind, value }
    private enum Kind: String, Codable { case preset, bundled, photo }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        let value = try c.decode(String.self, forKey: .value)
        switch kind {
        case .preset:  self = .preset(value)
        case .bundled: self = .bundled(value)
        case .photo:   self = .photo(value)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .preset(let s):  try c.encode(Kind.preset, forKey: .kind); try c.encode(s, forKey: .value)
        case .bundled(let s): try c.encode(Kind.bundled, forKey: .kind); try c.encode(s, forKey: .value)
        case .photo(let s):   try c.encode(Kind.photo, forKey: .kind); try c.encode(s, forKey: .value)
        }
    }
}

enum CoachVoice: String, Codable, CaseIterable, Identifiable {
    case warm, grounded, neutral

    var id: String { rawValue }

    var label: String {
        switch self {
        case .warm:     return "Warm"
        case .grounded: return "Grounded"
        case .neutral:  return "Neutral"
        }
    }

    var nuance: String {
        switch self {
        case .warm:
            return "Lean a little warmer and more encouraging in how you phrase things — without going soft on the substance."
        case .grounded:
            return "Lean a little more matter-of-fact and steady in how you phrase things — without going cold."
        case .neutral:
            return ""
        }
    }
}

@MainActor
final class CoachIdentityStore: ObservableObject {
    static let shared = CoachIdentityStore()

    @Published var identity: CoachIdentity {
        didSet { persist() }
    }

    private static let key = "coach.identity"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(CoachIdentity.self, from: data) {
            identity = decoded
        } else {
            identity = .default
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(identity) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    func applyPreset(_ preset: CoachIdentity) {
        deletePhotoIfNeeded(currentlyKeeping: preset.avatar)
        identity = preset
    }

    func setPreset(symbol: String) {
        deletePhotoIfNeeded(currentlyKeeping: .preset(symbol))
        identity.avatar = .preset(symbol)
    }

    func setName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        identity.name = trimmed
    }

    func setVoice(_ voice: CoachVoice) {
        identity.voice = voice
    }

    private static var photoDirectory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("com.noopapp.noop", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func photoURL(_ filename: String) -> URL {
        photoDirectory.appendingPathComponent(filename)
    }

    @discardableResult
    func setPhoto(_ data: Data) -> Bool {
        let filename = "coach-avatar-\(UUID().uuidString).img"
        do {
            try data.write(to: Self.photoURL(filename), options: .atomic)
        } catch {
            return false
        }
        deletePhotoIfNeeded(currentlyKeeping: .photo(filename))
        identity.avatar = .photo(filename)
        return true
    }

    func photoData() -> Data? {
        guard case .photo(let filename) = identity.avatar else { return nil }
        return try? Data(contentsOf: Self.photoURL(filename))
    }

    private func deletePhotoIfNeeded(currentlyKeeping next: CoachAvatar) {
        guard case .photo(let old) = identity.avatar else { return }
        if case .photo(let keep) = next, keep == old { return }
        try? FileManager.default.removeItem(at: Self.photoURL(old))
    }
}
