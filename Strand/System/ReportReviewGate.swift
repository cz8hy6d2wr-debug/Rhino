import Foundation

struct ReportReviewGate {

    let entries: [FileExport.BundleEntry]
    private(set) var isCleared: Bool = false

    init(entries: [FileExport.BundleEntry]) { self.entries = entries }

    static let notShownInline: Set<String> = [
        "screenshot.png", "raw-capture.jsonl", "oura-raw.jsonl", "oura-ibihr.jsonl", "oura-activity.jsonl",
    ]

    static let maxInlineBytes = 1024 * 1024

    var previewText: String {
        let textBlocks = entries.compactMap { entry -> String? in
            guard !Self.notShownInline.contains(entry.name), entry.data.count <= Self.maxInlineBytes,
                  let text = String(data: entry.data, encoding: .utf8) else { return nil }
            return "=== \(entry.name) ===\n\(text)"
        }.joined(separator: "\n\n")

        let binaryNames = entries.compactMap { entry -> String? in
            if Self.notShownInline.contains(entry.name) || entry.data.count > Self.maxInlineBytes { return entry.name }
            return String(data: entry.data, encoding: .utf8) == nil ? entry.name : nil
        }
        guard !binaryNames.isEmpty else { return textBlocks }
        let note = "=== attached (not shown above) ===\n" + binaryNames.joined(separator: "\n")
        return textBlocks.isEmpty ? note : textBlocks + "\n\n" + note
    }

    mutating func confirm() { isCleared = true }

    mutating func cancel() { isCleared = false }
}
