#if os(iOS)
import SwiftUI
import PhotosUI
import WhoopStore

struct NoopFitnessBodyScreen: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @State private var measurements: [BodyMeasurementRow] = []
    @State private var photos: [ProgressPhotoRow] = []
    @State private var selected: BodyMeasurementKind = .weight
    @State private var window: NoopExerciseSummary.Window = .year
    @State private var logging = false
    @AppStorage(NoopScaleSettings.enabledKey) private var scaleOn = false
    @State private var measuring = false
    @State private var pick: PhotosPickerItem?
    @State private var viewing: ProgressPhotoRow?
    @State private var comparing = false
    @State private var error: String?
    @AppStorage("noop.energy.profileConfirmed") private var profileConfirmed = false
    @State private var confirmingProfile = false
    @State private var explainingWaist = false

    private var units: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }

    var body: some View {
        NoopFitnessPage(navigation: navigation, title: "Body",
                        subtitle: "Weight, body fat and measurements over time, and photos to see the change.") {
            VStack(alignment: .leading, spacing: 22) {
                if scaleOn { NoopActionButton(title: "Measure now", systemImage: "scalemass") { measuring = true } }
                NoopActionButton(title: "Log measurements", variant: scaleOn ? .secondary : .primary) { logging = true }
                sizeCard
                if measurements.isEmpty {
                    NoopExerciseEmpty(text: "Nothing logged yet. Weigh in, or take a tape to your waist, and the trend starts here.")
                } else {
                    trend
                    latest
                }
                photosSection
                if let error { Text(error.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.red) }
            }
        }
        .task(id: repo.refreshSeq) { await load() }
        .onAppear {
            guard navigation.bodyOpensMeasuring else { return }
            navigation.bodyOpensMeasuring = false
            if scaleOn { measuring = true } else { logging = true }
        }
        .sheet(isPresented: $logging) {
            NoopBodyLogSheet(units: units, latest: latestByKind) { entries in
                Task { await save(entries) }
            }
            .noopSheet([.large])
        }
        .sheet(isPresented: $measuring) {
            NoopMeasureNowSheet(previousWeightKg: latestByKind[.weight]?.value) { weighIn in
                Task {
                    await save(scaleRows(weighIn))
                    guard let store = await repo.storeHandle() else { return }
                    let day = Repository.localDayKey(weighIn.at)
                    let points = weighIn.measurement.map { NoopScaleData.points(day: day, measurement: $0, person: weighIn.person) }
                        ?? NoopScaleData.points(day: day, reading: weighIn.reading, person: weighIn.person, formula: weighIn.formula)
                    _ = try? await store.upsertMetricSeries(points, deviceId: NoopScaleData.source)
                    NoopScaleData.pinNewMarkers(points)
                    await repo.refresh()
                }
            }
            .noopSheet([.large])
        }
        .sheet(item: $viewing) { photo in
            NoopProgressPhotoViewer(photo: photo) { Task { await delete(photo) } }.noopSheet([.large])
        }
        .sheet(isPresented: $comparing) {
            NoopProgressCompare(photos: photos).noopSheet([.large])
        }
        .sheet(isPresented: $confirmingProfile) {
            NoopEnergyProfileConfirmation(profile: profile) {
                profileConfirmed = true
                confirmingProfile = false
            }
            .noopSheet()
        }
        .alert("Why the waist is optional", isPresented: $explainingWaist) {
            if profile.waistCm > 0 { Button("Clear waist", role: .destructive) { profile.waistCm = 0 } }
            Button("OK", role: .cancel) {}
        } message: {
            Text("It adds an estimated VO₂max. It does not sharpen your body age, because that model cancels the body term out, so Noop will not nag you for it.")
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task { await addPhoto(item) }
        }
    }

    private var sizeCard: some View {
        let imperial = units == .imperial
        let step = imperial ? 2.54 : 1.0
        let cm = Int(profile.heightCm.rounded()), inches = Int((profile.heightCm / 2.54).rounded())
        let height = imperial ? String(localized: "\(inches / 12)\u{2032} \(inches % 12)\u{2033}") : String(localized: "\(cm) cm")
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Height").font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text(profileConfirmed ? height : "\u{2014}")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                NoopIconButton(systemImage: "minus", size: .small, label: "Less height") { changeHeight(-step) }
                NoopIconButton(systemImage: "plus", size: .small, label: "More height") { changeHeight(step) }
            }
            .frame(minHeight: 56)
            Divider().overlay(NoopHTMLColor.border)
            sizeRow("Weight", value: (latestByKind[.weight]?.value ?? (profileConfirmed ? profile.weightKg : nil))
                .map { NoopBodyFormat.label(NoopBodyFormat.display($0, .weight, units), .weight, units) } ?? "\u{2014}")
            Divider().overlay(NoopHTMLColor.border)
            HStack(spacing: 6) {
                sizeRow("Waist", value: (latestByKind[.waist]?.value ?? (profile.waistCm > 0 ? profile.waistCm : nil))
                    .map { NoopBodyFormat.label(NoopBodyFormat.display($0, .waist, units), .waist, units) } ?? "Not set")
                Button { explainingWaist = true } label: {
                    Image(systemName: "info.circle").font(.system(size: 16)).foregroundStyle(NoopHTMLColor.copy)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Why the waist is optional")
            }
        }
        .padding(.horizontal, 14)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
    }

    private func sizeRow(_ title: String, value: String) -> some View {
        Button { logging = true } label: {
            HStack {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text(value.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func changeHeight(_ by: Double) {
        guard profileConfirmed else { confirmingProfile = true; return }
        profile.heightCm = min(230, max(120, profile.heightCm + by))
    }

    private var kindsWithData: [BodyMeasurementKind] {
        BodyMeasurementKind.allCases.filter { k in measurements.contains { $0.kind == k } }
    }

    private var trend: some View {
        let kinds = kindsWithData
        let kind = kinds.contains(selected) ? selected : (kinds.first ?? .weight)
        let points = measurements.filter { $0.kind == kind }.map {
            NoopTrendPoint(id: $0.id, ts: $0.ts, value: NoopBodyFormat.display($0.value, kind, units))
        }
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            if kinds.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoopSpace.xs) {
                        ForEach(kinds, id: \.self) { k in NoopChip(title: k.title, isOn: kind == k) { selected = k } }
                    }
                }
            }
            NoopTrendChartCard(points: NoopTrendPoint.within(window, points),
                               label: { NoopBodyFormat.label($0, kind, units) }, tint: NoopHTMLColor.blush,
                               onOpen: Self.sheetID(kind).map { id in
                                   { navigation.metricSheet = NoopMetricSheetRequest(metricID: id, group: "marker", peers: Self.sheetIDs) }
                               })
                .noopAnimation(NoopMotion.swap, value: kind)
            NoopTabs(options: NoopExerciseSummary.Window.allCases.map { ($0.rawValue, $0) }, selection: $window)
        }
    }

    static func sheetID(_ kind: BodyMeasurementKind) -> String? {
        switch kind {
        case .weight: "apple-health:weight"
        case .bodyFat: "apple-health:body_fat"
        default: nil
        }
    }
    static let sheetIDs = ["apple-health:weight", "apple-health:body_fat"]

        private var latestByKind: [BodyMeasurementKind: BodyMeasurementRow] {
        var out: [BodyMeasurementKind: BodyMeasurementRow] = [:]
        for m in measurements { out[m.kind] = m }
        return out
    }

    private var latest: some View {
        VStack(alignment: .leading, spacing: 8) {
            NoopSectionLabel("Latest")
            ForEach(kindsWithData, id: \.self) { kind in
                let rows = measurements.filter { $0.kind == kind }
                if let last = rows.last {
                    let previous = rows.dropLast().last
                    Button { noopWithAnimation(NoopMotion.swap) { selected = kind } } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                Text(Date(timeIntervalSince1970: Double(last.ts)).formatted(.dateTime.day().month(.abbreviated).year()))
                                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            }
                            Spacer()
                            if let previous {
                                let delta = NoopBodyFormat.display(last.value, kind, units) - NoopBodyFormat.display(previous.value, kind, units)
                                if abs(delta) >= 0.05 {

                                    Text("\(delta > 0 ? "+" : "−")\(NoopBodyFormat.label(abs(delta), kind, units)) since last")
                                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(NoopHTMLColor.copy)
                                }
                            }
                            Text(NoopBodyFormat.label(NoopBodyFormat.display(last.value, kind, units), kind, units))
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(NoopHTMLColor.ink)
                        }
                        .padding(14)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(selected == kind ? NoopHTMLColor.blush.opacity(0.4) : NoopHTMLColor.border, lineWidth: 0.6))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .contextMenu {

                        if !last.id.hasPrefix(Self.healthPrefix) {
                            Button(role: .destructive) { Task { await deleteMeasurement(last) } } label: {
                                Label("Delete this entry", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    private var photosSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NoopSectionLabel("Progress photos")
                Spacer()
                if photos.count >= 2 {
                    Button("Compare") { comparing = true }
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.blush)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pick, matching: .images, photoLibrary: .shared()) {
                        VStack(spacing: 8) {
                            NoopCanonicalGlyph(name: .camera, size: 20, color: NoopHTMLColor.inkSoft)
                            Text("Add photo").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.inkSoft)
                        }
                        .frame(width: 104, height: 138)
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    }
                    ForEach(photos, id: \.id) { photo in
                        Button { viewing = photo } label: {
                            NoopProgressThumb(photo: photo).frame(width: 104, height: 138)
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                }
            }
            Text("Photos stay on this phone. They are not part of a Noop backup, so keep your own copy of any you want to keep.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load() async {
        guard let store = await repo.storeHandle() else { return }
        let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
        measurements = await Self.mergingHealth(logged, store: store)
        photos = (try? await store.progressPhotos(deviceId: repo.deviceId)) ?? []
    }

    static func mergingHealth(_ logged: [BodyMeasurementRow], store: WhoopStore) async -> [BodyMeasurementRow] {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        var rows = logged
        for (key, kind) in [("weight", BodyMeasurementKind.weight), ("body_fat", .bodyFat)] {
            let loggedDays = Set(logged.filter { $0.kind == kind }.map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.ts))) })
            let points = (try? await store.metricSeries(deviceId: "apple-health", key: key, from: "0000-00-00", to: "9999-99-99")) ?? []
            for p in points where !loggedDays.contains(p.day) && p.value > 0 {
                guard let day = parser.date(from: p.day) else { continue }
                let ts = Int(day.addingTimeInterval(12 * 3600).timeIntervalSince1970)
                rows.append(BodyMeasurementRow(id: healthPrefix + "\(key)-\(p.day)", deviceId: "apple-health",
                                               ts: ts, kind: kind, value: p.value))
            }
        }
        return rows.sorted { $0.ts < $1.ts }
    }

    static let healthPrefix = "health-"

    private func save(_ entries: [BodyMeasurementRow]) async {
        guard !entries.isEmpty, let store = await repo.storeHandle() else { return }
        do {
            try await store.upsertBodyMeasurements(entries)

            let newest = latestByKind
            for e in entries {
                guard newest[e.kind].map({ e.ts >= $0.ts }) ?? true else { continue }
                if e.kind == .weight { profile.weightKg = e.value }
                if e.kind == .waist { profile.waistCm = e.value }
            }
            if entries.contains(where: { $0.kind == .weight }) {
                NotificationCenter.default.post(name: .noopWeightRecorded, object: nil)
            }
            if let first = entries.first { selected = first.kind }
            await load()
        } catch {
            self.error = "The measurements could not be saved. Try again."
        }
    }

    private func scaleRows(_ weighIn: NoopScaleWeighIn) -> [BodyMeasurementRow] {
        let ts = Int(weighIn.at.timeIntervalSince1970)
        var rows = [BodyMeasurementRow(id: "body-weight-\(ts)", deviceId: repo.deviceId, ts: ts, kind: .weight,
                                       value: weighIn.reading.weightKg, note: weighIn.note)]
        if let fat = weighIn.bodyFatPercent {
            rows.append(BodyMeasurementRow(id: "body-bodyFat-\(ts)", deviceId: repo.deviceId, ts: ts, kind: .bodyFat,
                                           value: fat, note: nil))
        }
        return rows
    }

    private func deleteMeasurement(_ row: BodyMeasurementRow) async {
        guard let store = await repo.storeHandle() else { return }
        _ = try? await store.deleteBodyMeasurement(id: row.id)
        await load()
    }

    private func addPhoto(_ item: PhotosPickerItem) async {
        defer { pick = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let file = NoopProgressPhotoFiles.save(data), let store = await repo.storeHandle() else {
            error = "That photo could not be added."
            return
        }
        let row = ProgressPhotoRow(id: file.id, deviceId: repo.deviceId, ts: Int(Date().timeIntervalSince1970),
                                   pose: nil, fileName: file.name)
        _ = try? await store.upsertProgressPhoto(row)
        await load()
    }

    private func delete(_ photo: ProgressPhotoRow) async {
        guard let store = await repo.storeHandle() else { return }
        _ = try? await store.deleteProgressPhoto(id: photo.id)
        NoopProgressPhotoFiles.remove(photo.fileName)
        viewing = nil
        await load()
    }
}

