import Charts
import StrandDesign
import SwiftUI

struct NoopSveaReplyText: View {
    let text: String
    let size: CGFloat
    let ratio: CGFloat
    let color: Color

    let systemBody: Bool

    init(text: String, size: CGFloat, ratio: CGFloat, color: Color) {
        self.init(text: text, size: size, ratio: ratio, color: color, systemBody: false)
    }

    init(text: String, size: CGFloat, ratio: CGFloat, color: Color, systemBody: Bool) {
        self.text = text
        self.size = size
        self.ratio = ratio
        self.color = color
        self.systemBody = systemBody
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            ForEach(Array(CoachReplyMarkdown.blocks(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
    }

    @ViewBuilder
    private func view(for block: CoachReplyMarkdown.Block) -> some View {
        switch block {
        case .paragraph(let paragraph):
            line(paragraph)
        case .heading(let heading):
            lineBox(Text(styled(heading, base: .semibold)))
                .padding(.top, NoopSpace.xxs)
                .accessibilityAddTraits(.isHeader)
        case .bullet(let item):
            listRow("•", item)
        case .numbered(let number, let item):
            listRow("\(number).", item)
        case .table(let rows):
            Grid(alignment: .leading, horizontalSpacing: NoopSpace.s, verticalSpacing: NoopSpace.xs) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(styled(cell, base: index == 0 ? .semibold : .regular))
                        }
                    }
                }
            }
        }
    }

    private func line(_ text: String) -> some View {
        lineBox(Text(styled(text, base: .regular)))
    }

    @ViewBuilder
    private func lineBox(_ text: Text) -> some View {
        if systemBody {
            text.fixedSize(horizontal: false, vertical: true)
        } else {
            text.noopSveaLineBox(fontSize: size, ratio: ratio)
        }
    }

    private func font(_ weight: Font.Weight) -> Font {
        systemBody ? .body.weight(weight) : NoopHTMLFont.sans(size, weight: weight)
    }

    private func listRow(_ marker: String, _ item: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopSpace.xs) {
            Text(marker.noopLocalized).font(font(.regular)).foregroundStyle(NoopHTMLColor.faint)
            line(item)
        }
    }

    private func styled(_ text: String, base: Font.Weight) -> AttributedString {
        var out = CoachReplyMarkdown.inline(text)
        out.font = font(base)
        out.foregroundColor = base == .regular ? color : NoopHTMLColor.ink
        for run in out.runs {
            guard let intent = run.inlinePresentationIntent else {
                if run.link != nil { out[run.range].foregroundColor = NoopHTMLColor.night }
                continue
            }
            if intent.contains(.stronglyEmphasized) {
                out[run.range].font = font(.semibold)
                out[run.range].foregroundColor = NoopHTMLColor.ink
            }
            if intent.contains(.emphasized) {
                out[run.range].font = font(base).italic()
            }
            if intent.contains(.code) {
                out[run.range].font = systemBody ? .system(.body, design: .monospaced) : .system(size: size - 1, design: .monospaced)
            }
        }
        return out
    }
}

struct NoopSveaChatsSidebar: View {
    var navigation: NoopNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0

    private static var width: CGFloat { min(340, UIScreen.main.bounds.width * 0.84) }

    var body: some View {
        let open = navigation.sveaChatsOpen
        let shift = open ? min(0, drag) : -Self.width - 24
        ZStack(alignment: .leading) {
            Color.black.opacity(open ? 0.5 * (1 + shift / Self.width) : 0)
                .ignoresSafeArea()
                .allowsHitTesting(open)
                .onTapGesture { close() }

                .gesture(closeDrag)
            if open {
                NoopSveaChatsPanel(navigation: navigation, close: close)
                    .frame(width: Self.width)
                    .frame(maxHeight: .infinity)
                    .background(Color(hex: 0x0C100E).ignoresSafeArea())
                    .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.08)).frame(width: 0.5).ignoresSafeArea() }
                    .offset(x: shift)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))

                    .overlay(alignment: .trailing) {
                        Color.clear
                            .frame(width: 24)
                            .contentShape(Rectangle())
                            .gesture(closeDrag)
                            .offset(x: 12)
                    }
            }
        }
        .animation(reduceMotion ? NoopMotion.fadeShort : .spring(duration: 0.35, bounce: 0), value: open)
        .onChange(of: navigation.route) { _, _ in if open { navigation.sveaChatsOpen = false } }
    }

    private var closeDrag: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                drag = value.translation.width
            }
            .onEnded { value in
                if value.translation.width < -Self.width / 3 || value.predictedEndTranslation.width < -Self.width / 2 { close() }
                withAnimation(NoopMotion.reveal) { drag = 0 }
            }
    }

    static func when(_ date: Date, now: Date = Date()) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
            : date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func close() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        navigation.sveaChatsOpen = false
        drag = 0
    }
}

