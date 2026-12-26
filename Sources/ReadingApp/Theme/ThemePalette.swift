import AppKit
import SwiftUI
import ReadingCore

public struct ThemePalette: Sendable {
    public let colorScheme: ColorScheme
    public let windowTitlebarHex: UInt32
    public let bgCanvas: Color
    public let bgSidebar: Color
    public let bgSurface: Color
    public let bgSurfaceSoft: Color
    public let bgHover: Color
    public let bgActive: Color
    public let borderHairline: Color
    public let borderStrong: Color
    public let inkPrimary: Color
    public let inkSecondary: Color
    public let inkMuted: Color
    public let accent: Color
    public let accentHover: Color
    public let accentSoft: Color
    public let accentInk: Color
    public let hlUnknownBg: Color
    public let hlUnknownDot: Color
    public let hlUnknownInk: Color
    public let hlLearningBg: Color
    public let hlLearningDot: Color
    public let hlLearningInk: Color
    public let hlMasteredBg: Color
    public let hlMasteredDot: Color
    public let hlMasteredInk: Color
    public let hlCramBg: Color
    public let hlCramDot: Color
    public let hlCramInk: Color
    public let hlPosFamilyLine: Color
    public let hlPosFamilyDot: Color
    public let hlRelatedLine: Color
    public let hlRelatedDot: Color
    public let hlProperLine: Color
    public let hlProperBg: Color
    public let hlProperDot: Color
    public let hlProperSurface: Color
    public let hlProperBorder: Color
    public let phraseBg: Color
    public let phraseBorder: Color
    public let phraseLine: Color
    public let phraseInk: Color
    public let corefBg: Color
    public let corefClauseBg: Color
    public let corefBorder: Color
    public let corefLine: Color
    public let corefInk: Color
    public let rootBg: Color
    public let rootBorder: Color
    public let rootInk: Color
    public let rootActiveBg: Color
    public let rootActiveInk: Color
    public let affixBg: Color
    public let affixBorder: Color
    public let affixInk: Color
    public let affixActiveBg: Color
    public let affixActiveInk: Color
    public let variantBg: Color
    public let variantBorder: Color
    public let variantInk: Color
    public let variantActiveBg: Color
    public let variantActiveInk: Color
    public let wordHoverBg: Color
    public let wordSelectedRing: Color
    public let cardShadow: Color
    // Phase 7-5 semantic tokens (.scratch/tokens/colors*.elyx)
    public let selectionBackground: Color
    public let selectionBorder: Color
    public let unknownBorder: Color
    public let backdropScrim: Color

