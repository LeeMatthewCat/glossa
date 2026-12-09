import Foundation

public enum ExampleRenderMode: Hashable, Sendable {
    case clozeBlank
    case highlighted
}

public enum ExampleTextSegmentKind: Hashable, Sendable {
    case plain
    case highlighted
    case clozeBlank
}

public struct ExampleTextSegment: Hashable, Sendable {
    public let text: String
    public let kind: ExampleTextSegmentKind

    public init(text: String, kind: ExampleTextSegmentKind) {
        self.text = text
        self.kind = kind
    }
}

/// Shared helper for English target word/phrase matching and Chinese corresponding-term localization.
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
    private static let chineseGlossDelimiters = CharacterSet(charactersIn: "；;、，,。／/：:「」『』()（）[]【】 \t\n\r")
    private static let regularSuffixes = ["s", "es", "ed", "ing", "er", "est", "ly"]
    private static let dropESuffixes = ["ed", "ing", "er", "est"]
    private static let yToISuffixes = ["ies", "ied", "ier", "iest"]

    // MARK: - English Target Matching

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
            let knownPhrases = buildKnownPhrases(lemmaWords: lemmaWords, surfaceForms: surfaceForms, inflections: inflections)
            let len = lemmaWords.count
            guard words.count >= len else { return [] }
            var ranges: [Range<String.Index>] = []
            var idx = 0
            while idx <= words.count - len {
                let slice = words[idx..<(idx + len)]
                var contiguous = true
                for j in 0..<(len - 1) {
                    let between = sentence[words[idx + j].range.upperBound..<words[idx + j + 1].range.lowerBound]
                    if between.contains(where: { !$0.isWhitespace && $0 != "-" }) {
                        contiguous = false; break
                    }
                }
                if contiguous {
                    let sliceNorms = slice.map(\.normalized)
                    if knownPhrases.contains(sliceNorms) || matchesPhraseSlice(sliceNorms, targetWords: lemmaWords, resolveLemma: resolveLemma) {
                        ranges.append(words[idx].range.lowerBound..<words[idx + len - 1].range.upperBound)
                        idx += len
                        continue
                    }
                }
                idx += 1
            }
            return ranges
        }

        let knownForms = buildKnownForms(normalizedLemma: normalizedLemma, surfaceForms: surfaceForms, inflections: inflections)
        return words.compactMap { word in
            matchesSingleWord(word.normalized, targetLemma: normalizedLemma, knownForms: knownForms, resolveLemma: resolveLemma) ? word.range : nil
        }
    }

    public static func matchedEnglishTokenIds(
        tokens: [TextToken],
        lemma: String,
        surfaceForms: [String] = [],
        inflections: [String] = [],
        resolveLemma: ((String) -> String)? = nil
    ) -> Set<Int> {
        let normalizedLemma = normalizePhrase(lemma)
        guard !normalizedLemma.isEmpty else { return [] }
        let wordTokens = tokens.filter(\.isWord)
        guard !wordTokens.isEmpty else { return [] }

        let lemmaWords = normalizedLemma.split(separator: " ").map(String.init)
        if lemmaWords.count >= 2 {
            let knownPhrases = buildKnownPhrases(lemmaWords: lemmaWords, surfaceForms: surfaceForms, inflections: inflections)
            let len = lemmaWords.count
            guard wordTokens.count >= len else { return [] }
            var matchedIds: Set<Int> = []
            for start in 0...(wordTokens.count - len) {
                let slice = wordTokens[start..<(start + len)]
                let sliceNorms = slice.map { WordTokenizer.normalizeSurfaceWord($0.text) }
                if knownPhrases.contains(sliceNorms) || matchesPhraseSlice(sliceNorms, targetWords: lemmaWords, resolveLemma: resolveLemma) {
                    for tok in slice { matchedIds.insert(tok.id) }
                }
            }
            return matchedIds
        }

        let knownForms = buildKnownForms(normalizedLemma: normalizedLemma, surfaceForms: surfaceForms, inflections: inflections)
        var matchedIds: Set<Int> = []
        for token in wordTokens {
            let norm = token.normalizedWord ?? WordTokenizer.normalizeSurfaceWord(token.text)
            if matchesSingleWord(norm, targetLemma: normalizedLemma, knownForms: knownForms, resolveLemma: resolveLemma) {
                matchedIds.insert(token.id)
            }
        }
        return matchedIds
    }

    public static func maskEnglishSentenceForCloze(_ sentence: String, ranges: [Range<String.Index>], blank: String = "___") -> String {
        guard !ranges.isEmpty else { return sentence }
        return buildSegments(in: sentence, ranges: ranges, matchKind: .clozeBlank, replacementText: blank).map(\.text).joined()
    }

    public static func englishSegments(in sentence: String, ranges: [Range<String.Index>]) -> [ExampleTextSegment] {
        buildSegments(in: sentence, ranges: ranges, matchKind: .highlighted, replacementText: nil)
    }

    // MARK: - Chinese Gloss Extraction & Matching

    public static func extractChineseGlossCandidates(definitions: [DictionaryDefinition], zhBrief: String) -> [String] {
        var rawTexts: [String] = []
        if !zhBrief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { rawTexts.append(zhBrief) }
        for def in definitions {
            let trimmed = def.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { rawTexts.append(trimmed) }
        }

        var seen: Set<String> = []
        var candidates: [String] = []
        func addCandidate(_ raw: String) {
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, WordTokenizer.containsCJK(cleaned) else { return }
            if seen.insert(cleaned).inserted { candidates.append(cleaned) }
            if cleaned.count >= 3, let last = cleaned.last, trailingParticles.contains(last) {
                let stem = String(cleaned.dropLast())
                if stem.count >= 2, WordTokenizer.containsCJK(stem), seen.insert(stem).inserted {
                    candidates.append(stem)
                }
            }
        }

        for text in rawTexts {
            for part in stripParentheticalRemarks(text).components(separatedBy: chineseGlossDelimiters) {
                addCandidate(part)
            }
        }
        return candidates.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    public static func matchChineseTargetRanges(in chineseSentence: String, definitions: [DictionaryDefinition], zhBrief: String) -> [Range<String.Index>] {
        guard !chineseSentence.isEmpty else { return [] }
        let candidates = extractChineseGlossCandidates(definitions: definitions, zhBrief: zhBrief)
        guard !candidates.isEmpty else { return [] }

        let multiMatches = findNonOverlappingRanges(in: chineseSentence, candidates: candidates.filter { $0.count >= 2 })
        if !multiMatches.isEmpty { return multiMatches }

        let singleCharCandidates = candidates.filter { $0.count == 1 && $0.first.map { !singleCharStopwords.contains($0) } == true }
        return singleCharCandidates.isEmpty ? [] : findNonOverlappingRanges(in: chineseSentence, candidates: singleCharCandidates)
    }

    public static func chineseSegments(in chineseSentence: String, definitions: [DictionaryDefinition], zhBrief: String, mode: ExampleRenderMode) -> [ExampleTextSegment] {
        guard !chineseSentence.isEmpty else { return [] }
        let matchedRanges = matchChineseTargetRanges(in: chineseSentence, definitions: definitions, zhBrief: zhBrief)
        switch mode {
        case .highlighted:
            return buildSegments(in: chineseSentence, ranges: matchedRanges, matchKind: .highlighted, replacementText: nil)
        case .clozeBlank:
            if !matchedRanges.isEmpty {
                return buildSegments(in: chineseSentence, ranges: matchedRanges, matchKind: .clozeBlank, replacementText: "___")
            }
            let blankRanges = findBlankMarkerRanges(in: chineseSentence)
            if !blankRanges.isEmpty {
                return buildSegments(in: chineseSentence, ranges: blankRanges, matchKind: .clozeBlank, replacementText: "___")
            }
            return [ExampleTextSegment(text: chineseSentence, kind: .plain)]
        }
    }

    // MARK: - Internal Helpers

    private static func buildKnownForms(normalizedLemma: String, surfaceForms: [String], inflections: [String]) -> Set<String> {
        var set: Set<String> = [normalizedLemma]
        for form in surfaceForms + inflections {
            let norm = WordTokenizer.normalizeSurfaceWord(form)
            if !norm.isEmpty && !norm.contains(" ") { set.insert(norm) }
        }
        return set
    }

    private static func buildKnownPhrases(lemmaWords: [String], surfaceForms: [String], inflections: [String]) -> Set<[String]> {
        var set: Set<[String]> = [lemmaWords]
        for form in surfaceForms + inflections {
            let parts = normalizePhrase(form).split(separator: " ").map(String.init)
            if parts.count == lemmaWords.count { set.insert(parts) }
        }
        return set
    }

    private static func buildSegments(in text: String, ranges: [Range<String.Index>], matchKind: ExampleTextSegmentKind, replacementText: String?) -> [ExampleTextSegment] {
        guard !text.isEmpty else { return [] }
        guard !ranges.isEmpty else { return [ExampleTextSegment(text: text, kind: .plain)] }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var segments: [ExampleTextSegment] = []
        var cursor = text.startIndex
        for range in sorted {
            guard range.lowerBound >= cursor else { continue }
            if cursor < range.lowerBound {
                segments.append(ExampleTextSegment(text: String(text[cursor..<range.lowerBound]), kind: .plain))
            }
            segments.append(ExampleTextSegment(text: replacementText ?? String(text[range]), kind: matchKind))
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            segments.append(ExampleTextSegment(text: String(text[cursor..<text.endIndex]), kind: .plain))
        }
        return segments
    }

    private static func findNonOverlappingRanges(in text: String, candidates: [String]) -> [Range<String.Index>] {
        var matched: [Range<String.Index>] = []
        for candidate in candidates where !candidate.isEmpty {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(of: candidate, range: searchStart..<text.endIndex) {
                if !matched.contains(where: { $0.lowerBound < range.upperBound && range.lowerBound < $0.upperBound }) {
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
                if count >= 2 { ranges.append(start..<idx) }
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
            if ch == "(" || ch == "（" { depth += 1 }
            else if ch == ")" || ch == "）" { if depth > 0 { depth -= 1 } }
            else if depth == 0 { result.append(ch) }
        }
        return result
    }

    private static func extractIndexedWords(from text: String) -> [IndexedWord] {
        var words: [IndexedWord] = []
        var i = text.startIndex
        while i < text.endIndex {
            if text[i].isLetter {
                let start = i
                i = text.index(after: i)
                while i < text.endIndex {
                    let c = text[i]
                    if c.isLetter || c.isNumber {
                        i = text.index(after: i)
                    } else if c == "'" || c == "’" || c == "-" {
                        let next = text.index(after: i)
                        if next < text.endIndex && (text[next].isLetter || text[next].isNumber) { i = next } else { break }
                    } else {
                        break
                    }
                }
                let slice = String(text[start..<i])
                words.append(IndexedWord(text: slice, normalized: WordTokenizer.normalizeSurfaceWord(slice), range: start..<i))
            } else {
                i = text.index(after: i)
            }
        }
        return words
    }

    private static func normalizePhrase(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace)
            .map { WordTokenizer.normalizeSurfaceWord(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func matchesPhraseSlice(_ sliceNorms: [String], targetWords: [String], resolveLemma: ((String) -> String)?) -> Bool {
        guard sliceNorms.count == targetWords.count else { return false }
        for (word, target) in zip(sliceNorms, targetWords) {
            if word == target { continue }
            if let resolveLemma, resolveLemma(word).lowercased() == target { continue }
            if matchesInflectionHeuristic(word, targetLemma: target) { continue }
            return false
        }
        return true
    }

    private static func matchesSingleWord(_ normalizedWord: String, targetLemma: String, knownForms: Set<String>, resolveLemma: ((String) -> String)?) -> Bool {
        guard !normalizedWord.isEmpty else { return false }
        if knownForms.contains(normalizedWord) { return true }
        if let resolveLemma, resolveLemma(normalizedWord).lowercased() == targetLemma { return true }
        return matchesInflectionHeuristic(normalizedWord, targetLemma: targetLemma)
    }

    private static func matchesInflectionHeuristic(_ word: String, targetLemma: String) -> Bool {
        let wordLen = word.utf8.count
        let targetLen = targetLemma.utf8.count
        guard targetLen >= 4, wordLen > targetLen else { return false }
        if word.hasPrefix(targetLemma) {
            let tailLen = wordLen - targetLen
            for suffix in regularSuffixes where suffix.utf8.count == tailLen && word.hasSuffix(suffix) { return true }
        }
        if targetLemma.hasSuffix("e") {
            let stem = targetLemma.dropLast()
            if word.hasPrefix(stem) {
                let tailLen = wordLen - (targetLen - 1)
                for suffix in dropESuffixes where suffix.utf8.count == tailLen && word.hasSuffix(suffix) { return true }
            }
        }
        if targetLemma.hasSuffix("y") {
            let stem = targetLemma.dropLast()
            if word.hasPrefix(stem) {
                let tailLen = wordLen - (targetLen - 1)
                for suffix in yToISuffixes where suffix.utf8.count == tailLen && word.hasSuffix(suffix) { return true }
            }
        }
        return false
    }
}
