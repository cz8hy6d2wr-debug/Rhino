import SwiftUI

struct NoopLogItemPicker: View {
    let selected: String?
    let pick: (String) -> Void
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(LogItem.Group.allCases, id: \.self) { group in
                    let items = LogCatalog.items.filter { $0.group == group }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            NoopSectionLabel(group.title).padding(.horizontal, 2)
                            VStack(spacing: 0) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().overlay(NoopHTMLColor.border) }
                                    row(item)
                                }
                            }
                            .padding(.horizontal, 14)
                            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                        }
                    }
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader(top: 18) { NoopSheetHeader(title: "What to log", close: close) }
    }

    private func row(_ item: LogItem) -> some View {
        Button {
            pick(item.id)
            close()
        } label: {
            HStack(spacing: 12) {
                Text(item.name.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.body))
                    .foregroundStyle(NoopHTMLColor.ink)
                Spacer(minLength: 8)
                if item.id == selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x0A84FF))
                }
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityAddTraits(item.id == selected ? .isSelected : [])
    }
}