    private static let paperPalette = ThemePalette(
        colorScheme: .light,
        windowTitlebarHex: 0xF2ECE0,
        bgCanvas: Color(hex: 0xFAF7F0),
        bgSidebar: Color(hex: 0xF2ECE0),
        bgSurface: Color(hex: 0xFFFFFF),
        bgSurfaceSoft: Color(hex: 0xF5EFE4),
        bgHover: Color(r: 36, g: 31, b: 27, a: 0.055),
        bgActive: Color(r: 140, g: 74, b: 39, a: 0.10),
        borderHairline: Color(r: 36, g: 31, b: 27, a: 0.10),
        borderStrong: Color(r: 36, g: 31, b: 27, a: 0.18),
        inkPrimary: Color(hex: 0x231E1A),
        inkSecondary: Color(hex: 0x5B534B),
        inkMuted: Color(hex: 0x766D64),
        accent: Color(hex: 0x8C4A27),
        accentHover: Color(hex: 0x733B1D),
        accentSoft: Color(r: 140, g: 74, b: 39, a: 0.11),
        accentInk: Color(hex: 0xFFFFFF),
        hlUnknownBg: Color(r: 220, g: 68, b: 68, a: 0.16),
        hlUnknownDot: Color(hex: 0xD64545),
        hlUnknownInk: Color(hex: 0xA62828),
        hlLearningBg: Color(r: 217, g: 155, b: 16, a: 0.22),
        hlLearningDot: Color(hex: 0xC98A0C),
        hlLearningInk: Color(hex: 0x8C5B00),
        hlMasteredBg: Color(r: 46, g: 139, b: 87, a: 0.16),
        hlMasteredDot: Color(hex: 0x2E8B57),
        hlMasteredInk: Color(hex: 0x1F6B41),
        hlCramBg: Color(r: 118, g: 109, b: 100, a: 0.16),
        hlCramDot: Color(hex: 0x8A8177),
        hlCramInk: Color(hex: 0x575049),
        hlPosFamilyLine: Color(r: 124, g: 58, b: 237, a: 0.62),
        hlPosFamilyDot: Color(hex: 0x7C3AED),
        hlRelatedLine: Color(r: 219, g: 39, b: 119, a: 0.58),
        hlRelatedDot: Color(hex: 0xDB2777),
        hlProperLine: Color(r: 37, g: 99, b: 235, a: 0.62),
        hlProperBg: Color(r: 37, g: 99, b: 235, a: 0.13),
        hlProperDot: Color(hex: 0x2563EB),
        hlProperSurface: Color(r: 37, g: 99, b: 235, a: 0.065),
        hlProperBorder: Color(r: 37, g: 99, b: 235, a: 0.22),
        phraseBg: Color(r: 180, g: 106, b: 32, a: 0.16),
        phraseBorder: Color(r: 180, g: 106, b: 32, a: 0.45),
        phraseLine: Color(r: 164, g: 92, b: 24, a: 0.72),
        phraseInk: Color(hex: 0x7F4212),
        corefBg: Color(r: 29, g: 118, b: 130, a: 0.15),
        corefClauseBg: Color(r: 29, g: 118, b: 130, a: 0.10),
        corefBorder: Color(r: 29, g: 118, b: 130, a: 0.45),
        corefLine: Color(r: 29, g: 118, b: 130, a: 0.68),
        corefInk: Color(hex: 0x175C66),
        rootBg: Color(hex: 0xF6E9DC),
        rootBorder: Color(hex: 0xDFC2A7),
        rootInk: Color(hex: 0x7A3E1D),
        rootActiveBg: Color(hex: 0x8C4A27),
        rootActiveInk: Color(hex: 0xFFFFFF),
        affixBg: Color(hex: 0xEBF1FA),
        affixBorder: Color(hex: 0xC9DAEE),
        affixInk: Color(hex: 0x29528A),
        affixActiveBg: Color(hex: 0x29528A),
        affixActiveInk: Color(hex: 0xFFFFFF),
        variantBg: Color(hex: 0xE9F3F4),
        variantBorder: Color(hex: 0xBED8DB),
        variantInk: Color(hex: 0x175C66),
        variantActiveBg: Color(hex: 0x175C66),
        variantActiveInk: Color(hex: 0xFFFFFF),
        wordHoverBg: Color(r: 36, g: 31, b: 27, a: 0.08),
        wordSelectedRing: Color(r: 140, g: 74, b: 39, a: 0.45),
        cardShadow: Color(r: 35, g: 30, b: 26, a: 0.06),
        selectionBackground: Color(.sRGB, red: 0.82, green: 0.89, blue: 0.96, opacity: 1.0),
        selectionBorder: Color(.sRGB, red: 0.62, green: 0.75, blue: 0.89, opacity: 1.0),
        unknownBorder: Color(.sRGB, red: 0.91, green: 0.74, blue: 0.74, opacity: 1.0),
        backdropScrim: Color(.sRGB, red: 0.74, green: 0.72, blue: 0.69, opacity: 1.0)
    )

