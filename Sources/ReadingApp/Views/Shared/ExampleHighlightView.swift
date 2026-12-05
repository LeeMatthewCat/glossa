import SwiftUI
import ReadingCore

/// Shared SwiftUI renderer for synchronized English+Chinese example highlighting and cloze blanks.
/// Guarantees identical warm-soft + accent-semibold styling across Quiz (`#39`), Reader (`#40`),
/// and Vocab Library (`#40`).
public enum ExampleHighlightRenderer {
    public static func attributedString(
        from segments: [ExampleTextSegment],
        font: Font,
        highlightFont: Font,
        baseColor: Color,
        palette: ThemePalette
    ) -> AttributedString {
        var combined = AttributedString()
        for segment in segments {
            switch segment.kind {
            case .plain:
                var part = AttributedString(segment.text)
                part.font = font
                part.foregroundColor = baseColor
                combined.append(part)

            case .highlighted:
                var part = AttributedString(segment.text)
                part.font = highlightFont
                part.foregroundColor = palette.accent
                part.backgroundColor = palette.accentSoft
                combined.append(part)

            case .clozeBlank:
                var part = AttributedString(" \(segment.text) ")
                part.font = highlightFont.monospaced()
                part.foregroundColor = palette.accent
                part.backgroundColor = palette.accentSoft
                combined.append(part)
            }
        }
        return combined
    }

    public static func englishAttributedString(
        _ sentence: String,
        lemma: String,
        surfaceForms: [String] = [],
        inflections: [String] = [],
        resolveLemma: ((String) -> String)? = nil,
        font: Font,
        highlightFont: Font,
        baseColor: Color,
        palette: ThemePalette
    ) -> AttributedString {
        let ranges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: sentence,
            lemma: lemma,
            surfaceForms: surfaceForms,
            inflections: inflections,
            resolveLemma: resolveLemma
        )
        let segments = ExampleHighlightHelper.englishSegments(in: sentence, ranges: ranges)
        return attributedString(
            from: segments,
            font: font,
            highlightFont: highlightFont,
            baseColor: baseColor,
            palette: palette
        )
    }

    public static func chineseAttributedString(
        _ chineseSentence: String,
        definitions: [DictionaryDefinition],
        zhBrief: String,
        mode: ExampleRenderMode,
        font: Font,
        highlightFont: Font,
        baseColor: Color,
        palette: ThemePalette
    ) -> AttributedString {
        let segments = ExampleHighlightHelper.chineseSegments(
            in: chineseSentence,
            definitions: definitions,
            zhBrief: zhBrief,
            mode: mode
        )
        return attributedString(
            from: segments,
            font: font,
            highlightFont: highlightFont,
            baseColor: baseColor,
            palette: palette
        )
    }
}
