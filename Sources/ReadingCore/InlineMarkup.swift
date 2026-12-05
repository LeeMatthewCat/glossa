import Foundation

// MARK: - Inline Runs

public enum InlineKind: Hashable, Sendable {
    case text
    case code
    case math
    case link(String)

    /// Code, math and links are shown inline but never trigger word lookup.
    public var isLookupExempt: Bool {
        if case .text = self { return false }
        return true
    }
}

public struct InlineRun: Hashable, Sendable {
    public let text: String
    public let bold: Bool
    public let italic: Bool
    public let strike: Bool
    public let kind: InlineKind
    /// Character offset of this run inside the sentence's plain text.
    public let start: Int

    public init(text: String, bold: Bool = false, italic: Bool = false, strike: Bool = false, kind: InlineKind = .text, start: Int = 0) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.strike = strike
        self.kind = kind
        self.start = start
    }

    public var length: Int { text.count }
}

// MARK: - Inline Parser

/// Parses one sentence of inline Markdown into styled runs.
public enum InlineParser {
    public static func parse(_ source: String) -> [InlineRun] {
        var raw = parseRaw(Array(source), bold: false, italic: false, strike: false)
        // Assign offsets and merge neighbours with identical styling.
        var merged: [InlineRun] = []
        for run in raw where !run.text.isEmpty {
            if let last = merged.last, last.kind == .text, run.kind == .text,
               last.bold == run.bold, last.italic == run.italic, last.strike == run.strike {
                merged[merged.count - 1] = InlineRun(
                    text: last.text + run.text, bold: last.bold, italic: last.italic,
                    strike: last.strike, kind: .text, start: 0
                )
            } else {
                merged.append(run)
            }
        }
        raw = []
        var offset = 0
        var result: [InlineRun] = []
        for run in merged {
            result.append(InlineRun(text: run.text, bold: run.bold, italic: run.italic, strike: run.strike, kind: run.kind, start: offset))
            offset += run.text.count
        }
        return result
    }

    public static func plainText(_ source: String) -> String {
        parse(source).map(\.text).joined()
    }

    /// Character ranges (in plain text) that must not trigger word lookup.
    public static func lookupExemptRanges(_ runs: [InlineRun]) -> [Range<Int>] {
        runs.filter { $0.kind.isLookupExempt }.map { $0.start..<($0.start + $0.length) }
    }

    // MARK: Scanner

