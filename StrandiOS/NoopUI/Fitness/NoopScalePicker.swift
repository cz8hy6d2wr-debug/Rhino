#if os(iOS)
import SwiftUI
import ScaleProtocol

struct NoopScalePicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.noopAccent) private var accent
    @State private var query = ""

    private var groups: [(brand: String, entries: [ScaleCatalogEntry])] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return ScaleCatalog.byBrand }
        return ScaleCatalog.byBrand.compactMap { group in
            let found = group.entries.filter { entry in
                let text = "\(entry.brand) \(entry.model)".lowercased()
                return words.allSatisfy { text.contains($0) }
            }
            return found.isEmpty ? nil : (group.brand, found)
        }
    }

    private var showsS400: Bool {
        let words = query.lowercased().split(separator: " ")
        return words.allSatisfy { "xiaomi s400".contains($0) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: NoopSpace.l) {
                searchField
                if showsS400 { checkedCard }
                if !groups.isEmpty {
                    Text("These read correctly against recorded data, but haven't been tried on a real scale yet.")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, NoopSpace.xxs)
                        .padding(.top, NoopSpace.xs)
                }
                ForEach(groups, id: \.brand) { group in brandCard(group.brand, group.entries) }
                if groups.isEmpty && !showsS400 { noMatch }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.xs)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .top, spacing: 0) {
            NoopSheetHeader(title: "Your scale") { dismiss() }
                .padding(.horizontal, NoopSpace.l)
                .padding(.vertical, NoopSpace.s)
                .background(NoopHTMLColor.canvas)
        }
        .background(NoopCanvasFill())
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var searchField: some View {
        HStack(spacing: NoopSpace.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(NoopHTMLColor.faint)
            TextField("Search brand or model", text: $query)
                .font(NoopHTMLFont.sans(NoopType.subhead))
                .foregroundStyle(NoopHTMLColor.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NoopHTMLColor.faint)
                        .frame(width: 28, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, NoopSpace.m)
        .frame(minHeight: 48)
        .background(Color.white.opacity(0.07), in: Capsule())
    }

    private var checkedCard: some View {
        Button { choose(NoopScaleSettings.s400) } label: {
            HStack(spacing: NoopSpace.m) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(accent.fill)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Xiaomi S400")
                        .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text("Checked on a real scale. Body composition, heart rate, only listens.")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                mark(selection == NoopScaleSettings.s400)
            }
            .padding(NoopSpace.m)
            .background(accent.fill.opacity(0.1), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                    .strokeBorder(accent.fill.opacity(0.28), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func brandCard(_ brand: String, _ entries: [ScaleCatalogEntry]) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text(brand.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                .foregroundStyle(NoopHTMLColor.copy)
                .padding(.horizontal, NoopSpace.xxs)
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, NoopSpace.m)
                    }
                    row(entry)
                }
            }
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        }
    }

    private func row(_ entry: ScaleCatalogEntry) -> some View {
        Button { choose(entry.id) } label: {
            HStack(spacing: NoopSpace.s) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.model.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(entry.composition ? "Weight and body composition" : "Weight only")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                    Self.needs(entry)
                }
                Spacer(minLength: NoopSpace.s)
                mark(selection == entry.id)
            }
            .padding(.horizontal, NoopSpace.m)
            .padding(.vertical, NoopSpace.s)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityAddTraits(selection == entry.id ? .isSelected : [])
    }

    @ViewBuilder private static func needs(_ entry: ScaleCatalogEntry) -> some View {
        let lines = notes(entry)
        if !lines.isEmpty {
            HStack(spacing: NoopSpace.xs) {
                ForEach(lines, id: \.title) { line in
                    Label(line.title, systemImage: line.symbol)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(NoopHTMLColor.amber)
                }
            }
        }
    }

    private static func notes(_ entry: ScaleCatalogEntry) -> [(title: String, symbol: String)] {
        var lines: [(title: String, symbol: String)] = []
        switch entry.setup {
        case .ownerKey: lines.append((String(localized: "Needs a key"), "key"))
        case .ownerAddress: lines.append((String(localized: "Needs its address"), "number"))
        case .none: break
        }
        if entry.writes == .userProfile { lines.append(("Stores a profile", "person.crop.circle.badge.plus")) }
        return lines
    }

    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundStyle(on ? accent.fill : NoopHTMLColor.faint.opacity(0.5))
            .contentTransition(.symbolEffect(.replace))
            .accessibilityHidden(true)
    }

    private var noMatch: some View {
        VStack(spacing: NoopSpace.xs) {
            Text("No scale by that name")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                .foregroundStyle(NoopHTMLColor.ink)
            Text("If yours uses the Bluetooth weight standard, Any other scale may work.")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center)
            NoopActionButton(title: "Show all scales", variant: .plain, size: .small, fullWidth: false) { query = "" }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, NoopSpace.xl)
    }

    private func choose(_ id: String) {
        noopWithAnimation(.spring(duration: 0.18, bounce: 0)) { selection = id }
        Task {
            try? await Task.sleep(for: .seconds(0.22))
            dismiss()
        }
    }
}

