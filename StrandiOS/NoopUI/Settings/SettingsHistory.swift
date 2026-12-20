import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

extension NoopAct5Screens {
    var historyScreen: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 13) {
                act5BackHeader("Nutrition") { navigation.back(or: .nutrition) }
                pageCopy("Sessions, sleeps and every coffee, in one list. This is where the + button's taps end up.")
                    .padding(.bottom, 6)

                HStack(spacing: 6) {
                    ForEach(["All", "Sessions", "Sleep", "Logs"], id: \.self) { filter in
                        Button { historyFilter = filter } label: {
                            Text(filter.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                                .foregroundStyle(historyFilter == filter ? Self.blushLight : NoopHTMLColor.copy)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 40)
                                .background(historyFilter == filter ? Self.blush.opacity(0.18) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).stroke(historyFilter == filter ? Self.blush.opacity(0.4) : Color.white.opacity(0.07), lineWidth: 0.5))
                        }
                        .buttonStyle(NoopPlainHitStyle())
                    }
                }

                HStack(spacing: 9) {
                    historyMetricTile("\(history.monthSessions)", label: String(localized: "sessions in \(history.monthName.noopLocalized)"))
                    historyMetricTile(NoopRestRecord.duration(Double(history.monthMovingMin)), label: "moving")
                    historyMetricTile(history.monthStrain.map(noopStrainShort) ?? "—", label: "avg strain")
                }

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(filteredHistory) { day in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(day.day.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                                Spacer()
                                Text(day.summary.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                            }
                            .padding(.horizontal, 2)
                            dividedCard {
                                VStack(spacing: 0) {
                                    ForEach(Array(day.items.enumerated()), id: \.offset) { index, item in
                                        historyRow(item)
                                        if index < day.items.count - 1 { Divider().overlay(NoopHTMLColor.border) }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }

                if history.loaded && liveHistoryDays.isEmpty {
                    Text("Nothing logged yet. Tap + to log a workout, a coffee or a measurement.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy).lineSpacing(4).padding(.horizontal, 2)
                } else {
                    Text("Grouped by day, newest first. Sleeps sit in the same list as sessions because they are the same kind of fact about your week.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(4).padding(.horizontal, 2)
                }
            }
        }
    }

    @ViewBuilder
    func historyRow(_ item: NoopA5HistoryItem) -> some View {
        let glyphTint: Color = item.kind == .log
            ? Color(hex: 0x7F8A85)
            : item.kind == .sleep ? Self.lavender : NoopHTMLColor.blue
        Button {
            if item.kind == .sleep {
                if let date = item.date {

                    let back = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                                               to: Calendar.current.startOfDay(for: Date())).day ?? 0
                    navigation.selectedRestDay = max(0, back)
                    navigation.reset(to: .rest)
                }
            } else if let start = item.sessionStart {
                navigation.openSession(startTs: start)
            }
        } label: {
            HStack(spacing: 12) {
                Group {
                    switch item.icon {
                    case .glyph(let name): NoopCanonicalGlyph(name: name, size: 18, color: glyphTint)
                    case .sport(let sport): NoopSportIcon(sport: sport, size: 16, color: glyphTint)
                    }
                }
                .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: item.kind == .log ? .regular : .semibold))
                        .foregroundStyle(item.kind == .log ? NoopHTMLColor.inkSoft : NoopHTMLColor.ink)
                    Text(item.detail.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .foregroundStyle(Color(hex: 0x7F8A85))
                }
                Spacer()
                Text(item.value.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(Color(hex: 0x7F8A85))
                if item.opensSomething {
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
            }
            .frame(minHeight: 55)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!item.opensSomething)
    }

    var liveHistoryDays: [NoopA5HistoryDay] {
        (history.days ?? []).map { day in
            NoopA5HistoryDay(day: day.label, summary: "", items: day.entries.map { e in
                switch e.kind {
                case .session:
                    NoopA5HistoryItem(kind: .session, name: e.name, detail: e.detail, value: e.value,
                                      icon: .sport(e.sport ?? e.name),
                                      sessionStart: Int(e.date.timeIntervalSince1970))
                case .sleep:
                    NoopA5HistoryItem(kind: .sleep, name: e.name, detail: e.detail, value: e.value, icon: .glyph(.bed),
                                      date: e.date)
                case .log:
                    NoopA5HistoryItem(kind: .log, name: e.name, detail: e.detail, value: e.value, icon: .glyph(.check))
                }
            })
        }
    }

    var filteredHistory: [NoopA5HistoryDay] {
        (liveHistoryDays).compactMap { day in
            let items = day.items.filter { item in
                historyFilter == "All" ||
                    (historyFilter == "Sessions" && item.kind == .session) ||
                    (historyFilter == "Sleep" && item.kind == .sleep) ||
                    (historyFilter == "Logs" && item.kind == .log)
            }
            guard !items.isEmpty else { return nil }
            let sessions = items.filter { $0.kind == .session }.count
            let sleeps = items.filter { $0.kind == .sleep }.count
            let logs = items.filter { $0.kind == .log }.count
            var parts: [String] = []
            if sessions > 0 { parts.append(sessions == 1 ? String(localized: "1 session") : String(localized: "\(sessions) sessions")) }
            if sleeps > 0 { parts.append(sleeps == 1 ? String(localized: "sleep") : String(localized: "\(sleeps) sleeps")) }
            if logs > 0 { parts.append(logs == 1 ? String(localized: "1 log") : String(localized: "\(logs) logs")) }
            return NoopA5HistoryDay(day: day.day, summary: parts.joined(separator: " · "), items: items)
        }
    }

    func historyMetricTile(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .light))
                .tracking(-0.6)
                .monospacedDigit()
            Text(label.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.eyebrow))
                .foregroundStyle(Color(hex: 0x7F8A85))
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .frame(maxWidth: .infinity, minHeight: 79, maxHeight: 79, alignment: .topLeading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

enum NoopA5HistoryKind: Equatable { case session, sleep, log }

struct NoopA5HistoryItem {
    let kind: NoopA5HistoryKind
    let name: String
    let detail: String
    let value: String

    enum Icon { case glyph(NoopCanonicalGlyphName), sport(String) }
    let icon: Icon

    var sessionStart: Int? = nil

    var date: Date? = nil

    var opensSomething: Bool { kind == .sleep || sessionStart != nil }
}

struct NoopA5HistoryDay: Identifiable {
    let id = UUID()
    let day: String
    let summary: String
    let items: [NoopA5HistoryItem]
}
