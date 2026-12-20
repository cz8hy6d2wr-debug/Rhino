import StrandAnalytics
import StrandDesign
import SwiftUI

struct NoopAct6Screens: View {
    var navigation: NoopNavigation

    let measured: NoopAgesRecord
    @Environment(\.noopAgesOpenBody) private var openBody
    @Environment(\.noopAgesInSheet) private var inSheet

    var body: some View {

        if navigation.route == .ages, !inSheet, measured.bodyAge != nil {
            Color.clear.onAppear {
                navigation.reset(to: .trends)
                NoopAgesLink.shared.open()
            }
        } else if navigation.route == .method { method }
        else if measured.bodyAge == nil { liveBuilding }
        else { liveAges(measured) }
    }

    private var method: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 12) {
                NoopAgeBackHeader(label: "Your ages") { navigation.back(or: .ages) }
                NoopAgeLead("It is a model, and you should know what it is made of.")

                if !measured.inputs.isEmpty {
                let all = measured.inputs + (measured.bodyAge != nil ? measured.otherInputs : [])
                NoopSectionLabel("What body age read this week").padding(.horizontal, 4).padding(.top, 6)
                NoopHTMLCard(radius: 24, padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(all.enumerated()), id: \.offset) { index, input in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(input.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                                    Text(input.cover.noopLocalized)
                                        .font(NoopHTMLFont.sans(NoopType.caption))
                                        .foregroundStyle(NoopHTMLColor.copy)
                                }
                                Spacer()
                                NoopAgeStatePill(state: input.state)
                            }
                            .frame(minHeight: 64)
                            if index < all.count - 1 { Divider().overlay(NoopHTMLColor.border) }
                        }
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .padding(.vertical, 6)
                }
                }

                NoopHTMLCard(radius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        NoopSectionLabel("Confidence")
                        HStack(spacing: 4) {
                            ForEach(0..<NoopAgesRecord.allInputs, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(i < measured.inputsRead ? NoopHTMLColor.green : Color.white.opacity(0.09))
                                    .frame(height: 16)
                            }
                        }
                        Text(measured.chronoAge > 0 ? [String(localized: "\(measured.inputsRead) of \(NoopAgesRecord.allInputs) measures this week"),
                                                         measured.confidence.map { String(localized: "\(Int(($0 * 100).rounded()))% sure") }]
                                                        .compactMap { $0 }.joined(separator: " \u{00B7} ")
                                                      : String(localized: "Waiting for your profile"))
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        Text(measured.chronoAge > 0
                             ? String(localized: "Body Age needs at least \(VitalityEngine.minFactors) of the \(Self.modelFactors) strap measures and \(VitalityEngine.minNights) recorded nights in the week. Each measure counts by how complete and fresh it is; one without data is left out, never guessed.")
                             : String(localized: "Every factor is compared against people your age, so none counts until your profile is confirmed."))
                            .font(NoopHTMLFont.sans(NoopType.footnote))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .lineSpacing(3)
                    }
                }

                NoopHTMLCard(radius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        NoopSectionLabel(String(localized: "Why ± \(Int(measured.band.rounded())) years"))
                        Text("The model was fitted on a population, and on that population it lands within about \(Int(measured.band.rounded())) years of the truth. Those years are not noise to be averaged away — they are the honest width of the answer, which is why the band is drawn every time the number is.")
                            .font(NoopHTMLFont.sans(NoopType.footnote))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                            .lineSpacing(4)
                    }
                }

                NoopHTMLCard(radius: 24, padding: 16) {
                    VStack(alignment: .leading, spacing: 11) {
                        NoopSectionLabel("What it is not")
                        ForEach(NoopAgeNot.all, id: \.self) { sentence in
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(NoopHTMLColor.chevronDim).frame(width: 5, height: 5).padding(.top, 7)
                                Text(sentence.noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.footnote))
                                    .foregroundStyle(NoopHTMLColor.copy)
                                    .lineSpacing(3)
                            }
                        }
                    }
                }
                NoopAgeDisclaimer("Everything on this screen was computed on this phone. Nothing was sent anywhere to produce it.")
            }
        }
    }

    private static let modelFactors = 6
}

