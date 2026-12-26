import Foundation

// MARK: - Phase 3-2 Phrase Detection & Coreference Resolution Models (ADR-0008, #66 ~ #70)

public enum PhraseNormalizer {
    private static let placeholderPattern = try! NSRegularExpression(
        pattern: #"(?:\.{2,}|…+|_+|\[[^\]]+\]|\b(?:sb|sth|somebody|someone|something|oneself|one's)(?:/(?:sb|sth|somebody|someone|something|oneself|one's))*\b)"#,
        options: [.caseInsensitive]
    )

    public static func isDiscontinuousPattern(_ raw: String) -> Bool {
        raw.contains("...") || raw.contains("…")
    }

    /// Normalizes a phrase lemma into clean lowercase text, unifying discontinuous placeholders
    /// (`[something]`, `sb/sth`, `…`, `___`, `...`) into canonical `...` separated by single spaces.
    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let replaced = placeholderPattern.stringByReplacingMatches(
            in: trimmed,
            options: [],
            range: nsRange,
            withTemplate: " ... "
        )

        var tokens: [String] = []
        for rawPart in replaced.split(whereSeparator: \.isWhitespace) {
            let part = String(rawPart)
            if part == "..." {
                if tokens.last != "..." {
                    tokens.append("...")
                }
            } else {
                let norm = WordTokenizer.normalizeSurfaceWord(part)
                if !norm.isEmpty {
                    tokens.append(norm)
                }
            }
        }

        while tokens.first == "..." { tokens.removeFirst() }
        while tokens.last == "..." { tokens.removeLast() }
        return tokens.joined(separator: " ")
    }

    /// Splits a discontinuous phrase lemma on `...` into ordered non-empty word-arrays.
    public static func discontinuousSegments(of normalizedLemma: String) -> [[String]] {
        let parts = normalizedLemma
            .components(separatedBy: "...")
            .map { segment in
                segment.split(whereSeparator: \.isWhitespace)
                    .map { WordTokenizer.normalizeSurfaceWord(String($0)) }
                    .filter { !$0.isEmpty }
            }
            .filter { !$0.isEmpty }
        return parts
    }

    /// Computes bridge word positions strictly between discontinuous constituent positions.
    public static func computeBridgePositions(for wordPositions: [Int]) -> [Int] {
        let sorted = Array(Set(wordPositions)).sorted()
        guard let first = sorted.first, let last = sorted.last, last - first + 1 > sorted.count else {
            return []
        }
        let memberSet = Set(sorted)
        return (first...last).filter { !memberSet.contains($0) }
    }

    /// Groups sorted word positions into contiguous segments (e.g. `[5, 9, 10]` -> `[[5], [9, 10]]`).
    public static func contiguousPositionSegments(for wordPositions: [Int]) -> [[Int]] {
        let sorted = Array(Set(wordPositions)).sorted()
        guard !sorted.isEmpty else { return [] }
        var segments: [[Int]] = []
        var current: [Int] = [sorted[0]]
        for pos in sorted.dropFirst() {
            if pos == (current.last ?? pos) + 1 {
                current.append(pos)
            } else {
                segments.append(current)
                current = [pos]
            }
        }
        segments.append(current)
        return segments
    }
}

public struct DetectedPhrase: Identifiable, Codable, Hashable, Sendable {
    public var id: String {
        "\(focusIndex)::\(lemma)::\(wordPositions.map(String.init).joined(separator: ","))"
    }
    public let focusIndex: Int
    public let lemma: String
    public let displayForm: String
    public let isDiscontinuous: Bool
    public let wordPositions: [Int]
    public let bridgePositions: [Int]
    public let provider: String
    public let modelId: String