    private static func parseRaw(_ chars: [Character], bold: Bool, italic: Bool, strike: Bool) -> [InlineRun] {
        var runs: [InlineRun] = []
        var buffer = ""
        var bold = bold, italic = italic, strike = strike
        var boldOpen = false, italicOpen = false, strikeOpen = false
        let n = chars.count
        var i = 0

        func flush() {
            if !buffer.isEmpty {
                runs.append(InlineRun(text: buffer, bold: bold, italic: italic, strike: strike))
                buffer = ""
            }
        }
        func hasSeq(_ a: Character, _ b: Character, from: Int) -> Bool {
            var j = max(from, 0)
            while j + 1 < n {
                if chars[j] == a && chars[j + 1] == b { return true }
                j += 1
            }
            return false
        }
        func hasChar(_ c: Character, from: Int) -> Bool {
            var j = max(from, 0)
            while j < n {
                if chars[j] == c { return true }
                j += 1
            }
            return false
        }

        while i < n {
            let c = chars[i]

            if c == "\\", i + 1 < n, "\\`*_~$[]()#>-!.|".contains(chars[i + 1]) {
                buffer.append(chars[i + 1])
                i += 2
                continue
            }

            if c == "`" {
                var ticks = 1
                while i + ticks < n, chars[i + ticks] == "`" { ticks += 1 }
                if let close = findBacktickClose(chars, from: i + ticks, ticks: ticks) {
                    flush()
                    let code = String(chars[(i + ticks)..<close]).trimmingCharacters(in: .whitespaces)
                    runs.append(InlineRun(text: code, bold: bold, italic: italic, strike: strike, kind: .code))
                    i = close + ticks
                    continue
                }
                buffer.append(String(repeating: "`", count: ticks))
                i += ticks
                continue
            }

            if c == "$" {
                if let close = findMathClose(chars, from: i) {
                    flush()
                    let latex = String(chars[(i + 1)..<close]).trimmingCharacters(in: .whitespaces)
                    runs.append(InlineRun(text: latex, bold: bold, italic: italic, strike: strike, kind: .math))
                    i = close + 1
                    continue
                }
                buffer.append(c)
                i += 1
                continue
            }

            if c == "!", i + 1 < n, chars[i + 1] == "[", let link = matchLink(chars, from: i + 1) {
                // Inline image inside a sentence: keep only its alt text.
                buffer.append(contentsOf: link.label)
                i = link.end
                continue
            }

            if c == "[", let link = matchLink(chars, from: i) {
                flush()
                let inner = parseRaw(Array(link.label), bold: bold, italic: italic, strike: strike)
                for run in inner where !run.text.isEmpty {
                    if run.kind == .text {
                        runs.append(InlineRun(text: run.text, bold: run.bold, italic: run.italic, strike: run.strike, kind: .link(link.url)))
                    } else {
                        runs.append(run)
                    }
                }
                i = link.end
                continue
            }

            if (c == "h"), startsBareURL(chars, at: i) {
                var j = i
                while j < n, !chars[j].isWhitespace { j += 1 }
                var urlChars = Array(chars[i..<j])
                while let last = urlChars.last, ".,;:!?)\"'”’]".contains(last) { urlChars.removeLast() }
                let url = String(urlChars)
                flush()
                runs.append(InlineRun(text: url, bold: bold, italic: italic, strike: strike, kind: .link(url)))
                i += urlChars.count
                continue
            }

            if c == "*", i + 1 < n, chars[i + 1] == "*" {
                if boldOpen {
                    flush(); bold = false; boldOpen = false; i += 2; continue
                }
                if i + 2 < n, !chars[i + 2].isWhitespace, hasSeq("*", "*", from: i + 2) {
                    flush(); bold = true; boldOpen = true; i += 2; continue
                }
                buffer.append("**"); i += 2; continue
            }

            if c == "~", i + 1 < n, chars[i + 1] == "~" {
                if strikeOpen {
                    flush(); strike = false; strikeOpen = false; i += 2; continue
                }
                if i + 2 < n, !chars[i + 2].isWhitespace, hasSeq("~", "~", from: i + 2) {
                    flush(); strike = true; strikeOpen = true; i += 2; continue
                }
                buffer.append("~~"); i += 2; continue
            }

            if c == "*" {
                if italicOpen, i > 0, !chars[i - 1].isWhitespace {
                    flush(); italic = false; italicOpen = false; i += 1; continue
                }
                if !italicOpen, i + 1 < n, !chars[i + 1].isWhitespace, chars[i + 1] != "*", hasChar("*", from: i + 1) {
                    flush(); italic = true; italicOpen = true; i += 1; continue
                }
                buffer.append(c); i += 1; continue
            }

            if c == "_" {
                let prevIsWord = i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber)
                let nextIsWord = i + 1 < n && (chars[i + 1].isLetter || chars[i + 1].isNumber)
                if italicOpen, prevIsWord, !nextIsWord {
                    flush(); italic = false; italicOpen = false; i += 1; continue
                }
                if !italicOpen, !prevIsWord, nextIsWord, hasChar("_", from: i + 1) {
                    flush(); italic = true; italicOpen = true; i += 1; continue
                }
                buffer.append(c); i += 1; continue
            }

            buffer.append(c)
            i += 1
        }
        flush()
        return runs
    }

    private static func findBacktickClose(_ chars: [Character], from: Int, ticks: Int) -> Int? {
        var j = from
        let n = chars.count
        while j < n {
            if chars[j] == "`" {
                var k = 0
                while j + k < n, chars[j + k] == "`" { k += 1 }
                if k == ticks, j > from { return j }
                j += k
            } else {
                j += 1
            }
        }
        return nil
    }

    /// Matches inline `$...$` (and spaced `$ ... $` containing math tokens) while rejecting currency like `$100` or `$5 and $6`.
    static func findMathClose(_ chars: [Character], from open: Int) -> Int? {
        let n = chars.count
        guard open + 1 < n, chars[open + 1] != "$" else { return nil }
        let startsWithSpace = chars[open + 1].isWhitespace
        let startsWithDigit = chars[open + 1].isNumber
        var j = open + 1
        while j < n {
            if chars[j] == "\\", j + 1 < n { j += 2; continue }
            if chars[j] == "$" {
                guard j > open + 1 else { return nil }
                // Closing `$` followed by a digit (e.g. "$100-$200") is currency.
                if j + 1 < n, chars[j + 1].isNumber { return nil }
                let endsWithSpace = chars[j - 1].isWhitespace
                if startsWithSpace {
                    // Spaced inline math `$ x + y $` requires symmetric space and math-like content.
                    guard endsWithSpace else { return nil }
                    let inner = String(chars[(open + 1)..<j]).trimmingCharacters(in: .whitespaces)
                    guard !inner.isEmpty, looksLikeSpacedMath(inner) else { return nil }
                    return j
                } else {
                    guard !endsWithSpace else { return nil }
                    // Guard against currency immediately followed by punctuation before another `$` (e.g. "$100,$x$").
                    if startsWithDigit, ",;".contains(chars[j - 1]) { return nil }
                    return j
                }
            }
            j += 1
        }
        return nil
    }

    private static func looksLikeSpacedMath(_ inner: String) -> Bool {
        let mathSignals: Set<Character> = ["\\", "^", "_", "=", "+", "-", "*", "/", "<", ">", "{", "}", "(", ")", "|", "∑", "∫", "√", "π"]
        if inner.contains(where: { mathSignals.contains($0) }) { return true }
        // Single variable/symbol without spaces (e.g. `$ x $`)
        return !inner.contains(where: \.isWhitespace) && inner.contains(where: \.isLetter)
    }

    private static func matchLink(_ chars: [Character], from open: Int) -> (label: String, url: String, end: Int)? {
        let n = chars.count
        var depth = 0
        var j = open
        var labelEnd: Int?
        while j < n {
            if chars[j] == "\\", j + 1 < n { j += 2; continue }
            if chars[j] == "[" { depth += 1 }
            if chars[j] == "]" {
                depth -= 1
                if depth == 0 { labelEnd = j; break }
            }
            j += 1
        }
        guard let le = labelEnd, le + 1 < n, chars[le + 1] == "(" else { return nil }
        var k = le + 2
        var parens = 1
        while k < n {
            if chars[k] == "(" { parens += 1 }
            if chars[k] == ")" {
                parens -= 1
                if parens == 0 { break }
            }
            k += 1
        }
        guard k < n, parens == 0 else { return nil }
        let label = String(chars[(open + 1)..<le])
        var target = String(chars[(le + 2)..<k]).trimmingCharacters(in: .whitespaces)
        if let space = target.firstIndex(of: " ") { target = String(target[..<space]) }
        target = target.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        guard !target.isEmpty else { return nil }
        return (label, target, k + 1)
    }

    private static func startsBareURL(_ chars: [Character], at i: Int) -> Bool {
        if i > 0, chars[i - 1].isLetter || chars[i - 1].isNumber { return false }
        for prefix in ["https://", "http://"] {
            let p = Array(prefix)
            if i + p.count < chars.count, Array(chars[i..<(i + p.count)]) == p, !chars[i + p.count].isWhitespace {
                return true
            }
        }
        return false
    }
}

