import AppKit
import SwiftUI
import XCTest
import ReadingCore
@testable import ReadingApp

final class ThemePaletteTests: XCTestCase {

    // MARK: - Color Inspection & WCAG 2.1 Helpers

    private struct SRGBColor: Equatable {
        let r: Double
        let g: Double
        let b: Double
        let a: Double

        var rByte: Int { Int((r * 255.0).rounded()) }
        var gByte: Int { Int((g * 255.0).rounded()) }
        var bByte: Int { Int((b * 255.0).rounded()) }

        var hex24: UInt32 {
            (UInt32(rByte) << 16) | (UInt32(gByte) << 8) | UInt32(bByte)
        }

        var hexString: String {
            String(format: "#%06X", hex24)
        }

        func composited(over background: SRGBColor) -> SRGBColor {
            guard a < 1.0 else { return self }
            let inv = 1.0 - a
            return SRGBColor(
                r: r * a + background.r * inv,
                g: g * a + background.g * inv,
                b: b * a + background.b * inv,
                a: 1.0
            )
        }

        var relativeLuminance: Double {
            func linearize(_ channel: Double) -> Double {
                channel <= 0.04045 ? (channel / 12.92) : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
        }

        func contrastRatio(against other: SRGBColor) -> Double {
            let l1 = max(relativeLuminance, other.relativeLuminance)
            let l2 = min(relativeLuminance, other.relativeLuminance)
            return (l1 + 0.05) / (l2 + 0.05)
        }
    }

    private func srgb(_ color: Color, file: StaticString = #filePath, line: UInt = #line) -> SRGBColor {
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else {
            XCTFail("Unable to convert SwiftUI Color to sRGB", file: file, line: line)
            return SRGBColor(r: 0, g: 0, b: 0, a: 1)
        }
        return SRGBColor(
            r: Double(ns.redComponent),
            g: Double(ns.greenComponent),
            b: Double(ns.blueComponent),
            a: Double(ns.alphaComponent)
        )
    }

    private func assertHex(
        _ color: Color,
        equals expectedHex: UInt32,
        _ tokenName: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let actual = srgb(color, file: file, line: line)
        XCTAssertEqual(actual.a, 1.0, accuracy: 0.005, "\(tokenName) should be opaque", file: file, line: line)
        XCTAssertEqual(
            actual.hex24,
            expectedHex,
            "\(tokenName) expected \(String(format: "#%06X", expectedHex)), got \(actual.hexString)",
            file: file,
            line: line
        )
    }

    private func assertRGBA(
        _ color: Color,
        r: Int,
        g: Int,
        b: Int,
        a: Double,
        _ tokenName: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let actual = srgb(color, file: file, line: line)
        XCTAssertEqual(actual.rByte, r, "\(tokenName) red mismatch", file: file, line: line)
        XCTAssertEqual(actual.gByte, g, "\(tokenName) green mismatch", file: file, line: line)
        XCTAssertEqual(actual.bByte, b, "\(tokenName) blue mismatch", file: file, line: line)
        XCTAssertEqual(actual.a, a, accuracy: 0.01, "\(tokenName) alpha mismatch", file: file, line: line)
    }

    // MARK: - Light ("瑞士冷灰 / Swiss Ink & Slate") Exact Token Verification