private struct NoopSveaChatsPanel: View {
    @Environment(\.noopSveaInSheet) private var inSheet
    @Environment(\.dismiss) private var dismiss
    var navigation: NoopNavigation
    let close: () -> Void
    @EnvironmentObject private var coach: AICoachEngine
    @State private var search = ""
    @State private var renaming: CoachConversation?
    @State private var renameText = ""
    @State private var deleting: CoachConversation?

    @State private var older: [CoachConversation]?

    private var matching: [CoachConversation] {
        coach.conversations.filter { !$0.messages.isEmpty && $0.matches(search: search) }
    }

    private var olderMatching: [CoachConversation] {
        let live = Set(coach.conversations.map(\.id))
        return (older ?? []).filter { !live.contains($0.id) && !$0.messages.isEmpty && $0.matches(search: search) }
    }

    private var sections: [(title: String, chats: [CoachConversation])] {
        let live = matching.filter { !$0.archived && !$0.pinned }
        let calendar = Calendar.current
        let today = live.filter { calendar.isDateInToday($0.updatedAt) }
        let yesterday = live.filter { calendar.isDateInYesterday($0.updatedAt) }
        let earlier = live.filter { !calendar.isDateInToday($0.updatedAt) && !calendar.isDateInYesterday($0.updatedAt) }
        return [("Pinned", matching.filter { $0.pinned && !$0.archived }), ("Today", today), ("Yesterday", yesterday),
                ("Earlier", earlier), ("Archived", matching.filter(\.archived)), ("Older chats", olderMatching)]
            .filter { !$0.1.isEmpty }
            .map { (title: $0.0, chats: $0.1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: NoopSpace.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.faint)
                TextField("", text: $search, prompt: Text("Search chats").foregroundColor(NoopHTMLColor.faint))
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .submitLabel(.search)
            }
            .padding(.horizontal, NoopSpace.s)
            .frame(height: 44)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            VStack(spacing: 0) {
                place("New chat", "square.and.pencil", disabled: coach.sending) { coach.newConversation() }
                place("New ghost chat", "eye.slash", disabled: coach.sending) { coach.newUnsavedConversation() }
                place("Memory", "brain.head.profile") {
                    if inSheet { dismiss(); navigation.pushAfterSveaSheet(.memory) } else { navigation.push(.memory) }
                }
            }
            .padding(.bottom, NoopSpace.xs)
            if sections.isEmpty && !canShowOlder {
                Text(search.isEmpty ? "Your chats will collect here, one for each day you talk to Svea."
                                    : "No chat mentions \"\(search)\".")
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .padding(.top, NoopSpace.xs)
                Spacer(minLength: 0)
            } else {
                list
            }
        }
        .padding(.horizontal, NoopSpace.m)

