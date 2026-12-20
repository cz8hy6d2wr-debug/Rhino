import SwiftUI
import Foundation
import CoreText
#if canImport(UIKit)
import UIKit
#endif

public enum NoopSpecType {

    public enum Face {
        public static let outfitExtraLight = "Outfit-Thin_ExtraLight"
        public static let outfitLight      = "Outfit-Thin_Light"
        public static let outfitRegular    = "Outfit-Thin_Regular"
        public static let outfitMedium     = "Outfit-Thin_Medium"
        public static let sansRegular      = "InstrumentSans-Regular"
        public static let sansMedium       = "InstrumentSans-Regular_Medium"
        public static let sansSemiBold     = "InstrumentSans-Regular_SemiBold"
        public static let serifRegular     = "InstrumentSerif-Regular"
        public static let serifItalic      = "InstrumentSerif-Italic"

        public static let all = [outfitExtraLight, outfitLight, outfitRegular, outfitMedium,
                                 sansRegular, sansMedium, sansSemiBold,
                                 serifRegular, serifItalic]

        public static let families = ["Outfit", "Instrument Sans", "Instrument Serif"]
    }

    public enum FontFile {

        public static let shipped = ["Outfit", "InstrumentSans",
                                     "InstrumentSerif-Regular", "InstrumentSerif-Italic"]

        public static let staticInstances = Face.all

        public static let subdirectory = "Fonts"
    }

    public static let heroNumeral = Font.custom(Face.outfitExtraLight, fixedSize: 52).monospacedDigit()

    public static let screenTitle = Font.custom(Face.outfitRegular, size: 25, relativeTo: .title2)

    public static let headline = Font.custom(Face.outfitRegular, size: 23, relativeTo: .title3)

    public static let sectionHead = Font.custom(Face.outfitRegular, size: 19, relativeTo: .headline)

    public static let rowFigure = Font.custom(Face.outfitRegular, fixedSize: 17).monospacedDigit()

    public static let cardTitle = Font.custom(Face.sansSemiBold, size: 14, relativeTo: .subheadline)

    public static let rowLabel = Font.custom(Face.sansRegular, size: 13.5, relativeTo: .subheadline)

    public static let rowLabelStrong = Font.custom(Face.sansSemiBold, size: 13.5, relativeTo: .subheadline)

    public static let body = Font.custom(Face.sansRegular, size: 13.5, relativeTo: .footnote)

    public static let bodySmall = Font.custom(Face.sansRegular, size: 13, relativeTo: .footnote)

    public static let buttonLabel = Font.custom(Face.sansSemiBold, size: 12.5, relativeTo: .footnote)

    public static let chipValue = Font.custom(Face.sansSemiBold, fixedSize: 12).monospacedDigit()

    public static let subline = Font.custom(Face.sansRegular, size: 11.5, relativeTo: .caption)

    public static let finePrint = Font.custom(Face.sansRegular, size: 11, relativeTo: .caption)

    public static let caption = Font.custom(Face.sansSemiBold, fixedSize: 10)

    public static let captionMicro = Font.custom(Face.sansSemiBold, fixedSize: 9.5)

    public static let breathWord = Font.custom(Face.sansSemiBold, fixedSize: 12.5)

    public static let serifHeadline = Font.custom(Face.serifRegular, size: 29, relativeTo: .title2)

    public static let serifNote = Font.custom(Face.serifRegular, size: 16.5, relativeTo: .body)

    public static let serifEmphasis = Font.custom(Face.serifItalic, size: 16, relativeTo: .body)

    public enum Tracking {
        public static let heroNumeral: CGFloat = -1.56
        public static let screenTitle: CGFloat = -0.625
        public static let headline: CGFloat = -0.46
        public static let sectionHead: CGFloat = -0.38
        public static let rowFigure: CGFloat = -0.34
        public static let caption: CGFloat = 1.2
        public static let captionMicro: CGFloat = 1.14
        public static let breathWord: CGFloat = 1.375
        public static let serifHeadline: CGFloat = -0.29

        public static let none: CGFloat = 0
    }

