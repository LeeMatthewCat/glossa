import Foundation
import ReadingCore

/// TTS 朗讀（Kokoro-82M）28 組英美聲線口音群組（對應 ADR-0009）。
public enum NeuralVoiceGroup: String, CaseIterable, Hashable, Sendable, Identifiable {
    case americanFemale
    case americanMale
    case britishFemale
    case britishMale

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .americanFemale: return "美式女聲"
        case .americanMale: return "美式男聲"
        case .britishFemale: return "英式女聲"
        case .britishMale: return "英式男聲"
        }
    }

    public var shortAccentLabel: String {
        switch self {
        case .americanFemale, .americanMale: return "美式"
        case .britishFemale, .britishMale: return "英式"
        }
    }

    public var isBritish: Bool {
        switch self {
        case .britishFemale, .britishMale: return true
        case .americanFemale, .americanMale: return false
        }
    }
}

/// 單一 TTS 朗讀聲線定義。
public struct NeuralVoiceDescriptor: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let group: NeuralVoiceGroup
    public let styleNote: String
    public let isDefault: Bool
    public let estimatedSizeBytes: Int64

    public init(
        id: String,
        displayName: String,
        group: NeuralVoiceGroup,
        styleNote: String,
        isDefault: Bool = false,
        estimatedSizeBytes: Int64 = 522_240
    ) {
        self.id = id
        self.displayName = displayName
        self.group = group
        self.styleNote = styleNote
        self.isDefault = isDefault
        self.estimatedSizeBytes = estimatedSizeBytes
    }
}

/// 完整 28 組 Kokoro-82M 英美聲線目錄（11 美式女聲、9 美式男聲、4 英式女聲、4 英式男聲）。
public enum NeuralVoiceCatalog {
    public static let defaultVoiceId = AppPreferences.defaultNeuralSpeechVoiceId

    public static let allVoices: [NeuralVoiceDescriptor] = [
        // 美式女聲 (11) — 預設 af_heart 置頂
        NeuralVoiceDescriptor(id: "af_heart", displayName: "Heart", group: .americanFemale, styleNote: "溫暖自然（推薦預設）", isDefault: true),
        NeuralVoiceDescriptor(id: "af_bella", displayName: "Bella", group: .americanFemale, styleNote: "清晰活潑"),
        NeuralVoiceDescriptor(id: "af_nicole", displayName: "Nicole", group: .americanFemale, styleNote: "柔和沉穩"),
        NeuralVoiceDescriptor(id: "af_nova", displayName: "Nova", group: .americanFemale, styleNote: "明亮俐落"),
        NeuralVoiceDescriptor(id: "af_sarah", displayName: "Sarah", group: .americanFemale, styleNote: "平衡知性"),
        NeuralVoiceDescriptor(id: "af_sky", displayName: "Sky", group: .americanFemale, styleNote: "輕快清亮"),
        NeuralVoiceDescriptor(id: "af_alloy", displayName: "Alloy", group: .americanFemale, styleNote: "中性俐落"),
        NeuralVoiceDescriptor(id: "af_aoede", displayName: "Aoede", group: .americanFemale, styleNote: "抒情溫潤"),
        NeuralVoiceDescriptor(id: "af_jessica", displayName: "Jessica", group: .americanFemale, styleNote: "親切口語"),
        NeuralVoiceDescriptor(id: "af_kore", displayName: "Kore", group: .americanFemale, styleNote: "沈著敘事"),
        NeuralVoiceDescriptor(id: "af_river", displayName: "River", group: .americanFemale, styleNote: "平靜流暢"),

        // 美式男聲 (9)
        NeuralVoiceDescriptor(id: "am_adam", displayName: "Adam", group: .americanMale, styleNote: "穩重播報"),
        NeuralVoiceDescriptor(id: "am_michael", displayName: "Michael", group: .americanMale, styleNote: "清晰敘事"),
        NeuralVoiceDescriptor(id: "am_echo", displayName: "Echo", group: .americanMale, styleNote: "自然對話"),
        NeuralVoiceDescriptor(id: "am_eric", displayName: "Eric", group: .americanMale, styleNote: "俐落明快"),
        NeuralVoiceDescriptor(id: "am_fenrir", displayName: "Fenrir", group: .americanMale, styleNote: "低沉有力"),
        NeuralVoiceDescriptor(id: "am_liam", displayName: "Liam", group: .americanMale, styleNote: "年輕自然"),
        NeuralVoiceDescriptor(id: "am_onyx", displayName: "Onyx", group: .americanMale, styleNote: "渾厚磁性"),
        NeuralVoiceDescriptor(id: "am_puck", displayName: "Puck", group: .americanMale, styleNote: "生動輕快"),
        NeuralVoiceDescriptor(id: "am_santa", displayName: "Santa", group: .americanMale, styleNote: "溫厚長者"),

        // 英式女聲 (4)
        NeuralVoiceDescriptor(id: "bf_emma", displayName: "Emma", group: .britishFemale, styleNote: "典雅標準英音"),
        NeuralVoiceDescriptor(id: "bf_alice", displayName: "Alice", group: .britishFemale, styleNote: "清新明朗英音"),
        NeuralVoiceDescriptor(id: "bf_isabella", displayName: "Isabella", group: .britishFemale, styleNote: "溫婉沉靜英音"),
        NeuralVoiceDescriptor(id: "bf_lily", displayName: "Lily", group: .britishFemale, styleNote: "柔和細膩英音"),

        // 英式男聲 (4)
        NeuralVoiceDescriptor(id: "bm_george", displayName: "George", group: .britishMale, styleNote: "沉穩紳士英音"),
        NeuralVoiceDescriptor(id: "bm_daniel", displayName: "Daniel", group: .britishMale, styleNote: "清晰新聞英音"),
        NeuralVoiceDescriptor(id: "bm_fable", displayName: "Fable", group: .britishMale, styleNote: "故事感敘述英音"),
        NeuralVoiceDescriptor(id: "bm_lewis", displayName: "Lewis", group: .britishMale, styleNote: "厚實深沉英音")
    ]

