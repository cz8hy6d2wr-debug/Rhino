#if os(iOS)
import SwiftUI
import StrandAnalytics

@MainActor
enum NoopRacePredictionsData {
    struct Row: Identifiable {
        let prediction: RacePredictions.Prediction

        let trend: Double?
        var id: String { prediction.race.name }
    }

    static func rows(_ store: NoopBestEffortsStore) -> [Row] {
        var efforts = BestEfforts.Family.run.distances.flatMap { d in
            store.top(.run, d).map { RacePredictions.Effort(meters: d.meters, seconds: $0.seconds, ts: $0.sessionStart) }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--noop-predict-sample") { efforts = sample }
        #endif
        let now = Int(Date().timeIntervalSince1970)
        let trend = RacePredictions.trend(efforts, asOf: now)
        return RacePredictions.predict(efforts, asOf: now).map { Row(prediction: $0, trend: trend[$0.race]) }
    }

    #if DEBUG

    private static var sample: [RacePredictions.Effort] {
        let now = Int(Date().timeIntervalSince1970)
        return (0..<9).flatMap { i -> [RacePredictions.Effort] in
            let ts = now - (60 - i * 7) * 86_400
            let k = 1 - Double(i) * 0.006
            return [.init(meters: 1_000, seconds: 252 * k, ts: ts), .init(meters: 5_000, seconds: 1_390 * k, ts: ts)]
        }
    }
    #endif

    static func trendText(_ s: Double?) -> (text: String, color: Color)? {
        guard let s else { return nil }
        if abs(s) < 3 { return ("Holding", NoopHTMLColor.faint) }
        let amount = abs(s) < 60 ? "\(Int(abs(s).rounded())) s" : NoopEffortText.clock(abs(s))
        return s < 0 ? (String(localized: "\(amount) faster"), NoopHTMLColor.green) : (String(localized: "\(amount) slower"), NoopHTMLColor.warm)
    }

    static func needs(_ p: RacePredictions.Prediction) -> String {
        String(localized: "Run \(NoopEffortText.distance(p.neededMeters)) or more")
    }
}

struct NoopRacePredictionsCard: View {
    let rows: [NoopRacePredictionsData.Row]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "flag.checkered").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
                Text("Race predictions").font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                Text("estimate").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .padding(.horizontal, 7).frame(minHeight: 18)
                    .background(Color.white.opacity(0.06), in: Capsule())
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    rowView(row)
                    if row.id != rows.last?.id { Divider().overlay(NoopHTMLColor.border) }
                }
            }
            Text(rows.contains { $0.trend != nil }
                 ? "From your best efforts of the last 90 days, against a month ago."
                 : "From your best efforts of the last 90 days.")
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func rowView(_ row: NoopRacePredictionsData.Row) -> some View {
        let p = row.prediction
        return HStack(spacing: 12) {
            Text(p.race.name.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .frame(minWidth: 78, alignment: .leading)
            if p.seconds != nil, let t = NoopRacePredictionsData.trendText(row.trend) {
                Text(t.text.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(t.color)
                    .lineLimit(1)
                    .padding(.horizontal, 8).frame(minHeight: 22)
                    .background(t.color.opacity(0.13), in: Capsule())
            }
            Spacer(minLength: 8)
            if let s = p.seconds {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(NoopEffortText.clock(s)).font(NoopHTMLFont.outfit(NoopType.title3))
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                    Text(NoopEffortText.pace(s, meters: p.race.meters, family: .run))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                }
            } else {
                Text(NoopRacePredictionsData.needs(p))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 58)
        .accessibilityElement(children: .combine)
    }
}
#endif