    // @elyx .scratch/tokens/colors-light.elyx#lightColors
    private static let lightPalette = ThemePalette(
        colorScheme: .light,
        windowTitlebarHex: 0xF1F3F5,
        bgCanvas: Color(hex: 0xF9FAFB),
        bgSidebar: Color(hex: 0xF1F3F5),
        bgSurface: Color(hex: 0xFFFFFF),
        bgSurfaceSoft: Color(hex: 0xF4F6F8),
        bgHover: Color(hex: 0xEAEEF2),
        bgActive: Color(hex: 0xE4E9EF),
        borderHairline: Color(hex: 0xE4E7EC),
        borderStrong: Color(hex: 0xCBD2DB),
        inkPrimary: Color(hex: 0x111827),
        inkSecondary: Color(hex: 0x4B5563),
        inkMuted: Color(hex: 0x6B7280),
        accent: Color(hex: 0x1E293B),
        accentHover: Color(hex: 0x0F172A),
        accentSoft: Color(hex: 0xE8EDF3),
        accentInk: Color(hex: 0xFFFFFF),
        hlUnknownBg: Color(hex: 0xF8E8E8),
        hlUnknownDot: Color(hex: 0xB84242),
        hlUnknownInk: Color(hex: 0x8E2828),
        hlLearningBg: Color(hex: 0xF9F1DC),
        hlLearningDot: Color(hex: 0xA87918),
        hlLearningInk: Color(hex: 0x7A5409),
        hlMasteredBg: Color(hex: 0xE7F3EE),
        hlMasteredDot: Color(hex: 0x2F7A5A),
        hlMasteredInk: Color(hex: 0x1F5B41),
        hlCramBg: Color(hex: 0xEBEEF2),
        hlCramDot: Color(hex: 0x8E95A0),
        hlCramInk: Color(hex: 0x475569),
        hlPosFamilyLine: Color(r: 124, g: 58, b: 237, a: 0.62),
        hlPosFamilyDot: Color(hex: 0x7C3AED),
        hlRelatedLine: Color(r: 219, g: 39, b: 119, a: 0.58),
        hlRelatedDot: Color(hex: 0xDB2777),
        hlProperLine: Color(r: 37, g: 99, b: 235, a: 0.62),
        hlProperBg: Color(r: 37, g: 99, b: 235, a: 0.13),
        hlProperDot: Color(hex: 0x2563EB),
        hlProperSurface: Color(r: 37, g: 99, b: 235, a: 0.065),
        hlProperBorder: Color(r: 37, g: 99, b: 235, a: 0.22),
        phraseBg: Color(hex: 0xF5E6D3),
        phraseBorder: Color(hex: 0xD9A977),
        phraseLine: Color(r: 164, g: 92, b: 24, a: 0.72),
        phraseInk: Color(hex: 0x7F4212),
        corefBg: Color(hex: 0xE1F0F2),
        corefClauseBg: Color(r: 23, g: 92, b: 102, a: 0.10),
        corefBorder: Color(hex: 0x89BEC5),
        corefLine: Color(r: 23, g: 92, b: 102, a: 0.68),
        corefInk: Color(hex: 0x175C66),
        rootBg: Color(hex: 0xEEF1F5),
        rootBorder: Color(hex: 0xD0D7E0),
        rootInk: Color(hex: 0x1E293B),
        rootActiveBg: Color(hex: 0x1E293B),
        rootActiveInk: Color(hex: 0xFFFFFF),
        affixBg: Color(hex: 0xEBF1FA),
        affixBorder: Color(hex: 0xC9DAEE),
        affixInk: Color(hex: 0x29528A),
        affixActiveBg: Color(hex: 0x29528A),
        affixActiveInk: Color(hex: 0xFFFFFF),
        variantBg: Color(hex: 0xE9F3F4),
        variantBorder: Color(hex: 0xBED8DB),
        variantInk: Color(hex: 0x175C66),
        variantActiveBg: Color(hex: 0x175C66),
        variantActiveInk: Color(hex: 0xFFFFFF),
        wordHoverBg: Color(r: 17, g: 24, b: 39, a: 0.06),
        wordSelectedRing: Color(r: 30, g: 41, b: 59, a: 0.45),
        cardShadow: Color(r: 15, g: 23, b: 42, a: 0.06),
        selectionBackground: Color(.sRGB, red: 0.79, green: 0.88, blue: 0.98, opacity: 1.0),
        selectionBorder: Color(.sRGB, red: 0.56, green: 0.73, blue: 0.92, opacity: 1.0),
        unknownBorder: Color(.sRGB, red: 0.90, green: 0.73, blue: 0.73, opacity: 1.0),
        backdropScrim: Color(.sRGB, red: 0.72, green: 0.75, blue: 0.79, opacity: 1.0)
    )