    public static func descriptor(for voiceId: String) -> NeuralVoiceDescriptor? {
        allVoices.first { $0.id == voiceId }
    }

    public static func isBritish(voiceId: String) -> Bool {
        voiceId.hasPrefix("bf_") || voiceId.hasPrefix("bm_")
    }

    public static func voices(in group: NeuralVoiceGroup?) -> [NeuralVoiceDescriptor] {
        guard let group else { return allVoices }
        return allVoices.filter { $0.group == group }
    }
}

/// 本機 TTS 朗讀基礎模型生命週期狀態機（對齊方案 B 與 Spec #120 / #123）。
public enum NeuralTTSModelState: Equatable, Sendable {
    public static let expectedDownloadBytes: Int64 = 425 * 1024 * 1024

    case notDownloaded
    case downloading(progress: Double, bytesReceived: Int64, bytesTotal: Int64)
    case compiling(progress: Double)
    case ready(diskSizeBytes: Int64)
    case failed(message: String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var isBusy: Bool {
        switch self {
        case .downloading, .compiling: return true
        default: return false
        }
    }

    public var diskSizeBytes: Int64? {
        if case .ready(let bytes) = self { return bytes }
        return nil
    }
}

/// 外層純記憶體重播音訊 LRU 快取（不寫入硬碟、關 App 清空）。
/// 同時嚴格執行 50 筆上限與 25 MB 總容量上限（超過任一上限即淘汰最舊未使用項目）。
public struct NeuralTTSAudioCache: Sendable {
    public struct Key: Hashable, Sendable {
        public let normalizedText: String
        public let voiceId: String
        public let speechRate: SpeechRate

        public init(text: String, voiceId: String, speechRate: SpeechRate) {
            self.normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.voiceId = voiceId
            self.speechRate = speechRate
        }
    }

    public let maxEntries: Int
    public let maxBytes: Int

    private var storage: [Key: Data] = [:]
    /// 由舊到新排列（尾端為最新使用 MRU，首端為最舊未使用 LRU）。
    private var lruOrder: [Key] = []
    public private(set) var totalBytes: Int = 0

    public init(maxEntries: Int = 50, maxBytes: Int = 25 * 1024 * 1024) {
        self.maxEntries = max(1, maxEntries)
        self.maxBytes = max(1, maxBytes)
    }

