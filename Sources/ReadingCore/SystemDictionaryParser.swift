import Foundation

public struct ParsedSystemDictionaryEntry: Hashable, Sendable {
    public let definitions: [DictionaryDefinition]
    public let examples: [DictionaryExample]

    public init(definitions: [DictionaryDefinition], examples: [DictionaryExample] = []) {
        self.definitions = definitions
        self.examples = examples
    }
}

/// Pure-Swift structured parser for macOS built-in system dictionary output with precompiled static regexes.
public enum SystemDictionaryParser {
    private static let twTerms: [(String, String)] = [
        ("軟件", "軟體"), ("硬件", "硬體"), ("內存", "記憶體"), ("網絡", "網路"),
        ("默認", "預設"), ("信息", "資訊"), ("程序", "程式"), ("界面", "介面"),
        ("用戶", "使用者"), ("適配器", "轉接器"), ("視頻", "影片"),
        ("音頻", "音訊"), ("文件", "檔案"), ("服務器", "伺服器"), ("支持", "支援"),
        ("通過", "透過"), ("質量", "品質"), ("打印", "列印"), ("鏈接", "連結"),
    ]

    private static let posTokenRegexes: [(regex: NSRegularExpression, pos: String)] = {
        let shortSpecs: [(String, String)] = [
            (#"vt\.,\s*vi\.|vi\.,\s*vt\.|v\.t\.|v\.i\.|vt\.|vi\.|v\.|及物動詞|不及物動詞|動詞"#, "動"),
            (#"n\.|名詞"#, "名"), (#"adj\.|a\.|形容詞"#, "形"), (#"adv\.|ad\.|副詞"#, "副"),
            (#"prep\.|介系詞|介詞"#, "介"), (#"conj\.|連接詞|連詞"#, "連"), (#"pron\.|代名詞|代詞"#, "代"),
            (#"interj\.|int\.|感嘆詞|嘆詞"#, "感"), (#"phr\."#, "片")
        ]
        let fullSpecs: [(String, String)] = [
            (#"phrasal\s+verb|verb"#, "動"), ("noun", "名"), ("adjective", "形"), ("adverb", "副"),
            ("preposition", "介"), ("conjunction", "連"), ("pronoun", "代"), ("exclamation", "感"), (#"idiom|phrase"#, "片")
        ]
        let shortList = shortSpecs.compactMap { body, pos -> (NSRegularExpression, String)? in
            (try? NSRegularExpression(pattern: #"(?:^|[\s。；;）)])(?:\#(body))(?=\s|[\(（\[［\d])"#, options: [.caseInsensitive])).map { ($0, pos) }
        }
        let fullList = fullSpecs.compactMap { body, pos -> (NSRegularExpression, String)? in
            (try? NSRegularExpression(pattern: #"(?:^|[\n。！？；;])\s*(?:\#(body))(?=\s+(?:\d|[\u4e00-\u9fff\[［\(（]))"#, options: [.caseInsensitive])).map { ($0, pos) }
        }
        return shortList + fullList
    }()

    private static let noiseMarkerRegexes: [NSRegularExpression] = [
        #"同義參見"#,
        #"同義\s*(?:a\.|n\.|v\.|vt\.|vi\.|ad\.|adj\.|adv\.)"#,
        #"反義\s*(?:a\.|n\.|v\.|vt\.|vi\.|ad\.|adj\.|adv\.)"#,
        #"(?:^|\s)衍生\s+(?:a\.|n\.|v\.|vt\.|vi\.|ad\.|adj\.|adv\.)"#,
        #"(?:^|\s)(?:片語|短語|慣用語)\s+[A-Za-z]"#,
        #"(?:^|\s)(?:PHRASES|DERIVATIVES|ORIGIN|WORD ORIGIN)\b"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    private static let ipaPipeRegex = try! NSRegularExpression(pattern: #"\|\s*(?:美|英|US|UK|DJ|KK)?[^|\n]{1,60}\|"#)
    private static let ipaSlashRegex = try! NSRegularExpression(pattern: #"/[^/\n]{1,50}/"#)
    private static let horizSpaceRegex = try! NSRegularExpression(pattern: #"[ \t]{2,}"#)
    private static let inflectionNoteRegex = try! NSRegularExpression(pattern: #"\(\s*(?:past|pp|present|plural|comparative|superlative|→)[^()]{0,120}\)"#, options: [.caseInsensitive])
    private static let zhInflectionRegex = try! NSRegularExpression(pattern: #"[A-Za-z]+的動詞(?:現在分詞|過去式|過去分詞|第三人稱單數|動名詞)[^\n▸\d]{0,30}"#)
    private static let grammarBracketRegex = try! NSRegularExpression(pattern: #"[［\[][^］\]]{1,120}[］\]]"#)
    private static let numberedSenseRegex = try! NSRegularExpression(pattern: #"(?:^|\s)(\d{1,2})\.?\s+(?=[\u4e00-\u9fff（(\[［])"#)
    private static let leadingNumberRegex = try! NSRegularExpression(pattern: #"^\d{1,2}[\.\s]+"#)
    private static let multiSpaceRegex = try! NSRegularExpression(pattern: #"\s{2,}"#)
    private static let exampleBulletSet = CharacterSet(charactersIn: "▸•▪")
    private static let sentenceEndSet = CharacterSet(charactersIn: "。！？\n")
    private static let glossTrimSet = CharacterSet(charactersIn: " ；;，,。.")
    private static let semicolonSet = CharacterSet(charactersIn: "；;")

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
                    if !examples.contains(where: { $0.en == ex.en }) { examples.append(ex) }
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
        var out = text.applyingTransform(StringTransform(rawValue: "Hans-Hant"), reverse: false) ?? text
        for (src, dst) in twTerms where out.contains(src) {
            out = out.replacingOccurrences(of: src, with: dst)
        }
        return out
    }

    private static func stripLeadingHeadwordAndIPA(_ text: String, headword: String) -> String {
        var s = text
        let hw = headword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hw.isEmpty {
            var idx = s.startIndex
            while idx < s.endIndex && s[idx].isWhitespace {
                idx = s.index(after: idx)
            }
            let remaining = s[idx...]
            if remaining.count >= hw.count {
                let endHW = remaining.index(remaining.startIndex, offsetBy: hw.count)
                if remaining[..<endHW].compare(hw, options: [.caseInsensitive]) == .orderedSame {
                    var after = endHW
                    while after < remaining.endIndex && remaining[after].isASCII && remaining[after].isNumber {
                        after = remaining.index(after: after)
                    }
                    if after == remaining.endIndex || remaining[after].isWhitespace || remaining[after] == "|" || remaining[after] == "/" {
                        s = String(remaining[after...])
                    }
                }
            }
        }
        s = replace(ipaPipeRegex, in: s, with: " ")
        s = replace(ipaSlashRegex, in: s, with: " ")
        s = replace(horizSpaceRegex, in: s, with: " ")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func truncateTrailingNoiseSections(_ text: String) -> String {
        let nsText = text as NSString
        var cutOffset = nsText.length
        let fullRange = NSRange(location: 0, length: nsText.length)
        for regex in noiseMarkerRegexes {
            if let match = regex.firstMatch(in: text, range: fullRange) {
                cutOffset = min(cutOffset, match.range.location)
            }
        }
        return cutOffset < nsText.length ? nsText.substring(to: cutOffset) : text
    }

    private static func splitByPOS(_ text: String) -> [(pos: String, body: String)] {
        struct Hit { let matchStart: Int; let contentStart: Int; let pos: String }
        var hits: [Hit] = []
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        for (regex, pos) in posTokenRegexes {
            for match in regex.matches(in: text, range: fullRange) {
                hits.append(Hit(matchStart: match.range.location, contentStart: match.range.location + match.range.length, pos: pos))
            }
        }
        guard !hits.isEmpty else { return [] }
        hits.sort { $0.matchStart != $1.matchStart ? $0.matchStart < $1.matchStart : $0.contentStart > $1.contentStart }

        var filtered: [Hit] = []
        for hit in hits {
            if let last = filtered.last, hit.matchStart < last.contentStart { continue }
            filtered.append(hit)
        }
        var result: [(pos: String, body: String)] = []
        for (idx, hit) in filtered.enumerated() {
            let end = (idx + 1 < filtered.count) ? filtered[idx + 1].matchStart : nsText.length
            guard end > hit.contentStart else { continue }
            let slice = nsText.substring(with: NSRange(location: hit.contentStart, length: end - hit.contentStart))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty { result.append((hit.pos, slice)) }
        }
        return result
    }

    private static func extractGlossesAndExamples(from rawSection: String) -> ([String], [DictionaryExample]) {
        var text = replace(inflectionNoteRegex, in: rawSection, with: " ")
        text = replace(zhInflectionRegex, in: text, with: " ")
        text = replace(grammarBracketRegex, in: text, with: " ")

        var examples: [DictionaryExample] = []
        var glossSegments: [String] = []
        for chunk in splitNumberedSenses(text) {
            let parts = chunk.components(separatedBy: exampleBulletSet)
            if let glossPart = parts.first {
                let cleaned = cleanGlossFragment(glossPart)
                if !cleaned.isEmpty, containsChinese(cleaned), !glossSegments.contains(cleaned) {
                    glossSegments.append(cleaned)
                }
            }
            for exPart in parts.dropFirst() {
                if let ex = parseExampleChunk(exPart) { examples.append(ex) }
            }
        }
        return (glossSegments, examples)
    }

    private static func splitNumberedSenses(_ text: String) -> [String] {
        let nsText = text as NSString
        let rawMatches = numberedSenseRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var matches: [NSTextCheckingResult] = []
        for m in rawMatches {
            let numLoc = m.range(at: 1).location
            if numLoc > 0 {
                let before = nsText.substring(to: numLoc)
                let lastBullet = before.rangeOfCharacter(from: exampleBulletSet, options: .backwards)?.lowerBound
                let lastEnd = before.rangeOfCharacter(from: sentenceEndSet, options: .backwards)?.lowerBound
                if let b = lastBullet, (lastEnd == nil || b > lastEnd!) { continue }
            }
            matches.append(m)
        }
        guard !matches.isEmpty else { return [text] }

        var chunks: [String] = []
        let firstNumLoc = matches[0].range(at: 1).location
        if firstNumLoc > 0 {
            let prefix = nsText.substring(to: firstNumLoc).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty { chunks.append(prefix) }
        }
        for (i, m) in matches.enumerated() {
            let start = m.range.location + m.range.length
            let end = (i + 1 < matches.count) ? matches[i + 1].range(at: 1).location : nsText.length
            if end > start {
                let slice = nsText.substring(with: NSRange(location: start, length: end - start)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !slice.isEmpty { chunks.append(slice) }
            }
        }
        return chunks
    }

    private static func cleanGlossFragment(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\n", with: "；").trimmingCharacters(in: .whitespacesAndNewlines)
        s = replace(leadingNumberRegex, in: s, with: "")
        s = replace(multiSpaceRegex, in: s, with: " ")
        s = s.trimmingCharacters(in: glossTrimSet)
        var deduped: [String] = []
        for p in s.components(separatedBy: semicolonSet).map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !p.isEmpty {
            if !deduped.contains(p) { deduped.append(p) }
        }
        return deduped.joined(separator: "；")
    }

    private static func parseExampleChunk(_ raw: String) -> DictionaryExample? {
        let trimmed = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let firstCJK = trimmed.unicodeScalars.firstIndex(where: isCJK) {
            let enPart = String(trimmed[..<firstCJK]).trimmingCharacters(in: .whitespacesAndNewlines)
            let zhPart = String(trimmed[firstCJK...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !enPart.isEmpty else { return nil }
            return DictionaryExample(en: enPart, zh: zhPart)
        }
        return DictionaryExample(en: trimmed, zh: "")
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with replacement: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }
}
