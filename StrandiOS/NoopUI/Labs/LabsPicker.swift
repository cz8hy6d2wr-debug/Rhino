import SwiftUI
import UIKit
import PhotosUI
import PDFKit
import UniformTypeIdentifiers
import StrandImport
import StrandDesign
import WhoopStore

struct NoopLabUploadHero: View {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                card("Scan", "waveform.path.ecg.rectangle", lines: ["DEXA", "ECG", "Imaging"])
                    .rotationEffect(.degrees(shown ? 9 : 0)).offset(x: shown ? 84 : 0, y: shown ? 10 : 0)
                card("Notes", "doc.text", lines: ["Doctor's letter", "Discharge", "Follow-up"])
                    .rotationEffect(.degrees(shown ? -9 : 0)).offset(x: shown ? -84 : 0, y: shown ? 10 : 0)
                card("Blood test", "drop.fill", lines: ["Vitamin D  32", "LDL  118", "HbA1c  5.4"], lead: true)
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Add your health records").font(NoopHTMLFont.outfit(24, weight: .light)).foregroundStyle(NoopHTMLColor.ink)
                Text("Photos of each page, or the PDF from your lab").font(NoopHTMLFont.sans(15)).foregroundStyle(NoopHTMLColor.copy)

                Text("\(Image(systemName: "lock.fill"))  \(Text(NoopLabAI.provider == nil ? "Read and kept on this phone" : "Kept on this phone; sent to Svea's model only after you say yes"))")
                .font(NoopHTMLFont.sans(13, weight: .medium)).foregroundStyle(NoopHTMLColor.faint)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 8).padding(.bottom, 6)
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(.spring(duration: 0.6, bounce: 0.15).delay(0.1)) { shown = true } }
        }
    }

    private func card(_ title: String, _ symbol: String, lines: [String], lead: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(lead ? NoopHTMLColor.warm : NoopHTMLColor.copy)
                Text(title).font(NoopHTMLFont.sans(12, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            }
            ForEach(lines, id: \.self) { line in
                Text(line).font(NoopHTMLFont.sans(10.5)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
            }
        }
        .padding(12)
        .frame(width: 118, height: 128, alignment: .topLeading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(lead ? NoopHTMLColor.warm.opacity(0.5) : NoopHTMLColor.border, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

struct NoopLabPicker: View {
    var navigation: NoopNavigation
    @ObservedObject var draft: NoopLabReviewDraft
    @State private var photoSource: NoopLabPhotoSource?
    @State private var choosingPDF = false

    var body: some View {
        NoopScreen(topInset: NoopSpace.m) {
            VStack(alignment: .leading, spacing: 0) {
                header

                VStack(alignment: .leading, spacing: 13) {
                    NoopLabUploadHero()
                    takePhotoButton
                    chooseFromPhotosRow
                    byHandRow
                    footnote
                }
                .padding(.top, 6)
            }
        }

        .sheet(item: $photoSource) { source in
            NoopLabPhotoPicker(source: source) { photos in
                photoSource = nil
                if !photos.isEmpty { accept(photos) }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $choosingPDF, allowedContentTypes: [.pdf]) { result in
            guard case let .success(url) = result else { return }
            acceptPDF(url)
        }
    }

    private var header: some View {
        NoopSheetHeader(title: "Add results") { navigation.labPickerPresented = false }
            .padding(.bottom, 6)
    }

    private var takePhotoButton: some View {
        Button {
            photoSource = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .library
        } label: {
            HStack(spacing: 9) {
                NoopCanonicalGlyph(name: .camera, size: 19, color: Color(hex: 0x1E1405))
                Text("Take a photo")
                    .font(NoopHTMLFont.sans(17, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x1E1405))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(NoopHTMLColor.warm)
            )
        }
        .buttonStyle(NoopPlainHitStyle())
    }

    private var chooseFromPhotosRow: some View {
        VStack(alignment: .leading, spacing: NoopSpace.headerToCard) {
            Text("Or pick the pages you already have")
                .font(NoopHTMLFont.sans(11, weight: .semibold))
                .noopCapsTracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(Color(hex: 0x6C7570))
                .padding(.horizontal, 2)
            Button { photoSource = .library } label: {
                HStack(spacing: 10) {
                    NoopCanonicalGlyph(name: .file, size: 19, color: NoopHTMLColor.warm)
                    Text("Choose from Photos")
                        .font(NoopHTMLFont.sans(16, weight: .medium))
                    Spacer()
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                .padding(.horizontal, NoopSpace.cardPadding)
                .frame(height: 54)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
            }
            .buttonStyle(NoopPlainHitStyle())
            Button { choosingPDF = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.warm)
                        .frame(width: 19)
                    Text("Choose a PDF")
                        .font(NoopHTMLFont.sans(16, weight: .medium))
                    Spacer()
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                .padding(.horizontal, NoopSpace.cardPadding)
                .frame(height: 54)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                )
            }
            .buttonStyle(NoopPlainHitStyle())
            .padding(.top, 4)
        }
    }

    private var byHandRow: some View {
        Button {
            draft.beginManual()

            navigation.labPickerPresented = false
            navigation.reset(to: .labs)
            navigation.push(.review)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Enter results by hand")
                        .font(NoopHTMLFont.sans(16))
                        .foregroundStyle(Color(hex: 0xEDF1EF))
                    Text("The nine main markers. Every row is optional.")
                        .font(NoopHTMLFont.sans(13))
                        .foregroundStyle(Color(hex: 0x7F8A85))
                        .lineSpacing(NoopSpecType.lineSpacing(size: 13, cssLineHeight: 1.45, face: NoopSpecType.Face.sansRegular))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                    .fill(NoopHTMLColor.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    )
            )
        }
        .buttonStyle(NoopPlainHitStyle())
        .accessibilityLabel("Enter results by hand")
    }

    private var footnote: some View {
        Text("Cancelling here adds nothing.")
            .font(NoopHTMLFont.sans(13))
            .foregroundStyle(NoopHTMLColor.faint)
            .lineSpacing(NoopSpecType.lineSpacing(size: 13, cssLineHeight: 1.6, face: NoopSpecType.Face.sansRegular))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            .padding(.top, 2)
    }

    private func accept(_ photos: [NoopPickedLabPhoto]) {
        guard draft.begin(photos) else { return }

        navigation.labPickerPresented = false
        navigation.reset(to: .labs)
        Task { await draft.read(photos.map(\.data)) }
    }

    private func acceptPDF(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let pdf = PDFDocument(url: url),
              let pages = draft.begin(pdf: pdf, filename: url.lastPathComponent) else { return }
        navigation.labPickerPresented = false
        navigation.reset(to: .labs)
        Task { await draft.read(pages) }
    }
}