private struct NoopBodyLogSheet: View {
    let units: UnitSystem
    let latest: [BodyMeasurementKind: BodyMeasurementRow]
    let onSave: ([BodyMeasurementRow]) -> Void

    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @State private var text: [BodyMeasurementKind: String] = [:]
    @State private var date = Date()
    @State private var problem: String?

    @State private var water: Set<BodyMeasurementRow.WaterReason> = []

    @State private var hints: [NoopWaterHints.Hint] = []
    @State private var picked = false
    @State private var touched = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DatePicker("Taken", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                group("Body", [.weight, .bodyFat])
                if !(text[.weight] ?? "").isEmpty { waterSection.transition(.opacity) }
                group("Torso", [.neck, .shoulders, .chest, .waist, .hips])
                group("Arms", [.leftBicep, .rightBicep, .leftForearm, .rightForearm])
                group("Legs", [.leftThigh, .rightThigh, .leftCalf, .rightCalf])
                if let problem { Text(problem.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.red) }
                NoopActionButton(title: "Save", enabled: !entries.isEmpty) {
                    if let bad = invalid { problem = String(localized: "\(bad.title.noopLocalized) looks out of range. Check the number and the unit."); return }
                    onSave(entries)
                    dismiss()
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 8)
        }
        .noopSheetHeader {
            NoopSheetHeader(title: "Log measurements", closeLabel: "Cancel") { dismiss() }
        }
        .task(id: Repository.localDayKey(date)) {
            hints = await NoopWaterHints.load(repo: repo, day: Repository.localDayKey(date))
            pickFromHints()
        }
        .onChange(of: text[.weight] ?? "") { pickFromHints() }
        .background(NoopCanvasFill())
        .tint(NoopHTMLColor.blush)
    }

    private func group(_ title: String, _ kinds: [BodyMeasurementKind]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NoopSectionLabel(title)
            VStack(spacing: 0) {
                ForEach(Array(kinds.enumerated()), id: \.element) { i, kind in
                    HStack {
                        Text(kind.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                        TextField(latest[kind].map { LiftFormat.trim(NoopBodyFormat.display($0.value, kind, units)) } ?? "—",
                                  text: Binding(get: { text[kind] ?? "" }, set: { text[kind] = $0 }))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.ink).frame(width: 90)
                        Text(NoopBodyFormat.unit(kind, units)).font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy).frame(width: 26, alignment: .leading)
                    }
                    .frame(minHeight: 48).padding(.horizontal, 14)
                    if i < kinds.count - 1 { Divider().overlay(NoopHTMLColor.border).padding(.leading, 14) }
                }
            }
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
        }
    }

    private var waterSection: some View {
        let reasons = BodyMeasurementRow.WaterReason.allCases.filter {
            $0 != .period || ProfileStore.persistedUserProfile.sex != "male"
        }
        return VStack(alignment: .leading, spacing: 8) {
            NoopSectionLabel("Water might be off")
            NoopFlowLayout(spacing: 8) {
                ForEach(reasons, id: \.self) { reason in
                    NoopChip(title: Self.title(reason), isOn: water.contains(reason)) {
                        touched = true
                        if water.contains(reason) { water.remove(reason) } else { water.insert(reason) }
                    }
                }
            }
            if picked {
                ForEach(hints.filter { water.contains($0.reason) }, id: \.reason) { hint in
                    Label { Text(hint.why) } icon: { Image(systemName: "sparkles") }
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft)
                }
            }
            Text(water.isEmpty ? "Optional. Pick one if something today could hold or shed water."
                 : picked ? "Aura picked this from what you logged, since the scale jumped. It stays out of your maintenance trend."
                 : "This weigh-in stays out of your maintenance trend.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func pickFromHints() {
        guard !touched else { return }
        let jumped: Bool = {
            guard let raw = text[.weight]?.replacingOccurrences(of: ",", with: "."), let shown = Double(raw), shown > 0,
                  let last = latest[.weight], abs(date.timeIntervalSince1970 - Double(last.ts)) < 14 * 86_400 else { return false }
            return abs(NoopBodyFormat.stored(shown, .weight, units) - last.value) >= NoopWaterHints.jumpKg
        }()
        noopWithAnimation(NoopMotion.swap) {
            if jumped && !hints.isEmpty {
                water = Set(hints.map(\.reason))
                picked = true
            } else if picked {
                water = []
                picked = false
            }
        }
    }

    static func title(_ reason: BodyMeasurementRow.WaterReason) -> String {
        switch reason {
        case .creatine: String(localized: "Creatine")
        case .period: String(localized: "Period")
        case .salty: String(localized: "Salty food")
        case .medicine: String(localized: "New medicine")
        case .travel: String(localized: "Travelling")
        }
    }

    private var entries: [BodyMeasurementRow] {
        let ts = Int(date.timeIntervalSince1970)
        return BodyMeasurementKind.allCases.compactMap { kind in
            guard let raw = text[kind]?.replacingOccurrences(of: ",", with: "."), let shown = Double(raw), shown > 0 else { return nil }
            let reasons = kind == .weight && !water.isEmpty
                ? BodyMeasurementRow.WaterReason.allCases.filter(water.contains).map(\.rawValue).joined(separator: ",") : nil
            return BodyMeasurementRow(id: "body-\(kind.rawValue)-\(ts)", deviceId: repo.deviceId, ts: ts, kind: kind,
                                      value: NoopBodyFormat.stored(shown, kind, units), waterNote: reasons)
        }
    }

    private var invalid: BodyMeasurementKind? {
        entries.first { !$0.kind.plausible.contains($0.value) }?.kind
    }
}

