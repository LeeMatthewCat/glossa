import Foundation

/// Line-based Markdown parser producing unified `ArticleBlock`s.
/// Plain lines each become their own paragraph (phase-1 behaviour); blank lines are only separators.
public enum MarkdownBlockParser {
    public static func parse(_ markdown: String) -> [ArticleBlock] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var blocks: [ArticleBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty { i += 1; continue }

            // Fenced code / mermaid / math
            if let fence = fenceOpening(trimmed) {
                var body: [String] = []
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(fence.marker) && t.allSatisfy({ $0 == fence.marker.first! }) { i += 1; break }
                    body.append(lines[i])
                    i += 1
                }
                let code = body.joined(separator: "\n")
                switch fence.language?.lowercased() {
                case "mermaid": blocks.append(.mermaidBlock(source: code))
                case "math", "latex", "katex": blocks.append(.mathBlock(latex: code.trimmingCharacters(in: .whitespacesAndNewlines)))
                default: blocks.append(.codeBlock(language: fence.language, code: code))
                }
                continue
            }

            // Display math $$ ... $$
            if trimmed.hasPrefix("$$") {
                if trimmed.count > 4, trimmed.hasSuffix("$$") {
                    let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                    blocks.append(.mathBlock(latex: inner))
                    i += 1
                    continue
                }
                var body: [String] = []
                let first = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !first.isEmpty { body.append(first) }
                var j = i + 1
                var closed = false
                while j < lines.count {
                    let t = lines[j].trimmingCharacters(in: .whitespaces)
                    if t.hasSuffix("$$") {
                        let tail = String(t.dropLast(2)).trimmingCharacters(in: .whitespaces)
                        if !tail.isEmpty { body.append(tail) }
                        closed = true
                        j += 1
                        break
                    }
                    body.append(lines[j])
                    j += 1
                }
                if closed {
                    blocks.append(.mathBlock(latex: body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                    i = j
                    continue
                }
            }

            if isThematicBreak(trimmed) {
                blocks.append(.thematicBreak)
                i += 1
                continue
            }

            if let (level, text) = headingMatch(trimmed) {
                blocks.append(.heading(level: level, text: text))
                i += 1
                continue
            }

            if let image = imageMatch(trimmed) {
                blocks.append(image)
                i += 1
                continue
            }

            if let url = pureURL(trimmed) {
                blocks.append(.linkBlock(url: url))
                i += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix(">") else { break }
                    var content = String(t.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    i += 1
                }
                let sentences = quoteLines
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .flatMap { InlineSentenceSplitter.split($0) }
                if !sentences.isEmpty { blocks.append(.blockquote(sentences: sentences)) }
                continue
            }

            if i + 1 < lines.count, trimmed.contains("|"), isTableSeparator(lines[i + 1]) {
                let header = splitRow(trimmed)
                var rows: [[String]] = []
                i += 2
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty, t.contains("|") else { break }
                    rows.append(splitRow(t))
                    i += 1
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }

            if listMarker(line) != nil {
                var ordered = listMarker(line)!.ordered
                var items: [[String]] = []
                var texts: [String] = []
                func flushList() {
                    guard !texts.isEmpty else { return }
                    items = texts.map { InlineSentenceSplitter.split($0) }.filter { !$0.isEmpty }
                    if !items.isEmpty { blocks.append(.list(ordered: ordered, items: items)) }
                    texts = []
                }
                while i < lines.count {
                    let l = lines[i]
                    if l.trimmingCharacters(in: .whitespaces).isEmpty {
                        // A blank line followed by another item of the same list keeps the list going.
                        if i + 1 < lines.count, let m = listMarker(lines[i + 1]), m.ordered == ordered {
                            i += 1
                            continue
                        }
                        break
                    }
                    if let m = listMarker(l) {
                        if m.ordered != ordered && !texts.isEmpty {
                            flushList()
                            ordered = m.ordered
                        }
                        texts.append(m.text)
                        i += 1
                    } else if (l.hasPrefix("  ") || l.hasPrefix("\t")), !texts.isEmpty, !isThematicBreak(l.trimmingCharacters(in: .whitespaces)) {
                        texts[texts.count - 1] += " " + l.trimmingCharacters(in: .whitespaces)
                        i += 1
                    } else {
                        break
                    }
                }
                flushList()
                continue
            }

            let sentences = InlineSentenceSplitter.split(trimmed)
            if !sentences.isEmpty { blocks.append(.paragraph(sentences: sentences)) }
            i += 1
        }
        return blocks
    }

    // MARK: - Helpers

    private static func fenceOpening(_ t: String) -> (marker: String, language: String?)? {
        for marker in ["```", "~~~"] where t.hasPrefix(marker) {
            let rest = String(t.drop(while: { $0 == marker.first! })).trimmingCharacters(in: .whitespaces)
            if marker == "```", rest.contains("`") { return nil }
            let lang = rest.split(separator: " ").first.map(String.init)
            return (marker, (lang?.isEmpty ?? true) ? nil : lang)
        }
        return nil
    }

    private static func isThematicBreak(_ t: String) -> Bool {
        let compact = t.filter { !$0.isWhitespace }
        guard compact.count >= 3, let f = compact.first, "-*_".contains(f) else { return false }
        return compact.allSatisfy { $0 == f }
    }

    private static func headingMatch(_ t: String) -> (Int, String)? {
        guard t.hasPrefix("#") else { return nil }
        let hashes = t.prefix(while: { $0 == "#" }).count
        guard hashes <= 6 else { return nil }
        let rest = t.dropFirst(hashes)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (min(hashes, 3), text)
    }

    private static let imageRegex = try! NSRegularExpression(pattern: #"^!\[([^\]]*)\]\(\s*<?([^\s)>]+)>?(?:\s+"([^"]*)")?\s*\)$"#)

    private static func imageMatch(_ t: String) -> ArticleBlock? {
        let ns = t as NSString
        guard let m = imageRegex.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let alt = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        let src = ns.substring(with: m.range(at: 2))
        var caption = alt
        if m.range(at: 3).location != NSNotFound, caption.isEmpty {
            caption = ns.substring(with: m.range(at: 3))
        }
        return .image(source: src, fileName: nil, caption: caption.isEmpty ? nil : caption)
    }

    private static func pureURL(_ t: String) -> String? {
        var s = t
        if s.hasPrefix("<"), s.hasSuffix(">") { s = String(s.dropFirst().dropLast()) }
        guard s.hasPrefix("http://") || s.hasPrefix("https://"), !s.contains(where: { $0.isWhitespace }) else { return nil }
        return s
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("-"), t.contains("|") || t.hasPrefix(":") else { return false }
        return t.allSatisfy { "|-: ".contains($0) }
    }

    private static func splitRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static let listRegex = try! NSRegularExpression(pattern: #"^\s*([-*+]|\d{1,9}[.)])\s+(.+)$"#)

    private static func listMarker(_ line: String) -> (ordered: Bool, text: String)? {
        let ns = line as NSString
        guard let m = listRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let marker = ns.substring(with: m.range(at: 1))
        let text = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
        // "**bold** text" / "---" are not list items.
        if marker == "*", text.hasPrefix("*") || line.trimmingCharacters(in: .whitespaces).hasPrefix("**") { return nil }
        if isThematicBreak(line.trimmingCharacters(in: .whitespaces)) { return nil }
        return (marker.first!.isNumber, text)
    }
}