        .padding(.top, NoopWindow.statusInset + NoopSpace.xs)
        .onChange(of: search) { _, query in
            if !query.isEmpty, older == nil, CoachConversationStore.hasOlder { older = CoachConversationStore.loadOlder() }
        }
        .alert("Rename chat", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let renaming { coach.renameConversation(renaming.id, to: renameText) } }
        }
        .confirmationDialog("Delete this chat?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting {
                    coach.deleteConversation(deleting.id)
                    older?.removeAll { $0.id == deleting.id }
                }
            }
        } message: {
            Text("It cannot be brought back.")
        }
    }

    private var list: some View {
        List {
            ForEach(sections, id: \.title) { section in
                Section {
                    ForEach(section.chats) { row($0, isOlder: section.title == "Older chats") }
                } header: {
                    Text(section.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .textCase(nil)
                        .listRowInsets(EdgeInsets(top: NoopSpace.xs, leading: 0, bottom: NoopSpace.xxs, trailing: 0))
                }
            }
            if canShowOlder { olderButton }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
    }

    private func place(_ title: LocalizedStringKey, _ symbol: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            action()
            close()
        } label: {
            HStack(spacing: NoopSpace.s) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 22)
                Text(title)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(NoopHTMLColor.ink)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    private var canShowOlder: Bool { older == nil && search.isEmpty && CoachConversationStore.hasOlder }

    private var olderButton: some View {
        Button("Older chats") { older = CoachConversationStore.loadOlder() }
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .frame(maxWidth: .infinity, minHeight: 44)
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func row(_ chat: CoachConversation, isOlder: Bool) -> some View {
        Button {
            if isOlder { coach.openOlder(chat) } else { coach.switchTo(chat.id) }
            close()
        } label: {
            HStack(spacing: NoopSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chat.title.isEmpty ? "New chat" : chat.title)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(preview(chat))
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                .lineLimit(1)
                .minimumScaleFactor(1)
                Spacer(minLength: 0)
                Text(NoopSveaChatsSidebar.when(chat.updatedAt))
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                if chat.id == coach.activeConversationID {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .accessibilityLabel("Open now")
                }
            }
            .padding(.vertical, NoopSpace.xxs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: NoopSpace.xs, leading: 0, bottom: NoopSpace.xs, trailing: 0))
        .listRowSeparatorTint(Color.white.opacity(0.08))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = chat }
            if !isOlder {
                Button(chat.archived ? String(localized: "Unarchive") : String(localized: "Archive"),
                       systemImage: chat.archived ? "tray.and.arrow.up" : "archivebox") {
                    coach.setArchived(chat.id, !chat.archived)
                }
                .tint(NoopHTMLColor.night)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !isOlder {
                Button(chat.pinned ? String(localized: "Unpin") : String(localized: "Pin"),
                       systemImage: chat.pinned ? "pin.slash" : "pin") {
                    coach.setPinned(chat.id, !chat.pinned)
                }
                .tint(NoopHTMLColor.nightLight)
            }
        }
        .contextMenu {
            if isOlder {
                ShareLink(item: chat.markdownExport(coachName: CoachIdentityStore.shared.identity.name)) {
                    Label("Share as text", systemImage: "square.and.arrow.up")
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = chat }
            } else {
                rowMenu(chat)
            }
        }
    }

    @ViewBuilder
    private func rowMenu(_ chat: CoachConversation) -> some View {
        Button("Rename", systemImage: "pencil") {
            renameText = chat.title
            renaming = chat
        }
        Button(chat.pinned ? String(localized: "Unpin") : String(localized: "Pin to top"), systemImage: chat.pinned ? "pin.slash" : "pin") {
            coach.setPinned(chat.id, !chat.pinned)
        }
        ShareLink(item: chat.markdownExport(coachName: CoachIdentityStore.shared.identity.name)) {
            Label("Share as text", systemImage: "square.and.arrow.up")
        }
        Button(chat.archived ? String(localized: "Unarchive") : String(localized: "Archive"), systemImage: chat.archived ? "tray.and.arrow.up" : "archivebox") {
            coach.setArchived(chat.id, !chat.archived)
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = chat }
    }

    private func preview(_ chat: CoachConversation) -> String {
        let last = chat.messages.last { !$0.text.isEmpty }.map { CoachReplyMarkdown.plain($0.text) } ?? ""
        if chat.isUnsaved == true {
            let goes = chat.vanishesAt.map { String(localized: "Ghost, goes at \($0.formatted(date: .omitted, time: .shortened))") }
                ?? String(localized: "Ghost")
            return goes + " · " + last
        }
        guard let origin = chat.origin else { return last }
        return String(localized: "From \(origin)") + " · " + last
    }
}

struct NoopSveaChartCard: View {
    let artifact: CoachChartArtifact

    private var dates: [Date] { artifact.points.map(\.date) }
    private var sparse: Bool { artifact.points.count < 12 }