private struct NoopAgeBackHeader: View {
    let label: String
    let action: () -> Void

    @Environment(\.noopAgesInSheet) private var inSheet

    var body: some View {

        if !inSheet { NoopAgeBackRow(label: label, action: action) }
    }
}

private struct NoopAgeBackRow: View {
    let label: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            NoopBackButton(action: action)

            NoopBackTitle(label, named: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: NoopCloseButton.side)
        .padding(.horizontal, -2)
    }
}

private struct NoopAgeLead: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.outfit(26, weight: .light))
            .tracking(-0.7)
    }
}

private struct NoopAgeDisclaimer: View {
    let text: String
    let topPadding: CGFloat

    init(_ text: String, topPadding: CGFloat = 2) {
        self.text = text
        self.topPadding = topPadding
    }

    var body: some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.caption))
            .foregroundStyle(NoopHTMLColor.faint)
            .lineSpacing(3)
            .padding(.horizontal, 2)
            .padding(.top, topPadding)
    }
}

private struct NoopAgeOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var age: Int? = 34
    var animated = true
    var isOlder = false

    var body: some View {
        NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0, paused: reduceMotion || !animated) { timeline in
            let seconds = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
            let morph = NoopA4Animation.morph(seconds: seconds, duration: 24, reversed: false)
            let spin = reduceMotion || !animated ? 0 : seconds.truncatingRemainder(dividingBy: 60) / 60 * 360
            let accent = isOlder ? NoopHTMLColor.warm : NoopHTMLColor.green

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: accent.opacity(0.30), location: 0),
                                .init(color: .clear, location: 0.62)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: 75
                        )
                    )
                    .frame(width: 150, height: 150)
                    .blur(radius: 10)

                NoopA4BlobShape(radii: morph.radii)
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: Color(hex: 0x080B0A), location: 0),
                                .init(color: Color(hex: 0x080B0A), location: 0.30),
                                .init(color: accent.opacity(0.10), location: 0.39),
                                .init(color: accent.opacity(0.34), location: 0.53),
                                .init(color: isOlder ? accent.opacity(0.80) : Color(hex: 0x30CE84, alpha: 0.80), location: 0.70),
                                .init(color: isOlder ? accent.opacity(0.42) : Color(hex: 0x9EF0CC, alpha: 0.42), location: 0.85),
                                .init(color: accent.opacity(0.10), location: 0.95),
                                .init(color: .clear, location: 1)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: 89.1
                        )
                    )
                    .frame(width: 126, height: 126)
                    .scaleEffect(morph.scale)
                    .rotationEffect(.degrees(morph.rotation))
                    .blur(radius: 3)

                NoopAgeMiniSpeckField(isOlder: isOlder)
                    .frame(width: 126, height: 126)
                    .rotationEffect(.degrees(spin))

                if let age {
                    Text("\(age)")
                        .font(NoopHTMLFont.outfit200(38))
                        .tracking(-1.52)
                        .monospacedDigit()
                        .shadow(color: .black.opacity(0.6), radius: 9, y: 2)
                }
            }
        }
        .frame(width: 132, height: 132)
        .opacity(animated ? 1 : 0.7)
    }
}

private struct NoopAgeMiniSpeck: Identifiable {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
    let opacity: Double
}

private struct NoopAgeMiniSpeckField: View {
    var isOlder = false
    private static func hash(_ value: Int) -> Double {
        let x = sin(Double(value) * 127.1 + 311.7) * 43_758.5453
        return x - floor(x)
    }