    public var count: Int { storage.count }

    public mutating func get(_ key: Key) -> Data? {
        guard let value = storage[key] else { return nil }
        promoteToMostRecent(key)
        return value
    }

    public mutating func insert(_ data: Data, for key: Key) {
        guard !key.normalizedText.isEmpty else { return }
        guard data.count <= maxBytes else { return }

        if let existing = storage[key] {
            totalBytes -= existing.count
        }
        storage[key] = data
        totalBytes += data.count
        promoteToMostRecent(key)
        evictIfNeeded()
    }

    public mutating func clear() {
        storage.removeAll(keepingCapacity: false)
        lruOrder.removeAll(keepingCapacity: false)
        totalBytes = 0
    }

    public mutating func trimToRecent(maxEntries keptEntries: Int, maxBytes keptBytes: Int) {
        let entryLimit = max(0, keptEntries)
        let byteLimit = max(0, keptBytes)
        if entryLimit == 0 || byteLimit == 0 {
            clear()
            return
        }
        while (storage.count > entryLimit || totalBytes > byteLimit), !lruOrder.isEmpty {
            let oldest = lruOrder.removeFirst()
            if let removed = storage.removeValue(forKey: oldest) {
                totalBytes -= removed.count
            }
        }
    }

    private mutating func promoteToMostRecent(_ key: Key) {
        if let idx = lruOrder.firstIndex(of: key) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(key)
    }

    private mutating func evictIfNeeded() {
        while (storage.count > maxEntries || totalBytes > maxBytes), !lruOrder.isEmpty {
            let oldest = lruOrder.removeFirst()
            if let removed = storage.removeValue(forKey: oldest) {
                totalBytes -= removed.count
            }
        }
    }
}

/// 英式聲線（`bf_*` / `bm_*`）專用 Misaki 英式詞庫音素處理器：
/// 先查 `gb_lexicon_cache.json`，缺詞時將美式 G2P 回退音素轉換為英式非捲舌與母音對應。
public struct BritishEnglishPhonemizer: Sendable {
    public let wordToPhonemes: [String: [String]]
    public let caseSensitiveWordToPhonemes: [String: [String]]
    public let allowedPunctuation: Set<Character>

    public init(
        wordToPhonemes: [String: [String]],
        caseSensitiveWordToPhonemes: [String: [String]],
        allowedPunctuation: Set<Character>
    ) {
        self.wordToPhonemes = wordToPhonemes
        self.caseSensitiveWordToPhonemes = caseSensitiveWordToPhonemes
        self.allowedPunctuation = allowedPunctuation
    }

    private static let vowels: Set<Character> = [
        "A", "I", "O", "Q", "W", "Y", "a", "æ", "e", "i", "o", "u",
        "ɑ", "ɒ", "ɔ", "ə", "ɛ", "ɜ", "ɪ", "ʊ", "ʌ", "ᵊ", "ᵻ", "ː"
    ]
    private static let stressMarks: Set<Character> = ["ˈ", "ˌ"]
    private static let voicelessNonSibilants: Set<Character> = ["p", "t", "k", "f", "θ"]
    private static let sibilants: Set<Character> = ["s", "z", "ʃ", "ʒ", "ʧ", "ʤ"]
    private static let smartApostrophes: Set<Character> = ["\u{2019}", "\u{2018}", "\u{02BC}"]

    /// 將美式 Misaki 音素轉寫為英式 Misaki 音素（對應 MisakiBritishFallback 規則）。
    public static func convertAmericanToBritish(_ phonemes: String) -> String {
        var symbols: [Character] = phonemes.map { ch in
            switch ch {
            case "O": return "Q"
            case "ᵻ": return "ɪ"
            case "ɾ", "T", "ʔ": return "t"
            default: return ch
            }
        }
        var out: [Character] = []
        out.reserveCapacity(symbols.count)
        for (i, ch) in symbols.enumerated() {
            guard ch == "ɹ" else {
                out.append(ch)
                continue
            }
            var j = i + 1
            while j < symbols.count, stressMarks.contains(symbols[j]) { j += 1 }
            if j < symbols.count, vowels.contains(symbols[j]) {
                out.append(ch)
                continue
            }
            switch out.last {
            case "ɜ", "ɑ", "ɔ", "ɛ": out.append("ː")
            case "ɪ", "ʊ", "I", "W": out.append("ə")
            case "ə": break
            default: out.append(ch)
            }
        }
        symbols = out
        for i in symbols.indices {
            if symbols[i] == "æ" {
                symbols[i] = "a"
            } else if symbols[i] == "ɑ", i + 1 >= symbols.count || symbols[i + 1] != "ː" {
                symbols[i] = "ɒ"
            }
        }
        return String(symbols)
    }