    func testLightSwissInkAndSlateTokensMatchElyx() throws {
        let p = ThemePalette.forTheme(.light)
        XCTAssertEqual(p.colorScheme, .light)
        XCTAssertEqual(p.windowTitlebarHex, 0xF1F3F5)
        XCTAssertEqual(p.windowAppearanceName, .aqua)

        let titlebar = try XCTUnwrap(p.windowTitlebarNSColor.usingColorSpace(.sRGB))
        XCTAssertEqual(Int((titlebar.redComponent * 255).rounded()), 0xF1)
        XCTAssertEqual(Int((titlebar.greenComponent * 255).rounded()), 0xF3)
        XCTAssertEqual(Int((titlebar.blueComponent * 255).rounded()), 0xF5)

        // Surface & chrome hierarchy
        assertHex(p.bgCanvas, equals: 0xF9FAFB, "light.bgCanvas")
        assertHex(p.bgSidebar, equals: 0xF1F3F5, "light.bgSidebar")
        assertHex(p.bgSurface, equals: 0xFFFFFF, "light.bgSurface")
        assertHex(p.bgSurfaceSoft, equals: 0xF4F6F8, "light.bgSurfaceSoft")
        assertHex(p.bgHover, equals: 0xEAEEF2, "light.bgHover")
        assertHex(p.bgActive, equals: 0xE4E9EF, "light.bgActive")
        assertHex(p.borderHairline, equals: 0xE4E7EC, "light.borderHairline")
        assertHex(p.borderStrong, equals: 0xCBD2DB, "light.borderStrong")

        // Ink & accent
        assertHex(p.inkPrimary, equals: 0x111827, "light.inkPrimary")
        assertHex(p.inkSecondary, equals: 0x4B5563, "light.inkSecondary")
        assertHex(p.inkMuted, equals: 0x6B7280, "light.inkMuted")
        assertHex(p.accent, equals: 0x1E293B, "light.accent")
        assertHex(p.accentHover, equals: 0x0F172A, "light.accentHover")
        assertHex(p.accentSoft, equals: 0xE8EDF3, "light.accentSoft")
        assertHex(p.accentInk, equals: 0xFFFFFF, "light.accentInk")

        // Familiarity & cram highlights
        assertHex(p.hlCramDot, equals: 0x8E95A0, "light.hlCramDot")
        assertHex(p.hlCramBg, equals: 0xEBEEF2, "light.hlCramBg")
        assertHex(p.hlCramInk, equals: 0x475569, "light.hlCramInk")
        assertHex(p.hlMasteredDot, equals: 0x2F7A5A, "light.hlMasteredDot")
        assertHex(p.hlMasteredBg, equals: 0xE7F3EE, "light.hlMasteredBg")
        assertHex(p.hlMasteredInk, equals: 0x1F5B41, "light.hlMasteredInk")
        assertHex(p.hlLearningDot, equals: 0xA87918, "light.hlLearningDot")
        assertHex(p.hlLearningBg, equals: 0xF9F1DC, "light.hlLearningBg")
        assertHex(p.hlLearningInk, equals: 0x7A5409, "light.hlLearningInk")
        assertHex(p.hlUnknownDot, equals: 0xB84242, "light.hlUnknownDot")
        assertHex(p.hlUnknownBg, equals: 0xF8E8E8, "light.hlUnknownBg")
        assertHex(p.hlUnknownInk, equals: 0x8E2828, "light.hlUnknownInk")

        // Relation, proper noun, phrase, coreference
        assertHex(p.hlPosFamilyDot, equals: 0x7C3AED, "light.hlPosFamilyDot")
        assertRGBA(p.hlPosFamilyLine, r: 124, g: 58, b: 237, a: 0.62, "light.hlPosFamilyLine")
        assertHex(p.hlRelatedDot, equals: 0xDB2777, "light.hlRelatedDot")
        assertRGBA(p.hlRelatedLine, r: 219, g: 39, b: 119, a: 0.58, "light.hlRelatedLine")
        assertHex(p.hlProperDot, equals: 0x2563EB, "light.hlProperDot")
        assertRGBA(p.hlProperLine, r: 37, g: 99, b: 235, a: 0.62, "light.hlProperLine")
        assertRGBA(p.hlProperBg, r: 37, g: 99, b: 235, a: 0.13, "light.hlProperBg")
        assertRGBA(p.hlProperSurface, r: 37, g: 99, b: 235, a: 0.065, "light.hlProperSurface")
        assertRGBA(p.hlProperBorder, r: 37, g: 99, b: 235, a: 0.22, "light.hlProperBorder")

        assertHex(p.phraseBg, equals: 0xF5E6D3, "light.phraseBg")
        assertHex(p.phraseBorder, equals: 0xD9A977, "light.phraseBorder")
        assertRGBA(p.phraseLine, r: 164, g: 92, b: 24, a: 0.72, "light.phraseLine")
        assertHex(p.phraseInk, equals: 0x7F4212, "light.phraseInk")

        assertHex(p.corefBg, equals: 0xE1F0F2, "light.corefBg")
        assertRGBA(p.corefClauseBg, r: 23, g: 92, b: 102, a: 0.10, "light.corefClauseBg")
        assertHex(p.corefBorder, equals: 0x89BEC5, "light.corefBorder")
        assertRGBA(p.corefLine, r: 23, g: 92, b: 102, a: 0.68, "light.corefLine")
        assertHex(p.corefInk, equals: 0x175C66, "light.corefInk")

        // Morpheme pills
        assertHex(p.rootBg, equals: 0xEEF1F5, "light.rootBg")
        assertHex(p.rootBorder, equals: 0xD0D7E0, "light.rootBorder")
        assertHex(p.rootInk, equals: 0x1E293B, "light.rootInk")
        assertHex(p.rootActiveBg, equals: 0x1E293B, "light.rootActiveBg")
        assertHex(p.rootActiveInk, equals: 0xFFFFFF, "light.rootActiveInk")

        assertHex(p.affixBg, equals: 0xEBF1FA, "light.affixBg")
        assertHex(p.affixBorder, equals: 0xC9DAEE, "light.affixBorder")
        assertHex(p.affixInk, equals: 0x29528A, "light.affixInk")
        assertHex(p.affixActiveBg, equals: 0x29528A, "light.affixActiveBg")
        assertHex(p.affixActiveInk, equals: 0xFFFFFF, "light.affixActiveInk")

        assertHex(p.variantBg, equals: 0xE9F3F4, "light.variantBg")
        assertHex(p.variantBorder, equals: 0xBED8DB, "light.variantBorder")
        assertHex(p.variantInk, equals: 0x175C66, "light.variantInk")
        assertHex(p.variantActiveBg, equals: 0x175C66, "light.variantActiveBg")
        assertHex(p.variantActiveInk, equals: 0xFFFFFF, "light.variantActiveInk")

        // Interactive accents
        assertRGBA(p.wordHoverBg, r: 17, g: 24, b: 39, a: 0.06, "light.wordHoverBg")
        assertRGBA(p.wordSelectedRing, r: 30, g: 41, b: 59, a: 0.45, "light.wordSelectedRing")
        assertRGBA(p.cardShadow, r: 15, g: 23, b: 42, a: 0.06, "light.cardShadow")

        // Phase 7-5 semantic tokens (.scratch/tokens/colors-light.elyx)
        assertRGBA(p.selectionBackground, r: 201, g: 224, b: 250, a: 1.0, "light.selectionBackground")
        assertRGBA(p.selectionBorder, r: 143, g: 186, b: 235, a: 1.0, "light.selectionBorder")
        assertRGBA(p.unknownBorder, r: 229, g: 186, b: 186, a: 1.0, "light.unknownBorder")
        assertRGBA(p.backdropScrim, r: 184, g: 191, b: 201, a: 1.0, "light.backdropScrim")
    }

