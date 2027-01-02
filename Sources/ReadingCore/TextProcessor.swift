import Foundation

// MARK: - Article Splitter

public enum ArticleSplitter {
    private static let nonTerminalAbbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "rev",
        "gen", "col", "lt", "sgt", "capt", "cmdr", "adm", "hon",
        "vs", "etc", "al", "fig", "figs", "no", "nos", "vol", "vols",
        "inc", "ltd", "corp", "co", "dept", "est", "approx", "min", "max",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
        "e.g", "i.e", "u.s", "u.s.a", "u.k", "e.u", "ph.d", "m.d", "b.a", "m.a", "a.m", "p.m"
    ]

    private static let closingPunctuation: Set<Character> = ["\"", "”", "'", "’", ")", "]", "}"]

    /// Splits raw article body into paragraphs, each containing an array of sentences.
    public static func splitArticle(rawBody: String) -> [[String]] {
        let normalized = rawBody
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var result: [[String]] = []
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let sentences = splitParagraphIntoSentences(trimmed)
            if !sentences.isEmpty { result.append(sentences) }
        }
        return result
    }

    public static func countSentences(rawBody: String) -> Int {
        splitArticle(rawBody: rawBody).reduce(0) { $0 + $1.count }
    }

    public static func extractTitle(from rawBody: String, paragraphs: [[String]]? = nil, maxLength: Int = 80) -> String {
        let parsed = paragraphs ?? splitArticle(rawBody: rawBody)
        let candidate = (parsed.first?.first ?? rawBody.trimmingCharacters(in: .whitespacesAndNewlines))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return "Untitled" }
        guard candidate.count > maxLength else { return candidate }

        let prefix = String(candidate.prefix(maxLength))
        if let lastSpace = prefix.lastIndex(of: " "), prefix.distance(from: prefix.startIndex, to: lastSpace) >= maxLength / 2 {
            return String(prefix[..<lastSpace]).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
        }
        return prefix.trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func makePreview(rawBody: String, paragraphs: [[String]]? = nil, maxLength: Int = 160) -> String {
        let parsed = paragraphs ?? splitArticle(rawBody: rawBody)
        var collected = ""
        collected.reserveCapacity(maxLength + 32)
        let stopThreshold = maxLength + 32
        outer: for paragraph in parsed {
            for sentence in paragraph {
                if !collected.isEmpty { collected.append(" ") }
                collected.append(sentence)
                if collected.count > stopThreshold { break outer }
            }
        }
        let trimmed = collected.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = trimmed.isEmpty ? String(rawBody.trimmingCharacters(in: .whitespacesAndNewlines).prefix(stopThreshold)) : trimmed
        guard source.count > maxLength else { return source }
        let prefix = String(source.prefix(maxLength))
        if let lastSpace = prefix.lastIndex(of: " ") {
            return String(prefix[..<lastSpace]) + "…"
        }
        return prefix + "…"
    }

    static func splitParagraphIntoSentences(_ paragraph: String) -> [String] {
        let chars = Array(paragraph)
        let count = chars.count
        var sentences: [String] = []
        var start = 0
        var i = 0

        while i < count {
            let ch = chars[i]
            if ch == "." || ch == "!" || ch == "?" {
                if ch == "." && i + 1 < count && chars[i + 1] == "." { i += 1; continue }
                if ch == "." && i > 0 && i + 1 < count && chars[i - 1].isNumber && chars[i + 1].isNumber { i += 1; continue }

                var endIdx = i
                while endIdx + 1 < count && closingPunctuation.contains(chars[endIdx + 1]) { endIdx += 1 }

                let isAtEnd = (endIdx + 1 >= count)
                if isAtEnd || chars[endIdx + 1].isWhitespace {
                    let suppress = ch == "." && !isAtEnd && isAbbreviationEnding(at: i, in: chars)
                    if !suppress {
                        let slice = String(chars[start...endIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !slice.isEmpty { sentences.append(slice) }
                        i = endIdx + 1
                        while i < count && chars[i].isWhitespace { i += 1 }
                        start = i
                        continue
                    }
                }
            }
            i += 1
        }

        if start < count {
            let tail = String(chars[start..<count]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty { sentences.append(tail) }
        }
        return sentences
    }

    private static func isAbbreviationEnding(at dotIndex: Int, in chars: [Character]) -> Bool {
        var tokenStart = dotIndex
        while tokenStart > 0 && (chars[tokenStart - 1].isLetter || chars[tokenStart - 1] == ".") {
            tokenStart -= 1
        }
        guard tokenStart < dotIndex else { return false }

        let tokenWithoutFinalDot = String(chars[tokenStart..<dotIndex]).lowercased()
        if nonTerminalAbbreviations.contains(tokenWithoutFinalDot) { return true }
        if tokenWithoutFinalDot.contains(".") {
            let parts = tokenWithoutFinalDot.split(separator: ".")
            if !parts.isEmpty && parts.allSatisfy({ $0.count == 1 }) { return true }
        }
        return dotIndex - tokenStart == 1 && chars[tokenStart].isUppercase
    }
}

// MARK: - Word Tokenizer

public enum WordTokenizer {
    /// Splits text into alternating word and non-word tokens while preserving exact characters.
    public static func tokenize(_ text: String) -> [TextToken] {
        guard !text.isEmpty else { return [] }
        // Fast UTF-8 path for pure-ASCII strings (99%+ of English sentences).
        if text.utf8.allSatisfy({ $0 < 128 }) {
            return tokenizeASCII(text)
        }
        return tokenizeUnicode(text)
    }

    private static func tokenizeASCII(_ text: String) -> [TextToken] {
        var tokens: [TextToken] = []
        tokens.reserveCapacity(max(8, text.utf8.count / 3))
        let utf8 = text.utf8
        var i = utf8.startIndex
        let end = utf8.endIndex
        var nextId = 0

        @inline(__always)
        func isASCIILetter(_ b: UInt8) -> Bool {
            (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
        }

        @inline(__always)
        func isASCIIDigit(_ b: UInt8) -> Bool {
            b >= 48 && b <= 57
        }

        while i < end {
            if isASCIILetter(utf8[i]) {
                let start = i
                var needsLower = utf8[i] <= 90
                var prevWasDigit = false
                i = utf8.index(after: i)
                while i < end {
                    let b = utf8[i]
                    if isASCIILetter(b) {
                        if b <= 90 { needsLower = true }
                        prevWasDigit = false
                        i = utf8.index(after: i)
                    } else if isASCIIDigit(b) {
                        prevWasDigit = true
                        i = utf8.index(after: i)
                    } else if b == 39 { // '\''
                        let next = utf8.index(after: i)
                        if next < end && isASCIILetter(utf8[next]) {
                            i = next
                            if utf8[i] <= 90 { needsLower = true }
                            prevWasDigit = false
                            i = utf8.index(after: i)
                        } else {
                            break
                        }
                    } else if b == 45 { // '-'
                        let next = utf8.index(after: i)
                        if next < end && (isASCIILetter(utf8[next]) || isASCIIDigit(utf8[next])) {
                            i = next
                            let nb = utf8[i]
                            if nb >= 65 && nb <= 90 { needsLower = true }
                            prevWasDigit = isASCIIDigit(nb)
                            i = utf8.index(after: i)
                        } else {
                            break
                        }
                    } else if b == 46 && prevWasDigit { // '.' between digits inside alphanumeric word (e.g. GPT-4.5)
                        let next = utf8.index(after: i)
                        if next < end && isASCIIDigit(utf8[next]) {
                            i = next
                            prevWasDigit = true
                            i = utf8.index(after: i)
                        } else {
                            break
                        }
                    } else {
                        break
                    }
                }
                let word = String(text[start..<i])
                let normalized = needsLower ? word.lowercased() : word
                tokens.append(TextToken(id: nextId, text: word, isWord: true, normalizedWord: normalized, isNumeric: false))
                nextId += 1
            } else if isASCIIDigit(utf8[i]) {
                let start = i
                i = utf8.index(after: i)
                while i < end {
                    let b = utf8[i]
                    if isASCIIDigit(b) {
                        i = utf8.index(after: i)
                    } else if b == 46 { // '.'
                        let next = utf8.index(after: i)
                        if next < end && isASCIIDigit(utf8[next]) {
                            i = utf8.index(after: next)
                        } else {
                            break
                        }
                    } else {
                        break
                    }
                }
                tokens.append(TextToken(id: nextId, text: String(text[start..<i]), isWord: false, normalizedWord: nil, isNumeric: true))
                nextId += 1
            } else {
                let start = i
                i = utf8.index(after: i)
                while i < end && !isASCIILetter(utf8[i]) && !isASCIIDigit(utf8[i]) {
                    i = utf8.index(after: i)
                }
                tokens.append(TextToken(id: nextId, text: String(text[start..<i]), isWord: false, normalizedWord: nil, isNumeric: false))
                nextId += 1
            }
        }
        return tokens
    }

    private static func tokenizeUnicode(_ text: String) -> [TextToken] {
        let chars = Array(text)
        let count = chars.count
        var tokens: [TextToken] = []
        tokens.reserveCapacity(max(8, count / 3))
        var i = 0
        var nextId = 0

        @inline(__always)
        func isASCIIDigitChar(_ c: Character) -> Bool {
            c.isASCII && c.isNumber
        }

        while i < count {
            if isWordLetter(chars[i]) {
                let start = i
                var prevWasDigit = false
                i += 1
                while i < count {
                    let c = chars[i]
                    if isWordLetter(c) {
                        prevWasDigit = false
                        i += 1
                    } else if isASCIIDigitChar(c) {
                        prevWasDigit = true
                        i += 1
                    } else if (c == "'" || c == "’") && i + 1 < count && isWordLetter(chars[i + 1]) {
                        prevWasDigit = false
                        i += 2
                    } else if c == "-" && i + 1 < count && (isWordLetter(chars[i + 1]) || isASCIIDigitChar(chars[i + 1])) {
                        prevWasDigit = isASCIIDigitChar(chars[i + 1])
                        i += 2
                    } else if c == "." && prevWasDigit && i + 1 < count && isASCIIDigitChar(chars[i + 1]) {
                        prevWasDigit = true
                        i += 2
                    } else {
                        break
                    }
                }
                let word = String(chars[start..<i])
                tokens.append(TextToken(id: nextId, text: word, isWord: true, normalizedWord: normalizeSurfaceWord(word), isNumeric: false))
                nextId += 1
            } else if isASCIIDigitChar(chars[i]) {
                let start = i
                i += 1
                while i < count {
                    let c = chars[i]
                    if isASCIIDigitChar(c) {
                        i += 1
                    } else if c == "." && i + 1 < count && isASCIIDigitChar(chars[i + 1]) {
                        i += 2
                    } else {
                        break
                    }
                }
                tokens.append(TextToken(id: nextId, text: String(chars[start..<i]), isWord: false, normalizedWord: nil, isNumeric: true))
                nextId += 1
            } else {
                let start = i
                i += 1
                while i < count && !isWordLetter(chars[i]) && !isASCIIDigitChar(chars[i]) { i += 1 }
                tokens.append(TextToken(id: nextId, text: String(chars[start..<i]), isWord: false, normalizedWord: nil, isNumeric: false))
                nextId += 1
            }
        }
        return tokens
    }

    /// Tokenizes text, demoting words inside `lookupExempt` character ranges (inline code, math, links) to plain text.
    public static func tokenize(_ text: String, lookupExempt: [Range<Int>]) -> [TextToken] {
        let base = tokenize(text)
        guard !lookupExempt.isEmpty else { return base }
        var offset = 0
        var result: [TextToken] = []
        result.reserveCapacity(base.count)
        for token in base {
            let length = token.text.count
            let range = offset..<(offset + length)
            offset += length
            if (token.isWord || token.isNumeric), lookupExempt.contains(where: { $0.overlaps(range) }) {
                result.append(TextToken(id: token.id, text: token.text, isWord: false, normalizedWord: nil, isNumeric: false))
            } else {
                result.append(token)
            }
        }
        return result
    }

    public static func normalizeSurfaceWord(_ surface: String) -> String {
        // Fast path for already-trimmed ASCII words.
        let utf8 = surface.utf8
        if !utf8.isEmpty && utf8.allSatisfy({ $0 > 32 && $0 < 127 }) {
            return utf8.contains(where: { $0 >= 65 && $0 <= 90 }) ? surface.lowercased() : surface
        }
        let trimmed = surface.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.contains("’") ? trimmed.replacingOccurrences(of: "’", with: "'") : trimmed
        return normalized.lowercased()
    }

    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x4E00...0x9FFF).contains(s.value) ||
            (0x3400...0x4DBF).contains(s.value) ||
            (0xF900...0xFAFF).contains(s.value)
        }
    }

    static func containsASCIILetter(_ text: String) -> Bool {
        text.utf8.contains { ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) }
    }

    private static func isWordLetter(_ c: Character) -> Bool {
        c.isLetter && c.unicodeScalars.allSatisfy { s in
            (s.value >= 65 && s.value <= 90) ||
            (s.value >= 97 && s.value <= 122) ||
            (s.value >= 0x00C0 && s.value <= 0x024F)
        }
    }
}

