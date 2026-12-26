import SwiftUI
import ReadingCore

/// Shared SwiftUI renderer for synchronized English+Chinese example highlighting and cloze blanks.
/// Guarantees identical warm-soft + accent-semibold styling across Quiz (`#39`), Reader (`#40`),
/// and Vocab Library (`#40`).
public enum ExampleHighlightRenderer {
    private struct SourceSentenceCacheKey: Hashable {
        let sentence: String
        let matchedForms: [String]
        let paletteHex: UInt32
    }

    private struct EnglishHighlightCacheKey: Hashable {
        let sentence: String
        let lemma: String
        let surfaceForms: [String]
        let inflections: [String]
        let paletteHex: UInt32
    }

    private struct ChineseSegmentsCacheKey: Hashable {
        let chineseSentence: String
        let definitionsSignature: String
        let zhBrief: String
        let mode: ExampleRenderMode
    }

    @MainActor private static var sourceSentenceCache: [SourceSentenceCacheKey: AttributedString] = [:]
    @MainActor private static var englishCache: [EnglishHighlightCacheKey: AttributedString] = [:]
    private static let chineseSegmentsLock = NSLock()
    private nonisolated(unsafe) static var chineseSegmentsCache: [ChineseSegmentsCacheKey: [ExampleTextSegment]] = [:]
    private static let maxCacheEntries = 256

    @MainActor
    public static func clearCache() {
        sourceSentenceCache.removeAll(keepingCapacity: false)
        englishCache.removeAll(keepingCapacity: false)
        chineseSegmentsLock.withLock {
            chineseSegmentsCache.removeAll(keepingCapacity: false)
        }
    }

    @MainActor
    public static func sourceSentenceAttributedString(
        _ match: SourceSentenceMatch,
        tokenize: (String) -> [TextToken],
        palette: ThemePalette
    ) -> AttributedString {
        let key = SourceSentenceCacheKey(
            sentence: match.sentenceText,
            matchedForms: match.matchedSurfaceForms,
            paletteHex: palette.windowTitlebarHex
        )
        if let hit = sourceSentenceCache[key] {
            return hit
        }
        let matchedSet = Set(match.matchedSurfaceForms.map { $0.lowercased() })
        let tokens = tokenize(match.sentenceText)
        var combined = AttributedString()
        for token in tokens {
            var part = AttributedString(token.text)
            if token.isWord && matchedSet.contains(token.text.lowercased()) {
                part.backgroundColor = palette.accentSoft
                part.foregroundColor = palette.inkPrimary
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            combined.append(part)
        }
        if sourceSentenceCache.count >= maxCacheEntries {
            sourceSentenceCache.removeAll(keepingCapacity: false)
        }
        sourceSentenceCache[key] = combined
        return combined
    }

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
        let defsSig = definitions.map { "\($0.pos):\($0.zh)" }.joined(separator: "|")
        let key = ChineseSegmentsCacheKey(
            chineseSentence: chineseSentence,
            definitionsSignature: defsSig,
            zhBrief: zhBrief,
            mode: mode
        )
        let segments: [ExampleTextSegment] = chineseSegmentsLock.withLock {
            if let hit = chineseSegmentsCache[key] {
                return hit
            }
            let computed = ExampleHighlightHelper.chineseSegments(
                in: chineseSentence,
                definitions: definitions,
                zhBrief: zhBrief,
                mode: mode
            )
            if chineseSegmentsCache.count >= maxCacheEntries {
                chineseSegmentsCache.removeAll(keepingCapacity: false)
            }
            chineseSegmentsCache[key] = computed
            return computed
        }
        return attributedString(
            from: segments,
            font: font,
            highlightFont: highlightFont,
            baseColor: baseColor,
            palette: palette
        )
    }
}
