import Foundation

// MARK: - Tiny tolerant HTML tree

public final class HTMLNode {
    public let tag: String            // lowercased; "" for text nodes; "#root" for the root
    public var attrs: [String: String]
    public var children: [HTMLNode] = []
    public var text: String
    public weak var parent: HTMLNode?

    init(tag: String, attrs: [String: String] = [:], text: String = "") {
        self.tag = tag
        self.attrs = attrs
        self.text = text
    }

    var isText: Bool { tag.isEmpty }
    var classes: String { (attrs["class"] ?? "").lowercased() }

    func descendants(where predicate: (HTMLNode) -> Bool) -> [HTMLNode] {
        var out: [HTMLNode] = []
        collectDescendants(where: predicate, into: &out)
        return out
    }

    private func collectDescendants(where predicate: (HTMLNode) -> Bool, into out: inout [HTMLNode]) {
        for c in children {
            if predicate(c) { out.append(c) }
            c.collectDescendants(where: predicate, into: &out)
        }
    }

    func first(tag name: String) -> HTMLNode? {
        for c in children {
            if c.tag == name { return c }
            if let hit = c.first(tag: name) { return hit }
        }
        return nil
    }

    var textContent: String {
        if isText { return text }
        var out = ""
        appendTextContent(into: &out)
        return out
    }

    private func appendTextContent(into out: inout String) {
        for c in children {
            if c.isText { out += c.text } else { c.appendTextContent(into: &out) }
        }
    }
}

public enum HTMLParser {
    private static let voidTags: Set<String> = ["br", "img", "hr", "input", "meta", "link", "source", "area", "base", "col", "embed", "wbr", "track", "param"]
    private static let rawTextTags: Set<String> = ["script", "style", "noscript", "template", "iframe", "svg"]
    private static let headAllowedTags: Set<String> = ["title", "base", "link", "meta", "style", "script", "noscript", "template"]