// MARK: - Lookup History (5-Step Sliding Window)

public struct LookupHistory: Hashable, Sendable {
    public static let capacity = 5
    public private(set) var entries: [LookupItem] = []
    public private(set) var trimmed: Bool = false

    public init(entries: [LookupItem] = [], trimmed: Bool = false) {
        let wasTrimmed = trimmed || entries.count > Self.capacity
        let sliced = Array(entries.suffix(Self.capacity))
        var normalized: [LookupItem] = []
        normalized.reserveCapacity(sliced.count)
        for (idx, item) in sliced.enumerated() {
            let effectivePreserves: Bool
            if idx == 0 {
                effectivePreserves = wasTrimmed ? item.preservesArticleOrigin : true
            } else {
                effectivePreserves = normalized[idx - 1].preservesArticleOrigin && item.preservesArticleOrigin
            }
            normalized.append(
                LookupItem(
                    surfaceForm: item.surfaceForm,
                    lemma: item.lemma,
                    preferProperNoun: item.preferProperNoun,
                    preservesArticleOrigin: effectivePreserves
                )
            )
        }
        self.entries = normalized
        self.trimmed = wasTrimmed
    }

    public var current: LookupItem? { entries.last }
    public var canGoBack: Bool { entries.count > 1 }
    public var isEmpty: Bool { entries.isEmpty }
    public var preservesArticleOrigin: Bool { entries.last?.preservesArticleOrigin ?? false }

    public mutating func push(_ item: LookupItem) {
        let effectivePreserves = entries.isEmpty
            ? true
            : (preservesArticleOrigin && item.preservesArticleOrigin)
        let resolved = LookupItem(
            surfaceForm: item.surfaceForm,
            lemma: item.lemma,
            preferProperNoun: item.preferProperNoun,
            preservesArticleOrigin: effectivePreserves
        )
        if let last = entries.last,
           last.surfaceForm == resolved.surfaceForm,
           last.lemma == resolved.lemma,
           last.preferProperNoun == resolved.preferProperNoun {
            return
        }
        if entries.count >= Self.capacity {
            entries.removeFirst()
            trimmed = true
        }
        entries.append(resolved)
    }

    @discardableResult
    public mutating func pop() -> LookupItem? {
        guard entries.count > 1 else { return entries.last }
        entries.removeLast()
        return entries.last
    }

    @discardableResult
    public mutating func jumpTo(index: Int) -> LookupItem? {
        guard index >= 0 && index < entries.count else { return nil }
        entries = Array(entries[0...index])
        return entries.last
    }

    public mutating func clear() {
        entries.removeAll()
        trimmed = false
    }
}