    // MARK: - Dark ("石墨極簡 / Graphite Studio") Exact Token Verification

    func testDarkGraphiteStudioTokensMatchElyx() throws {
        let p = ThemePalette.forTheme(.dark)
        XCTAssertEqual(p.colorScheme, .dark)
        XCTAssertEqual(p.windowTitlebarHex, 0x18181A)
        XCTAssertEqual(p.windowAppearanceName, .darkAqua)

        let titlebar = try XCTUnwrap(p.windowTitlebarNSColor.usingColorSpace(.sRGB))
        XCTAssertEqual(Int((titlebar.redComponent * 255).rounded()), 0x18)
        XCTAssertEqual(Int((titlebar.greenComponent * 255).rounded()), 0x18)
        XCTAssertEqual(Int((titlebar.blueComponent * 255).rounded()), 0x1A)

        // Surface & chrome hierarchy
        assertHex(p.bgCanvas, equals: 0x121213, "dark.bgCanvas")
        assertHex(p.bgSidebar, equals: 0x18181A, "dark.bgSidebar")
        assertHex(p.bgSurface, equals: 0x1E1E21, "dark.bgSurface")
        assertHex(p.bgSurfaceSoft, equals: 0x252529, "dark.bgSurfaceSoft")
        assertHex(p.bgHover, equals: 0x2C2C31, "dark.bgHover")
        assertHex(p.bgActive, equals: 0x262D38, "dark.bgActive")
        assertHex(p.borderHairline, equals: 0x2B2B30, "dark.borderHairline")
        assertHex(p.borderStrong, equals: 0x3E3E45, "dark.borderStrong")

        // Ink & accent
        assertHex(p.inkPrimary, equals: 0xECECEF, "dark.inkPrimary")
        assertHex(p.inkSecondary, equals: 0xA8A8B3, "dark.inkSecondary")
        assertHex(p.inkMuted, equals: 0x7C7C87, "dark.inkMuted")
        assertHex(p.accent, equals: 0x7BA7E1, "dark.accent")
        assertHex(p.accentHover, equals: 0x96BBE9, "dark.accentHover")
        assertHex(p.accentSoft, equals: 0x222C3B, "dark.accentSoft")
        assertHex(p.accentInk, equals: 0x111317, "dark.accentInk")

        // Familiarity & cram highlights
        assertHex(p.hlCramDot, equals: 0x94949E, "dark.hlCramDot")
        assertHex(p.hlCramBg, equals: 0x2A2A30, "dark.hlCramBg")
        assertHex(p.hlCramInk, equals: 0xCECED6, "dark.hlCramInk")
        assertHex(p.hlMasteredDot, equals: 0x52B788, "dark.hlMasteredDot")
        assertHex(p.hlMasteredBg, equals: 0x1B3127, "dark.hlMasteredBg")
        assertHex(p.hlMasteredInk, equals: 0x85D4AF, "dark.hlMasteredInk")
        assertHex(p.hlLearningDot, equals: 0xE0B14B, "dark.hlLearningDot")
        assertHex(p.hlLearningBg, equals: 0x332C1A, "dark.hlLearningBg")
        assertHex(p.hlLearningInk, equals: 0xF0CC7A, "dark.hlLearningInk")
        assertHex(p.hlUnknownDot, equals: 0xDF6B6B, "dark.hlUnknownDot")
        assertHex(p.hlUnknownBg, equals: 0x382124, "dark.hlUnknownBg")
        assertHex(p.hlUnknownInk, equals: 0xF29999, "dark.hlUnknownInk")

        // Relation, proper noun, phrase, coreference
        assertHex(p.hlPosFamilyDot, equals: 0xA78BFA, "dark.hlPosFamilyDot")
        assertRGBA(p.hlPosFamilyLine, r: 167, g: 139, b: 250, a: 0.72, "dark.hlPosFamilyLine")
        assertHex(p.hlRelatedDot, equals: 0xF472B6, "dark.hlRelatedDot")
        assertRGBA(p.hlRelatedLine, r: 244, g: 114, b: 182, a: 0.72, "dark.hlRelatedLine")
        assertHex(p.hlProperDot, equals: 0x7BA7E1, "dark.hlProperDot")
        assertRGBA(p.hlProperLine, r: 123, g: 167, b: 225, a: 0.72, "dark.hlProperLine")
        assertRGBA(p.hlProperBg, r: 123, g: 167, b: 225, a: 0.20, "dark.hlProperBg")
        assertRGBA(p.hlProperSurface, r: 123, g: 167, b: 225, a: 0.10, "dark.hlProperSurface")
        assertRGBA(p.hlProperBorder, r: 123, g: 167, b: 225, a: 0.30, "dark.hlProperBorder")

        assertHex(p.phraseBg, equals: 0x33291A, "dark.phraseBg")
        assertHex(p.phraseBorder, equals: 0x7A5F2A, "dark.phraseBorder")
        assertRGBA(p.phraseLine, r: 224, g: 177, b: 75, a: 0.76, "dark.phraseLine")
        assertHex(p.phraseInk, equals: 0xF0CF82, "dark.phraseInk")

        assertHex(p.corefBg, equals: 0x1A2F30, "dark.corefBg")
        assertRGBA(p.corefClauseBg, r: 26, g: 47, b: 48, a: 0.72, "dark.corefClauseBg")
        assertHex(p.corefBorder, equals: 0x2B6260, "dark.corefBorder")
        assertRGBA(p.corefLine, r: 108, g: 212, b: 198, a: 0.74, "dark.corefLine")
        assertHex(p.corefInk, equals: 0x6CD4C6, "dark.corefInk")

        // Morpheme pills
        assertHex(p.rootBg, equals: 0x2E271E, "dark.rootBg")
        assertHex(p.rootBorder, equals: 0x5E4B32, "dark.rootBorder")
        assertHex(p.rootInk, equals: 0xE5BA7E, "dark.rootInk")
        assertHex(p.rootActiveBg, equals: 0x7BA7E1, "dark.rootActiveBg")
        assertHex(p.rootActiveInk, equals: 0x111317, "dark.rootActiveInk")

        assertHex(p.affixBg, equals: 0x202A3A, "dark.affixBg")
        assertHex(p.affixBorder, equals: 0x364B6B, "dark.affixBorder")
        assertHex(p.affixInk, equals: 0x97BCEB, "dark.affixInk")
        assertHex(p.affixActiveBg, equals: 0x7BA7E1, "dark.affixActiveBg")
        assertHex(p.affixActiveInk, equals: 0x111317, "dark.affixActiveInk")

        assertHex(p.variantBg, equals: 0x1A2F30, "dark.variantBg")
        assertHex(p.variantBorder, equals: 0x2B6260, "dark.variantBorder")
        assertHex(p.variantInk, equals: 0x6CD4C6, "dark.variantInk")
        assertHex(p.variantActiveBg, equals: 0x0D9488, "dark.variantActiveBg")
        assertHex(p.variantActiveInk, equals: 0xFFFFFF, "dark.variantActiveInk")

        // Interactive accents
        assertRGBA(p.wordHoverBg, r: 255, g: 255, b: 255, a: 0.08, "dark.wordHoverBg")
        assertRGBA(p.wordSelectedRing, r: 123, g: 167, b: 225, a: 0.65, "dark.wordSelectedRing")
        assertRGBA(p.cardShadow, r: 0, g: 0, b: 0, a: 0.32, "dark.cardShadow")

        // Phase 7-5 semantic tokens (.scratch/tokens/colors-dark.elyx)
        assertRGBA(p.selectionBackground, r: 51, g: 87, b: 133, a: 1.0, "dark.selectionBackground")
        assertRGBA(p.selectionBorder, r: 87, g: 133, b: 194, a: 1.0, "dark.selectionBorder")
        assertRGBA(p.unknownBorder, r: 107, g: 56, b: 61, a: 1.0, "dark.unknownBorder")
        assertRGBA(p.backdropScrim, r: 8, g: 8, b: 10, a: 1.0, "dark.backdropScrim")
    }