// MARK: - Sentence splitting for inline Markdown

public enum InlineSentenceSplitter {
    /// Splits a paragraph of inline Markdown into sentences without breaking code spans or link targets,
    /// and re-balances `**` / `~~` markers that were cut by a sentence boundary.
    public static func split(_ paragraph: String) -> [String] {
        let masked = mask(paragraph)
        let parts = ArticleSplitter.splitParagraphIntoSentences(masked).map(unmask)
        return rebalance(parts)
    }

    private static let maskMap: [(Character, Character)] = [
        (".", "\u{E000}"), ("!", "\u{E001}"), ("?", "\u{E002}")
    ]

    private static func mask(_ s: String) -> String {
        var chars = Array(s)
        let n = chars.count
        var i = 0
        func maskRange(_ a: Int, _ b: Int) {
            guard a < b else { return }
            for k in a..<b {
                for (from, to) in maskMap where chars[k] == from { chars[k] = to }
            }
        }
        while i < n {
            if chars[i] == "`" {
                var j = i + 1
                while j < n, chars[j] != "`" { j += 1 }
                if j < n { maskRange(i, j); i = j + 1; continue }
            }
            if chars[i] == "$", let close = InlineParser.findMathClose(chars, from: i) {
                maskRange(i, close)
                i = close + 1
                continue
            }
            if chars[i] == "]", i + 1 < n, chars[i + 1] == "(" {
                var j = i + 2
                while j < n, chars[j] != ")" { j += 1 }
                if j < n { maskRange(i + 2, j); i = j + 1; continue }
            }
            if chars[i] == "h", i + 7 < n, String(chars[i..<min(i + 8, n)]).hasPrefix("http") {
                var j = i
                while j < n, !chars[j].isWhitespace { j += 1 }
                // Keep a trailing sentence period unmasked.
                var end = j
                while end > i, ".!?,;:)".contains(chars[end - 1]) { end -= 1 }
                maskRange(i, end)
                i = j
                continue
            }
            i += 1
        }
        return String(chars)
    }

    private static func unmask(_ s: String) -> String {
        var out = s
        for (from, to) in maskMap { out = out.replacingOccurrences(of: String(to), with: String(from)) }
        return out
    }

    private static func rebalance(_ sentences: [String]) -> [String] {
        var result: [String] = []
        var openBold = false
        var openStrike = false
        for sentence in sentences {
            var s = sentence
            let boldCount = s.components(separatedBy: "**").count - 1
            let strikeCount = s.components(separatedBy: "~~").count - 1
            if openBold { s = "**" + s }
            if openStrike { s = "~~" + s }
            let boldTotal = boldCount + (openBold ? 1 : 0)
            let strikeTotal = strikeCount + (openStrike ? 1 : 0)
            if boldTotal % 2 == 1 { s += "**" }
            if strikeTotal % 2 == 1 { s += "~~" }
            openBold = boldTotal % 2 == 1
            openStrike = strikeTotal % 2 == 1
            result.append(s)
        }
        return result
    }
}
