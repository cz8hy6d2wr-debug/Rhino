import Foundation

public struct AuraRelease: Equatable, Sendable {

    public enum Kind: String, Equatable, Sendable {

        case beta

        case major

        case release
    }

    public let version: String
    public let build: Int
    public let prerelease: Bool
    public let name: String
    public let url: URL
    public let notes: String

    public let body: String

    public let ipaURL: URL?
    public let ipaName: String?
    public let ipaSize: Int64

    public init(version: String, build: Int, prerelease: Bool, name: String, url: URL, notes: String,
                body: String = "", ipaURL: URL? = nil, ipaName: String? = nil, ipaSize: Int64 = 0) {
        self.version = version
        self.build = build
        self.prerelease = prerelease
        self.name = name
        self.url = url
        self.notes = notes
        self.body = body
        self.ipaURL = ipaURL
        self.ipaName = ipaName
        self.ipaSize = ipaSize
    }

    public init?(gitHub json: [String: Any], cleanNotes: (String) -> String = { $0 }) {
        let assets = json["assets"] as? [[String: Any]] ?? []
        let ipa = assets.first { ($0["name"] as? String)?.hasSuffix(".ipa") == true }
        guard json["draft"] as? Bool != true,
              let tag = json["tag_name"] as? String,
              let parsed = Self.parseTag(tag) ?? Self.parsePlainTag(tag, ipaName: ipa?["name"] as? String),
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)) else { return nil }
        let body = json["body"] as? String ?? ""

        let link = (ipa?["browser_download_url"] as? String).flatMap(URL.init(string:))
            .flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
        self.init(version: parsed.version, build: parsed.build,
                  prerelease: json["prerelease"] as? Bool ?? false,
                  name: json["name"] as? String ?? "",
                  url: page, notes: cleanNotes(body), body: body,
                  ipaURL: link, ipaName: link == nil ? nil : ipa?["name"] as? String,
                  ipaSize: (ipa?["size"] as? NSNumber)?.int64Value ?? 0)
    }

    public static func onChannel(_ releases: [AuraRelease], betas: Bool) -> [AuraRelease] {
        betas ? releases : releases.filter { !$0.prerelease }
    }

    public static func parseTag(_ tag: String) -> (version: String, build: Int)? {
        var t = Substring(tag.trimmingCharacters(in: .whitespaces))
        if t.first == "v" || t.first == "V" { t = t.dropFirst() }
        let parts = t.components(separatedBy: "-aura.")
        guard parts.count == 2, !parts[0].isEmpty, let build = Int(parts[1]) else { return nil }
        return (parts[0], build)
    }

    public static func parsePlainTag(_ tag: String, ipaName: String?) -> (version: String, build: Int)? {
        var t = Substring(tag.trimmingCharacters(in: .whitespaces))
        if t.first == "v" || t.first == "V" { t = t.dropFirst() }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let name = ipaName, name.hasSuffix(".ipa"),
              let marker = name.range(of: "-aura.", options: .backwards),
              let build = Int(name[marker.upperBound...].dropLast(4)) else { return nil }
        return (String(t), build)
    }

    public func kind(installedVersion: String) -> Kind {
        if prerelease { return .beta }
        let mine = VersionCheck.segments(installedVersion).first ?? 0
        let theirs = VersionCheck.segments(version).first ?? 0
        return theirs > mine ? .major : .release
    }

    public static func announcements(_ releases: [AuraRelease], installedBuild: Int) -> [AuraRelease] {
        let newer = releases.filter { $0.build > installedBuild }.sorted { $0.build > $1.build }
        let stable = newer.first { !$0.prerelease }
        let beta = newer.first { $0.prerelease && $0.build > (stable?.build ?? installedBuild) }
        return [beta, stable].compactMap { $0 }
    }
}