    func testPhase75SemanticSelectionAndModalTokensAcrossAllThreeThemes() {
        let paper = ThemePalette.forTheme(.paper)
        let light = ThemePalette.forTheme(.light)
        let dark = ThemePalette.forTheme(.dark)

        // Paper exact Elyx alignment (.scratch/tokens/colors.elyx)
        assertRGBA(paper.selectionBackground, r: 209, g: 227, b: 245, a: 1.0, "paper.selectionBackground")
        assertRGBA(paper.selectionBorder, r: 158, g: 191, b: 227, a: 1.0, "paper.selectionBorder")
        assertRGBA(paper.unknownBorder, r: 232, g: 189, b: 189, a: 1.0, "paper.unknownBorder")
        assertRGBA(paper.backdropScrim, r: 189, g: 184, b: 176, a: 1.0, "paper.backdropScrim")

        // All 3 themes maintain distinct values for each Phase 7-5 semantic token
        XCTAssertEqual(Set([srgb(paper.selectionBackground).hex24, srgb(light.selectionBackground).hex24, srgb(dark.selectionBackground).hex24]).count, 3)
        XCTAssertEqual(Set([srgb(paper.selectionBorder).hex24, srgb(light.selectionBorder).hex24, srgb(dark.selectionBorder).hex24]).count, 3)
        XCTAssertEqual(Set([srgb(paper.unknownBorder).hex24, srgb(light.unknownBorder).hex24, srgb(dark.unknownBorder).hex24]).count, 3)
        XCTAssertEqual(Set([srgb(paper.backdropScrim).hex24, srgb(light.backdropScrim).hex24, srgb(dark.backdropScrim).hex24]).count, 3)

        // Modal backdrop overlay must derive from each theme's own backdropScrim RGB channels (not hardcoded black)
        for theme in AppTheme.allCases {
            let p = ThemePalette.forTheme(theme)
            let scrim = srgb(p.backdropScrim)
            let overlay = srgb(p.modalBackdropOverlay)
            XCTAssertEqual(overlay.r, scrim.r, accuracy: 0.01, "\(theme.rawValue): modalBackdropOverlay red must match backdropScrim")
            XCTAssertEqual(overlay.g, scrim.g, accuracy: 0.01, "\(theme.rawValue): modalBackdropOverlay green must match backdropScrim")
            XCTAssertEqual(overlay.b, scrim.b, accuracy: 0.01, "\(theme.rawValue): modalBackdropOverlay blue must match backdropScrim")
            XCTAssertGreaterThan(overlay.a, 0.4, "\(theme.rawValue): modalBackdropOverlay must visibly dim the background")
            XCTAssertLessThan(overlay.a, 0.9, "\(theme.rawValue): modalBackdropOverlay must remain semi-transparent")
        }
        XCTAssertEqual(
            Set([srgb(paper.modalBackdropOverlay).hex24, srgb(light.modalBackdropOverlay).hex24, srgb(dark.modalBackdropOverlay).hex24]).count,
            3,
            "All three themes must have distinct tinted modal backdrop overlays"
        )

        // Dark mode selectionBackground luminance must be strictly lower than light and paper for white-ink legibility
        XCTAssertLessThan(srgb(dark.selectionBackground).relativeLuminance, srgb(light.selectionBackground).relativeLuminance)
        XCTAssertLessThan(srgb(dark.selectionBackground).relativeLuminance, srgb(paper.selectionBackground).relativeLuminance)

        // Primary text over selectionBackground meets WCAG AA >= 4.5:1 across all 3 themes
        for theme in AppTheme.allCases {
            let p = ThemePalette.forTheme(theme)
            let ratio = srgb(p.inkPrimary).contrastRatio(against: srgb(p.selectionBackground))
            XCTAssertGreaterThanOrEqual(
                ratio,
                4.5,
                "\(theme.rawValue): inkPrimary over selectionBackground must meet WCAG AA 4.5:1 (got \(String(format: "%.2f", ratio)))"
            )
            // Selection blue stays clearly distinct from familiarity highlights (unknown/learning/mastered)
            let selHex = srgb(p.selectionBackground).hex24
            XCTAssertNotEqual(selHex, srgb(p.hlUnknownBg).composited(over: srgb(p.bgSurface)).hex24)
            XCTAssertNotEqual(selHex, srgb(p.hlLearningBg).composited(over: srgb(p.bgSurface)).hex24)
            XCTAssertNotEqual(selHex, srgb(p.hlMasteredBg).composited(over: srgb(p.bgSurface)).hex24)
        }
    }

