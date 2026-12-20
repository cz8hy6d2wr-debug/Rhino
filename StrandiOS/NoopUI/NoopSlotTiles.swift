import SwiftUI
import StrandDesign

struct NoopGlossTile: View {
    let symbol: String

    let tint: (Color, Color)

    var side: CGFloat = 34

    var beat: Int? = nil

    var dimmed = false

    var picture: String? = nil

    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [tint.0, tint.1], startPoint: .top, endPoint: .bottom))
            .overlay {

                Capsule().fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .center))
                    .padding(1.5)
                Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.75).blendMode(.plusLighter)
            }
            .overlay {
                if let picture {
                    Image(picture).resizable().interpolation(.high).scaledToFit()
                        .frame(width: side * 0.96, height: side * 0.96)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                } else {
                    NoopBeatingSymbol(symbol: symbol, size: side * 0.44, beat: dimmed ? nil : beat)
                }
            }
            .frame(width: side * 1.18, height: side)
            .saturation(dimmed ? 0 : 1)
            .opacity(dimmed ? 0.5 : 1)
            .shadow(color: tint.1.opacity(dimmed ? 0 : 0.45), radius: 7, y: 3)
    }
}

private struct NoopBeatingSymbol: View {
    let symbol: String
    let size: CGFloat
    let beat: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let glyph = Image(systemName: symbol).font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.22), radius: 1, y: 1)

        NoopBeat(bpm: reduceMotion ? nil : beat) { glyph }
    }
}

struct NoopSlotPill: View {

    enum Accessory {
        case none

        case chevron

        case menu

        case progress(Double)

        case target(Double, ClosedRange<Double>)

        case live
    }

    static let height: CGFloat = 60

    let symbol: String
    let tint: (Color, Color)
    let title: String
    let subtitle: String
    var accessory: Accessory = .chevron
    var accessibility: String? = nil

    var beat: Int? = nil

    var dimmed = false

    var glow = false
    let action: () -> Void

    @State private var entered = false

    @State private var onScreen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.noopReturning) private var returning

    private var shownTitle: String {
        entered || returning ? title : String(title.map { $0.isNumber ? "0" : $0 })
    }

    private var fill: Double { entered || returning ? 1 : 0 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                NoopGlossTile(symbol: symbol, tint: tint, side: 36, beat: beat, dimmed: dimmed)
                VStack(alignment: .leading, spacing: 1) {
                    Text(shownTitle.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(dimmed ? NoopHTMLColor.faint : NoopHTMLColor.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .noopAnimation(onScreen ? .smooth(duration: 0.45) : nil, value: shownTitle)
                    Text(subtitle.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .layoutPriority(1)
                Spacer(minLength: 0)
                accessoryView
            }
            .padding(.leading, 9).padding(.trailing, 13).padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background {
                Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.075), Color.white.opacity(0.045)],
                                              startPoint: .top, endPoint: .bottom))
            }
            .overlay(Capsule().strokeBorder(glow ? tint.0.opacity(0.55) : NoopHTMLColor.borderStrong, lineWidth: glow ? 1 : 0.5))
            .background {
                if glow {
                    Capsule().fill(tint.1.opacity(0.18)).blur(radius: 14)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .modifier(NoopSlotVisibility(onScreen: $onScreen))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility ?? "\(subtitle), \(title)")
        .accessibilityAddTraits(.isButton)
        .onAppear {
            guard !entered else { return }
            if reduceMotion || returning { entered = true; return }
            withAnimation(NoopMotion.float.delay(0.12)) { entered = true }
        }
    }

    @ViewBuilder
    private var accessoryView: some View {
        switch accessory {
        case .none:
            EmptyView()
        case .chevron:
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                .foregroundStyle(NoopHTMLColor.faint)
        case .menu:
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                .foregroundStyle(NoopHTMLColor.faint)
        case .progress(let value):

            ZStack {
                Circle().inset(by: 1.5).stroke(Color.white.opacity(0.1), lineWidth: 3)
                Circle().inset(by: 1.5).trim(from: 0, to: max(0.001, min(1, value * fill)))
                    .stroke(tint.0, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 20, height: 20)
            .animation(NoopMotion.drift, value: value)
        case .target(let value, let band):
            ZStack {
                Circle().inset(by: 1.5).stroke(Color.white.opacity(0.1), lineWidth: 3)
                Circle().inset(by: 1.5).trim(from: band.lowerBound, to: band.upperBound)
                    .stroke(Color.white.opacity(0.22), lineWidth: 3)
                    .rotationEffect(.degrees(-90))
                Circle().inset(by: 1.5).trim(from: 0, to: max(0.001, min(1, value * fill)))
                    .stroke(tint.0, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Capsule().fill(.white).frame(width: 1.6, height: 3)
                    .offset(y: -8.5)
                    .rotationEffect(.degrees(360 * (band.lowerBound + band.upperBound) / 2))
            }
            .frame(width: 20, height: 20)
            .animation(NoopMotion.drift, value: value)
        case .live:
            NoopLiveDot(color: tint.0)
        }
    }
}