enum NoopProgressPhotoFiles {
    static var folder: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("ProgressPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func save(_ data: Data) -> (id: String, name: String)? {
        guard let image = UIImage(data: data), let folder else { return nil }
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = resized.jpegData(compressionQuality: 0.82) else { return nil }
        let id = UUID().uuidString
        let name = "\(id).jpg"
        do {
            try jpeg.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
            return (id, name)
        } catch { return nil }
    }

    static func image(_ name: String) -> UIImage? {
        folder.flatMap { UIImage(contentsOfFile: $0.appendingPathComponent(name).path) }
    }

    static func remove(_ name: String) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
}

private struct NoopProgressThumb: View {
    let photo: ProgressPhotoRow
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image = NoopProgressPhotoFiles.image(photo.fileName) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                NoopHTMLColor.card
            }
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            Text(Date(timeIntervalSince1970: Double(photo.ts)).formatted(.dateTime.day().month(.abbreviated)))
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(.white)
                .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
    }
}

private struct NoopProgressPhotoViewer: View {
    let photo: ProgressPhotoRow
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 14) {
            NoopSheetHeader(title: "Progress photo",
                            subtitle: Date(timeIntervalSince1970: Double(photo.ts)).formatted(.dateTime.weekday(.wide).day().month(.wide).year()),
                            close: { dismiss() }) {
                NoopGlassDisc(symbol: "trash", label: "Delete photo", tint: NoopHTMLColor.red) { confirm = true }
            }
            if let image = NoopProgressPhotoFiles.image(photo.fileName) {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(NoopCanvasFill())
        .alert("Delete this photo?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { onDelete() }
        } message: { Text("It is removed from this phone. Noop keeps no other copy.") }
    }
}