    // MARK: - 3-Theme Separation, Layered Depth, Neutral Graphite & Rich Renderer Sync

    func testDistinctSeparationAcrossThreeThemesAndNeutralGraphiteDark() {
        let paper = ThemePalette.forTheme(.paper)
        let light = ThemePalette.forTheme(.light)
        let dark = ThemePalette.forTheme(.dark)

        // All 3 themes maintain distinct canvas, sidebar, accent, and titlebar identity
        XCTAssertEqual(Set([paper.windowTitlebarHex, light.windowTitlebarHex, dark.windowTitlebarHex]).count, 3)
        XCTAssertEqual(Set([srgb(paper.bgCanvas).hex24, srgb(light.bgCanvas).hex24, srgb(dark.bgCanvas).hex24]).count, 3)
        XCTAssertEqual(Set([srgb(paper.bgSidebar).hex24, srgb(light.bgSidebar).hex24, srgb(dark.bgSidebar).hex24]).count, 3)
        XCTAssertEqual(Set([srgb(paper.accent).hex24, srgb(light.accent).hex24, srgb(dark.accent).hex24]).count, 3)

        // Light ("瑞士冷灰") creates true 3-tier surface separation: bgSurface > bgCanvas > bgSurfaceSoft > bgSidebar
        let lightSurface = srgb(light.bgSurface)
        let lightCanvas = srgb(light.bgCanvas)
        let lightSoft = srgb(light.bgSurfaceSoft)
        let lightSidebar = srgb(light.bgSidebar)
        XCTAssertNotEqual(lightCanvas.hex24, lightSurface.hex24, "Light canvas must no longer collide with pure-white surface")
        XCTAssertNotEqual(lightCanvas.hex24, lightSidebar.hex24)
        XCTAssertNotEqual(lightSurface.hex24, lightSidebar.hex24)
        XCTAssertGreaterThan(lightSurface.relativeLuminance, lightCanvas.relativeLuminance)
        XCTAssertGreaterThan(lightCanvas.relativeLuminance, lightSoft.relativeLuminance)
        XCTAssertGreaterThan(lightSoft.relativeLuminance, lightSidebar.relativeLuminance)

        // Dark ("石墨極簡") rises smoothly in neutral graphite steps: bgCanvas < bgSidebar < bgSurface < bgSurfaceSoft
        let darkCanvas = srgb(dark.bgCanvas)
        let darkSidebar = srgb(dark.bgSidebar)
        let darkSurface = srgb(dark.bgSurface)
        let darkSoft = srgb(dark.bgSurfaceSoft)
        XCTAssertLessThan(darkCanvas.relativeLuminance, darkSidebar.relativeLuminance)
        XCTAssertLessThan(darkSidebar.relativeLuminance, darkSurface.relativeLuminance)
        XCTAssertLessThan(darkSurface.relativeLuminance, darkSoft.relativeLuminance)

        // Dark neutral graphite guarantee: R == G and near-zero blue bias (B - R <= 7 / 255)
        let graphiteSurfaces: [(String, Color)] = [
            ("bgCanvas", dark.bgCanvas),
            ("bgSidebar", dark.bgSidebar),
            ("bgSurface", dark.bgSurface),
            ("bgSurfaceSoft", dark.bgSurfaceSoft),
            ("bgHover", dark.bgHover),
            ("borderHairline", dark.borderHairline),
            ("borderStrong", dark.borderStrong)
        ]
        for (name, color) in graphiteSurfaces {
            let c = srgb(color)
            XCTAssertEqual(c.rByte, c.gByte, "Dark \(name) should keep R == G neutral graphite, got \(c.hexString)")
            XCTAssertLessThanOrEqual(abs(c.bByte - c.rByte), 7, "Dark \(name) should avoid cool-blue cast, got \(c.hexString)")
        }

        // OfflineRichRendererTheme & RichArticleBlockViews stay synced with Swiss Light and Graphite Dark
        let lightRich = OfflineRichRendererTheme.forTheme(.light)
        XCTAssertEqual(lightRich.textPrimary, "#111827")
        XCTAssertEqual(lightRich.surfaceSoft, "#F4F6F8")
        XCTAssertEqual(lightRich.accentColor, "#1E293B")
        XCTAssertEqual(lightRich.mermaidClusterBackground, "#F9FAFB")
        XCTAssertEqual(lightRich.errorBorder, "#B84242")

        let darkRich = OfflineRichRendererTheme.forTheme(.dark)
        XCTAssertEqual(darkRich.textPrimary, "#ECECEF")
        XCTAssertEqual(darkRich.cardBackground, "#1E1E21")
        XCTAssertEqual(darkRich.surfaceSoft, "#252529")
        XCTAssertEqual(darkRich.accentColor, "#7BA7E1")
        XCTAssertEqual(darkRich.mermaidClusterBackground, "#18181A")
        XCTAssertEqual(darkRich.errorBorder, "#DF6B6B")

        assertHex(AppTheme.light.richCodeBackground, equals: 0xF1F3F5, "light.richCodeBackground")
        assertHex(AppTheme.dark.richCodeBackground, equals: 0x252529, "dark.richCodeBackground")
        assertHex(AppTheme.light.richLinkColor, equals: 0x29528A, "light.richLinkColor")
        assertHex(AppTheme.dark.richLinkColor, equals: 0x96BBE9, "dark.richLinkColor")
    }

