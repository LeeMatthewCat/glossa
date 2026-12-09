import Foundation

// MARK: - Unified article blocks (ADR 0006)

public enum ArticleBlock: Hashable, Sendable, Codable {
    case heading(level: Int, text: String)
    case paragraph(sentences: [String])
    case list(ordered: Bool, items: [[String]])
    case blockquote(sentences: [String])
    case table(header: [String], rows: [[String]])
    case thematicBreak
    case image(source: String, fileName: String?, caption: String?)
    case codeBlock(language: String?, code: String)
    case mathBlock(latex: String)
    case mermaidBlock(source: String)
    case linkBlock(url: String)

    /// Blocks whose sentences join the focus sequence and reading progress.
    public var isFocusable: Bool {
        switch self {
        case .heading, .paragraph, .list, .blockquote: return true
        default: return false
        }
    }

    /// Plain-text sentences (inline markup removed) for previews and legacy `paragraphs`.
    public var plainSentences: [String] {
        switch self {
        case .heading(_, let text): return [InlineParser.plainText(text)]
        case .paragraph(let s), .blockquote(let s): return s.map(InlineParser.plainText)
        case .list(_, let items): return items.flatMap { $0 }.map(InlineParser.plainText)
        default: return []
        }
    }
}

public enum FocusUnitKind: Hashable, Sendable {
    case title
    case heading(Int)
    case paragraph
    case listItem
    case quote
}

// MARK: - Focus sequence

public enum ArticleBlocks {
    /// Legacy phase-1 paragraphs become paragraph blocks.
    public static func fromParagraphs(_ paragraphs: [[String]]) -> [ArticleBlock] {
        paragraphs.map { .paragraph(sentences: $0) }
    }

    public static func focusUnits(title: String, blocks: [ArticleBlock]) -> [FocusUnit] {
        var units: [FocusUnit] = [FocusUnit(index: 0, text: title, isTitle: true, paragraphIndex: nil)]
        var next = 1

        func append(_ source: String, kind: FocusUnitKind, block: Int, marker: String? = nil) {
            let runs = InlineParser.parse(source)
            let text = runs.map(\.text).joined()
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            units.append(
                FocusUnit(
                    index: next, text: text, isTitle: false, paragraphIndex: block,
                    kind: kind, runs: runs, listMarker: marker
                )
            )
            next += 1
        }

        for (bIdx, block) in blocks.enumerated() {
            switch block {
            case .heading(let level, let text):
                append(text, kind: .heading(min(max(level, 1), 3)), block: bIdx)
            case .paragraph(let sentences):
                for s in sentences { append(s, kind: .paragraph, block: bIdx) }
            case .blockquote(let sentences):
                for s in sentences { append(s, kind: .quote, block: bIdx) }
            case .list(let ordered, let items):
                for (n, item) in items.enumerated() {
                    let marker = ordered ? "\(n + 1)." : "•"
                    for (k, s) in item.enumerated() {
                        append(s, kind: .listItem, block: bIdx, marker: k == 0 ? marker : nil)
                    }
                }
            default:
                break
            }
        }
        return units
    }

    public static func sentenceCount(blocks: [ArticleBlock]) -> Int {
        func isNonEmpty(_ raw: String) -> Bool {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return false }
            // Fast path: plain sentence without inline markup delimiters.
            if !trimmed.contains(where: { $0 == "*" || $0 == "_" || $0 == "`" || $0 == "$" || $0 == "[" || $0 == "~" || $0 == "\\" }) {
                return true
            }
            return !InlineParser.plainText(trimmed).trimmingCharacters(in: .whitespaces).isEmpty
        }
        var count = 0
        for block in blocks {
            switch block {
            case .heading(_, let text): if isNonEmpty(text) { count += 1 }
            case .paragraph(let s), .blockquote(let s):
                for line in s where isNonEmpty(line) { count += 1 }
            case .list(_, let items):
                for item in items { for line in item where isNonEmpty(line) { count += 1 } }
            default: break
            }
        }
        return count
    }

    public static func imageCount(blocks: [ArticleBlock]) -> Int {
        blocks.reduce(0) { if case .image = $1 { return $0 + 1 }; return $0 }
    }

    /// Legacy `paragraphs` view (plain sentences grouped per focusable block).
    public static func plainParagraphs(blocks: [ArticleBlock]) -> [[String]] {
        blocks.map(\.plainSentences).filter { !$0.isEmpty }
    }
}

// MARK: - Reader layout (focus units interleaved with skipped visual blocks)

public enum ReaderItem: Identifiable, Hashable, Sendable {
    case unit(FocusUnit)
    case visual(blockIndex: Int, block: ArticleBlock)

    public var id: String {
        switch self {
        case .unit(let u): return "u\(u.index)"
        case .visual(let i, _): return "b\(i)"
        }
    }
}

public extension Article {
    /// Ordered rendering list: title first, then each block's focus units or its skipped visual block.
    var readerItems: [ReaderItem] {
        let units = focusUnits
        var items: [ReaderItem] = []
        guard let titleUnit = units.first else { return items }
        items.append(.unit(titleUnit))
        var cursor = 1
        for (bIdx, block) in blocks.enumerated() {
            if block.isFocusable {
                while cursor < units.count, units[cursor].paragraphIndex == bIdx {
                    items.append(.unit(units[cursor]))
                    cursor += 1
                }
            } else {
                items.append(.visual(blockIndex: bIdx, block: block))
            }
        }
        return items
    }
}
