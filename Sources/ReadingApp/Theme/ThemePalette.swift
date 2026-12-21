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
        cardShadow: Color(r: 35, g: 30, b: 26, a: 0.06)
    )

    private static let lightPalette = ThemePalette(
        colorScheme: .light,
        windowTitlebarHex: 0xF5F5F7,
        bgCanvas: Color(hex: 0xFFFFFF),
        bgSidebar: Color(hex: 0xF5F5F7),
        bgSurface: Color(hex: 0xFFFFFF),
        bgSurfaceSoft: Color(hex: 0xF7F7F9),
        bgHover: Color(r: 29, g: 29, b: 31, a: 0.05),
        bgActive: Color(r: 37, g: 99, b: 235, a: 0.09),
        borderHairline: Color(r: 29, g: 29, b: 31, a: 0.09),
        borderStrong: Color(r: 29, g: 29, b: 31, a: 0.17),
        inkPrimary: Color(hex: 0x1D1D1F),
        inkSecondary: Color(hex: 0x515156),
        inkMuted: Color(hex: 0x6E6E73),
        accent: Color(hex: 0x2563EB),
        accentHover: Color(hex: 0x1D4ED8),
        accentSoft: Color(r: 37, g: 99, b: 235, a: 0.10),
        accentInk: Color(hex: 0xFFFFFF),
        hlUnknownBg: Color(r: 239, g: 68, b: 68, a: 0.14),
        hlUnknownDot: Color(hex: 0xDC2626),
        hlUnknownInk: Color(hex: 0xB91C1C),
        hlLearningBg: Color(r: 234, g: 179, b: 8, a: 0.20),
        hlLearningDot: Color(hex: 0xCA8A04),
        hlLearningInk: Color(hex: 0x92400E),
        hlMasteredBg: Color(r: 22, g: 163, b: 74, a: 0.14),
        hlMasteredDot: Color(hex: 0x16A34A),
        hlMasteredInk: Color(hex: 0x15803D),
        hlCramBg: Color(r: 110, g: 110, b: 115, a: 0.15),
        hlCramDot: Color(hex: 0x8E8E93),
        hlCramInk: Color(hex: 0x48484A),
        hlPosFamilyLine: Color(r: 124, g: 58, b: 237, a: 0.62),
        hlPosFamilyDot: Color(hex: 0x7C3AED),
        hlRelatedLine: Color(r: 219, g: 39, b: 119, a: 0.58),
        hlRelatedDot: Color(hex: 0xDB2777),
        hlProperLine: Color(r: 59, g: 130, b: 246, a: 0.62),
        hlProperBg: Color(r: 59, g: 130, b: 246, a: 0.13),
        hlProperDot: Color(hex: 0x2563EB),
        hlProperSurface: Color(r: 59, g: 130, b: 246, a: 0.06),
        hlProperBorder: Color(r: 59, g: 130, b: 246, a: 0.22),
        phraseBg: Color(r: 217, g: 119, b: 6, a: 0.15),
        phraseBorder: Color(r: 217, g: 119, b: 6, a: 0.45),
        phraseLine: Color(r: 180, g: 83, b: 9, a: 0.72),
        phraseInk: Color(hex: 0x92400E),
        corefBg: Color(r: 13, g: 148, b: 136, a: 0.14),
        corefClauseBg: Color(r: 13, g: 148, b: 136, a: 0.09),
        corefBorder: Color(r: 13, g: 148, b: 136, a: 0.42),
        corefLine: Color(r: 15, g: 118, b: 110, a: 0.68),
        corefInk: Color(hex: 0x0F766E),
        rootBg: Color(hex: 0xFEF3E6),
        rootBorder: Color(hex: 0xE8C29B),
        rootInk: Color(hex: 0x8A4218),
        rootActiveBg: Color(hex: 0xB45309),
        rootActiveInk: Color(hex: 0xFFFFFF),
        affixBg: Color(hex: 0xEFF6FF),
        affixBorder: Color(hex: 0xBFDBFE),
        affixInk: Color(hex: 0x1D4ED8),
        affixActiveBg: Color(hex: 0x1D4ED8),
        affixActiveInk: Color(hex: 0xFFFFFF),
        variantBg: Color(hex: 0xF0FDFA),
        variantBorder: Color(hex: 0x99F6E4),
        variantInk: Color(hex: 0x0F766E),
        variantActiveBg: Color(hex: 0x0F766E),
        variantActiveInk: Color(hex: 0xFFFFFF),
        wordHoverBg: Color(r: 29, g: 29, b: 31, a: 0.07),
        wordSelectedRing: Color(r: 37, g: 99, b: 235, a: 0.45),
        cardShadow: Color(r: 15, g: 23, b: 42, a: 0.05)
    )

    private static let darkPalette = ThemePalette(
        colorScheme: .dark,
        windowTitlebarHex: 0x1C1F25,
        bgCanvas: Color(hex: 0x15171B),
        bgSidebar: Color(hex: 0x1C1F25),
        bgSurface: Color(hex: 0x1F2229),
        bgSurfaceSoft: Color(hex: 0x252932),
        bgHover: Color(r: 255, g: 255, b: 255, a: 0.06),
        bgActive: Color(r: 96, g: 165, b: 250, a: 0.14),
        borderHairline: Color(r: 255, g: 255, b: 255, a: 0.09),
        borderStrong: Color(r: 255, g: 255, b: 255, a: 0.18),
        inkPrimary: Color(hex: 0xECEEF2),
        inkSecondary: Color(hex: 0xB7BDC9),
        inkMuted: Color(hex: 0x8E95A4),
        accent: Color(hex: 0x60A5FA),
        accentHover: Color(hex: 0x93C5FD),
        accentSoft: Color(r: 96, g: 165, b: 250, a: 0.15),
        accentInk: Color(hex: 0x0F172A),
        hlUnknownBg: Color(r: 248, g: 113, b: 113, a: 0.22),
        hlUnknownDot: Color(hex: 0xF87171),
        hlUnknownInk: Color(hex: 0xFCA5A5),
        hlLearningBg: Color(r: 250, g: 204, b: 21, a: 0.20),
        hlLearningDot: Color(hex: 0xFACC15),
        hlLearningInk: Color(hex: 0xFDE047),
        hlMasteredBg: Color(r: 74, g: 222, b: 128, a: 0.18),
        hlMasteredDot: Color(hex: 0x4ADE80),
        hlMasteredInk: Color(hex: 0x86EFAC),
        hlCramBg: Color(r: 156, g: 163, b: 175, a: 0.22),
        hlCramDot: Color(hex: 0x9CA3AF),
        hlCramInk: Color(hex: 0xD1D5DB),
        hlPosFamilyLine: Color(r: 167, g: 139, b: 250, a: 0.72),
        hlPosFamilyDot: Color(hex: 0xA78BFA),
        hlRelatedLine: Color(r: 244, g: 114, b: 182, a: 0.72),
        hlRelatedDot: Color(hex: 0xF472B6),
        hlProperLine: Color(r: 96, g: 165, b: 250, a: 0.72),
        hlProperBg: Color(r: 96, g: 165, b: 250, a: 0.21),
        hlProperDot: Color(hex: 0x60A5FA),
        hlProperSurface: Color(r: 96, g: 165, b: 250, a: 0.09),
        hlProperBorder: Color(r: 96, g: 165, b: 250, a: 0.28),
        phraseBg: Color(r: 245, g: 158, b: 11, a: 0.22),
        phraseBorder: Color(r: 251, g: 191, b: 36, a: 0.50),
        phraseLine: Color(r: 251, g: 191, b: 36, a: 0.78),
        phraseInk: Color(hex: 0xFCD34D),
        corefBg: Color(r: 45, g: 212, b: 191, a: 0.20),
        corefClauseBg: Color(r: 45, g: 212, b: 191, a: 0.12),
        corefBorder: Color(r: 45, g: 212, b: 191, a: 0.50),
        corefLine: Color(r: 45, g: 212, b: 191, a: 0.76),
        corefInk: Color(hex: 0x5EEAD4),
        rootBg: Color(r: 217, g: 119, b: 6, a: 0.16),
        rootBorder: Color(r: 245, g: 158, b: 11, a: 0.36),
        rootInk: Color(hex: 0xFBBF24),
        rootActiveBg: Color(hex: 0xD97706),
        rootActiveInk: Color(hex: 0xFFFFFF),
        affixBg: Color(r: 96, g: 165, b: 250, a: 0.16),
        affixBorder: Color(r: 96, g: 165, b: 250, a: 0.36),
        affixInk: Color(hex: 0x93C5FD),
        affixActiveBg: Color(hex: 0x93C5FD),
        affixActiveInk: Color(hex: 0x1F2229),
        variantBg: Color(r: 45, g: 212, b: 191, a: 0.16),
        variantBorder: Color(r: 45, g: 212, b: 191, a: 0.38),
        variantInk: Color(hex: 0x5EEAD4),
        variantActiveBg: Color(hex: 0x0D9488),
        variantActiveInk: Color(hex: 0xFFFFFF),
        wordHoverBg: Color(r: 255, g: 255, b: 255, a: 0.10),
        wordSelectedRing: Color(r: 96, g: 165, b: 250, a: 0.65),
        cardShadow: Color(r: 0, g: 0, b: 0, a: 0.28)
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