    @inline(__always) private static func isASCIIWhitespace(_ b: UInt8) -> Bool {
        b == 32 || b == 9 || b == 10 || b == 13 || b == 12
    }
    @inline(__always) private static func isASCIILetter(_ b: UInt8) -> Bool {
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122)
    }
    @inline(__always) private static func lowerASCII(_ b: UInt8) -> UInt8 {
        (b >= 65 && b <= 90) ? (b &+ 32) : b
    }

    public static func parse(_ html: String) -> HTMLNode {
        let root = HTMLNode(tag: "#root")
        var stack: [HTMLNode] = [root]
        let bytes = Array(html.utf8)
        let n = bytes.count
        var i = 0
        var textStart = 0

        func flushText(upTo end: Int) {
            guard end > textStart else { return }
            let raw = String(decoding: bytes[textStart..<end], as: UTF8.self)
            let node = HTMLNode(tag: "", text: decodeEntities(raw))
            node.parent = stack.last
            stack.last?.children.append(node)
        }

        func matchesLower(_ needle: [UInt8], at idx: Int) -> Bool {
            guard idx + needle.count <= n else { return false }
            for k in 0..<needle.count {
                if lowerASCII(bytes[idx + k]) != needle[k] { return false }
            }
            return true
        }

        let commentOpen: [UInt8] = [60, 33, 45, 45] // "<!--"
        let commentClose: [UInt8] = [45, 45, 62]    // "-->"

        while i < n {
            if bytes[i] != 60 { i += 1; continue } // '<'

            if matchesLower(commentOpen, at: i) {
                flushText(upTo: i)
                var j = i + 4
                while j + 2 < n && !(bytes[j] == 45 && bytes[j + 1] == 45 && bytes[j + 2] == 62) { j += 1 }
                i = (j + 2 < n) ? (j + 3) : n
                textStart = i
                continue
            }

            if i + 1 < n && (bytes[i + 1] == 33 || bytes[i + 1] == 63) { // '!' or '?'
                flushText(upTo: i)
                while i < n && bytes[i] != 62 { i += 1 }
                i = min(n, i + 1)
                textStart = i
                continue
            }

            // Closing tag
            if i + 1 < n && bytes[i + 1] == 47 { // '/'
                flushText(upTo: i)
                var j = i + 2
                let nameStart = j
                while j < n && bytes[j] != 62 && !isASCIIWhitespace(bytes[j]) { j += 1 }
                let name = String(decoding: bytes[nameStart..<j], as: UTF8.self).lowercased()
                while j < n && bytes[j] != 62 { j += 1 }
                if let idx = stack.lastIndex(where: { $0.tag == name }), idx > 0 {
                    stack.removeSubrange(idx...)
                }
                i = min(n, j + 1)
                textStart = i
                continue
            }

            // Opening tag
            guard i + 1 < n && isASCIILetter(bytes[i + 1]) else { i += 1; continue }
            flushText(upTo: i)
            var j = i + 1
            let nameStart = j
            while j < n && !isASCIIWhitespace(bytes[j]) && bytes[j] != 62 && bytes[j] != 47 { j += 1 }
            let name = String(decoding: bytes[nameStart..<j], as: UTF8.self).lowercased()

            var attrs: [String: String] = [:]
            var selfClosing = false
            while j < n && bytes[j] != 62 {
                if isASCIIWhitespace(bytes[j]) { j += 1; continue }
                if bytes[j] == 47 { selfClosing = true; j += 1; continue }
                selfClosing = false
                let keyStart = j
                while j < n && !isASCIIWhitespace(bytes[j]) && bytes[j] != 61 && bytes[j] != 62 && bytes[j] != 47 { j += 1 }
                let key = String(decoding: bytes[keyStart..<j], as: UTF8.self)
                var value = ""
                while j < n && isASCIIWhitespace(bytes[j]) { j += 1 }
                if j < n && bytes[j] == 61 { // '='
                    j += 1
                    while j < n && isASCIIWhitespace(bytes[j]) { j += 1 }
                    if j < n && (bytes[j] == 34 || bytes[j] == 39) { // '"' or '\''
                        let q = bytes[j]
                        j += 1
                        let vStart = j
                        while j < n && bytes[j] != q { j += 1 }
                        value = String(decoding: bytes[vStart..<j], as: UTF8.self)
                        if j < n { j += 1 }
                    } else {
                        let vStart = j
                        while j < n && !isASCIIWhitespace(bytes[j]) && bytes[j] != 62 { j += 1 }
                        value = String(decoding: bytes[vStart..<j], as: UTF8.self)
                    }
                }
                if !key.isEmpty { attrs[key.lowercased()] = decodeEntities(value) }
            }
            j = min(n, j + 1)

            if rawTextTags.contains(name), !selfClosing {
                let closeNeedle: [UInt8] = [60, 47] + Array(name.utf8) // "</" + lowercased name
                var k = j
                while k < n {
                    if bytes[k] == 60 && matchesLower(closeNeedle, at: k) { break }
                    k += 1
                }
                while k < n && bytes[k] != 62 { k += 1 }
                i = min(n, k + 1)
                textStart = i
                continue
            }

            if let headIdx = stack.lastIndex(where: { $0.tag == "head" }), !headAllowedTags.contains(name) {
                stack.removeSubrange(headIdx...)
            }
            if name == "p", stack.last?.tag == "p" { stack.removeLast() }
            if name == "li", let idx = stack.lastIndex(where: { $0.tag == "li" || $0.tag == "ul" || $0.tag == "ol" }), stack[idx].tag == "li" {
                stack.removeSubrange(idx...)
            }

            let node = HTMLNode(tag: name, attrs: attrs)
            node.parent = stack.last
            stack.last?.children.append(node)
            if !voidTags.contains(name), !selfClosing { stack.append(node) }
            i = j
            textStart = i
        }
        flushText(upTo: n)
        return root
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "copy": "©", "reg": "®", "trade": "™", "middot": "·", "bull": "•"
    ]

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            if chars[i] == "&", let semi = chars[i...].prefix(12).firstIndex(of: ";") {
                let body = String(chars[(i + 1)..<semi])
                if body.hasPrefix("#") {
                    let numeric = body.dropFirst()
                    let value = (numeric.hasPrefix("x") || numeric.hasPrefix("X"))
                        ? UInt32(numeric.dropFirst(), radix: 16)
                        : UInt32(numeric)
                    if let v = value, let scalar = Unicode.Scalar(v) {
                        out.append(Character(scalar)); i = semi + 1; continue
                    }
                } else if let rep = namedEntities[body.lowercased()] {
                    out.append(rep); i = semi + 1; continue
                }
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }
}

// MARK: - HTML → Markdown

public enum HTMLToMarkdown {
    public static func convert(_ html: String, baseURL: URL? = nil) -> String {
        convert(root: HTMLParser.parse(html), baseURL: baseURL)
    }

    public static func convert(root: HTMLNode, baseURL: URL? = nil) -> String {
        normalize(Emitter(baseURL: baseURL).block(root))
    }

    private static let horizontalSpace = CharacterSet(charactersIn: " \t")

