import Foundation
import WhoopProtocol

@MainActor
final class UpdateChecker: ObservableObject {

    enum State: Equatable {
        case idle
        case checking
        case upToDate(version: String)
        case available(version: String, url: URL, notes: String)
        case failed
    }

    @Published var state: State = .idle

    private static let endpoint = URL(string: "https://api.github.com/repos/cz8hy6d2wr-debug/Rhino/releases/latest")!

    struct Release: Equatable {
        let version: String
        let url: URL
        let notes: String
    }

    static func fetchLatest() async -> Release? {
        do {
            var req = URLRequest(url: Self.endpoint, timeoutInterval: 12)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String,
                  let urlString = json["html_url"] as? String,
                  let url = URL(string: urlString) else { return nil }
            let bare = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag

            let latest = bare.components(separatedBy: "-").first ?? bare
            return Release(version: latest, url: url, notes: cleanNotes(json["body"] as? String ?? ""))
        } catch {
            return nil
        }
    }

    #if os(iOS)

    static func fetchAuraReleases() async -> [AuraRelease] {
        guard let url = URL(string: "https://api.github.com/repos/cz8hy6d2wr-debug/Rhino/releases?per_page=30") else { return [] }
        do {
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return list.compactMap { AuraRelease(gitHub: $0, cleanNotes: cleanNotes) }
        } catch {
            return []
        }
    }
    #endif

    func check(currentVersion: String) {
        guard state != .checking else { return }
        state = .checking
        Task {
            guard let release = await Self.fetchLatest() else {
                state = .failed
                return
            }
            state = VersionCheck.isNewer(release.version, than: currentVersion)
                ? .available(version: release.version, url: release.url, notes: release.notes)
                : .upToDate(version: release.version)
        }
    }

    static func cleanNotes(_ body: String) -> String {
        var s = body.components(separatedBy: "Downloads").first ?? body
        for marker in ["**", "## ", "# "] { s = s.replacingOccurrences(of: marker, with: "") }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 700 { s = String(s.prefix(700)).trimmingCharacters(in: .whitespacesAndNewlines) + "…" }
        return s
    }
}
