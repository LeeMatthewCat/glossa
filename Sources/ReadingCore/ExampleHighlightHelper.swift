import Foundation

/// Rendering mode for example sentence Chinese translations.
public enum ExampleRenderMode: Hashable, Sendable {
    /// Quiz unrevealed state: replaces target Chinese gloss(es) with `___`.
    case clozeBlank
    /// Quiz revealed state, Reader LookupTray, and Vocab Library: highlights target term(s).
    case highlighted
}

/// Visual segment kind for rendered example text.
public enum ExampleTextSegmentKind: Hashable, Sendable {
    case plain
    case highlighted
    case clozeBlank
}

/// A contiguous run of example text with its semantic highlight/cloze role.
public struct ExampleTextSegment: Hashable, Sendable {
    public let text: String
    public let kind: ExampleTextSegmentKind

    public init(text: String, kind: ExampleTextSegmentKind) {
        self.text = text
        self.kind = kind
    }
}

/// Shared helper for English target word/phrase matching and Chinese corresponding-term
/// localization across Flashcard Quiz (`#39`), Reader LookupTray (`#40`), and Vocab Library (`#40`).
public enum ExampleHighlightHelper {

    private struct IndexedWord {
        let text: String
        let normalized: String
        let range: Range<String.Index>
    }

    private static let singleCharStopwords: Set<Character> = Set(
        "的了在是和與有不人一上下中大小去來做說看到為以於被把讓給將之也都很太就又而但或且從向對跟"
    )

    private static let trailingParticles: Set<Character> = Set("的地著了")

    // MARK: - English Target Matching

    /// Finds sorted, non-overlapping character ranges in `sentence` that correspond to `lemma`
    /// (including inflected forms, supplied `surfaceForms`, and multi-word phrases).
    public static func matchEnglishTargetRanges(
        in sentence: String,
        lemma: String,
        surfaceForms: [String] = [],
        inflections: [String] = [],
        resolveLemma: ((String) -> String)? = nil
    ) -> [Range<String.Index>] {
        let normalizedLemma = normalizePhrase(lemma)
        guard !normalizedLemma.isEmpty, !sentence.isEmpty else { return [] }

        let words = extractIndexedWords(from: sentence)
        guard !words.isEmpty else { return [] }

        let lemmaWords = normalizedLemma.split(separator: " ").map(String.init)
        if lemmaWords.count >= 2 {
            return matchEnglishPhraseRanges(
                words: words,
                sentence: sentence,
                lemmaWords: lemmaWords,
                surfaceForms: surfaceForms,
                inflections: inflections,
                resolveLemma: resolveLemma
            )
        }

        var knownForms: Set<String> = [normalizedLemma]
        for form in surfaceForms + inflections {
            let norm = normalizeSingleWord(form)
            if !norm.isEmpty && !norm.contains(" ") {
                knownForms.insert(norm)
            }
        }

        var ranges: [Range<String.Index>] = []
        for word in words {
            if matchesSingleWord(
                word.normalized,
                targetLemma: normalizedLemma,
                knownForms: knownForms,
                resolveLemma: resolveLemma
            ) {
                ranges.append(word.range)
            }
        }
        return ranges
    }

    /// Returns the IDs of `TextToken`s in `tokens` that match the target word/phrase,
    /// used by `InteractiveSentenceTokensView` so words stay clickable while highlighted.
    public static func matchedEnglishTokenIds(
        tokens: [TextToken],
        lemma: String,
        surfaceForms: [String] = [],
        inflections: [String] = [],
        resolveLemma: ((String) -> String)? = nil
    ) -> Set<Int> {
        let normalizedLemma = normalizePhrase(lemma)
        guard !normalizedLemma.isEmpty else { return [] }

        let lemmaWords = normalizedLemma.split(separator: " ").map(String.init)
        let wordTokens = tokens.filter(\.isWord)
        guard !wordTokens.isEmpty else { return [] }

        if lemmaWords.count >= 2 {
            var knownPhrases: Set<[String]> = [lemmaWords]
            for form in surfaceForms + inflections {
                let parts = normalizePhrase(form).split(separator: " ").map(String.init)
                if parts.count == lemmaWords.count {
                    knownPhrases.insert(parts)
                }
            }
            let len = lemmaWords.count
            guard wordTokens.count >= len else { return [] }
            var matchedIds: Set<Int> = []
            for start in 0...(wordTokens.count - len) {
                let slice = Array(wordTokens[start..<(start + len)])
                let sliceNorms = slice.map { normalizeSingleWord($0.text) }
                if knownPhrases.contains(sliceNorms) || matchesPhraseSlice(sliceNorms, targetWords: lemmaWords, resolveLemma: resolveLemma) {
                    for tok in slice {
                        matchedIds.insert(tok.id)
                    }
                }
            }
            return matchedIds
        }

        var knownForms: Set<String> = [normalizedLemma]
        for form in surfaceForms + inflections {
            let norm = normalizeSingleWord(form)
            if !norm.isEmpty && !norm.contains(" ") {
                knownForms.insert(norm)
            }
        }

        var matchedIds: Set<Int> = []
        for token in wordTokens {
            let norm = normalizeSingleWord(token.text)
            if matchesSingleWord(norm, targetLemma: normalizedLemma, knownForms: knownForms, resolveLemma: resolveLemma) {
                matchedIds.insert(token.id)
            }
        }
        return matchedIds
    }

