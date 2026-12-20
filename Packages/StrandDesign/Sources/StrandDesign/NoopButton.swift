import SwiftUI

public enum NoopButtonKind: Sendable {

    case primary

    case secondary

    case tertiary

    case destructive
}

public enum NoopButtonMetrics {

    public static let height: CGFloat = NoopMetrics.controlHeight

    public static let cornerRadius: CGFloat = 14

    public static let hPadding: CGFloat = 18

    public static let iconSpacing: CGFloat = 8

    public static let tracking: CGFloat = 0.2

    public static let minHitTarget: CGFloat = 44

    public static let pressedScale: CGFloat = 0.97

    public static let pressedOpacity: Double = 0.82

    public static let disabledOpacity: Double = 0.4
}

struct NoopButtonAppearance {
    let fill: Color?
    let label: Color
    let border: Color?
    let usesPanelSurface: Bool

    init(_ kind: NoopButtonKind, accent: Color = StrandPalette.accent) {
        switch kind {
        case .primary:
            fill = accent
            label = StrandPalette.goldDeepText
            border = nil
            usesPanelSurface = false
        case .secondary:
            fill = nil
            label = StrandPalette.textPrimary
            border = nil
            usesPanelSurface = true
        case .tertiary:
            fill = nil
            label = accent
            border = nil
            usesPanelSurface = false
        case .destructive:
            fill = StrandPalette.statusCritical
            label = StrandPalette.goldDeepText
            border = nil
            usesPanelSurface = false
        }
    }
}

private struct NoopButtonBackground: View {
    let appearance: NoopButtonAppearance

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: NoopButtonMetrics.cornerRadius, style: .continuous)
        ZStack {
            if appearance.usesPanelSurface {
                NoopPanelSurface(cornerRadius: NoopButtonMetrics.cornerRadius)
            }
            if let fill = appearance.fill {
                shape.fill(fill)
            }
            if let border = appearance.border {
                shape.strokeBorder(border, lineWidth: 1)
            }
        }
    }
}

public struct NoopButtonStyle: ButtonStyle {
    private let kind: NoopButtonKind
    private let fullWidth: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.appleInspiredControlColor) private var interfaceColor

    public init(_ kind: NoopButtonKind = .primary, fullWidth: Bool = false) {
        self.kind = kind
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        let appearance = NoopButtonAppearance(kind, accent: interfaceColor ?? StrandPalette.accent)
        let pressed = configuration.isPressed

        let scale: CGFloat = (pressed && !reduceMotion) ? NoopButtonMetrics.pressedScale : 1
        let opacity: Double = pressed ? NoopButtonMetrics.pressedOpacity : 1

        configuration.label
            .labelStyle(.titleAndIcon)
            .font(StrandFont.headline.weight(.semibold))
            .tracking(NoopButtonMetrics.tracking)
            .lineLimit(1)
            .minimumScaleFactor(0.9)
            .foregroundStyle(appearance.label)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, NoopButtonMetrics.hPadding)
            .frame(height: NoopButtonMetrics.height)
            .frame(minHeight: NoopButtonMetrics.minHitTarget)
            .contentShape(Rectangle())
            .background(NoopButtonBackground(appearance: appearance))
            .clipShape(RoundedRectangle(cornerRadius: NoopButtonMetrics.cornerRadius, style: .continuous))
            .opacity(isEnabled ? opacity : NoopButtonMetrics.disabledOpacity)
            .scaleEffect(scale)
            .animation(reduceMotion ? nil : StrandMotion.interactive, value: pressed)
    }
}

public struct NoopButton: View {
    private let title: LocalizedStringKey
    private let systemImage: String?
    private let kind: NoopButtonKind
    private let fullWidth: Bool
    private let action: () -> Void

    public init(
        _ title: LocalizedStringKey,
        systemImage: String? = nil,
        kind: NoopButtonKind = .primary,
        fullWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.kind = kind
        self.fullWidth = fullWidth
        self.action = action
    }

    public var body: some View {
        Button(action: action) {

            HStack(spacing: NoopButtonMetrics.iconSpacing) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .imageScale(.medium)
                }
                Text(title)
            }
        }
        .buttonStyle(NoopButtonStyle(kind, fullWidth: fullWidth))
    }
}

#if DEBUG
#Preview("NoopButton") {
    ScrollView {
        VStack(spacing: NoopMetrics.rowSpacing) {
            NoopButton("Primary action", systemImage: "checkmark", kind: .primary) {}
            NoopButton("Secondary action", systemImage: "square.and.arrow.up", kind: .secondary) {}
            NoopButton("Tertiary action", kind: .tertiary) {}
            NoopButton("Delete recording", systemImage: "trash", kind: .destructive) {}

            Divider().overlay(StrandPalette.hairline)

            NoopButton("Full-width primary", systemImage: "bolt.fill", kind: .primary, fullWidth: true) {}
            NoopButton("Full-width secondary", kind: .secondary, fullWidth: true) {}

            Button("Adopted via NoopButtonStyle") {}
                .buttonStyle(NoopButtonStyle(.secondary, fullWidth: true))

            NoopButton("Disabled", kind: .primary) {}
                .disabled(true)
        }
        .screenPadding()
        .padding(.vertical, NoopMetrics.space6)
    }
    .frame(width: 380, height: 560)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
