import Foundation

public struct ParsedSystemDictionaryEntry: Hashable, Sendable {
    public let definitions: [DictionaryDefinition]
    public let examples: [DictionaryExample]

    public init(definitions: [DictionaryDefinition], examples: [DictionaryExample] = []) {
        self.definitions = definitions
        self.examples = examples
    }
}

/// Pure-Swift structured parser for macOS built-in system dictionary output
/// (supports Traditional Chinese Yahoo!/譯典通, Simplified Oxford Bilingual converted to TW Traditional,
/// and simple plain-text Chinese glosses; safely returns `nil` for pure English or unrecognized formats).
public enum SystemDictionaryParser {
    private static let twTerms: [(String, String)] = [
        ("軟件", "軟體"), ("硬件", "硬體"), ("內存", "記憶體"), ("網絡", "網路"),
        ("默認", "預設"), ("信息", "資訊"), ("程序", "程式"), ("界面", "介面"),
        ("用戶", "使用者"), ("適配器", "轉接器"), ("視頻", "影片"),
        ("音頻", "音訊"), ("文件", "檔案"), ("服務器", "伺服器"), ("支持", "支援"),
        ("通過", "透過"), ("質量", "品質"), ("打印", "列印"), ("鏈接", "連結"),
    ]

    private static let posTokenMap: [(pattern: String, pos: String)] = [
        (#"(?:^|[\s。；;）)])(?:vt\.,\s*vi\.|vi\.,\s*vt\.|v\.t\.|v\.i\.|vt\.|vi\.|v\.|及物動詞|不及物動詞|動詞)(?=\s|[\(（\[［\d])"#, "動"),
        (#"(?:^|[\s。；;）)])(?:n\.|名詞)(?=\s|[\(（\[［\d])"#, "名"),
        (#"(?:^|[\s。；;）)])(?:adj\.|a\.|形容詞)(?=\s|[\(（\[［\d])"#, "形"),
        (#"(?:^|[\s。；;）)])(?:adv\.|ad\.|副詞)(?=\s|[\(（\[［\d])"#, "副"),
        (#"(?:^|[\s。；;）)])(?:prep\.|介系詞|介詞)(?=\s|[\(（\[［\d])"#, "介"),
        (#"(?:^|[\s。；;）)])(?:conj\.|連接詞|連詞)(?=\s|[\(（\[［\d])"#, "連"),
        (#"(?:^|[\s。；;）)])(?:pron\.|代名詞|代詞)(?=\s|[\(（\[［\d])"#, "代"),
        (#"(?:^|[\s。；;）)])(?:interj\.|int\.|感嘆詞|嘆詞)(?=\s|[\(（\[［\d])"#, "感"),
        (#"(?:^|[\s。；;）)])(?:phr\.)(?=\s|[\(（\[［\d])"#, "片"),
        // Full-word Oxford POS labels must appear at line/clause boundary AND precede a sense number or CJK/bracket
        (#"(?:^|[\n。！？；;])\s*(?:phrasal\s+verb|verb)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "動"),
        (#"(?:^|[\n。！？；;])\s*(?:noun)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "名"),
        (#"(?:^|[\n。！？；;])\s*(?:adjective)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "形"),
        (#"(?:^|[\n。！？；;])\s*(?:adverb)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "副"),
        (#"(?:^|[\n。！？；;])\s*(?:preposition)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "介"),
        (#"(?:^|[\n。！？；;])\s*(?:conjunction)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "連"),
        (#"(?:^|[\n。！？；;])\s*(?:pronoun)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "代"),
        (#"(?:^|[\n。！？；;])\s*(?:exclamation)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "感"),
        (#"(?:^|[\n。！？；;])\s*(?:idiom|phrase)(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, "片"),
    ]

    /// Parses raw system dictionary text into POS-aligned Traditional Chinese definitions and examples.
    /// Returns `nil` when the output has no Chinese (e.g. pure English dictionary) or cannot be cleanly structured.
    public static func parse(raw: String, headword: String) -> ParsedSystemDictionaryEntry? {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, containsChinese(normalized) else { return nil }

        var body = convertToTaiwanTraditional(normalized)
        body = stripLeadingHeadwordAndIPA(body, headword: headword)
        body = truncateTrailingNoiseSections(body)
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, containsChinese(body) else { return nil }

        let sections = splitByPOS(body)
        var defsByPos: [(pos: String, glosses: [String])] = []
        var posIndex: [String: Int] = [:]
        var examples: [DictionaryExample] = []

        if !sections.isEmpty {
            for section in sections {
                let (glosses, sectionExamples) = extractGlossesAndExamples(from: section.body)
                for ex in sectionExamples where examples.count < 3 {
                    if !examples.contains(where: { $0.en == ex.en }) {
                        examples.append(ex)
                    }
                }
                guard !glosses.isEmpty else { continue }
                if let idx = posIndex[section.pos] {
                    for g in glosses where !defsByPos[idx].glosses.contains(g) && defsByPos[idx].glosses.count < 4 {
                        defsByPos[idx].glosses.append(g)
                    }
                } else {
                    posIndex[section.pos] = defsByPos.count
                    defsByPos.append((section.pos, Array(glosses.prefix(4))))
                }
            }
        } else {
            // No explicit POS header (e.g. phrasal verbs like "take in" or plain Chinese fallback)
            let (glosses, sectionExamples) = extractGlossesAndExamples(from: body)
            examples = Array(sectionExamples.prefix(3))
            if !glosses.isEmpty {
                let defaultPos = headword.trimmingCharacters(in: .whitespacesAndNewlines).contains(" ") ? "片" : ""
                defsByPos.append((defaultPos, Array(glosses.prefix(4))))
            }
        }

        let definitions = defsByPos.compactMap { item -> DictionaryDefinition? in
            let zh = item.glosses.joined(separator: "；")
            guard !zh.isEmpty, containsChinese(zh) else { return nil }
            return DictionaryDefinition(pos: item.pos, zh: zh, en: "")
        }

        guard !definitions.isEmpty else { return nil }
        return ParsedSystemDictionaryEntry(definitions: definitions, examples: examples)
    }

    private static func isCJK(_ scalar: UnicodeScalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }

    public static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isCJK)
    }

    public static func convertToTaiwanTraditional(_ text: String) -> String {
        let converted = text.applyingTransform(StringTransform(rawValue: "Hans-Hant"), reverse: false) ?? text
        var out = converted
        for (src, dst) in twTerms where out.contains(src) {
            out = out.replacingOccurrences(of: src, with: dst)
        }
        return out
    }

    private static func stripLeadingHeadwordAndIPA(_ text: String, headword: String) -> String {
        var s = text
        let hw = headword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hw.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: hw)
            s = replaceRegex(#"^\s*"# + escaped + #"\d*(?=\s|\||/|$)"#, in: s, with: "", caseInsensitive: true)
        }
        // Remove all US/UK IPA pipe blocks `| 美 ... |`, `| 英 ... |`, `| ... |`
        s = replaceRegex(#"\|\s*(?:美|英|US|UK|DJ|KK)?[^|\n]{1,60}\|"#, in: s, with: " ")
        // Remove slash IPA blocks `/ˈ.../`
        s = replaceRegex(#"/[^/\n]{1,50}/"#, in: s, with: " ")
        // Collapse excessive horizontal spaces while preserving newlines
        s = replaceRegex(#"[ \t]{2,}"#, in: s, with: " ")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func truncateTrailingNoiseSections(_ text: String) -> String {
        let markers = [
            #"同義參見"#,
            #"同義\s*(?:a\.|n\.|v\.|vt\.|vi\.|ad\.|adj\.|adv\.)"#,
            #"反義\s*(?:a\.|n\.|v\.|vt\.|vi\.|ad\.|adj\.|adv\.)"#,
            #"(?:^|\s)衍生\s+(?:a\.|n\.|v\.|vt\.|vi\.|ad\.|adj\.|adv\.)"#,
            #"(?:^|\s)(?:片語|短語|慣用語)\s+[A-Za-z]"#,
            #"(?:^|\s)(?:PHRASES|DERIVATIVES|ORIGIN|WORD ORIGIN)\b"#,
        ]
        let nsText = text as NSString
        var cutOffset = nsText.length
        let fullRange = NSRange(location: 0, length: nsText.length)
        for pattern in markers {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []),
               let match = regex.firstMatch(in: text, options: [], range: fullRange) {
                cutOffset = min(cutOffset, match.range.location)
            }
        }
        if cutOffset < nsText.length {
            return nsText.substring(to: cutOffset)
        }
        return text
    }

    private static func splitByPOS(_ text: String) -> [(pos: String, body: String)] {
        struct Hit {
            let matchStart: Int
            let contentStart: Int
            let pos: String
        }
        var hits: [Hit] = []
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        for (pattern, pos) in posTokenMap {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for match in regex.matches(in: text, options: [], range: fullRange) {
                hits.append(Hit(
                    matchStart: match.range.location,
                    contentStart: match.range.location + match.range.length,
                    pos: pos
                ))
            }
        }

        guard !hits.isEmpty else { return [] }
        hits.sort { lhs, rhs in
            if lhs.matchStart != rhs.matchStart { return lhs.matchStart < rhs.matchStart }
            return lhs.contentStart > rhs.contentStart
        }
        // Deduplicate overlapping POS matches
        var filtered: [Hit] = []
        for hit in hits {
            if let last = filtered.last, hit.matchStart < last.contentStart {
                continue
            }
            filtered.append(hit)
        }

        var result: [(pos: String, body: String)] = []
        for (idx, hit) in filtered.enumerated() {
            let end = (idx + 1 < filtered.count) ? filtered[idx + 1].matchStart : nsText.length
            guard end > hit.contentStart else { continue }
            let slice = nsText.substring(with: NSRange(location: hit.contentStart, length: end - hit.contentStart))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty {
                result.append((hit.pos, slice))
            }
        }
        return result
    }

    private static func extractGlossesAndExamples(from rawSection: String) -> ([String], [DictionaryExample]) {
        var text = rawSection
        // Remove inflection notes like `(past adapted, pp adapted, present adapting)` and `(→ think)`
        text = replaceRegex(#"\(\s*(?:past|pp|present|plural|comparative|superlative|→)[^()]{0,120}\)"#, in: text, with: " ", caseInsensitive: true)
        // Remove Chinese inflection trailing notes like `think的動詞現在分詞、動名詞`
        text = replaceRegex(#"[A-Za-z]+的動詞(?:現在分詞|過去式|過去分詞|第三人稱單數|動名詞)[^\n▸\d]{0,30}"#, in: text, with: " ")
        // Remove verbose grammar bracket blocks `［...］` and `[...]`
        text = replaceRegex(#"[［\[][^］\]]{1,120}[］\]]"#, in: text, with: " ")

        var examples: [DictionaryExample] = []
        var glossSegments: [String] = []

        // Split on numbered senses (`1 ... 2 ...`) first, then peel off `▸` examples inside each sense
        let numberedChunks = splitNumberedSenses(text)
        for chunk in numberedChunks {
            let parts = chunk.components(separatedBy: CharacterSet(charactersIn: "▸•▪"))
            if let glossPart = parts.first {
                let cleaned = cleanGlossFragment(glossPart)
                if !cleaned.isEmpty, containsChinese(cleaned), !glossSegments.contains(cleaned) {
                    glossSegments.append(cleaned)
                }
            }
            for exPart in parts.dropFirst() {
                if let ex = parseExampleChunk(exPart) {
                    examples.append(ex)
                }
            }
        }

        return (glossSegments, examples)
    }

    private static func splitNumberedSenses(_ text: String) -> [String] {
        // Match numbered senses (`1 ...`, `2. ...`) while ignoring numbers inside `▸` examples
        // (inside an example, a new sense only starts after sentence-ending punctuation `。！？\n`).
        guard let regex = try? NSRegularExpression(
            pattern: #"(?:^|\s)(\d{1,2})\.?\s+(?=[\u4e00-\u9fff（(\[［])"#,
            options: []
        ) else {
            return [text]
        }
        let nsText = text as NSString
        let rawMatches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        var matches: [NSTextCheckingResult] = []
        for m in rawMatches {
            let numLoc = m.range(at: 1).location
            if numLoc > 0 {
                let before = nsText.substring(to: numLoc)
                // If an example bullet appeared more recently than sentence-ending punctuation, we're mid-example
                let lastBullet = before.rangeOfCharacter(from: CharacterSet(charactersIn: "▸•▪"), options: .backwards)?.lowerBound
                let lastEnd = before.rangeOfCharacter(from: CharacterSet(charactersIn: "。！？\n"), options: .backwards)?.lowerBound
                if let b = lastBullet, (lastEnd == nil || b > lastEnd!) {
                    continue
                }
            }
            matches.append(m)
        }
        guard !matches.isEmpty else { return [text] }

        var chunks: [String] = []
        let firstNumRange = matches[0].range(at: 1)
        if firstNumRange.location > 0 {
            let prefix = nsText.substring(to: firstNumRange.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty { chunks.append(prefix) }
        }
        for (i, m) in matches.enumerated() {
            let start = m.range.location + m.range.length
            let end = (i + 1 < matches.count) ? matches[i + 1].range(at: 1).location : nsText.length
            if end > start {
                let slice = nsText.substring(with: NSRange(location: start, length: end - start))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !slice.isEmpty { chunks.append(slice) }
            }
        }
        return chunks
    }

    private static func cleanGlossFragment(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "\n", with: "；")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading numbering like "1 " or "1."
        s = replaceRegex(#"^\d{1,2}[\.\s]+"#, in: s, with: "")
        // Collapse repeated spaces
        s = replaceRegex(#"\s{2,}"#, in: s, with: " ")
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " ；;，,。."))
        // Deduplicate semicolon-separated pieces
        let pieces = s.components(separatedBy: CharacterSet(charactersIn: "；;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var deduped: [String] = []
        for p in pieces where !deduped.contains(p) {
            deduped.append(p)
        }
        return deduped.joined(separator: "；")
    }

    private static func parseExampleChunk(_ raw: String) -> DictionaryExample? {
        let trimmed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Split English sentence and trailing Chinese translation at first CJK scalar
        if let firstCJK = trimmed.unicodeScalars.firstIndex(where: isCJK) {
            let enPart = String(trimmed[..<firstCJK]).trimmingCharacters(in: .whitespacesAndNewlines)
            let zhPart = String(trimmed[firstCJK...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !enPart.isEmpty else { return nil }
            return DictionaryExample(en: enPart, zh: zhPart)
        }
        return DictionaryExample(en: trimmed, zh: "")
    }

    private static func replaceRegex(
        _ pattern: String,
        in text: String,
        with replacement: String,
        caseInsensitive: Bool = false
    ) -> String {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: replacement)
    }
}