    /// Replaces matched English target ranges with `blank` (default `"___"`) so an offline
    /// translator can produce a cloze Chinese translation when literal gloss matching has no hit.
    public static func maskEnglishSentenceForCloze(
        _ sentence: String,
        ranges: [Range<String.Index>],
        blank: String = "___"
    ) -> String {
        guard !ranges.isEmpty else { return sentence }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var output = ""
        var cursor = sentence.startIndex
        for range in sorted {
            guard range.lowerBound >= cursor else { continue }
            output.append(contentsOf: sentence[cursor..<range.lowerBound])
            output.append(blank)
            cursor = range.upperBound
        }
        if cursor < sentence.endIndex {
            output.append(contentsOf: sentence[cursor..<sentence.endIndex])
        }
        return output
    }

    /// Splits an English sentence into `.plain` and `.highlighted` segments for rendering.
    public static func englishSegments(
        in sentence: String,
        ranges: [Range<String.Index>]
    ) -> [ExampleTextSegment] {
        buildSegments(in: sentence, ranges: ranges, matchKind: .highlighted, replacementText: nil)
    }

    // MARK: - Chinese Gloss Extraction & Matching

    /// Extracts deduplicated Chinese gloss candidates from dictionary definitions and brief gloss,
    /// sorted longest-first so more specific terms (e.g. "連貫性") match before shorter prefixes ("連貫").
    public static func extractChineseGlossCandidates(
        definitions: [DictionaryDefinition],
        zhBrief: String
    ) -> [String] {
        var rawTexts: [String] = []
        if !zhBrief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawTexts.append(zhBrief)
        }
        for def in definitions {
            let trimmed = def.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                rawTexts.append(trimmed)
            }
        }

        var seen: Set<String> = []
        var candidates: [String] = []

        func addCandidate(_ raw: String) {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, containsCJK(cleaned) else { return }
            if seen.insert(cleaned).inserted {
                candidates.append(cleaned)
            }
            // Emit particle-stripped stem for 3+ char glosses ending in 的/地/著/了 (e.g. "認知的" -> "認知").
            if cleaned.count >= 3, let last = cleaned.last, trailingParticles.contains(last) {
                let stem = String(cleaned.dropLast())
                if stem.count >= 2, containsCJK(stem), seen.insert(stem).inserted {
                    candidates.append(stem)
                }
            }
        }

        for text in rawTexts {
            let withoutParens = stripParentheticalRemarks(text)
            let parts = splitChineseGlossDelimiters(withoutParens)
            for part in parts {
                addCandidate(part)
            }
        }

        return candidates.sorted { lhs, rhs in
            if lhs.count != rhs.count {
                return lhs.count > rhs.count
            }
            return lhs < rhs
        }
    }

    /// Finds sorted, non-overlapping ranges in `chineseSentence` matching the word's Chinese glosses.
    /// Returns `[]` safely for idiomatic translations that have no reliable lexical match.
    public static func matchChineseTargetRanges(
        in chineseSentence: String,
        definitions: [DictionaryDefinition],
        zhBrief: String
    ) -> [Range<String.Index>] {
        guard !chineseSentence.isEmpty else { return [] }
        let candidates = extractChineseGlossCandidates(definitions: definitions, zhBrief: zhBrief)
        guard !candidates.isEmpty else { return [] }

        let multiCharCandidates = candidates.filter { $0.count >= 2 }
        let multiMatches = findNonOverlappingRanges(in: chineseSentence, candidates: multiCharCandidates)
        if !multiMatches.isEmpty {
            return multiMatches
        }

        // Conservative 1-character fallback: only when a gloss is literally 1 non-stopword CJK char.
        let singleCharCandidates = candidates.filter { cand in
            cand.count == 1 && cand.first.map { !singleCharStopwords.contains($0) } == true
        }
        guard !singleCharCandidates.isEmpty else { return [] }
        return findNonOverlappingRanges(in: chineseSentence, candidates: singleCharCandidates)
    }

    /// Renders a Chinese translation into segments for either `.clozeBlank` or `.highlighted` mode.
    public static func chineseSegments(
        in chineseSentence: String,
        definitions: [DictionaryDefinition],
        zhBrief: String,
        mode: ExampleRenderMode
    ) -> [ExampleTextSegment] {
        guard !chineseSentence.isEmpty else { return [] }
        let matchedRanges = matchChineseTargetRanges(
            in: chineseSentence,
            definitions: definitions,
            zhBrief: zhBrief
        )

        switch mode {
        case .highlighted:
            return buildSegments(
                in: chineseSentence,
                ranges: matchedRanges,
                matchKind: .highlighted,
                replacementText: nil
            )
        case .clozeBlank:
            if !matchedRanges.isEmpty {
                return buildSegments(
                    in: chineseSentence,
                    ranges: matchedRanges,
                    matchKind: .clozeBlank,
                    replacementText: "___"
                )
            }
            // Fallback: detect existing blank markers (`___` / `＿＿＿`) from masked-English offline translation.
            let blankRanges = findBlankMarkerRanges(in: chineseSentence)
            if !blankRanges.isEmpty {
                return buildSegments(
                    in: chineseSentence,
                    ranges: blankRanges,
                    matchKind: .clozeBlank,
                    replacementText: "___"
                )
            }
            return [ExampleTextSegment(text: chineseSentence, kind: .plain)]
        }
    }

    // MARK: - Internal Helpers

    private static func buildSegments(
        in text: String,
        ranges: [Range<String.Index>],
        matchKind: ExampleTextSegmentKind,
        replacementText: String?
    ) -> [ExampleTextSegment] {
        guard !text.isEmpty else { return [] }
        guard !ranges.isEmpty else {
            return [ExampleTextSegment(text: text, kind: .plain)]
        }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var segments: [ExampleTextSegment] = []
        var cursor = text.startIndex
        for range in sorted {
            guard range.lowerBound >= cursor else { continue }
            if cursor < range.lowerBound {
                segments.append(ExampleTextSegment(text: String(text[cursor..<range.lowerBound]), kind: .plain))
            }
            let slice = replacementText ?? String(text[range])
            segments.append(ExampleTextSegment(text: slice, kind: matchKind))
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            segments.append(ExampleTextSegment(text: String(text[cursor..<text.endIndex]), kind: .plain))
        }
        return segments
    }

    private static func findNonOverlappingRanges(
        in text: String,
        candidates: [String]
    ) -> [Range<String.Index>] {
        var matched: [Range<String.Index>] = []
        for candidate in candidates where !candidate.isEmpty {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(of: candidate, range: searchStart..<text.endIndex) {
                let overlaps = matched.contains { existing in
                    existing.lowerBound < range.upperBound && range.lowerBound < existing.upperBound
                }
                if !overlaps {
                    matched.append(range)
                }
                searchStart = range.upperBound
            }
        }
        return matched.sorted { $0.lowerBound < $1.lowerBound }
    }

    private static func findBlankMarkerRanges(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "_" || ch == "＿" {
                let start = idx
                var count = 0
                while idx < text.endIndex && (text[idx] == "_" || text[idx] == "＿") {
                    idx = text.index(after: idx)
                    count += 1
                }
                if count >= 2 {
                    ranges.append(start..<idx)
                }
            } else {
                idx = text.index(after: idx)
            }
        }
        return ranges
    }

    private static func stripParentheticalRemarks(_ text: String) -> String {
        var result = ""
        var depth = 0
        for ch in text {
            if ch == "(" || ch == "（" {
                depth += 1
            } else if ch == ")" || ch == "）" {
                if depth > 0 { depth -= 1 }
            } else if depth == 0 {
                result.append(ch)
            }
        }
        return result
    }

    private static func splitChineseGlossDelimiters(_ text: String) -> [String] {
        let delimiters = CharacterSet(charactersIn: "；;、，,。／/：:「」『』()（）[]【】 \t\n\r")
        return text.components(separatedBy: delimiters)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF) ||
            (scalar.value >= 0x3400 && scalar.value <= 0x4DBF)
        }
    }

    private static func extractIndexedWords(from text: String) -> [IndexedWord] {
        var words: [IndexedWord] = []
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if isWordStart(ch) {
                let start = i
                i = text.index(after: i)
                while i < text.endIndex {
                    let c = text[i]
                    if isWordLetter(c) {
                        i = text.index(after: i)
                    } else if (c == "'" || c == "’" || c == "-") {
                        let next = text.index(after: i)
                        if next < text.endIndex && isWordLetter(text[next]) {
                            i = next
                        } else {
                            break
                        }
                    } else {
                        break
                    }
                }
                let slice = String(text[start..<i])
                words.append(
                    IndexedWord(
                        text: slice,
                        normalized: normalizeSingleWord(slice),
                        range: start..<i
                    )
                )
            } else {
                i = text.index(after: i)
            }
        }
        return words
    }

    private static func isWordStart(_ ch: Character) -> Bool {
        ch.isLetter
    }

    private static func isWordLetter(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber
    }

    private static func normalizeSingleWord(_ raw: String) -> String {
        WordTokenizer.normalizeSurfaceWord(raw)
    }

    private static func normalizePhrase(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace)
            .map { WordTokenizer.normalizeSurfaceWord(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func matchEnglishPhraseRanges(
        words: [IndexedWord],
        sentence: String,
        lemmaWords: [String],
        surfaceForms: [String],
        inflections: [String],
        resolveLemma: ((String) -> String)?
    ) -> [Range<String.Index>] {
        var knownPhrases: Set<[String]> = [lemmaWords]
        for form in surfaceForms + inflections {
            let parts = normalizePhrase(form).split(separator: " ").map(String.init)
            if parts.count == lemmaWords.count {
                knownPhrases.insert(parts)
            }
        }

        let len = lemmaWords.count
        guard words.count >= len else { return [] }
        var ranges: [Range<String.Index>] = []
        var idx = 0
        while idx <= words.count - len {
            let slice = Array(words[idx..<(idx + len)])
            // Ensure no sentence-breaking punctuation sits between phrase words.
            var contiguous = true
            for j in 0..<(len - 1) {
                let between = sentence[slice[j].range.upperBound..<slice[j + 1].range.lowerBound]
                if between.contains(where: { !$0.isWhitespace && $0 != "-" }) {
                    contiguous = false
                    break
                }
            }
            if contiguous {
                let sliceNorms = slice.map(\.normalized)
                if knownPhrases.contains(sliceNorms) || matchesPhraseSlice(sliceNorms, targetWords: lemmaWords, resolveLemma: resolveLemma) {
                    ranges.append(slice.first!.range.lowerBound..<slice.last!.range.upperBound)
                    idx += len
                    continue
                }
            }
            idx += 1
        }
        return ranges
    }

    private static func matchesPhraseSlice(
        _ sliceNorms: [String],
        targetWords: [String],
        resolveLemma: ((String) -> String)?
    ) -> Bool {
        guard sliceNorms.count == targetWords.count else { return false }
        for (word, target) in zip(sliceNorms, targetWords) {
            if word == target { continue }
            if let resolveLemma, resolveLemma(word).lowercased() == target { continue }
            if matchesInflectionHeuristic(word, targetLemma: target) { continue }
            return false
        }
        return true
    }

    private static func matchesSingleWord(
        _ normalizedWord: String,
        targetLemma: String,
        knownForms: Set<String>,
        resolveLemma: ((String) -> String)?
    ) -> Bool {
        guard !normalizedWord.isEmpty else { return false }
        if knownForms.contains(normalizedWord) {
            return true
        }
        if let resolveLemma, resolveLemma(normalizedWord).lowercased() == targetLemma {
            return true
        }
        return matchesInflectionHeuristic(normalizedWord, targetLemma: targetLemma)
    }

    private static func matchesInflectionHeuristic(_ word: String, targetLemma: String) -> Bool {
        guard targetLemma.count >= 4, word.count > targetLemma.count else { return false }
        let regularSuffixes = ["s", "es", "ed", "ing", "er", "est", "ly"]
        for suffix in regularSuffixes {
            if word == targetLemma + suffix {
                return true
            }
        }
        // Trailing 'e' drop (e.g. make -> making, move -> moved, refine -> refining)
        if targetLemma.hasSuffix("e") {
            let stem = String(targetLemma.dropLast())
            for suffix in ["ed", "ing", "er", "est"] {
                if word == stem + suffix {
                    return true
                }
            }
        }
        // Trailing 'y' -> 'ies'/'ied'/'ier'/'iest' (e.g. study -> studied)
        if targetLemma.hasSuffix("y") {
            let stem = String(targetLemma.dropLast())
            for suffix in ["ies", "ied", "ier", "iest"] {
                if word == stem + suffix {
                    return true
                }
            }
        }
        return false
    }
}
