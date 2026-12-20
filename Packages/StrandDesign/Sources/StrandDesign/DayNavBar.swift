#if !os(watchOS)

import SwiftUI

public struct DayNavBar: View {
    private let selectedOffset: Int
    private let today: Date
    private let onSelect: (Int) -> Void

    @State private var showingPicker = false
    @Environment(\.locale) private var locale

    public init(selectedOffset: Int, today: Date, onSelect: @escaping (Int) -> Void) {
        self.selectedOffset = selectedOffset
        self.today = today
        self.onSelect = onSelect
    }

    private var selectedDay: Date {
        Calendar.current.date(byAdding: .day, value: -selectedOffset, to: today) ?? today
    }

    private var canGoNewer: Bool { selectedOffset > 0 }

    private var label: LocalizedStringKey {
        switch selectedOffset {
        case 0:  return "Today"
        case 1:  return "Yesterday"
        default:
            let formattedDay = selectedDay.formatted(
                .dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)
            )
            return LocalizedStringKey(formattedDay)
        }
    }

    public var body: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            Button { onSelect(selectedOffset + 1) } label: {
                Image(systemName: "chevron.left")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Previous day", bundle: .module))

            Button { showingPicker = true } label: {
                VStack(spacing: 2) {
                    Text(label, bundle: .module)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)

                    if selectedOffset > 0 {
                        Text(selectedDay.formatted(
                            .dateTime.day().month(.abbreviated).year().locale(locale)
                        ))
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.accent)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 9)
                .padding(.horizontal, 20)

                .background(blockFill, in: blockShape)
                .overlay(blockShape.strokeBorder(StrandPalette.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Pick a date", bundle: .module))
            .popover(isPresented: $showingPicker) {
                datePickerPopover
            }

            Button { if canGoNewer { onSelect(selectedOffset - 1) } } label: {
                Image(systemName: "chevron.right")
                    .font(StrandFont.headline)
                    .foregroundStyle(canGoNewer ? StrandPalette.accent : StrandPalette.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canGoNewer)
            .accessibilityLabel(Text("Next day", bundle: .module))
            Spacer(minLength: 0)
        }
    }

    private var datePickerPopover: some View {

        let pickedBinding = Binding<Date>(
            get: { selectedDay },
            set: { newValue in
                let cal = Calendar.current
                let start = cal.startOfDay(for: newValue)

                let anchor = cal.startOfDay(for: today)
                let days = cal.dateComponents([.day], from: start, to: anchor).day ?? 0
                onSelect(max(0, days))
                showingPicker = false
            }
        )
        return DatePicker("", selection: pickedBinding, in: ...today, displayedComponents: [.date])
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(12)

            .frame(minWidth: 320, minHeight: 360)
    }

    private var blockShape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    private var blockFill: Color {
        #if os(macOS)

        StrandPalette.surfaceBase.opacity(0.72)
        #else
        StrandPalette.surfaceInset
        #endif
    }

}
#endif