    public func phonemize(
        _ text: String,
        americanFallback: @Sendable (String) async throws -> String?
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let normalizedText = String(trimmed.map { Self.smartApostrophes.contains($0) ? "'" : $0 })
        var parts: [String] = []

        for token in Self.splitWords(normalizedText) {
            if token.isEmpty { continue }
            if token.count == 1, let ch = token.first, !ch.isLetter, !ch.isNumber {
                guard allowedPunctuation.contains(ch) else { continue }
                if parts.isEmpty {
                    parts.append(String(ch))
                } else {
                    parts[parts.count - 1].append(ch)
                }
                continue
            }

            if let ipa = try await resolveWord(token, americanFallback: americanFallback), !ipa.isEmpty {
                parts.append(ipa)
            }
        }

        return parts.joined(separator: " ")
    }

    private func resolveWord(
        _ word: String,
        americanFallback: @Sendable (String) async throws -> String?
    ) async throws -> String? {
        if let direct = lookupBritishLexicon(word) {
            return direct
        }

        // Hyphenated compounds: try splitting parts
        if word.contains("-") {
            let subparts = word.split(separator: "-", omittingEmptySubsequences: true).map(String.init)
            if subparts.count >= 2 {
                var resolved: [String] = []
                for part in subparts {
                    if let subIPA = try await resolveWord(part, americanFallback: americanFallback), !subIPA.isEmpty {
                        resolved.append(subIPA)
                    }
                }
                if !resolved.isEmpty {
                    return resolved.joined(separator: " ")
                }
            }
        }

        // Possessive 's stem lookup with British epenthetic vowel `ɪz`
        let lowered = word.lowercased()
        if lowered.count >= 3, lowered.hasSuffix("'s") {
            let stem = String(word.dropLast(2))
            if let stemIPA = lookupBritishLexicon(stem), !stemIPA.isEmpty {
                return stemIPA + Self.britishClitic(after: stemIPA)
            }
        }

        let key = Self.normalizeKey(word)
        guard !key.isEmpty else { return nil }
        if let usPhonemes = try await americanFallback(key), !usPhonemes.isEmpty {
            return Self.convertAmericanToBritish(usPhonemes)
        }
        return nil
    }

    private func lookupBritishLexicon(_ word: String) -> String? {
        let key = Self.normalizeKey(word)
        if let tokens = caseSensitiveWordToPhonemes[word]
            ?? caseSensitiveWordToPhonemes[key]
            ?? wordToPhonemes[word.lowercased()]
            ?? wordToPhonemes[key],
            !tokens.isEmpty
        {
            return tokens.joined()
        }
        return nil
    }

    private static func britishClitic(after stemIPA: String) -> String {
        guard let last = stemIPA.last else { return "z" }
        if voicelessNonSibilants.contains(last) { return "s" }
        if sibilants.contains(last) { return "ɪz" }
        return "z"
    }

    private static func normalizeKey(_ word: String) -> String {
        let allowed = CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "'"))
        let scalars = word.lowercased().unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private static func splitWords(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty {
                out.append(current)
                current.removeAll(keepingCapacity: true)
            }
        }
        for idx in text.indices {
            let ch = text[idx]
            if ch.isWhitespace {
                flush()
            } else if ch == "'" {
                let next = text.index(after: idx)
                let nextIsWord = next < text.endIndex && (text[next].isLetter || text[next].isNumber)
                if !current.isEmpty && nextIsWord {
                    current.append(ch)
                } else {
                    flush()
                    out.append(String(ch))
                }
            } else if ch.isLetter || ch.isNumber || ch == "-" {
                current.append(ch)
            } else {
                flush()
                out.append(String(ch))
            }
        }
        flush()
        return out
    }
}