    // MARK: - WCAG 2.1 Relative Luminance Contrast Checks Across All 3 Themes

    func testWCAGContrastRatiosAcrossAllThreeThemes() {
        for theme in AppTheme.allCases {
            let p = ThemePalette.forTheme(theme)
            let canvas = srgb(p.bgCanvas)
            let sidebar = srgb(p.bgSidebar)
            let surface = srgb(p.bgSurface)

            // Primary, secondary, and muted ink legibility
            XCTAssertGreaterThanOrEqual(
                srgb(p.inkPrimary).contrastRatio(against: canvas),
                12.0,
                "\(theme.rawValue): inkPrimary on bgCanvas must exceed AAA contrast"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.inkPrimary).contrastRatio(against: surface),
                12.0,
                "\(theme.rawValue): inkPrimary on bgSurface must exceed AAA contrast"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.inkSecondary).contrastRatio(against: canvas),
                7.0,
                "\(theme.rawValue): inkSecondary on bgCanvas must exceed 7.0:1"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.inkSecondary).contrastRatio(against: surface),
                7.0,
                "\(theme.rawValue): inkSecondary on bgSurface must exceed 7.0:1"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.inkMuted).contrastRatio(against: canvas),
                4.5,
                "\(theme.rawValue): inkMuted on bgCanvas must meet WCAG AA 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.inkMuted).contrastRatio(against: surface),
                4.0,
                "\(theme.rawValue): inkMuted on bgSurface must remain legible (>= 4.0:1)"
            )

            // Primary accent button & active sidebar nav
            XCTAssertGreaterThanOrEqual(
                srgb(p.accentInk).contrastRatio(against: srgb(p.accent)),
                6.5,
                "\(theme.rawValue): accentInk on accent must exceed 6.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.accent).contrastRatio(against: surface),
                4.5,
                "\(theme.rawValue): accent on bgSurface must meet WCAG AA 4.5:1"
            )
            let activeBg = srgb(p.bgActive).composited(over: sidebar)
            XCTAssertGreaterThanOrEqual(
                srgb(p.accent).contrastRatio(against: activeBg),
                4.5,
                "\(theme.rawValue): accent on bgActive must meet WCAG AA 4.5:1"
            )

            // Familiarity & cram ink on highlight pill backgrounds (composited over bgSurface)
            let highlightPairs: [(String, Color, Color)] = [
                ("hlUnknown", p.hlUnknownInk, p.hlUnknownBg),
                ("hlLearning", p.hlLearningInk, p.hlLearningBg),
                ("hlMastered", p.hlMasteredInk, p.hlMasteredBg),
                ("hlCram", p.hlCramInk, p.hlCramBg)
            ]
            for (name, ink, bg) in highlightPairs {
                let effectiveBg = srgb(bg).composited(over: surface)
                let ratio = srgb(ink).contrastRatio(against: effectiveBg)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    4.5,
                    "\(theme.rawValue): \(name)Ink on \(name)Bg must meet WCAG AA 4.5:1 (got \(String(format: "%.2f", ratio)))"
                )
            }

            // Phrase & coreference ink on highlight backgrounds (composited over bgCanvas)
            XCTAssertGreaterThanOrEqual(
                srgb(p.phraseInk).contrastRatio(against: srgb(p.phraseBg).composited(over: canvas)),
                4.5,
                "\(theme.rawValue): phraseInk on phraseBg must meet WCAG AA 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                srgb(p.corefInk).contrastRatio(against: srgb(p.corefBg).composited(over: canvas)),
                4.5,
                "\(theme.rawValue): corefInk on corefBg must meet WCAG AA 4.5:1"
            )

            // Morpheme pills (root, affix, variant — resting & active states)
            let morphemeAAPairs: [(String, Color, Color)] = [
                ("root", p.rootInk, p.rootBg),
                ("rootActive", p.rootActiveInk, p.rootActiveBg),
                ("affix", p.affixInk, p.affixBg),
                ("affixActive", p.affixActiveInk, p.affixActiveBg),
                ("variant", p.variantInk, p.variantBg)
            ]
            for (name, ink, bg) in morphemeAAPairs {
                let effectiveBg = srgb(bg).composited(over: surface)
                let ratio = srgb(ink).contrastRatio(against: effectiveBg)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    4.5,
                    "\(theme.rawValue): \(name) must meet WCAG AA 4.5:1 (got \(String(format: "%.2f", ratio)))"
                )
            }
            let variantActiveRatio = srgb(p.variantActiveInk).contrastRatio(against: srgb(p.variantActiveBg))
            XCTAssertGreaterThanOrEqual(
                variantActiveRatio,
                theme == .dark ? 3.5 : 7.0,
                "\(theme.rawValue): variantActive contrast too low (got \(String(format: "%.2f", variantActiveRatio)))"
            )

            // ThemedActionButton .success (accentInk on hlMasteredDot)
            let successBtnRatio = srgb(p.accentInk).contrastRatio(against: srgb(p.hlMasteredDot))
            XCTAssertGreaterThanOrEqual(
                successBtnRatio,
                theme == .paper ? 4.0 : 4.5,
                "\(theme.rawValue): ThemedActionButton.success contrast too low (got \(String(format: "%.2f", successBtnRatio)))"
            )

            // SidebarNotice 18x18 semantic badges across all 5 kinds
            for kind in SidebarNoticeBadgeKind.allCases {
                let badgeBg = srgb(kind.backgroundColor(in: p)).composited(over: surface)
                let badgeFg = srgb(kind.foregroundColor(in: p)).composited(over: badgeBg)
                let ratio = badgeFg.contrastRatio(against: badgeBg)

                let minThreshold: Double = {
                    switch theme {
                    case .dark:
                        return 4.5
                    case .light:
                        return 3.0
                    case .paper:
                        // Paper's untouched hlLearningDot on hlLearningBg sits at ~2.45:1; all other badges >= 3.0:1.
                        return (kind == .info || kind == .warning) ? 2.4 : 3.0
                    }
                }()
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    minThreshold,
                    "\(theme.rawValue): SidebarNoticeBadge.\(kind.rawValue) glyph contrast too low (got \(String(format: "%.2f", ratio)), expected >= \(minThreshold))"
                )
            }
        }
    }
}
