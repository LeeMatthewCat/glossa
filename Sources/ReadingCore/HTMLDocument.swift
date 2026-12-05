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
        for c in children {
            if predicate(c) { out.append(c) }
            out.append(contentsOf: c.descendants(where: predicate))
        }
        return out
    }

    func first(tag name: String) -> HTMLNode? {
        descendants(where: { $0.tag == name }).first
    }

    var textContent: String {
        isText ? text : children.map(\.textContent).joined()
    }
}

public enum HTMLParser {
    private static let voidTags: Set<String> = ["br", "img", "hr", "input", "meta", "link", "source", "area", "base", "col", "embed", "wbr", "track", "param"]
    private static let rawTextTags: Set<String> = ["script", "style", "noscript", "template", "iframe", "svg", "head"]

    public static func parse(_ html: String) -> HTMLNode {
        let root = HTMLNode(tag: "#root")
        var stack: [HTMLNode] = [root]
        let chars = Array(html)
        let n = chars.count
        var i = 0
        var textBuf = ""

        func flushText() {
            if !textBuf.isEmpty {
                let node = HTMLNode(tag: "", text: decodeEntities(textBuf))
                node.parent = stack.last
                stack.last?.children.append(node)
                textBuf = ""
            }
        }

        func hasPrefix(_ s: String, at idx: Int, caseInsensitive: Bool = true) -> Bool {
            let p = Array(s)
            guard idx + p.count <= n else { return false }
            for k in 0..<p.count {
                let a = chars[idx + k], b = p[k]
                if caseInsensitive ? (String(a).lowercased() != String(b).lowercased()) : (a != b) { return false }
            }
            return true
        }

        while i < n {
            let c = chars[i]
            if c != "<" { textBuf.append(c); i += 1; continue }

            if hasPrefix("<!--", at: i) {
                flushText()
                var j = i + 4
                while j < n, !hasPrefix("-->", at: j) { j += 1 }
                i = min(n, j + 3)
                continue
            }
            if i + 1 < n, chars[i + 1] == "!" || chars[i + 1] == "?" {
                flushText()
                while i < n, chars[i] != ">" { i += 1 }
                i += 1
                continue
            }

            // Closing tag
            if i + 1 < n, chars[i + 1] == "/" {
                var j = i + 2
                var name = ""
                while j < n, chars[j] != ">", !chars[j].isWhitespace { name.append(chars[j]); j += 1 }
                while j < n, chars[j] != ">" { j += 1 }
                flushText()
                name = name.lowercased()
                if let idx = stack.lastIndex(where: { $0.tag == name }), idx > 0 {
                    stack.removeSubrange(idx...)
                }
                i = j + 1
                continue
            }

            // Opening tag
            guard i + 1 < n, chars[i + 1].isLetter else { textBuf.append(c); i += 1; continue }
            var j = i + 1
            var name = ""
            while j < n, !chars[j].isWhitespace, chars[j] != ">", chars[j] != "/" { name.append(chars[j]); j += 1 }
            name = name.lowercased()
            var attrs: [String: String] = [:]
            var selfClosing = false
            while j < n, chars[j] != ">" {
                if chars[j].isWhitespace { j += 1; continue }
                if chars[j] == "/" { selfClosing = true; j += 1; continue }
                selfClosing = false
                var key = ""
                while j < n, !chars[j].isWhitespace, chars[j] != "=", chars[j] != ">", chars[j] != "/" { key.append(chars[j]); j += 1 }
                var value = ""
                while j < n, chars[j].isWhitespace { j += 1 }
                if j < n, chars[j] == "=" {
                    j += 1
                    while j < n, chars[j].isWhitespace { j += 1 }
                    if j < n, chars[j] == "\"" || chars[j] == "'" {
                        let q = chars[j]
                        j += 1
                        while j < n, chars[j] != q { value.append(chars[j]); j += 1 }
                        j += 1
                    } else {
                        while j < n, !chars[j].isWhitespace, chars[j] != ">" { value.append(chars[j]); j += 1 }
                    }
                }
                if !key.isEmpty { attrs[key.lowercased()] = decodeEntities(value) }
            }
            j += 1
            flushText()

            if rawTextTags.contains(name), !selfClosing {
                // Skip everything up to the matching close tag.
                var k = j
                while k < n, !hasPrefix("</" + name, at: k) { k += 1 }
                while k < n, chars[k] != ">" { k += 1 }
                i = k + 1
                continue
            }

            // Implicit closes
            if name == "p", stack.last?.tag == "p" { stack.removeLast() }
            if name == "li", let idx = stack.lastIndex(where: { $0.tag == "li" || $0.tag == "ul" || $0.tag == "ol" }), stack[idx].tag == "li" {
                stack.removeSubrange(idx...)
            }

            let node = HTMLNode(tag: name, attrs: attrs)
            node.parent = stack.last
            stack.last?.children.append(node)
            if !voidTags.contains(name), !selfClosing { stack.append(node) }
            i = j
        }
        flushText()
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
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            if chars[i] == "&", let semi = chars[i...].prefix(12).firstIndex(of: ";") {
                let body = String(chars[(i + 1)..<semi])
                if body.hasPrefix("#") {
                    let numeric = body.dropFirst()
                    let value: UInt32?
                    if numeric.hasPrefix("x") || numeric.hasPrefix("X") {
                        value = UInt32(numeric.dropFirst(), radix: 16)
                    } else {
                        value = UInt32(numeric)
                    }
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
        let emitter = Emitter(baseURL: baseURL)
        let raw = emitter.block(root)
        return normalize(raw)
    }

    static func normalize(_ s: String) -> String {
        var lines = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t")) }
        var out: [String] = []
        var blank = 0
        var inFence = false
        for l in lines {
            if l.hasPrefix("```") { inFence.toggle() }
            if l.isEmpty && !inFence {
                blank += 1
                if blank <= 1 { out.append(l) }
            } else {
                blank = 0
                out.append(l)
            }
        }
        lines = out
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let blockTags: Set<String> = [
        "p", "div", "section", "article", "main", "header", "footer", "aside", "nav", "figure", "figcaption",
        "ul", "ol", "li", "blockquote", "pre", "table", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "hr",
        "body", "html", "dl", "dt", "dd", "details", "summary", "form", "fieldset"
    ]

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
            for ch in s {
                if "\\`*_~$".contains(ch) { out.append("\\") }
                out.append(ch)
            }
            return out
        }

        /// Renders block-level content: children wrapped so that every block is separated by a blank line.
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
                if child.isText || !HTMLToMarkdown.blockTags.contains(child.tag) {
                    if child.tag == "img" {
                        flushInline()
                        out += imageLine(child)
                    } else if child.tag == "span" || child.tag == "div", let math = mathText(child) {
                        if math.hasPrefix("\n\n$$") {
                            flushInline()
                            out += math
                        } else {
                            inlineBuf += math
                        }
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
            case "hr":
                return "\n\n---\n\n"
            case "pre":
                return preBlock(node)
            case "blockquote":
                let inner = HTMLToMarkdown.normalize(block(node))
                guard !inner.isEmpty else { return "" }
                let quoted = inner.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")
                return "\n\n" + quoted + "\n\n"
            case "ul", "ol":
                return list(node, ordered: node.tag == "ol")
            case "table":
                return table(node)
            case "figure", "div", "section", "article", "main", "body", "html", "header", "footer", "aside", "nav", "form", "details", "summary", "dl", "dt", "dd", "fieldset", "figcaption":
                if node.tag == "div", let math = mathText(node) { return math }
                return block(node)
            default: // p, li outside list, etc.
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
            let text = (codeNode ?? node).textContent.trimmingCharacters(in: CharacterSet.newlines)
            return "\n\n```" + lang + "\n" + text + "\n```\n\n"
        }

        func imageLine(_ node: HTMLNode) -> String {
            var src = node.attrs["src"] ?? ""
            if src.isEmpty || src.hasPrefix("data:") {
                src = node.attrs["data-src"] ?? node.attrs["data-original"] ?? ""
            }
            if src.isEmpty, let srcset = node.attrs["srcset"] {
                src = srcset.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "" } ?? ""
            }
            guard !src.isEmpty, !src.hasPrefix("data:") else { return "" }
            let alt = (node.attrs["alt"] ?? "").replacingOccurrences(of: "]", with: "").replacingOccurrences(of: "\n", with: " ")
            return "\n\n![\(alt)](\(resolve(src)))\n\n"
        }

        /// KaTeX / MathJax output carries the original TeX in an annotation element.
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
                guard let href = node.attrs["href"], !href.hasPrefix("#"), !href.lowercased().hasPrefix("javascript:") else { return text }
                let label = collapse(text)
                if label.isEmpty { return "" }
                return "[" + label.replacingOccurrences(of: "]", with: "\\]") + "](" + resolve(href).replacingOccurrences(of: ")", with: "%29") + ")"
            case "img":
                return imageLine(node)
            case "sup", "sub", "span", "small", "mark", "u", "abbr", "time", "label", "font", "bdi", "bdo", "q", "var", "dfn":
                return inner()
            default:
                if HTMLToMarkdown.blockTags.contains(node.tag) { return "\n" + inner() + "\n" }
                return inner()
            }
        }

        func wrap(_ t: String, _ mark: String) -> String {
            let lead = t.prefix(while: { $0 == " " })
            let trail = String(t.reversed().prefix(while: { $0 == " " }))
            return String(lead) + mark + t.trimmingCharacters(in: .whitespaces) + mark + trail
        }

        func collapse(_ s: String) -> String {
            var out = ""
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
