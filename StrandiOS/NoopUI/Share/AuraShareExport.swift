#if os(iOS)
import Photos
import SwiftUI
import UIKit

@MainActor
enum AuraShareExport {

    static func render(_ card: AuraShareCardView) -> UIImage? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = card.backdrop != .clear
        return renderer.uiImage
    }

    static func file(_ image: UIImage, named name: String) -> URL? {
        guard let data = image.pngData() else { return nil }
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe) · Aura.png")
        return (try? data.write(to: url, options: .atomic)) == nil ? nil : url
    }

    static func copy(_ image: UIImage) {
        guard let data = image.pngData() else { return }
        UIPasteboard.general.setData(data, forPasteboardType: "public.png")
    }

    static func copy(text: String) {
        UIPasteboard.general.string = text
    }

    enum SaveError: Error { case denied, failed }

    static func save(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.denied }
        guard let data = image.pngData() else { throw SaveError.failed }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }

    static var metaAppID: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "AuraMetaAppID") as? String,
              !id.isEmpty, !id.hasPrefix("$(") else { return nil }
        return id
    }

    static var canShareToStories: Bool {
        guard metaAppID != nil, let url = URL(string: "instagram-stories://share") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    static func shareToStories(sticker: UIImage, background: UIImage?, top: Color, bottom: Color) {
        guard let id = metaAppID, let png = sticker.pngData(),
              let url = URL(string: "instagram-stories://share?source_application=\(id)") else { return }
        var item: [String: Any] = [
            "com.instagram.sharedSticker.stickerImage": png,
            "com.instagram.sharedSticker.backgroundTopColor": hex(top),
            "com.instagram.sharedSticker.backgroundBottomColor": hex(bottom),
        ]
        if let bg = background?.jpegData(compressionQuality: 0.92) {
            item["com.instagram.sharedSticker.backgroundImage"] = bg
        }
        UIPasteboard.general.setItems([item], options: [.expirationDate: Date().addingTimeInterval(300)])
        UIApplication.shared.open(url)
    }

    private static func hex(_ c: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

struct AuraShareCamera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
#endif