    // @elyx .scratch/tokens/colors-dark.elyx#darkColors
    private static let darkPalette = ThemePalette(
        colorScheme: .dark,
        windowTitlebarHex: 0x18181A,
        bgCanvas: Color(hex: 0x121213),
        bgSidebar: Color(hex: 0x18181A),
        bgSurface: Color(hex: 0x1E1E21),
        bgSurfaceSoft: Color(hex: 0x252529),
        bgHover: Color(hex: 0x2C2C31),
        bgActive: Color(hex: 0x262D38),
        borderHairline: Color(hex: 0x2B2B30),
        borderStrong: Color(hex: 0x3E3E45),
        inkPrimary: Color(hex: 0xECECEF),
        inkSecondary: Color(hex: 0xA8A8B3),
        inkMuted: Color(hex: 0x7C7C87),
        accent: Color(hex: 0x7BA7E1),
        accentHover: Color(hex: 0x96BBE9),
        accentSoft: Color(hex: 0x222C3B),
        accentInk: Color(hex: 0x111317),
        hlUnknownBg: Color(hex: 0x382124),
        hlUnknownDot: Color(hex: 0xDF6B6B),
        hlUnknownInk: Color(hex: 0xF29999),
        hlLearningBg: Color(hex: 0x332C1A),
        hlLearningDot: Color(hex: 0xE0B14B),
        hlLearningInk: Color(hex: 0xF0CC7A),
        hlMasteredBg: Color(hex: 0x1B3127),
        hlMasteredDot: Color(hex: 0x52B788),
        hlMasteredInk: Color(hex: 0x85D4AF),
        hlCramBg: Color(hex: 0x2A2A30),
        hlCramDot: Color(hex: 0x94949E),
        hlCramInk: Color(hex: 0xCECED6),
        hlPosFamilyLine: Color(r: 167, g: 139, b: 250, a: 0.72),
        hlPosFamilyDot: Color(hex: 0xA78BFA),
        hlRelatedLine: Color(r: 244, g: 114, b: 182, a: 0.72),
        hlRelatedDot: Color(hex: 0xF472B6),
        hlProperLine: Color(r: 123, g: 167, b: 225, a: 0.72),
        hlProperBg: Color(r: 123, g: 167, b: 225, a: 0.20),
        hlProperDot: Color(hex: 0x7BA7E1),
        hlProperSurface: Color(r: 123, g: 167, b: 225, a: 0.10),
        hlProperBorder: Color(r: 123, g: 167, b: 225, a: 0.30),
        phraseBg: Color(hex: 0x33291A),
        phraseBorder: Color(hex: 0x7A5F2A),
        phraseLine: Color(r: 224, g: 177, b: 75, a: 0.76),
        phraseInk: Color(hex: 0xF0CF82),
        corefBg: Color(hex: 0x1A2F30),
        corefClauseBg: Color(r: 26, g: 47, b: 48, a: 0.72),
        corefBorder: Color(hex: 0x2B6260),
        corefLine: Color(r: 108, g: 212, b: 198, a: 0.74),
        corefInk: Color(hex: 0x6CD4C6),
        rootBg: Color(hex: 0x2E271E),
        rootBorder: Color(hex: 0x5E4B32),
        rootInk: Color(hex: 0xE5BA7E),
        rootActiveBg: Color(hex: 0x7BA7E1),
        rootActiveInk: Color(hex: 0x111317),
        affixBg: Color(hex: 0x202A3A),
        affixBorder: Color(hex: 0x364B6B),
        affixInk: Color(hex: 0x97BCEB),
        affixActiveBg: Color(hex: 0x7BA7E1),
        affixActiveInk: Color(hex: 0x111317),
        variantBg: Color(hex: 0x1A2F30),
        variantBorder: Color(hex: 0x2B6260),
        variantInk: Color(hex: 0x6CD4C6),
        variantActiveBg: Color(hex: 0x0D9488),
        variantActiveInk: Color(hex: 0xFFFFFF),
        wordHoverBg: Color(r: 255, g: 255, b: 255, a: 0.08),
        wordSelectedRing: Color(r: 123, g: 167, b: 225, a: 0.65),
        cardShadow: Color(r: 0, g: 0, b: 0, a: 0.32),
        selectionBackground: Color(.sRGB, red: 0.20, green: 0.34, blue: 0.52, opacity: 1.0),
        selectionBorder: Color(.sRGB, red: 0.34, green: 0.52, blue: 0.76, opacity: 1.0),
        unknownBorder: Color(.sRGB, red: 0.42, green: 0.22, blue: 0.24, opacity: 1.0),
        backdropScrim: Color(.sRGB, red: 0.03, green: 0.03, blue: 0.04, opacity: 1.0)
    )