    private var span: String {
        guard let first = dates.first, let last = dates.last else { return "" }
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        return String(localized: "\(artifact.points.count) readings, \(first.formatted(style)) to \(last.formatted(style))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(artifact.title.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            Chart(artifact.points) { point in
                LineMark(x: .value("Date", point.date), y: .value(artifact.title, point.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(NoopHTMLColor.night)
                if sparse {
                    PointMark(x: .value("Date", point.date), y: .value(artifact.title, point.value))
                        .foregroundStyle(NoopHTMLColor.night)
                }
            }
            .chartYScale(domain: artifact.valueRange)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel {
                        if let number = value.as(Double.self) { Text(artifact.valueFormat(number)) }
                    }
                    .foregroundStyle(Color(hex: 0x7F8A85))
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel().foregroundStyle(Color(hex: 0x7F8A85))
                }
            }
            .noopChart(x: Date.self, snap: dates) { date in
                guard let point = artifact.points.first(where: { $0.date == date }) else { return nil }
                return NoopChartReadout(value: artifact.valueFormat(point.value),
                                        detail: date.formatted(date: .abbreviated, time: .omitted),
                                        y: point.value, tint: NoopHTMLColor.night)
            }
            .frame(height: 170)
            Text(span.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(Color(hex: 0x7F8A85))
        }
        .padding(15)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(NoopHTMLColor.night.opacity(0.24), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(artifact.title), \(span)")
    }
}

struct NoopSveaPendingWriteCard: View {
    let write: CoachPendingWrite
    @EnvironmentObject private var coach: AICoachEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Add this to your record?")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(Color(hex: 0x7F8A85))
                Text(write.summary.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
            }
            HStack(spacing: NoopSpace.s) {
                NoopActionButton(title: "Not now", variant: .secondary, size: .medium) { coach.declineWrite(write) }
                NoopActionButton(title: "Save", size: .medium) {
                    NoopHaptics.play(.settle)
                    Task { await coach.confirmWrite(write) }
                }
            }
        }
        .padding(15)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.noopAccent, .of(NoopHTMLColor.night))
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
}

struct NoopSveaToolSteps: View {
    let toolNames: [String]
    var live = false
    @State private var open = false

    private var tools: [CoachTool] { ChatMessage.uniqueTools(from: toolNames) }

    private var line: String? {
        guard let first = live ? tools.last : tools.first else { return nil }
        if live || tools.count == 1 { return first.step + (live ? "…" : "") }
        return String(localized: "\(first.step) and \(tools.count - 1) more")
    }

    var body: some View {
        if let line {
            Button { open = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                        .font(.system(size: 11))
                    Text(line)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .contentTransition(.opacity)
                    if !live {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                }
                .foregroundStyle(NoopHTMLColor.faint)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .disabled(live)
            .animation(NoopMotion.swap, value: line)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHint(Text("Shows what Svea looked at"))
            .sheet(isPresented: $open) { sheet }
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            NoopSheetHeader(title: "What Svea looked at") { open = false }
            ScrollView {
                VStack(alignment: .leading, spacing: NoopSpace.m) {
                    ForEach(tools, id: \.self) { tool in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tool.step)
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text(tool.stepDetail)
                                .font(NoopHTMLFont.sans(NoopType.footnote))
                                .foregroundStyle(NoopHTMLColor.copy)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.l)
        .noopSheet()
        .presentationDetents([.medium])
    }
}

struct NoopSveaPlanCard: View {
    @ObservedObject private var plans = CoachPlanStore.shared

    private var pending: [PlanProposal] {
        let today = Repository.localDayKey(Date())
        return plans.pending.filter { $0.day >= today }.sorted { $0.day < $1.day }
    }

    private func sessionLine(_ item: PlanProposal) -> String {
        var parts = [item.sport]
        if let minutes = item.durationMin { parts.append(String(localized: "\(minutes) min")) }
        if let zone = item.zone { parts.append(String(localized: "Zone \(zone)")) }
        return parts.joined(separator: ", ")
    }

    private func dayLabel(_ key: String) -> String {
        guard let date = Repository.dayKeyDate(key) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var body: some View {
        if !pending.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(pending.count == 1 ? String(localized: "Proposed session") : String(localized: "Proposed plan, \(pending.count) sessions"))
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(Color(hex: 0x7F8A85))
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(pending.prefix(28)) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(dayLabel(item.day))
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(Color(hex: 0x7F8A85))
                                .frame(width: 92, alignment: .leading)
                            Text(sessionLine(item))
                                .font(NoopHTMLFont.sans(NoopType.footnote))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                HStack(spacing: NoopSpace.s) {
                    NoopActionButton(title: "Not this", variant: .secondary, size: .medium) {
                        for item in pending { plans.decline(item.id) }
                    }
                    NoopActionButton(title: pending.count == 1 ? "Accept" : "Accept plan", size: .medium) {
                        NoopHaptics.play(.settle)
                        for item in pending { plans.accept(item.id) }
                    }
                }
            }
            .padding(15)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .environment(\.noopAccent, .of(NoopHTMLColor.night))
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
}