struct NoopScaleDriverSetup: View {
    let entry: ScaleCatalogEntry
    @State private var saved: [String: String]
    @State private var showingGuide = false

    init(entry: ScaleCatalogEntry) {
        self.entry = entry
        _saved = State(initialValue: NoopScaleDriverStore.load(entry.id))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            if entry.writes == .userProfile {
                NoopToggleRow(title: "Store my profile on this scale",
                              subtitle: "This scale needs your age, sex and height, and may take a free user slot. Nothing is removed, and other people's slots stay as they are.",
                              isOn: Binding(get: { saved[ScaleCatalogEntry.allowProfileKey] == "true" },
                                            set: { store(ScaleCatalogEntry.allowProfileKey, $0 ? "true" : "") }))
            }
            ForEach(entry.setupFields, id: \.key) { field in
                VStack(alignment: .leading, spacing: NoopSpace.xxs) {
                    Text(field.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Group {
                        let text = Binding(get: { saved[field.key] ?? "" }, set: { store(field.key, $0) })
                        if field.secret { SecureField(field.hint, text: text) } else { TextField(field.hint, text: text) }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .padding(NoopSpace.s)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                }
            }
            if entry.setup != .none {
                NoopActionButton(title: "What do I need here, and how do I get it?", variant: .plain, size: .small) { showingGuide = true }
                    .sheet(isPresented: $showingGuide) {
                        NoopScaleKeyGuide(kind: entry.id == "xiaomi-s800" ? .xiaomi : .huawei)
                    }
            }
            if entry.mixesPeople {
                Text("This scale doesn't record who stepped on, so Noop only takes the weigh-in you do with Measure now open.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func store(_ key: String, _ value: String) {
        saved[key] = value.isEmpty ? nil : value
        NoopScaleDriverStore.save(saved, id: entry.id)
    }
}

struct NoopScaleKeyGuide: View {
    enum Kind { case xiaomi, huawei }

    let kind: Kind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.noopAccent) private var accent

    private static let extractor = URL(string: "https://github.com/PiotrMachowski/Xiaomi-cloud-tokens-extractor")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.xl) {
                switch kind {
                case .xiaomi: xiaomi
                case .huawei: huawei
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.xs)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            NoopSheetHeader(title: kind == .xiaomi ? "Your scale key" : "Huawei and Honor setup") { dismiss() }
                .padding(.horizontal, NoopSpace.l)
                .padding(.vertical, NoopSpace.s)
                .background(NoopHTMLColor.canvas)
        }
        .background(NoopCanvasFill())
    }

    @ViewBuilder private var xiaomi: some View {
        paragraph("Your scale encrypts every weigh-in it sends. Its key lets this phone read them, with no Xiaomi app or server involved. It's 32 letters and numbers, is unique to your scale, and stays in this phone's keychain.")
        steps("How to get it", [
            "Set up the scale in Xiaomi Home and weigh in once.",
            "On a computer, run Xiaomi Cloud Tokens Extractor.",
            "Sign in with your Xiaomi account. The QR code option avoids typing your password.",
            "Find your scale in the list and copy its BLE key.",
            "Paste it here, in Settings.",
        ])
        Link(destination: Self.extractor) {
            Label("Open the tool's page", systemImage: "arrow.up.right")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                .foregroundStyle(accent.fill)
                .frame(minHeight: 44)
        }
        note("Before you run it", "It's a free community tool, not made by Xiaomi or Noop, and it signs in to your Xiaomi account from your computer. Noop never sees that sign-in. Use it only if you're comfortable with that.")
        note("If it stops working", "If Noop stops reading your scale after you add it to Xiaomi Home again, get the key again.")
    }

    @ViewBuilder private var huawei: some View {
        paragraph("These scales encrypt their data using their Bluetooth address, and iPhones hide that address from apps, so you have to enter it yourself. Scale 3, Scale 2 Pro and other newer models also need three keys: CAK, C1 and C2.")
        note("The hard part", "Huawei doesn't show the keys anywhere, and Noop has no simple way to get them. Getting them means pulling them out of Huawei's app on your own. Until every value is in, Measure now can't start with this scale.")
        note("Our advice", "Unless you already have these values, this scale isn't practical with Noop yet.")
    }

    private func paragraph(_ text: String) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.subhead))
            .foregroundStyle(NoopHTMLColor.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func steps(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                .foregroundStyle(NoopHTMLColor.copy)
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {
                    Text("\(index + 1)")
                        .font(NoopHTMLFont.outfit(NoopType.subhead, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(accent.fill)
                        .frame(width: 18, alignment: .leading)
                    Text(line.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private func note(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xxs) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                .foregroundStyle(NoopHTMLColor.ink)
            Text(text.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
