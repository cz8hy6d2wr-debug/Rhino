#if os(iOS)
import SwiftUI
import StrandFitness
import StrandAnalytics
import UniformTypeIdentifiers
import Security
import WhoopStore
import StrandImport
import StrandTraining

struct NoopLiftImportSheet: View {
    var navigation: NoopNavigation
    @ObservedObject var flow: NoopLiftFlowModel
    @Environment(\.dismiss) private var dismiss
    @State private var reviewing = false

    var body: some View {
        Group {
            if reviewing {
                NoopLiftReviewScreen(navigation: navigation, flow: flow,
                                     inSheet: (back: { noopWithAnimation(NoopMotion.swap) { reviewing = false } }, close: { dismiss() }))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                NoopLiftImportScreen(navigation: navigation, flow: flow,
                                     inSheet: (close: { dismiss() }, review: { noopWithAnimation(NoopMotion.swap) { reviewing = true } }))
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .onAppear { flow.importCommitted = false; flow.importError = nil }
    }
}

struct NoopLiftImportScreen: View {
    var navigation: NoopNavigation
    @ObservedObject var flow: NoopLiftFlowModel
    @State private var choosingFile = false
    @State private var showKey = false
    @State private var showHevy = false
    @State private var keyDraft = ""
    @State private var keySuffix: String?
    @State private var keyMessage: String?

    var inSheet: (close: () -> Void, review: () -> Void)? = nil

    @ViewBuilder
    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if let inSheet {
            ScrollView { content().padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 28) }
                .noopSheetHeader(top: 18) { NoopSheetHeader(title: "Import", close: inSheet.close) }
                .background(NoopCanvasFill())
        } else {
            NoopScreen(bottomInset: 40, topInset: 58) { content() }
        }
    }

    var body: some View {
        page {
            VStack(alignment: .leading, spacing: 14) {
                if inSheet == nil {
                    NoopLiftSheetHeader(label: "Programs", trailing: nil) { navigation.back(or: .liftLibrary) }
                }
                NoopLiftTitle(title: "Bring your lifting across",
                              subtitle: "Import adds sessions. Nothing you already have is changed, replaced or removed, and running it twice does not double anything.")

                VStack(spacing: 9) {
                    importDoor(icon: .file, title: "Choose a file", meta: "a Hevy, Strong, FitNotes or OpenGym export",
                               note: "Everything in the export: sessions, exercises and the sets it contains. An OpenGym plan file adds its routines to Programs.") {
                        choosingFile = true
                    }
                    importDoor(icon: .link, title: HevySync.shared.hasKey ? "Hevy · connected" : "Connect Hevy",
                               meta: "workouts, routines and body, kept in step",
                               note: "Every set of every workout, edits and deletions included. Your key stays in this phone’s Keychain.") {
                        showHevy = true
                    }
                }

                if showKey { keyCard }
                if flow.isReadingImport { readingCard }
                if let error = flow.importError { failureCard(error) }

                VStack(alignment: .leading, spacing: 9) {
                    NoopSectionLabel("What it does to your numbers")
                    Text("Hevy and Strong count warm-ups in a set count. Aura does not: warm-up sets fold away and are left out of every figure a session states.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft).lineSpacing(4)
                    Text("Exercise names are matched to Aura’s own catalogue where they match, and kept exactly as the file wrote them where they do not. Nothing is renamed for you.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft).lineSpacing(4)
                    Text("A Strong file does not say whether its weights are kg or lb, so Aura reads them in the unit you use here (Settings › Units). Set that first if Strong used the other one.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft).lineSpacing(4)
                }
                .padding(16).background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))

                Text("The file stays where it is. Aura reads it, writes its own rows only after review, and never modifies or deletes what you handed it.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy.opacity(0.82))
                    .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
        .onAppear { keySuffix = NoopHevyKeyStore.read().map { String($0.suffix(4)) } }
        .fileImporter(isPresented: $choosingFile,
                      allowedContentTypes: [.commaSeparatedText, .json, .plainText, .data],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    await flow.readImport(url: url)
                    if flow.importResult != nil { if let inSheet { inSheet.review() } else { navigation.push(.liftReview) } }
                }
            case .failure:
                flow.importError = "The file picker did not return a readable file. Nothing was added."
            }
        }
        .sheet(isPresented: $showHevy) { NoopHevyScreen() }
        .sheet(isPresented: Binding(get: { flow.openGymPlan != nil }, set: { if !$0 { flow.openGymPlan = nil } })) {
            if let plan = flow.openGymPlan { NoopOpenGymPlanSheet(plan: plan, flow: flow) }
        }
    }

    private func importDoor(icon: NoopCanonicalGlyphName, title: String, meta: String,
                            note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 13) {
                    NoopCanonicalGlyph(name: icon, size: 21, color: NoopHTMLColor.blue)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text(meta.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy.opacity(0.82))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    NoopChevron()
                }
                Text(note.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy.opacity(0.82))
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, NoopSpace.cardPadding).padding(.vertical, 15)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                NoopSectionLabel(keySuffix == nil ? String(localized: "Hevy key") : String(localized: "Replace the Hevy key"), color: NoopHTMLColor.blueLight)
                Spacer()
                if keySuffix != nil {
                    Button("Remove") {
                        NoopHevyKeyStore.clear(); keySuffix = nil; keyDraft = ""; keyMessage = "Removed from this phone."
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
                    .buttonStyle(NoopPlainHitStyle())
                }
            }
            SecureField("Paste the read-only key", text: $keyDraft)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                .padding(.horizontal, 13).frame(height: 46)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            NoopLiftActionButton(title: keySuffix == nil ? "Keep this key" : "Replace key", disabled: keyDraft.isEmpty) {
                if NoopHevyKeyStore.save(keyDraft) {
                    keySuffix = String(keyDraft.suffix(4)); keyDraft = ""
                    keyMessage = "Stored in this phone’s Keychain."
                } else {
                    keyMessage = "The key could not be stored. Nothing changed."
                }
            }
            if let keyMessage {
                Text(keyMessage.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .padding(16).background(NoopHTMLColor.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.blue.opacity(0.24), lineWidth: 0.5))
    }

    private var readingCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack { NoopSectionLabel("Reading the file", color: NoopHTMLColor.blueLight); Spacer()
                Text("on this phone").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy) }
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.white.opacity(0.07))
                    .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(NoopHTMLColor.blue).frame(width: proxy.size.width * 0.72) }
            }.frame(height: 6)
            Text("Reading does not write anything. Nothing is added until you have seen what it found.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineSpacing(3)
        }
        .padding(16).background(NoopHTMLColor.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.blue.opacity(0.24), lineWidth: 0.5))
    }

    private func failureCard(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The file stopped here").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            failurePart("What happened", error)
            failurePart("Why it stopped", "Guessing which value is a weight or rep count would write numbers nobody measured.")
            failurePart("What you can do", "Export your data from Hevy, Strong, FitNotes or OpenGym and choose that CSV. A screenshot or workout summary cannot be read, and nothing was added.")
            HStack(spacing: 8) {
                NoopLiftActionButton(title: "Pick another file", accent: false) { choosingFile = true }
                NoopLiftActionButton(title: "Leave it", accent: false) {
                    if let inSheet { inSheet.close() } else { navigation.back(or: .liftLibrary) }
                }
            }
        }
        .padding(16).background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func failurePart(_ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(NoopHTMLColor.blueLight).frame(width: 7, height: 7).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                NoopSectionLabel(title)
                Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
#endif