    public init(
        focusIndex: Int,
        lemma: String,
        displayForm: String? = nil,
        isDiscontinuous: Bool? = nil,
        wordPositions: [Int],
        bridgePositions: [Int]? = nil,
        provider: String = "",
        modelId: String = ""
    ) {
        let sortedPositions = Array(Set(wordPositions)).sorted()
        let computedBridge = bridgePositions.map { Array(Set($0)).sorted() }
            ?? PhraseNormalizer.computeBridgePositions(for: sortedPositions)
        let normLemma = PhraseNormalizer.normalize(lemma)
        let discontinuous = isDiscontinuous ?? (!computedBridge.isEmpty || normLemma.contains("..."))

        self.focusIndex = focusIndex
        self.lemma = normLemma
        let rawDisplay = (displayForm?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        self.displayForm = discontinuous ? normLemma : (rawDisplay ?? normLemma)
        self.isDiscontinuous = discontinuous
        self.wordPositions = sortedPositions
        self.bridgePositions = discontinuous ? computedBridge : []
        self.provider = provider
        self.modelId = modelId
    }

    public static let offlineProvider = "offline"
    public static let aiFallbackProvider = "ai-fallback"
    public static let layer1DictModelId = "layer1-dict"
    public static let layer1SavedModelId = "layer1-saved"

    public var isOfflineOrSaved: Bool {
        provider == Self.offlineProvider
            || modelId == Self.layer1DictModelId
            || modelId == Self.layer1SavedModelId
    }

    public var isLayer1Saved: Bool {
        modelId == Self.layer1SavedModelId
    }

    /// True only for background Layer 2 AI-scanned phrases gated by the AI phrase-detection toggle.
    public var requiresPhraseDetectionToggle: Bool {
        !isOfflineOrSaved && provider != Self.aiFallbackProvider
    }

    public var contiguousSegments: [[Int]] {
        PhraseNormalizer.contiguousPositionSegments(for: wordPositions)
    }
}

public struct ArticlePhraseScanChunk: Identifiable, Hashable, Sendable {
    public let id: String
    public let articleId: String
    public let chunkStartIndex: Int
    public let chunkEndIndex: Int
    public let phrases: [DetectedPhrase]
    public let provider: String
    public let modelId: String
    public let cacheVersion: String
    public let updatedAt: Date
    public let lang: String

    public init(
        id: String = UUID().uuidString,
        articleId: String,
        chunkStartIndex: Int,
        chunkEndIndex: Int,
        phrases: [DetectedPhrase],
        provider: String = "",
        modelId: String = "",
        cacheVersion: String = AICacheVersion.phraseTarget,
        updatedAt: Date = Date(),
        lang: String = "en"
    ) {
        self.id = id
        self.articleId = articleId
        self.chunkStartIndex = chunkStartIndex
        self.chunkEndIndex = chunkEndIndex
        self.phrases = phrases
        self.provider = provider
        self.modelId = modelId
        self.cacheVersion = cacheVersion
        self.updatedAt = updatedAt
        self.lang = lang
    }
}

public enum ReadingTapMode: String, Hashable, Sendable {
    case properNoun
    case phrase
    case coreference
    case word
}

public struct ReadingTapArbitrationResult: Hashable, Sendable {
    public let primaryMode: ReadingTapMode
    public let tappedWordIndex: Int
    public let selectedSpan: TokenSpan
    public let singleWordSpan: TokenSpan
    public let matchedProperNounSpan: TokenSpan?
    public let matchedPhrase: DetectedPhrase?
    public let matchedPhraseTokenIds: [Int]
    public let matchedPhraseBridgeTokenIds: [Int]
    public let isCoreferenceCandidate: Bool
    public let canExpandLeft: Bool
    public let canExpandRight: Bool

    public init(
        primaryMode: ReadingTapMode,
        tappedWordIndex: Int,
        selectedSpan: TokenSpan,
        singleWordSpan: TokenSpan,
        matchedProperNounSpan: TokenSpan? = nil,
        matchedPhrase: DetectedPhrase? = nil,
        matchedPhraseTokenIds: [Int] = [],
        matchedPhraseBridgeTokenIds: [Int] = [],
        isCoreferenceCandidate: Bool = false,
        canExpandLeft: Bool = false,
        canExpandRight: Bool = false
    ) {
        self.primaryMode = primaryMode
        self.tappedWordIndex = tappedWordIndex
        self.selectedSpan = selectedSpan
        self.singleWordSpan = singleWordSpan
        self.matchedProperNounSpan = matchedProperNounSpan
        self.matchedPhrase = matchedPhrase
        self.matchedPhraseTokenIds = matchedPhraseTokenIds
        self.matchedPhraseBridgeTokenIds = matchedPhraseBridgeTokenIds
        self.isCoreferenceCandidate = isCoreferenceCandidate
        self.canExpandLeft = canExpandLeft
        self.canExpandRight = canExpandRight
    }
}

// MARK: - Coreference Resolution Models (#68, #70)

public enum CoreferencePronounWhitelist {
    public static let words: Set<String> = [
        "it", "its", "itself",
        "this", "that", "these", "those",
        "they", "them", "their", "theirs", "themselves",
        "he", "him", "his", "himself",
        "she", "her", "hers", "herself",
        "which", "who", "whom", "whose",
        "such", "former", "latter", "one", "ones"
    ]

    public static func contains(_ word: String) -> Bool {
        words.contains(WordTokenizer.normalizeSurfaceWord(word))
    }
}

public enum CoreferenceTargetKind: String, Codable, Hashable, Sendable {
    case span
    case clause
}

public struct CoreferenceResolution: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let articleId: String
    public let focusIndex: Int
    public let tokenIndex: Int
    public let pronounWord: String
    public let kind: CoreferenceTargetKind
    public let targetFocusIndex: Int
    public let targetWordPositions: [Int]
    public let targetText: String
    public let summaryZh: String
    public let provider: String
    public let modelId: String
    public let cacheVersion: String
    public let updatedAt: Date
    public let lang: String