private struct NoopProgressCompare: View {
    let photos: [ProgressPhotoRow]
    @Environment(\.dismiss) private var dismiss
    @State private var beforeID: String?
    @State private var afterID: String?
    @State private var split: CGFloat = 0.5

    private var before: ProgressPhotoRow? { photos.first { $0.id == beforeID } ?? photos.last }
    private var after: ProgressPhotoRow? { photos.first { $0.id == afterID } ?? photos.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NoopSheetHeader(title: "Compare") { dismiss() }
            if let before, let after,
               let a = NoopProgressPhotoFiles.image(before.fileName), let b = NoopProgressPhotoFiles.image(after.fileName) {
                GeometryReader { geo in
                    ZStack {
                        Image(uiImage: b).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                        Image(uiImage: a).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                            .mask(alignment: .leading) { Rectangle().frame(width: geo.size.width * split) }
                        Rectangle().fill(.white).frame(width: 2).position(x: geo.size.width * split, y: geo.size.height / 2)
                        Circle().fill(.white).frame(width: 34, height: 34)
                            .overlay(Image(systemName: "arrow.left.and.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.black))
                            .position(x: geo.size.width * split, y: geo.size.height / 2)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { split = min(1, max(0, $0.location.x / geo.size.width)) })
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .aspectRatio(3 / 4, contentMode: .fit)
                .sensoryFeedback(.selection, trigger: split > 0.5)
                HStack {
                    picker("Before", selection: $beforeID, current: before)
                    Spacer()
                    picker("After", selection: $afterID, current: after)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(NoopCanvasFill())
    }

    private func picker(_ title: String, selection: Binding<String?>, current: ProgressPhotoRow) -> some View {
        Menu {
            ForEach(photos, id: \.id) { p in
                Button(Date(timeIntervalSince1970: Double(p.ts)).formatted(.dateTime.day().month(.abbreviated).year())) { selection.wrappedValue = p.id }
            }
        } label: {
            VStack(alignment: title == "Before" ? .leading : .trailing, spacing: 2) {
                Text(title.noopLocalized.noopCaps).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1).foregroundStyle(NoopHTMLColor.muted)
                Text(Date(timeIntervalSince1970: Double(current.ts)).formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            }
        }
    }
}

enum NoopBodyFormat {
    static func display(_ stored: Double, _ kind: BodyMeasurementKind, _ units: UnitSystem) -> Double {
        switch kind.unit {
        case .mass: LiftFormat.display(fromKilograms: stored, system: units)
        case .percent: stored
        case .length: units == .imperial ? stored / 2.54 : stored
        }
    }

    static func stored(_ shown: Double, _ kind: BodyMeasurementKind, _ units: UnitSystem) -> Double {
        switch kind.unit {
        case .mass: LiftFormat.kilograms(fromDisplay: shown, system: units)
        case .percent: shown
        case .length: units == .imperial ? shown * 2.54 : shown
        }
    }

    static func unit(_ kind: BodyMeasurementKind, _ units: UnitSystem) -> String {
        switch kind.unit {
        case .mass: LiftFormat.weightUnit(units)
        case .percent: "%"
        case .length: units == .imperial ? "in" : "cm"
        }
    }

    static func label(_ shown: Double, _ kind: BodyMeasurementKind, _ units: UnitSystem) -> String {
        let n = (shown * 10).rounded() / 10
        return kind.unit == .percent ? "\(LiftFormat.shown(n))%" : "\(LiftFormat.shown(n)) \(unit(kind, units).noopLocalized)"
    }
}
#endif
