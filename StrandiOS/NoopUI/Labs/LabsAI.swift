import UIKit
import StrandImport

enum NoopLabAI {

    @MainActor static var provider: AIProvider? {
        #if DEBUG

        if CommandLine.arguments.contains("--noop-lab-ai-demo") { return .openAI }
        #endif
        guard FoodAI.canPhotograph, let (provider, _, _) = try? FoodAI.gate() else { return nil }
        return provider
    }

    private static func consentKey(_ provider: AIProvider) -> String { "labs.ai.consent.\(provider.rawValue)" }

    static func hasConsent(_ provider: AIProvider) -> Bool {
        UserDefaults.standard.bool(forKey: consentKey(provider))
    }

    static func giveConsent(_ provider: AIProvider) {
        UserDefaults.standard.set(true, forKey: consentKey(provider))
    }

    static let prompt = """
    You read a medical laboratory report photo. Reply with JSON only, no prose:
    {"date":"YYYY-MM-DD","rows":[{"name":"...","short":"...","value":"...","unit":"...","range":"..."}]}
    One row per result on the page, in the page's order. "name" is the marker's standard English name;
    "short" is the short name printed beside it (HGB, PLT, LPLTs), or empty. "value", "unit" and "range"
    are exactly as printed, with a dot as the decimal point. A white-cell type printed as a percentage and a
    count gives two rows, the percentage with unit "%". "date" is when the sample was taken, or empty.
    Leave out everything about the person: names, ID and insurance numbers, birth date, age, address,
    doctors and signatures. Do not judge or explain the results.
    """

    static func jpeg(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longSide = max(image.size.width, image.size.height)
        let scale = min(1, 2000 / max(longSide, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawn = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return drawn.jpegData(compressionQuality: 0.8)
    }

    @MainActor static func read(_ data: Data) async -> LabReportReader.AIRead? {
        guard let (provider, model, key) = try? FoodAI.gate(), let jpeg = jpeg(data) else { return nil }
        let reply = try? await FoodAI.vision(provider: provider, model: model, key: key, jpeg: jpeg,
                                             text: "Read every result on this laboratory report.",
                                             systemPrompt: prompt, session: .shared)
        return reply.flatMap(LabReportReader.aiRead)
    }
}
