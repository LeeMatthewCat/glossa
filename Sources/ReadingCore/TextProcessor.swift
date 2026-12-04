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

    private static let closingPunctuation: Set<Character> = [
        "\"", "”", "'", "’", ")", "]", "}"
    ]

    /// Splits raw article body into paragraphs, each containing an array of sentences.
    public static func splitArticle(rawBody: String) -> [[String]] {
        let normalized = rawBody
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let rawParagraphs = normalized
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var result: [[String]] = []
        for paragraph in rawParagraphs {
            let sentences = splitParagraphIntoSentences(paragraph)
            if !sentences.isEmpty {
                result.append(sentences)
            }
        }
        return result
    }

    /// Fast count of body sentences for the Add Article modal.
    public static func countSentences(rawBody: String) -> Int {
        splitArticle(rawBody: rawBody).reduce(0) { $0 + $1.count }
    }

    /// Auto-extracts a title from the first sentence when the user leaves title blank.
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

    /// Produces a clean ~2-line snippet for the article library list.
    public static func makePreview(rawBody: String, paragraphs: [[String]]? = nil, maxLength: Int = 160) -> String {
        let parsed = paragraphs ?? splitArticle(rawBody: rawBody)
        let joined = parsed
            .flatMap { $0 }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let source = joined.isEmpty ? rawBody.trimmingCharacters(in: .whitespacesAndNewlines) : joined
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
                // Skip ellipsis runs like "..."
                if ch == "." && i + 1 < count && chars[i + 1] == "." {
                    i += 1
                    continue
                }

                // Do not split decimal numbers like 3.14 or version numbers like 15.0
                if ch == "." && i > 0 && i + 1 < count && chars[i - 1].isNumber && chars[i + 1].isNumber {
                    i += 1
                    continue
                }

                // Consume trailing closing quotes/brackets directly following punctuation
                var endIdx = i
                while endIdx + 1 < count && closingPunctuation.contains(chars[endIdx + 1]) {
                    endIdx += 1
                }

                let isAtEnd = (endIdx + 1 >= count)
                let followedByWhitespace = !isAtEnd && chars[endIdx + 1].isWhitespace

                if isAtEnd || followedByWhitespace {
                    let shouldSuppressSplit: Bool
                    if ch == "." && !isAtEnd {
                        shouldSuppressSplit = isAbbreviationEnding(at: i, in: chars)
                    } else {
                        shouldSuppressSplit = false
                    }

                    if !shouldSuppressSplit {
                        let slice = String(chars[start...endIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !slice.isEmpty {
                            sentences.append(slice)
                        }
                        i = endIdx + 1
                        while i < count && chars[i].isWhitespace {
                            i += 1
                        }
                        start = i
                        continue
                    }
                }
            }
            i += 1
        }

        if start < count {
            let tail = String(chars[start..<count]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                sentences.append(tail)
            }
        }

        return sentences
    }

    private static func isAbbreviationEnding(at dotIndex: Int, in chars: [Character]) -> Bool {
        // Walk back to find the token immediately preceding the dot (including internal dots like U.S. or e.g.)
        var tokenStart = dotIndex
        while tokenStart > 0 {
            let prev = chars[tokenStart - 1]
            if prev.isLetter || prev == "." {
                tokenStart -= 1
            } else {
                break
            }
        }
        guard tokenStart < dotIndex else { return false }

        let tokenWithoutFinalDot = String(chars[tokenStart..<dotIndex]).lowercased()
        if nonTerminalAbbreviations.contains(tokenWithoutFinalDot) {
            return true
        }

        // Dotted initialisms like "U.S." / "A.I." / "e.g." (contains internal dot with 1-char segments)
        if tokenWithoutFinalDot.contains(".") {
            let parts = tokenWithoutFinalDot.split(separator: ".")
            if !parts.isEmpty && parts.allSatisfy({ $0.count == 1 }) {
                return true
            }
        }

        // Single uppercase letter initial like "J." in "J. K. Rowling"
        if dotIndex - tokenStart == 1 && chars[tokenStart].isUppercase {
            return true
        }

        return false
    }
}

// MARK: - Word Tokenizer

public enum WordTokenizer {
    /// Splits text into alternating word and non-word tokens while preserving exact characters.
    public static func tokenize(_ text: String) -> [TextToken] {
        let chars = Array(text)
        let count = chars.count
        var tokens: [TextToken] = []
        var i = 0
        var nextId = 0

        while i < count {
            if isWordStart(chars[i]) {
                let start = i
                i += 1
                while i < count {
                    let c = chars[i]
                    if isWordLetter(c) {
                        i += 1
                    } else if (c == "'" || c == "’" || c == "-") && i + 1 < count && isWordLetter(chars[i + 1]) {
                        i += 1
                    } else {
                        break
                    }
                }
                let word = String(chars[start..<i])
                let normalized = normalizeSurfaceWord(word)
                tokens.append(TextToken(id: nextId, text: word, isWord: true, normalizedWord: normalized))
                nextId += 1
            } else {
                let start = i
                i += 1
                while i < count && !isWordStart(chars[i]) {
                    i += 1
                }
                let punct = String(chars[start..<i])
                tokens.append(TextToken(id: nextId, text: punct, isWord: false, normalizedWord: nil))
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
            if token.isWord, lookupExempt.contains(where: { $0.overlaps(range) }) {
                result.append(TextToken(id: token.id, text: token.text, isWord: false, normalizedWord: nil))
            } else {
                result.append(token)
            }
        }
        return result
    }

    public static func normalizeSurfaceWord(_ surface: String) -> String {
        let trimmed = surface.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
        return trimmed.lowercased()
    }

    private static func isWordStart(_ c: Character) -> Bool {
        isWordLetter(c)
    }

    private static func isWordLetter(_ c: Character) -> Bool {
        c.isLetter && c.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 65 && scalar.value <= 90) ||
            (scalar.value >= 97 && scalar.value <= 122) ||
            (scalar.value >= 0x00C0 && scalar.value <= 0x024F)
        }
    }
}

// MARK: - Lookup History (5-Step Sliding Window)

public struct LookupHistory: Hashable, Sendable {
    public static let capacity = 5

    public private(set) var entries: [LookupItem] = []
    public private(set) var trimmed: Bool = false

    public init(entries: [LookupItem] = [], trimmed: Bool = false) {
        self.entries = Array(entries.suffix(Self.capacity))
        self.trimmed = trimmed || entries.count > Self.capacity
    }

    public var current: LookupItem? { entries.last }
    public var canGoBack: Bool { entries.count > 1 }
    public var isEmpty: Bool { entries.isEmpty }

    /// Pushes a new lookup step.
    /// - Skips duplicates when `entries.last == item`.
    /// - When full (5 items), drops index 0 and sets `trimmed = true`.
    public mutating func push(_ item: LookupItem) {
        if entries.last == item {
            return
        }
        if entries.count >= Self.capacity {
            entries.removeFirst()
            trimmed = true
        }
        entries.append(item)
    }

    /// Steps back by one entry and returns the new current item (or nil if unable to pop).
    @discardableResult
    public mutating func pop() -> LookupItem? {
        guard entries.count > 1 else { return entries.last }
        entries.removeLast()
        return entries.last
    }

    /// Jumps back to the given index (`0..<entries.count`), truncating anything after it.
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