    private static let specks: [NoopAgeMiniSpeck] = (0..<30).map { index in
        let angle = Double(index) * 2.39996 + hash(index) * 1.1
        let radius = 0.58 + hash(index + 90) * 0.44
        let size = 1 + hash(index + 31) * 1.8
        return .init(
            id: index,
            x: CGFloat(0.5 + cos(angle) * radius * 0.47),
            y: CGFloat(0.5 + sin(angle) * radius * 0.47),
            size: CGFloat(size),
            opacity: 0.22 + hash(index + 11) * 0.45
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(Self.specks) { speck in
                    Circle()
                        .fill(isOlder ? NoopHTMLColor.warm.opacity(speck.opacity) : Color(hex: 0xD8FFEC, alpha: speck.opacity))
                        .frame(width: speck.size, height: speck.size)
                        .shadow(color: isOlder ? NoopHTMLColor.warm.opacity(0.8) : Color(hex: 0x68E6A4, alpha: 0.8), radius: speck.size * 1.3)
                        .position(x: speck.x * proxy.size.width, y: speck.y * proxy.size.height)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct NoopAgeMethodRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                NoopAgeInfoGlyph()
                VStack(alignment: .leading, spacing: 2) {
                    Text("How this is figured")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text("what it read this week, and what it cannot see")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(Color(hex: 0x7F8A85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

private struct NoopAgeInfoGlyph: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 24
            var path = Path()
            path.addEllipse(in: CGRect(x: 4.4, y: 4.4, width: 15.2, height: 15.2))
            path.move(to: CGPoint(x: 12, y: 10.6))
            path.addLine(to: CGPoint(x: 12, y: 15.8))
            path.move(to: CGPoint(x: 12, y: 8.1))
            path.addLine(to: CGPoint(x: 12, y: 8.2))
            context.stroke(
                path.applying(CGAffineTransform(scaleX: scale, y: scale)),
                with: .color(NoopHTMLColor.green),
                style: StrokeStyle(lineWidth: 1.7 * scale, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

private struct NoopAgeStatePill: View {
    let state: NoopAgesRecord.InputCover.State

    var body: some View {
        Text(label.noopLocalized)
            .font(NoopHTMLFont.sans(10, weight: .semibold))
            .noopCapsTracking(0.9)
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(fill.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var label: String {
        switch state { case .reading: "READING"; case .partial: "PARTIAL"; case .notRead: "NOT READ" }
    }
    private var ink: Color {
        switch state { case .reading: Color(hex: 0x8FEFC0); case .partial: Color(hex: 0xF3C888); case .notRead: NoopHTMLColor.faint }
    }
    private var fill: Color {
        switch state { case .reading: NoopHTMLColor.green; case .partial: NoopHTMLColor.warm; case .notRead: Color.white }
    }
}

private enum NoopAgeNot {
    static let all = [
        "Not a prediction about you. It is a comparison with a population, and populations do not have birthdays.",
        "Not a diagnosis, and not a screen for anything. A number that looks fine does not rule anything out.",
        "Not a full blood panel. It reads nine markers from your lab results when you add them, and nothing else from your blood."
    ]
}

private extension NoopAct6Screens {
    func liveAges(_ r: NoopAgesRecord) -> some View {
        NoopAgesPage(record: r, openTrend: { key in

            guard let id = NoopAgesRecord.metricID(for: key) else { return }
            navigation.metricSheet = NoopMetricSheetRequest(metricID: id, group: "marker")
        }, openBody: openBody) {
            VStack(alignment: .leading, spacing: 12) {

                NoopAgeMethodRow { navigation.push(.method) }
                NoopAgeDisclaimer("Estimates from a wrist sensor, not a diagnosis. Body Age is a statistical comparison against population data \u{2014} it is not a prediction about you, and no part of this screen is a medical device.")

                Color.clear.frame(height: 48)
            }
        }

        .overlay(alignment: .bottom) {
            NoopSveaPageFloat(page: .ages, navigation: navigation)
                .padding(.bottom, NoopSpace.s)
        }
    }

    var liveBuilding: some View {
        let needsProfile = (measured.chronoAge ?? 0) <= 0
        return NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 12) {
                NoopAgeBackHeader(label: "Trends") { navigation.back(or: .trends) }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Body age")
                            .font(NoopHTMLFont.sans(13, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.green)
                        Text(measured.buildReason ?? "Checking recorded signals")
                            .font(NoopHTMLFont.sans(11.5))
                            .foregroundStyle(NoopHTMLColor.copy)
                    }
                    .frame(width: 88, alignment: .leading)
                    Spacer()
                    NoopAgeOrb(age: nil, animated: false)
                    Spacer()
                    Color.clear.frame(width: 88)
                }
                .padding(.vertical, 2)
                NoopHTMLCard(radius: 24, padding: 18) {
                    VStack(alignment: .leading, spacing: 13) {
                        NoopSectionLabel("Body age")
                        HStack(alignment: .bottom, spacing: 10) {
                            Text(measured.provisionalAge.map { "\(Int($0.rounded()))" } ?? "\u{2014}")
                                .font(NoopHTMLFont.outfit200(70))
                                .tracking(-3.5)
                                .monospacedDigit()
                                .foregroundStyle(measured.provisionalAge == nil ? Color(hex: 0x3E4643) : NoopHTMLColor.muted)
                                .frame(minHeight: 63, alignment: .top)
                            Text(measured.provisionalAge == nil ? "not yet available" : "calibrating")
                                .font(NoopHTMLFont.sans(13))
                                .foregroundStyle(Color(hex: 0x8B958F))
                                .padding(.bottom, 8)
                        }
                        Text(needsProfile
                             ? String(localized: "Confirm your profile before Body Age can use your age.")
                             : measured.provisionalAge != nil
                             ? String(localized: "A first estimate from this week, greyed while Body Age calibrates. It becomes a reading after \(VitalityEngine.calibrationNights) recorded nights.")
                             : String(localized: "No Body Age estimate is available from your recorded signals yet."))
                            .font(NoopHTMLFont.sans(11.5))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .lineSpacing(3)
                    }
                }
                if needsProfile {
                    Button("Confirm your profile") { navigation.openProfile() }
                        .font(NoopHTMLFont.sans(13, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.green)
                        .buttonStyle(NoopHTMLPressStyle())
                        .padding(.horizontal, 2)
                }

                NoopAgeMethodRow { navigation.push(.method) }
                NoopAgeDisclaimer("Estimates from a wrist sensor, not a diagnosis. No part of this screen is a medical device.", topPadding: 0)
            }
        }
    }
}

private struct NoopAgesInSheetKey: EnvironmentKey { static let defaultValue = false }

private struct NoopAgesOpenBodyKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }

extension EnvironmentValues {
    var noopAgesOpenBody: (() -> Void)? {
        get { self[NoopAgesOpenBodyKey.self] }
        set { self[NoopAgesOpenBodyKey.self] = newValue }
    }

    var noopAgesInSheet: Bool {
        get { self[NoopAgesInSheetKey.self] }
        set { self[NoopAgesInSheetKey.self] = newValue }
    }
}

struct NoopAgesSheet: View {
    @Bindable var navigation: NoopNavigation
    let measured: NoopAgesRecord
    let close: () -> Void

    var openBody: (() -> Void)? = nil
    @Environment(Repository.self) private var repo

    private static let own: Set<NoopRoute> = [.ages, .driver, .method]

    private static func pageDrawsTitle(_ record: NoopAgesRecord) -> Bool {
        guard record.bodyAge != nil else { return false }
        if #available(iOS 18.0, *) { return true }
        return false
    }

    var body: some View {
        NoopAct6Screens(navigation: navigation, measured: measured)
            .environment(\.noopAgesInSheet, true)
            .environment(\.noopAgesOpenBody, openBody)
            .sheet(item: $navigation.metricSheet) { request in
                NoopMetricSheet(metrics: request.metrics, selectedID: request.selectedID)
                    .environment(repo)
                    .noopSheet()
            }

            .environment(\.noopScreenTopCap, 4)
            .noopSheetHeader(top: 18) {

                if navigation.route == .ages {

                    NoopSheetHeader(title: Self.pageDrawsTitle(measured) ? "" : "Your ages", close: close)
                } else {
                    NoopAgeBackRow(label: "Your ages") { navigation.back(or: .ages) }
                }
            }

            .environment(\.noopScrollMemory, navigation.scrollMemory)
            .environment(\.noopScrollKey, navigation.scrollKey)
            .onChange(of: navigation.route) { _, route in
                if !Self.own.contains(route) { close() }
            }
    }
}