    public init(
        id: String = UUID().uuidString,
        articleId: String,
        focusIndex: Int,
        tokenIndex: Int,
        pronounWord: String,
        kind: CoreferenceTargetKind,
        targetFocusIndex: Int,
        targetWordPositions: [Int],
        targetText: String,
        summaryZh: String,
        provider: String = "",
        modelId: String = "",
        cacheVersion: String = AICacheVersion.coreferenceTarget,
        updatedAt: Date = Date(),
        lang: String = "en"
    ) {
        self.id = id
        self.articleId = articleId
        self.focusIndex = focusIndex
        self.tokenIndex = tokenIndex
        self.pronounWord = pronounWord
        self.kind = kind
        self.targetFocusIndex = targetFocusIndex
        self.targetWordPositions = Array(Set(targetWordPositions)).sorted()
        self.targetText = targetText
        self.summaryZh = summaryZh
        self.provider = provider
        self.modelId = modelId
        self.cacheVersion = cacheVersion
        self.updatedAt = updatedAt
        self.lang = lang
    }
}

public struct CoreferenceContextWindow: Equatable, Sendable {
    public struct IndexedSentence: Equatable, Sendable {
        public let focusIndex: Int
        public let text: String

        public init(focusIndex: Int, text: String) {
            self.focusIndex = focusIndex
            self.text = text
        }
    }

    public let articleTitle: String
    public let targetSentence: IndexedSentence
    public let precedingSentences: [IndexedSentence]
    public let followingSentences: [IndexedSentence]

    public init(
        articleTitle: String,
        targetSentence: IndexedSentence,
        precedingSentences: [IndexedSentence],
        followingSentences: [IndexedSentence]
    ) {
        self.articleTitle = articleTitle
        self.targetSentence = targetSentence
        self.precedingSentences = precedingSentences
        self.followingSentences = followingSentences
    }

    /// Asymmetric coreference context window (ADR-0005 / ADR-0008):
    /// Article title + up to 5 preceding sentences + focus sentence + up to 1 following sentence,
    /// dynamically shrinking for small `inputTokenLimit` models while preserving title & focus sentence.
    public static func build(
        articleTitle: String,
        focusUnits: [FocusUnit],
        focusIndex: Int,
        inputTokenLimit: Int?
    ) -> CoreferenceContextWindow {
        guard focusIndex >= 0 && focusIndex < focusUnits.count else {
            return CoreferenceContextWindow(
                articleTitle: articleTitle,
                targetSentence: IndexedSentence(focusIndex: focusIndex, text: ""),
                precedingSentences: [],
                followingSentences: []
            )
        }

        let maxPreceding: Int
        let maxFollowing: Int
        if let limit = inputTokenLimit {
            if limit <= 1_536 {
                maxPreceding = 0
                maxFollowing = 0
            } else if limit <= 2_048 {
                maxPreceding = 1
                maxFollowing = 0
            } else if limit <= 4_096 {
                maxPreceding = 2
                maxFollowing = 1
            } else if limit <= 6_144 {
                maxPreceding = 3
                maxFollowing = 1
            } else {
                maxPreceding = 5
                maxFollowing = 1
            }
        } else {
            maxPreceding = 5
            maxFollowing = 1
        }

        var preceding: [IndexedSentence] = []
        if maxPreceding > 0 && focusIndex > 0 {
            var idx = focusIndex - 1
            while idx >= 0 && preceding.count < maxPreceding {
                let unit = focusUnits[idx]
                if !unit.isTitle {
                    preceding.append(IndexedSentence(focusIndex: unit.index, text: unit.text))
                }
                idx -= 1
            }
            preceding.reverse()
        }

        var following: [IndexedSentence] = []
        if maxFollowing > 0 && focusIndex + 1 < focusUnits.count {
            let end = min(focusUnits.count - 1, focusIndex + maxFollowing)
            for idx in (focusIndex + 1)...end {
                let unit = focusUnits[idx]
                following.append(IndexedSentence(focusIndex: unit.index, text: unit.text))
            }
        }

        return CoreferenceContextWindow(
            articleTitle: articleTitle,
            targetSentence: IndexedSentence(focusIndex: focusUnits[focusIndex].index, text: focusUnits[focusIndex].text),
            precedingSentences: preceding,
            followingSentences: following
        )
    }

    public var estimatedTokens: Int {
        let chars = articleTitle.count
            + targetSentence.text.count
            + precedingSentences.reduce(0) { $0 + $1.text.count }
            + followingSentences.reduce(0) { $0 + $1.text.count }
        return max(48, chars / 3 + 160)
    }
}