    public static func forTheme(_ theme: AppTheme) -> ThemePalette {
        switch theme {
        case .paper: return paperPalette
        case .light: return lightPalette
        case .dark: return darkPalette
        }
    }

    public var windowTitlebarColor: Color {
        Color(hex: windowTitlebarHex)
    }

    public var windowTitlebarNSColor: NSColor {
        let r = CGFloat((windowTitlebarHex >> 16) & 0xFF) / 255.0
        let g = CGFloat((windowTitlebarHex >> 8) & 0xFF) / 255.0
        let b = CGFloat(windowTitlebarHex & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    public var windowAppearanceName: NSAppearance.Name {
        colorScheme == .dark ? .darkAqua : .aqua
    }

    /// Live-overlay backdrop dimming color derived from each theme's `backdropScrim` token.
    public var modalBackdropOverlay: Color {
        colorScheme == .dark
            ? backdropScrim.opacity(0.68)
            : backdropScrim.opacity(0.62)
    }

    public func vocabStatusDotColor(entryKind: VocabEntryKind, familiarity: Familiarity?) -> Color {
        switch entryKind {
        case .active:
            switch familiarity ?? .unknown {
            case .mastered: return hlMasteredDot
            case .learning: return hlLearningDot
            case .unknown: return hlUnknownDot
            }
        case .cramStaged: return hlCramDot
        case .posFamily: return hlPosFamilyDot
        case .related: return hlRelatedDot
        case .properNoun: return hlProperDot
        case .ignored: return inkMuted.opacity(0.4)
        }
    }
}

@MainActor
enum WindowThemeConfigurator {
    static func apply(palette: ThemePalette, to window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .line
        window.backgroundColor = palette.windowTitlebarNSColor
        window.appearance = NSAppearance(named: palette.windowAppearanceName)
    }
}

struct WindowThemeAccessor: NSViewRepresentable {
    let palette: ThemePalette

    final class ObserverView: NSView {
        var palette: ThemePalette?
        private var lastAppliedHex: UInt32?
        private weak var lastAppliedWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyIfAttached()
        }

        @MainActor
        func applyIfAttached() {
            guard let window, let palette else { return }
            if lastAppliedWindow === window && lastAppliedHex == palette.windowTitlebarHex { return }
            lastAppliedWindow = window
            lastAppliedHex = palette.windowTitlebarHex
            WindowThemeConfigurator.apply(palette: palette, to: window)
        }
    }

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView(frame: .zero)
        view.palette = palette
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.palette = palette
        nsView.applyIfAttached()
    }
}

private extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(r: Double, g: Double, b: Double, a: Double) {
        self.init(.sRGB, red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: a)
    }
}

public extension ReaderFontSize {
    var bodyFontSize: CGFloat {
        switch self {
        case .small: return 17
        case .standard: return 20
        case .large: return 23
        case .xlarge: return 26
        }
    }

    var titleFontSize: CGFloat {
        bodyFontSize * 1.45
    }

    var labelZh: String {
        switch self {
        case .small: return "小"
        case .standard: return "標準"
        case .large: return "大"
        case .xlarge: return "特大"
        }
    }
}

public extension AppTheme {
    var labelZh: String {
        switch self {
        case .light: return "淺色"
        case .paper: return "暖紙"
        case .dark: return "深色"
        }
    }
}