    public static func lineSpacing(size: CGFloat, cssLineHeight: CGFloat, face: String) -> CGFloat {
        #if canImport(UIKit)
        let natural = UIFont(name: face, size: size)?.lineHeight ?? size * 1.2
        #else
        let natural = size * 1.2
        #endif
        return max(0, size * cssLineHeight - natural)
    }

    public static func registerFonts() {
        #if canImport(UIKit)
        registrationLock.lock()
        defer { registrationLock.unlock() }
        guard !didRegister else { return }
        didRegister = true

        for basename in FontFile.staticInstances + FontFile.shipped {
            guard let url = url(for: basename) else { continue }
            var error: Unmanaged<CFError>?
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
            error?.release()
        }

        validateFaces()
        #endif
    }

    #if canImport(UIKit)
    private nonisolated(unsafe) static var didRegister = false
    private static let registrationLock = NSLock()

    private static func url(for basename: String) -> URL? {
        Bundle.module.url(forResource: basename, withExtension: "ttf", subdirectory: FontFile.subdirectory)
            ?? Bundle.module.url(forResource: basename, withExtension: "ttf")
            ?? Bundle.module.url(forResource: basename, withExtension: "otf", subdirectory: FontFile.subdirectory)
            ?? Bundle.module.url(forResource: basename, withExtension: "otf")
    }

    private static func validateFaces() {
        let missing = Face.all.filter { UIFont(name: $0, size: 12) == nil }
        guard !missing.isEmpty else { return }
        #if DEBUG
        print("‼️ Noop: these faces did not resolve: \(missing.joined(separator: ", "))")
        for family in Face.families {
            let have = UIFont.fontNames(forFamilyName: family)
            print("   family \"\(family)\" exposes: \(have.isEmpty ? "— nothing registered —" : have.joined(separator: ", "))")
        }
        print("   A variable file registers ONE family; its named instances are only addressable if")
        print("   the file carries them. The two variable files were verified to carry theirs — so an")
        print("   empty list here means the FILES are missing from the package bundle (check they are")
        print("   in Sources/StrandDesign/Resources/Fonts/), and a short list means the font drop")
        print("   changed. Remedy for the latter: add the static instances to that folder. RULES §6.")
        assertionFailure("Noop: \(missing.count) of \(Face.all.count) faces unavailable. See the console dump.")
        #endif
    }
    #endif
}

public struct NoopRole {
    public let face: String
    public let size: CGFloat

    public let textStyle: Font.TextStyle?

    public let trackingEm: CGFloat

    public let cssLineHeight: CGFloat?

    public let cap: DynamicTypeSize?
    public let tabular: Bool

    public init(face: String, size: CGFloat, textStyle: Font.TextStyle?,
                trackingEm: CGFloat = 0, cssLineHeight: CGFloat? = nil,
                cap: DynamicTypeSize? = .xxxLarge, tabular: Bool = false) {
        self.face = face
        self.size = size
        self.textStyle = textStyle
        self.trackingEm = trackingEm
        self.cssLineHeight = cssLineHeight
        self.cap = textStyle == nil ? nil : cap
        self.tabular = tabular
    }

    public var font: Font {
        let f = textStyle.map { Font.custom(face, size: size, relativeTo: $0) }
            ?? Font.custom(face, fixedSize: size)
        return tabular ? f.monospacedDigit() : f
    }

    public func scaledSize(at typeSize: DynamicTypeSize) -> CGFloat {
        guard let textStyle else { return size }
        #if canImport(UIKit)
        let effective = min(typeSize, cap ?? .accessibility5)
        let traits = UITraitCollection(preferredContentSizeCategory: effective.uiContentSize)
        return UIFontMetrics(forTextStyle: textStyle.uiTextStyle).scaledValue(for: size, compatibleWith: traits)
        #else
        return size
        #endif
    }

    public func tracking(at typeSize: DynamicTypeSize) -> CGFloat {
        trackingEm * scaledSize(at: typeSize)
    }

    public func lineSpacing(at typeSize: DynamicTypeSize) -> CGFloat {
        guard let cssLineHeight else { return 0 }
        return NoopSpecType.lineSpacing(size: scaledSize(at: typeSize),
                                       cssLineHeight: cssLineHeight, face: face)
    }
}

public extension NoopSpecType {

    enum Role {

