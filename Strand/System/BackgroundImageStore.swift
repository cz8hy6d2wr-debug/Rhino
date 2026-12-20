import Foundation
import Combine
import SwiftUI
import StrandDesign

@MainActor
final class BackgroundImageStore: ObservableObject {
    static let shared = BackgroundImageStore()

    struct Recent: Equatable {
        let id: String
        let fillMode: BackgroundFillMode
    }

    @Published private(set) var recents: [Recent] = []

    @Published private(set) var image: Image?

    @Published private(set) var thumbnails: [Image?] = []

    @Published var enabled: Bool {
        didSet { d.set(enabled, forKey: BackgroundImagePrefs.enabledKey) }
    }

    private let d = UserDefaults.standard

    var fillMode: BackgroundFillMode { recents.first?.fillMode ?? .fill }

    var isActive: Bool { enabled && image != nil }

    var hasImage: Bool { image != nil }

    private init() {
        enabled = d.bool(forKey: BackgroundImagePrefs.enabledKey)
        var list = Self.parse(d.string(forKey: BackgroundImagePrefs.recentsKey) ?? "")
            .filter { Self.fileExists($0.id) }

        if list.isEmpty, d.bool(forKey: BackgroundImagePrefs.presentKey), Self.fileExists("background.jpg") {
            list = [Recent(id: "background.jpg",
                           fillMode: BackgroundFillMode.resolve(d.string(forKey: BackgroundImagePrefs.fillModeKey) ?? ""))]
        }
        let capped = Array(list.prefix(Self.maxRecents))
        recents = capped

        Self.gcOrphans(keeping: Set(capped.map(\.id)))
        image = capped.first.flatMap { Self.fullImage(id: $0.id) }
        thumbnails = capped.map { Self.thumbnail(id: $0.id) }
        persist()
    }

    func setImage(from data: Data) {
        let jpeg = AvatarImage.downscaledJPEG(from: data, maxDimension: Self.maxDimension, quality: 0.9) ?? data
        guard PlatformImage(data: jpeg) != nil else { return }
        let id = "bg-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        guard let url = try? Self.fileURL(id: id, create: true) else { return }
        do { try jpeg.write(to: url, options: .atomic) } catch { return }

        let next = Array(([Recent(id: id, fillMode: fillMode)] + recents).prefix(Self.maxRecents))
        for r in recents where !next.contains(r) {
            if let u = try? Self.fileURL(id: r.id, create: false) { try? FileManager.default.removeItem(at: u) }
        }
        recents = next
        refresh()

        if !enabled { enabled = true }
        persist()
    }

    func applyRecent(_ index: Int) {
        guard recents.indices.contains(index), index != 0 else { return }
        let chosen = recents[index]
        recents = [chosen] + recents.enumerated().filter { $0.offset != index }.map { $0.element }
        refresh()
        if !enabled { enabled = true }
        persist()
    }

    func setFillMode(_ mode: BackgroundFillMode) {
        guard !recents.isEmpty else {
            d.set(mode.rawValue, forKey: BackgroundImagePrefs.fillModeKey)
            return
        }
        recents = recents.enumerated().map { $0.offset == 0 ? Recent(id: $0.element.id, fillMode: mode) : $0.element }
        persist()
    }

    func clearImage() {
        guard let removed = recents.first else { return }
        if let u = try? Self.fileURL(id: removed.id, create: false) { try? FileManager.default.removeItem(at: u) }
        recents = Array(recents.dropFirst())
        refresh()
        persist()
    }

    private func refresh() {
        image = recents.first.flatMap { Self.fullImage(id: $0.id) }
        thumbnails = recents.map { Self.thumbnail(id: $0.id) }
    }

    private func persist() {
        d.set(Self.serialize(recents), forKey: BackgroundImagePrefs.recentsKey)
        d.set(fillMode.rawValue, forKey: BackgroundImagePrefs.fillModeKey)
        d.set(!recents.isEmpty, forKey: BackgroundImagePrefs.presentKey)
    }

    static let maxRecents = 3

    private static let maxDimension: CGFloat = 2560

    static func serialize(_ list: [Recent]) -> String {
        list.map { "\($0.id),\($0.fillMode.rawValue)" }.joined(separator: ";")
    }

    static func parse(_ s: String) -> [Recent] {
        s.split(separator: ";").compactMap { entry -> Recent? in
            let parts = entry.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            return Recent(id: String(parts[0]), fillMode: BackgroundFillMode.resolve(String(parts[1])))
        }
    }

    private static func fullImage(id: String) -> Image? {
        guard let url = try? fileURL(id: id, create: false),
              let data = try? Data(contentsOf: url),
              let platform = PlatformImage(data: data) else { return nil }
        return Image(platformImage: platform)
    }

    private static func thumbnail(id: String) -> Image? {
        guard let url = try? fileURL(id: id, create: false),
              let data = try? Data(contentsOf: url),
              let jpeg = AvatarImage.downscaledJPEG(from: data, maxDimension: 256, quality: 0.85),
              let platform = PlatformImage(data: jpeg) else { return nil }
        return Image(platformImage: platform)
    }

    private static func fileExists(_ id: String) -> Bool {
        guard let url = try? fileURL(id: id, create: false) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    private static func fileURL(id: String, create: Bool) throws -> URL {
        let dir = try dirURL(create: create)
        return dir.appendingPathComponent(id, isDirectory: false)
    }

    private static func dirURL(create: Bool = false) throws -> URL {
        let fm = FileManager.default
        let dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                             appropriateFor: nil, create: create)
            .appendingPathComponent("OpenWhoop", isDirectory: true)
        if create { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        return dir
    }

    private static func gcOrphans(keeping kept: Set<String>) {
        guard let dir = try? dirURL(create: false),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where (name.hasPrefix("bg-") || name == "background.jpg") && !kept.contains(name) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }
}

struct BackgroundImageBackdrop: View {
    @ObservedObject private var store = BackgroundImageStore.shared

    var body: some View {
        if let image = store.image {
            scaled(image)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func scaled(_ image: Image) -> some View {
        switch store.fillMode {
        case .fill:
            image.resizable().scaledToFill()
        case .fit:

            image.resizable().scaledToFit()
        case .stretch:

            image.resizable()
        case .tile:

            image.resizable(resizingMode: .tile)
        }
    }
}