    static func normalize(_ s: String) -> String {
        var out: [String] = []
        var blank = 0
        var inFence = false
        for raw in s.components(separatedBy: "\n") {
            let l = raw.trimmingCharacters(in: horizontalSpace)
            if l.hasPrefix("```") { inFence.toggle() }
            if l.isEmpty && !inFence {
                blank += 1
                if blank <= 1 { out.append(l) }
            } else {
                blank = 0
                out.append(l)
            }
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let blockTags: Set<String> = [
        "p", "div", "section", "article", "main", "header", "footer", "aside", "nav", "figure", "figcaption",
        "ul", "ol", "li", "blockquote", "pre", "table", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "hr",
        "body", "html", "head", "dl", "dt", "dd", "details", "summary", "form", "fieldset"
    ]
    private static let skippedTags: Set<String> = ["head", "title", "meta", "link", "base"]

    static func sanitizedURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        guard !trimmed.isEmpty else { return nil }
        let schemeProbe = String(trimmed.unicodeScalars.filter { scalar in
            !(scalar.value <= 0x20 || scalar.value == 0x7F)
        }).lowercased()
        if schemeProbe.hasPrefix("javascript:")
            || schemeProbe.hasPrefix("vbscript:")
            || schemeProbe.hasPrefix("data:") {
            return nil
        }
        return trimmed
    }

    struct Emitter {
        let baseURL: URL?

        func resolve(_ href: String) -> String {
            let t = href.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("http://") || t.hasPrefix("https://") { return t }
            if t.hasPrefix("//") { return "https:" + t }
            if let base = baseURL, let u = URL(string: t, relativeTo: base) { return u.absoluteURL.absoluteString }
            return t
        }

        func escape(_ s: String) -> String {
            var out = ""
            out.reserveCapacity(s.count)
            for ch in s {
                if "\\`*_~$".contains(ch) { out.append("\\") }
                out.append(ch)
            }
            return out
        }

        func block(_ node: HTMLNode) -> String {
            var out = ""
            var inlineBuf = ""
            func flushInline() {
                let t = inlineBuf
                    .components(separatedBy: "\n")
                    .map { collapse($0) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                if !t.isEmpty { out += "\n\n" + t + "\n\n" }
                inlineBuf = ""
            }
            for child in node.children {
                if !child.isText && HTMLToMarkdown.skippedTags.contains(child.tag) {
                    continue
                }
                if child.isText || !HTMLToMarkdown.blockTags.contains(child.tag) {
                    if child.tag == "img" {
                        flushInline()
                        out += imageLine(child)
                    } else if (child.tag == "span" || child.tag == "div"), let math = mathText(child) {
                        if math.hasPrefix("\n\n$$") { flushInline(); out += math } else { inlineBuf += math }
                    } else {
                        inlineBuf += inline(child)
                    }
                    continue
                }
                flushInline()
                out += blockElement(child)
            }
            flushInline()
            return out
        }

        func blockElement(_ node: HTMLNode) -> String {
            switch node.tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = min(Int(String(node.tag.dropFirst())) ?? 3, 3)
                let text = collapse(node.children.map(inline).joined())
                return text.isEmpty ? "" : "\n\n" + String(repeating: "#", count: level) + " " + text + "\n\n"
            case "hr": return "\n\n---\n\n"
            case "pre": return preBlock(node)
            case "blockquote":
                let inner = HTMLToMarkdown.normalize(block(node))
                guard !inner.isEmpty else { return "" }
                let quoted = inner.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")
                return "\n\n" + quoted + "\n\n"
            case "ul", "ol": return list(node, ordered: node.tag == "ol")
            case "table": return table(node)
            case "div":
                if let math = mathText(node) { return math }
                return block(node)
            default:
                return block(node)
            }
        }

        func list(_ node: HTMLNode, ordered: Bool) -> String {
            var out = "\n\n"
            var n = 0
            for li in node.children where li.tag == "li" {
                n += 1
                let inner = HTMLToMarkdown.normalize(block(li)).components(separatedBy: "\n").filter { !$0.isEmpty }.joined(separator: " ")
                guard !inner.isEmpty else { continue }
                out += (ordered ? "\(n). " : "- ") + inner + "\n"
            }
            return out + "\n"
        }

        func table(_ node: HTMLNode) -> String {
            let rows = node.descendants(where: { $0.tag == "tr" })
            var grid: [[String]] = rows.map { tr in
                tr.children.filter { $0.tag == "td" || $0.tag == "th" }.map {
                    collapse($0.children.map(inline).joined()).replacingOccurrences(of: "|", with: "\\|")
                }
            }.filter { !$0.isEmpty }
            guard let header = grid.first else { return "" }
            grid.removeFirst()
            let width = header.count
            var out = "\n\n| " + header.joined(separator: " | ") + " |\n"
            out += "| " + Array(repeating: "---", count: width).joined(separator: " | ") + " |\n"
            for row in grid {
                var cells = row
                while cells.count < width { cells.append("") }
                out += "| " + cells.prefix(width).joined(separator: " | ") + " |\n"
            }
            return out + "\n"
        }

        func preBlock(_ node: HTMLNode) -> String {
            let codeNode = node.first(tag: "code")
            let className = (codeNode?.classes ?? "") + " " + node.classes
            var lang = ""
            for part in className.split(separator: " ") {
                if part.hasPrefix("language-") { lang = String(part.dropFirst(9)); break }
                if part.hasPrefix("lang-") { lang = String(part.dropFirst(5)); break }
                if part == "mermaid" { lang = "mermaid"; break }
            }
            let text = (codeNode ?? node).textContent.trimmingCharacters(in: .newlines)
            return "\n\n```" + lang + "\n" + text + "\n```\n\n"
        }

        func imageLine(_ node: HTMLNode) -> String {
            var src = node.attrs["src"] ?? ""
            if HTMLToMarkdown.sanitizedURL(src) == nil {
                src = node.attrs["data-src"] ?? node.attrs["data-original"] ?? ""
            }
            if HTMLToMarkdown.sanitizedURL(src) == nil, let srcset = node.attrs["srcset"] {
                src = srcset.split(separator: ",").first.map {
                    String($0).trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: " ").first ?? ""
                } ?? ""
            }
            guard let safeSrc = HTMLToMarkdown.sanitizedURL(src) else { return "" }
            let alt = (node.attrs["alt"] ?? "").replacingOccurrences(of: "]", with: "").replacingOccurrences(of: "\n", with: " ")
            return "\n\n![\(alt)](\(resolve(safeSrc)))\n\n"
        }

        func mathText(_ node: HTMLNode) -> String? {
            let cls = node.classes
            guard cls.contains("katex") || cls.contains("math") else { return nil }
            if let ann = node.descendants(where: { $0.tag == "annotation" && ($0.attrs["encoding"] ?? "").contains("tex") }).first {
                let tex = ann.textContent.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !tex.isEmpty else { return nil }
                return cls.contains("display") ? "\n\n$$\n" + tex + "\n$$\n\n" : "$" + tex + "$"
            }
            return nil
        }

        func inline(_ node: HTMLNode) -> String {
            if node.isText { return escape(node.text) }
            if HTMLToMarkdown.skippedTags.contains(node.tag) { return "" }
            if let math = mathText(node) { return math }
            let inner = { node.children.map(inline).joined() }
            switch node.tag {
            case "br": return "\n"
            case "strong", "b":
                let t = inner()
                return t.trimmingCharacters(in: .whitespaces).isEmpty ? t : wrap(t, "**")
            case "em", "i", "cite":
                let t = inner()
                return t.trimmingCharacters(in: .whitespaces).isEmpty ? t : wrap(t, "*")
            case "del", "s", "strike":
                let t = inner()
                return t.trimmingCharacters(in: .whitespaces).isEmpty ? t : wrap(t, "~~")
            case "code", "kbd", "samp", "tt":
                let t = node.textContent.replacingOccurrences(of: "`", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? "" : "`" + t + "`"
            case "a":
                let text = inner()
                guard let rawHref = node.attrs["href"],
                      let safeHref = HTMLToMarkdown.sanitizedURL(rawHref),
                      !safeHref.hasPrefix("#") else { return text }
                let label = collapse(text)
                return label.isEmpty ? "" : "[" + label.replacingOccurrences(of: "]", with: "\\]") + "](" + resolve(safeHref).replacingOccurrences(of: ")", with: "%29") + ")"
            case "img": return imageLine(node)
            default:
                return HTMLToMarkdown.blockTags.contains(node.tag) ? "\n" + inner() + "\n" : inner()
            }
        }

        func wrap(_ t: String, _ mark: String) -> String {
            let lead = t.prefix(while: { $0 == " " })
            let trail = String(t.reversed().prefix(while: { $0 == " " }))
            return String(lead) + mark + t.trimmingCharacters(in: .whitespaces) + mark + trail
        }

        func collapse(_ s: String) -> String {
            var out = ""
            out.reserveCapacity(s.count)
            var lastSpace = false
            for ch in s {
                if ch == "\u{00A0}" || ch.isWhitespace {
                    if !lastSpace { out.append(" ") }
                    lastSpace = true
                } else {
                    out.append(ch)
                    lastSpace = false
                }
            }
            return out.trimmingCharacters(in: .whitespaces)
        }
    }
}