        public static let heroNumeral = NoopRole(face: Face.outfitExtraLight, size: 52, textStyle: nil, trackingEm: -0.03, tabular: true)
        public static let rowFigure   = NoopRole(face: Face.outfitRegular, size: 17, textStyle: nil, trackingEm: -0.02, tabular: true)
        public static let chipValue   = NoopRole(face: Face.sansSemiBold, size: 12, textStyle: nil, tabular: true)
        public static let caption     = NoopRole(face: Face.sansSemiBold, size: 10, textStyle: nil, trackingEm: 0.12)
        public static let captionMicro = NoopRole(face: Face.sansSemiBold, size: 9.5, textStyle: nil, trackingEm: 0.12)
        public static let breathWord  = NoopRole(face: Face.sansSemiBold, size: 12.5, textStyle: nil, trackingEm: 0.11)

        public static let screenTitle = NoopRole(face: Face.outfitRegular, size: 25, textStyle: .title2, trackingEm: -0.025, cssLineHeight: 1.24, cap: .xxxLarge)
        public static let headline    = NoopRole(face: Face.outfitRegular, size: 23, textStyle: .title3, trackingEm: -0.02, cssLineHeight: 1.15, cap: .xxxLarge)
        public static let sectionHead = NoopRole(face: Face.outfitRegular, size: 19, textStyle: .headline, trackingEm: -0.02, cssLineHeight: 1.2, cap: .xxxLarge)
        public static let cardTitle   = NoopRole(face: Face.sansSemiBold, size: 14, textStyle: .subheadline)
        public static let rowLabel    = NoopRole(face: Face.sansRegular, size: 13.5, textStyle: .subheadline, cap: .accessibility5)
        public static let rowLabelStrong = NoopRole(face: Face.sansSemiBold, size: 13.5, textStyle: .subheadline, cap: .accessibility5)
        public static let body        = NoopRole(face: Face.sansRegular, size: 13.5, textStyle: .footnote, cssLineHeight: 1.5, cap: .accessibility5)
        public static let bodySmall   = NoopRole(face: Face.sansRegular, size: 13, textStyle: .footnote, cssLineHeight: 1.55, cap: .accessibility5)
        public static let buttonLabel = NoopRole(face: Face.sansSemiBold, size: 12.5, textStyle: .footnote, cap: .accessibility5)
        public static let subline     = NoopRole(face: Face.sansRegular, size: 11.5, textStyle: .caption, cssLineHeight: 1.45, cap: .accessibility5)
        public static let finePrint   = NoopRole(face: Face.sansRegular, size: 11, textStyle: .caption, cssLineHeight: 1.55, cap: .accessibility5)

        public static let serifHeadline = NoopRole(face: Face.serifRegular, size: 29, textStyle: .title2, trackingEm: -0.01, cssLineHeight: 1.22, cap: .xxxLarge)
        public static let serifNote     = NoopRole(face: Face.serifRegular, size: 16.5, textStyle: .body, cssLineHeight: 1.45, cap: .accessibility5)
        public static let serifEmphasis = NoopRole(face: Face.serifItalic, size: 16, textStyle: .body, cap: .accessibility5)
    }
}

#if canImport(UIKit)
extension DynamicTypeSize {
    var uiContentSize: UIContentSizeCategory {
        switch self {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

extension Font.TextStyle {
    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title1
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .body: return .body
        case .callout: return .callout
        case .footnote: return .footnote
        case .caption: return .caption1
        case .caption2: return .caption2
        @unknown default: return .body
        }
    }
}
#endif

public struct NoopTextRole: ViewModifier {
    private let role: NoopRole
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ role: NoopRole) { self.role = role }

    public func body(content: Content) -> some View {
        content
            .font(role.font)
            .tracking(role.tracking(at: typeSize))
            .lineSpacing(role.lineSpacing(at: typeSize))
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...(role.cap ?? .accessibility5))
    }
}

public extension View {

    func noopText(_ role: NoopRole) -> some View {
        modifier(NoopTextRole(role))
    }

    func noopText(
        _ font: Font,
        tracking: CGFloat = NoopSpecType.Tracking.none,
        lineSpacing: CGFloat = 0
    ) -> some View {
        self.font(font)
            .tracking(tracking)
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
    }
}
