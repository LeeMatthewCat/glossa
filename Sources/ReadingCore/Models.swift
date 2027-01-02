import Foundation

// MARK: - Errors

public enum ReadingCoreError: Error, LocalizedError, Sendable, Equatable {
    case sqliteError(code: Int32, message: String)
    case articleNotFound(String)
    case invalidFocusIndex(Int)
    case invalidInput(String)
    case translationUnavailable
    case invalidBackupFile(String)
    case ioError(String)

    public var errorDescription: String? {
        switch self {
        case let .sqliteError(code, message):
            return "SQLite error (\(code)): \(message)"
        case let .articleNotFound(id):
            return "Article not found: \(id)"
        case let .invalidFocusIndex(index):
            return "Invalid focus index: \(index)"
        case let .invalidInput(message):
            return message
        case .translationUnavailable:
            return "Sentence translator is not configured."
        case let .invalidBackupFile(reason):
            return "Invalid backup file: \(reason)"
        case let .ioError(message):
            return "I/O error: \(message)"
        }
    }
}

// MARK: - Articles & Focus Units

public struct FocusUnit: Identifiable, Hashable, Sendable {
    public var id: Int { index }
    public let index: Int
    public let text: String
    public let isTitle: Bool
    public let paragraphIndex: Int?
    /// Rich-text metadata (heading level, list/quote role, inline styling).
    public let kind: FocusUnitKind
    public let runs: [InlineRun]
    public let listMarker: String?

    public init(
        index: Int,
        text: String,
        isTitle: Bool,
        paragraphIndex: Int?,
        kind: FocusUnitKind? = nil,
        runs: [InlineRun]? = nil,
        listMarker: String? = nil
    ) {
        self.index = index
        self.text = text
        self.isTitle = isTitle
        self.paragraphIndex = paragraphIndex
        self.kind = kind ?? (isTitle ? .title : .paragraph)
        self.runs = runs ?? [InlineRun(text: text)]
        self.listMarker = listMarker
    }

    /// Character ranges of inline code, math and links that must not trigger word lookup.
    public var lookupExemptRanges: [Range<Int>] {
        InlineParser.lookupExemptRanges(runs)
    }
}

public struct Article: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let rawBody: String
    public let paragraphs: [[String]]
    public let sentenceCount: Int
    public let farthestFocusIndex: Int
    public let lastFocusIndex: Int
    public let createdAt: Date
    public let updatedAt: Date
    public let lang: String
    /// Unified structured blocks (ADR 0006). Legacy articles derive them from `paragraphs`.
    public let blocks: [ArticleBlock]
    public let sourceURL: String?
    /// Optional lightweight preview snippet precomputed for library summary rows.
    public let precomputedPreview: String?

    public init(
        id: String,
        title: String,
        rawBody: String,
        paragraphs: [[String]],
        sentenceCount: Int,
        farthestFocusIndex: Int,
        lastFocusIndex: Int,
        createdAt: Date,
        updatedAt: Date,
        lang: String = "en",
        blocks: [ArticleBlock]? = nil,
        sourceURL: String? = nil,
        precomputedPreview: String? = nil
    ) {
        self.blocks = blocks ?? ArticleBlocks.fromParagraphs(paragraphs)
        self.sourceURL = sourceURL
        self.precomputedPreview = precomputedPreview
        self.id = id
        self.title = title
        self.rawBody = rawBody
        self.paragraphs = paragraphs
        self.sentenceCount = sentenceCount
        self.farthestFocusIndex = farthestFocusIndex
        self.lastFocusIndex = lastFocusIndex
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lang = lang
    }

    /// Total focusable units: index 0 is Title, indices 1...sentenceCount are body sentences.
    public var totalFocusUnits: Int {
        1 + sentenceCount
    }

    /// Monotonic reading progress percentage (0...100).
    public var progressPercent: Int {
        let maxIndex = totalFocusUnits - 1
        guard maxIndex > 0 else { return 100 }
        let clamped = min(max(farthestFocusIndex, 0), maxIndex)
        return Int((Double(clamped) / Double(maxIndex) * 100.0).rounded())
    }

    /// Short 2-line preview snippet from body text.
    public var previewText: String {
        precomputedPreview ?? ArticleSplitter.makePreview(rawBody: rawBody, paragraphs: paragraphs)
    }

    /// Ordered focus units where index 0 is always the article title.
    public var focusUnits: [FocusUnit] {
        ArticleBlocks.focusUnits(title: title, blocks: blocks)
    }
}

public struct SentenceTranslation: Identifiable, Hashable, Sendable {
    public let id: String
    public let articleId: String
    public let focusIndex: Int
    public let sourceText: String
    public let translatedZh: String
    public let provider: String
    public let modelId: String
    public let updatedAt: Date
    public let lang: String

    public var isAITranslation: Bool {
        provider != "apple_offline" && !modelId.isEmpty
    }

    public init(
        id: String,
        articleId: String,
        focusIndex: Int,
        sourceText: String,
        translatedZh: String,
        provider: String,
        modelId: String = "",
        updatedAt: Date,
        lang: String = "en"
    ) {
        self.id = id
        self.articleId = articleId
        self.focusIndex = focusIndex
        self.sourceText = sourceText
        self.translatedZh = translatedZh
        self.provider = provider
        self.modelId = modelId
        self.updatedAt = updatedAt
        self.lang = lang
    }
}

// MARK: - Reference Dictionary

public struct DictionaryDefinition: Codable, Hashable, Sendable {
    public let pos: String
    public let zh: String
    public let en: String

    public init(pos: String, zh: String, en: String) {
        self.pos = pos
        self.zh = zh
        self.en = en
    }
}

public struct DictionaryExample: Codable, Hashable, Sendable {
    public let en: String
    public let zh: String

    public init(en: String, zh: String) {
        self.en = en
        self.zh = zh
    }
}

public struct DictionaryInflection: Codable, Hashable, Sendable {
    public let label: String
    public let form: String

    public init(label: String, form: String) {
        self.label = label
        self.form = form
    }
}

public enum RelationType: String, Codable, Hashable, CaseIterable, Sendable {
    case posFamily = "pos_family"
    case synonym = "synonym"
    case confusable = "confusable"
    case properCounterpart = "proper_counterpart"

    public var displayTitle: String {
        switch self {
        case .posFamily: return "其他詞性"
        case .synonym: return "語意相近"
        case .confusable: return "形似字"
        case .properCounterpart: return "對應詞條"
        }
    }
}

public struct RelatedWordItem: Identifiable, Hashable, Sendable {
    public var id: String { "\(lemma)#\(isProperNoun ? "proper" : "general")#\(relationType.rawValue)" }
    public let lemma: String
    public let english: String
    public let zhBrief: String
    public let pos: String
    public let relationType: RelationType
    public let isProperNoun: Bool
    public let userEntryKind: VocabEntryKind?
    public let familiarity: Familiarity?

    public init(
        lemma: String,
        english: String,
        zhBrief: String,
        pos: String,
        relationType: RelationType,
        isProperNoun: Bool = false,
        userEntryKind: VocabEntryKind? = nil,
        familiarity: Familiarity? = nil
    ) {
        self.lemma = lemma
        self.english = english
        self.zhBrief = zhBrief
        self.pos = pos
        self.relationType = relationType
        self.isProperNoun = isProperNoun
        self.userEntryKind = userEntryKind
        self.familiarity = familiarity
    }

    /// Standard display format required by UI spec: "英文 中文 詞性".
    public var formattedDisplay: String {
        [english, zhBrief, pos].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

public struct RelatedWordGroups: Hashable, Sendable {
    public let posFamily: [RelatedWordItem]
    public let synonyms: [RelatedWordItem]
    public let confusables: [RelatedWordItem]
    public let properCounterparts: [RelatedWordItem]

    public init(
        posFamily: [RelatedWordItem] = [],
        synonyms: [RelatedWordItem] = [],
        confusables: [RelatedWordItem] = [],
        properCounterparts: [RelatedWordItem] = []
    ) {
        self.posFamily = posFamily
        self.synonyms = synonyms
        self.confusables = confusables
        self.properCounterparts = properCounterparts
    }

    public var isEmpty: Bool {
        posFamily.isEmpty && synonyms.isEmpty && confusables.isEmpty && properCounterparts.isEmpty
    }

    public var totalCount: Int {
        posFamily.count + synonyms.count + confusables.count + properCounterparts.count
    }
}

public enum DictionarySource: String, Codable, Hashable, Sendable {
    case offlineReference = "offline_reference"
    case appleSystemDictionary = "apple_system_dictionary"
    case appleOfflineTranslation = "apple_offline_translation"
    case aiBackfill = "ai_backfill"

    public var displayLabel: String {
        switch self {
        case .offlineReference: return ""
        case .appleSystemDictionary: return "來自系統字典"
        case .appleOfflineTranslation: return "來自系統離線翻譯"
        case .aiBackfill: return "來自 AI 詞典補全"
        }
    }
}

public struct FallbackTranslationTarget: Hashable, Sendable {
    public let pos: String
    public let sourceText: String
    public let isEnglishGloss: Bool

    public init(pos: String, sourceText: String, isEnglishGloss: Bool) {
        self.pos = pos
        self.sourceText = sourceText
        self.isEnglishGloss = isEnglishGloss
    }
}

public struct FallbackDictionaryRecord: Hashable, Sendable {
    public static let currentFormatVersion = 2

    public let lemma: String
    public let displayForm: String
    public let primaryPos: String
    public let zhBrief: String
    public let definitions: [DictionaryDefinition]
    public let examples: [DictionaryExample]
    public let source: DictionarySource
    public let formatVersion: Int
    public let updatedAt: Date

    public var isStaleFormat: Bool {
        formatVersion < Self.currentFormatVersion
    }

    public init(
        lemma: String,
        displayForm: String,
        primaryPos: String = "",
        zhBrief: String = "",
        definitions: [DictionaryDefinition],
        examples: [DictionaryExample] = [],
        source: DictionarySource,
        formatVersion: Int = Self.currentFormatVersion,
        updatedAt: Date = Date()
    ) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.definitions = definitions
        self.examples = examples
        self.source = source
        self.formatVersion = formatVersion
        self.updatedAt = updatedAt
    }
}

public struct DictionaryEntry: Hashable, Sendable {
    public let lemma: String
    public let ipa: String
    public let primaryPos: String
    public let zhBrief: String
    public let definitions: [DictionaryDefinition]
    public let examples: [DictionaryExample]
    public let inflections: [DictionaryInflection]
    public let wordFreq: Double
    public let relatedGroups: RelatedWordGroups
    public let source: DictionarySource

    public init(
        lemma: String,
        ipa: String,
        primaryPos: String,
        zhBrief: String,
        definitions: [DictionaryDefinition],
        examples: [DictionaryExample],
        inflections: [DictionaryInflection],
        wordFreq: Double,
        relatedGroups: RelatedWordGroups = RelatedWordGroups(),
        source: DictionarySource = .offlineReference
    ) {
        self.lemma = lemma
        self.ipa = ipa
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.definitions = definitions
        self.examples = examples
        self.inflections = inflections
        self.wordFreq = wordFreq
        self.relatedGroups = relatedGroups
        self.source = source
    }

    public var hasChineseGloss: Bool {
        !zhBrief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        definitions.contains { !$0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// True when the entry has no Chinese gloss at all OR any POS definition row still lacks Chinese (#16).
    public var hasMissingChineseDefinition: Bool {
        if definitions.isEmpty {
            return zhBrief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return definitions.contains { $0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Definition rows that currently lack a Traditional Chinese gloss (#16, #18).
    public var missingChineseDefinitions: [DictionaryDefinition] {
        definitions.filter { $0.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

public struct LicenseAttribution: Codable, Hashable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let license: String
    public let url: String?
    public let note: String?

    public init(name: String, license: String, url: String? = nil, note: String? = nil) {
        self.name = name
        self.license = license
        self.url = url
        self.note = note
    }
}

// MARK: - Vocab Entries & Highlights

public enum VocabEntryKind: String, Codable, Hashable, CaseIterable, Sendable {
    case active
    case cramStaged = "cram_staged"
    case posFamily = "pos_family"
    case related
    case properNoun = "proper_noun"
    case ignored

    public var isExtended: Bool {
        self == .posFamily || self == .related
    }
}

public enum VocabStatusStage: String, Codable, Hashable, CaseIterable, Sendable {
    case cramStaged = "cram_staged"
    case unknown
    case learning
    case mastered

    public var displayTitle: String {
        switch self {
        case .cramStaged: return "暫存"
        case .unknown: return "不會"
        case .learning: return "不熟"
        case .mastered: return "已掌握"
        }
    }

    public var familiarity: Familiarity? {
        switch self {
        case .cramStaged: return nil
        case .unknown: return .unknown
        case .learning: return .learning
        case .mastered: return .mastered
        }
    }

    public init(familiarity: Familiarity) {
        switch familiarity {
        case .unknown: self = .unknown
        case .learning: self = .learning
        case .mastered: self = .mastered
        }
    }
}

public enum Familiarity: String, Codable, Hashable, CaseIterable, Sendable {
    case unknown
    case learning
    case mastered

    public var displayTitle: String {
        switch self {
        case .unknown: return "不會"
        case .learning: return "不熟"
        case .mastered: return "已掌握"
        }
    }
}

public enum VocabOriginKind: String, Codable, Hashable, CaseIterable, Sendable {
    case article
    case extended
    case manual
    case root

    public var displayTitle: String {
        switch self {
        case .article: return "文章加入"
        case .extended: return "延伸帶入"
        case .manual: return "手動加入"
        case .root: return "詞素庫"
        }
    }
}

public struct VocabOrigin: Hashable, Sendable {
    public let kind: VocabOriginKind
    public let articleId: String?
    public let focusIndex: Int?
    public let sourceLemma: String?

    public init(
        kind: VocabOriginKind,
        articleId: String? = nil,
        focusIndex: Int? = nil,
        sourceLemma: String? = nil
    ) {
        self.kind = kind
        self.articleId = articleId
        self.focusIndex = focusIndex
        self.sourceLemma = sourceLemma
    }

    public static func article(articleId: String, focusIndex: Int) -> VocabOrigin {
        VocabOrigin(kind: .article, articleId: articleId, focusIndex: focusIndex)
    }

    public static func extended(sourceLemma: String?) -> VocabOrigin {
        VocabOrigin(kind: .extended, sourceLemma: sourceLemma)
    }

    public static func root(allomorphId: String) -> VocabOrigin {
        VocabOrigin(kind: .root, sourceLemma: allomorphId)
    }

    public static func affix(kind: WordAffixKind, affixId: String) -> VocabOrigin {
        VocabOrigin(
            kind: .root,
            sourceLemma: MorphemeOriginRef.affix(kind: kind, affixId: affixId).storageValue
        )
    }

    public static let manual = VocabOrigin(kind: .manual)
}

public enum VocabEntryForm: String, Codable, CaseIterable, Hashable, Sendable {
    case word
    case phrase

    public var displayTitle: String {
        switch self {
        case .word: return "單字"
        case .phrase: return "片語"
        }
    }

    public static func infer(fromLemma lemma: String, isProperNoun: Bool = false) -> VocabEntryForm {
        if isProperNoun { return .word }
        let trimmed = lemma.trimmingCharacters(in: .whitespacesAndNewlines)
        if PhraseNormalizer.isDiscontinuousPattern(trimmed) || trimmed.contains(where: \.isWhitespace) {
            return .phrase
        }
        return .word
    }
}

public enum VocabFormFilter: String, CaseIterable, Hashable, Sendable {
    case all
    case word
    case phrase

    public var displayTitle: String {
        switch self {
        case .all: return "全部"
        case .word: return "單字"
        case .phrase: return "片語"
        }
    }
}

public struct VocabEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let lemma: String
    public let displayForm: String
    public let isProperNoun: Bool
    public let entryKind: VocabEntryKind
    public let entryForm: VocabEntryForm
    public let familiarity: Familiarity?
    public let properNote: String
    public let extendedSourceLemma: String?
    public let fsrsStability: Double
    public let fsrsDifficulty: Double
    public let fsrsDueAt: Date?
    public let fsrsReps: Int
    public let fsrsLapses: Int
    public let fsrsLastReviewAt: Date?
    public let lastFsrsUpgradeAt: Date?
    public let originKind: VocabOriginKind
    public let originArticleId: String?
    public let originFocusIndex: Int?
    public let originSourceLemma: String?
    public let createdAt: Date
    public let updatedAt: Date
    public let lang: String

    public init(
        id: String,
        lemma: String,
        displayForm: String,
        isProperNoun: Bool,
        entryKind: VocabEntryKind,
        entryForm: VocabEntryForm? = nil,
        familiarity: Familiarity?,
        properNote: String,
        extendedSourceLemma: String?,
        fsrsStability: Double = 0,
        fsrsDifficulty: Double = 0,
        fsrsDueAt: Date? = nil,
        fsrsReps: Int = 0,
        fsrsLapses: Int = 0,
        fsrsLastReviewAt: Date? = nil,
        lastFsrsUpgradeAt: Date? = nil,
        originKind: VocabOriginKind = .manual,
        originArticleId: String? = nil,
        originFocusIndex: Int? = nil,
        originSourceLemma: String? = nil,
        createdAt: Date,
        updatedAt: Date,
        lang: String = "en"
    ) {
        self.id = id
        self.lemma = lemma
        self.displayForm = displayForm
        self.isProperNoun = isProperNoun
        self.entryKind = entryKind
        self.entryForm = entryForm ?? VocabEntryForm.infer(fromLemma: lemma, isProperNoun: isProperNoun)
        self.familiarity = familiarity
        self.properNote = properNote
        self.extendedSourceLemma = extendedSourceLemma
        self.fsrsStability = fsrsStability
        self.fsrsDifficulty = fsrsDifficulty
        self.fsrsDueAt = fsrsDueAt
        self.fsrsReps = fsrsReps
        self.fsrsLapses = fsrsLapses
        self.fsrsLastReviewAt = fsrsLastReviewAt
        self.lastFsrsUpgradeAt = lastFsrsUpgradeAt
        self.originKind = originKind
        self.originArticleId = originArticleId
        self.originFocusIndex = originFocusIndex
        self.originSourceLemma = originSourceLemma
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lang = lang
    }
}

public enum HighlightStyle: String, Hashable, CaseIterable, Sendable {
    case none
    case cramStaged
    case unknown
    case learning
    case mastered
    case posFamily
    case related
    case properNoun
}

// MARK: - Tokenization & Lookup

public struct TextToken: Identifiable, Hashable, Sendable {
    public let id: Int
    public let text: String
    public let isWord: Bool
    public let normalizedWord: String?
    public let isNumeric: Bool

    public init(id: Int, text: String, isWord: Bool, normalizedWord: String?, isNumeric: Bool = false) {
        self.id = id
        self.text = text
        self.isWord = isWord
        self.normalizedWord = normalizedWord
        self.isNumeric = isNumeric
    }
}

public enum SpanExpansionDirection: Hashable, Sendable {
    case left
    case right
}

public struct TokenSpan: Hashable, Sendable {
    public let startTokenId: Int
    public let endTokenId: Int
    public let wordTokenIds: [Int]
    public let surfaceText: String
    public let matchedLemma: String

    public var isPhrase: Bool { wordTokenIds.count > 1 }

    public init(
        startTokenId: Int,
        endTokenId: Int,
        wordTokenIds: [Int],
        surfaceText: String,
        matchedLemma: String
    ) {
        self.startTokenId = startTokenId
        self.endTokenId = endTokenId
        self.wordTokenIds = wordTokenIds
        self.surfaceText = surfaceText
        self.matchedLemma = matchedLemma.lowercased()
    }
}

public struct TapResolution: Hashable, Sendable {
    public let selectedSpan: TokenSpan
    public let singleWordSpan: TokenSpan
    public let autoPhraseSpan: TokenSpan?
    public let canExpandLeft: Bool
    public let canExpandRight: Bool

    public init(
        selectedSpan: TokenSpan,
        singleWordSpan: TokenSpan,
        autoPhraseSpan: TokenSpan?,
        canExpandLeft: Bool,
        canExpandRight: Bool
    ) {
        self.selectedSpan = selectedSpan
        self.singleWordSpan = singleWordSpan
        self.autoPhraseSpan = autoPhraseSpan
        self.canExpandLeft = canExpandLeft
        self.canExpandRight = canExpandRight
    }
}

public struct LookupItem: Hashable, Sendable {
    public let surfaceForm: String
    public let lemma: String
    public let preferProperNoun: Bool
    public let preservesArticleOrigin: Bool

    public init(
        surfaceForm: String,
        lemma: String,
        preferProperNoun: Bool = false,
        preservesArticleOrigin: Bool = false
    ) {
        self.surfaceForm = surfaceForm
        self.lemma = lemma.lowercased()
        self.preferProperNoun = preferProperNoun
        self.preservesArticleOrigin = preservesArticleOrigin
    }
}

public struct CompoundComponent: Identifiable, Hashable, Sendable {
    public var id: String { "\(surfacePart.lowercased()):\(lemma)" }
    public let surfacePart: String
    public let lemma: String
    public let inflectionLabel: String?
    public let primaryPos: String
    public let zhBrief: String
    public let enBrief: String

    public init(
        surfacePart: String,
        lemma: String,
        inflectionLabel: String? = nil,
        primaryPos: String = "",
        zhBrief: String = "",
        enBrief: String = ""
    ) {
        self.surfacePart = surfacePart
        self.lemma = lemma
        self.inflectionLabel = inflectionLabel
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.enBrief = enBrief
    }
}

public struct InflectionBaseLink: Identifiable, Hashable, Sendable {
    public var id: String { "\(lemma)#\(formLabel)" }
    public let lemma: String
    public let formLabel: String
    public let primaryPos: String
    public let zhBrief: String

    public init(
        lemma: String,
        formLabel: String,
        primaryPos: String = "",
        zhBrief: String = ""
    ) {
        self.lemma = lemma
        self.formLabel = formLabel
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
    }
}

public struct WordLookupResult: Hashable, Sendable {
    public let surfaceForm: String
    public let lemma: String
    public let inflectionLabel: String?
    public let dictionaryEntry: DictionaryEntry?
    public let generalEntry: VocabEntry?
    public let properNounEntry: VocabEntry?
    public let isIgnored: Bool
    public let extendedSourceLemma: String?
    public let counterpartInfo: RelatedWordItem?
    public let showingProperNoun: Bool
    public let compoundComponents: [CompoundComponent]
    public let inflectionBaseLinks: [InflectionBaseLink]
    public let hasStaleFallbackCache: Bool
    public let generalTags: [String]
    public let properNounTags: [String]

    public var currentTags: [String] {
        showingProperNoun ? properNounTags : generalTags
    }

    public init(
        surfaceForm: String,
        lemma: String,
        inflectionLabel: String?,
        dictionaryEntry: DictionaryEntry?,
        generalEntry: VocabEntry?,
        properNounEntry: VocabEntry?,
        isIgnored: Bool,
        extendedSourceLemma: String?,
        counterpartInfo: RelatedWordItem?,
        showingProperNoun: Bool,
        compoundComponents: [CompoundComponent] = [],
        inflectionBaseLinks: [InflectionBaseLink] = [],
        hasStaleFallbackCache: Bool = false,
        generalTags: [String] = [],
        properNounTags: [String] = []
    ) {
        self.surfaceForm = surfaceForm
        self.lemma = lemma
        self.inflectionLabel = inflectionLabel
        self.dictionaryEntry = dictionaryEntry
        self.generalEntry = generalEntry
        self.properNounEntry = properNounEntry
        self.isIgnored = isIgnored
        self.extendedSourceLemma = extendedSourceLemma
        self.counterpartInfo = counterpartInfo
        self.showingProperNoun = showingProperNoun
        self.compoundComponents = compoundComponents
        self.inflectionBaseLinks = inflectionBaseLinks
        self.hasStaleFallbackCache = hasStaleFallbackCache
        self.generalTags = generalTags
        self.properNounTags = properNounTags
    }

    /// True when the entry is absent from the offline reference dictionary, any POS definition still lacks Traditional Chinese,
    /// or its persisted fallback cache uses an older format version (#20).
    public var needsFallbackLookup: Bool {
        if hasStaleFallbackCache { return true }
        guard let dict = dictionaryEntry else { return true }
        return dict.hasMissingChineseDefinition
    }
}

// MARK: - Vocab Library & Details

public enum VocabFilter: String, CaseIterable, Hashable, Sendable {
    case all
    case unknown
    case learning
    case mastered
    case cramStaged
    case posFamily
    case related
    case properNoun

    public var displayTitle: String {
        switch self {
        case .all: return "全部"
        case .unknown: return "不會"
        case .learning: return "不熟"
        case .mastered: return "已掌握"
        case .cramStaged: return "考前暫存"
        case .posFamily: return "其他詞性"
        case .related: return "關聯字"
        case .properNoun: return "專有名詞"
        }
    }
}

public struct VocabFilterCounts: Hashable, Sendable {
    public let all: Int
    public let unknown: Int
    public let learning: Int
    public let mastered: Int
    public let posFamily: Int
    public let related: Int
    public let properNoun: Int
    public let cramStaged: Int

    public init(
        all: Int = 0,
        unknown: Int = 0,
        learning: Int = 0,
        mastered: Int = 0,
        posFamily: Int = 0,
        related: Int = 0,
        properNoun: Int = 0,
        cramStaged: Int = 0
    ) {
        self.all = all
        self.unknown = unknown
        self.learning = learning
        self.mastered = mastered
        self.posFamily = posFamily
        self.related = related
        self.properNoun = properNoun
        self.cramStaged = cramStaged
    }

    public func count(for filter: VocabFilter) -> Int {
        switch filter {
        case .all: return all
        case .unknown: return unknown
        case .learning: return learning
        case .mastered: return mastered
        case .cramStaged: return cramStaged
        case .posFamily: return posFamily
        case .related: return related
        case .properNoun: return properNoun
        }
    }
}

public struct VocabSummaryItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let lemma: String
    public let displayForm: String
    public let isProperNoun: Bool
    public let entryKind: VocabEntryKind
    public let entryForm: VocabEntryForm
    public let familiarity: Familiarity?
    public let zhBrief: String
    public let primaryPos: String
    public let properNote: String
    public let extendedSourceLemma: String?
    public let createdAt: Date
    public let updatedAt: Date
    public let originKind: VocabOriginKind
    public let originArticleId: String?
    public let originFocusIndex: Int?
    public let originSourceLemma: String?
    public let tags: [String]
    public let isFreeRoot: Bool

    public init(
        id: String,
        lemma: String,
        displayForm: String,
        isProperNoun: Bool,
        entryKind: VocabEntryKind,
        entryForm: VocabEntryForm? = nil,
        familiarity: Familiarity?,
        zhBrief: String,
        primaryPos: String,
        properNote: String,
        extendedSourceLemma: String?,
        updatedAt: Date,
        createdAt: Date? = nil,
        originKind: VocabOriginKind = .manual,
        originArticleId: String? = nil,
        originFocusIndex: Int? = nil,
        originSourceLemma: String? = nil,
        tags: [String] = [],
        isFreeRoot: Bool = false
    ) {
        self.id = id
        self.lemma = lemma
        self.displayForm = displayForm
        self.isProperNoun = isProperNoun
        self.entryKind = entryKind
        self.entryForm = entryForm ?? VocabEntryForm.infer(fromLemma: lemma, isProperNoun: isProperNoun)
        self.familiarity = familiarity
        self.zhBrief = zhBrief
        self.primaryPos = primaryPos
        self.properNote = properNote
        self.extendedSourceLemma = extendedSourceLemma
        self.createdAt = createdAt ?? updatedAt
        self.updatedAt = updatedAt
        self.originKind = originKind
        self.originArticleId = originArticleId
        self.originFocusIndex = originFocusIndex
        self.originSourceLemma = originSourceLemma
        self.tags = tags
        self.isFreeRoot = isFreeRoot
    }
}

public struct TagHandoffMeta: Hashable, Sendable {
    public static let autoHandoffDays: Double = 7.0

    public let lastCrammedAt: Date?
    public let handedOffAt: Date?
    public let createdAt: Date

    public init(lastCrammedAt: Date?, handedOffAt: Date?, createdAt: Date) {
        self.lastCrammedAt = lastCrammedAt
        self.handedOffAt = handedOffAt
        self.createdAt = createdAt
    }

    public func isHandedOff(at now: Date = Date()) -> Bool {
        if handedOffAt != nil { return true }
        let anchor = lastCrammedAt ?? createdAt
        return now.timeIntervalSince(anchor) >= Self.autoHandoffDays * FSRSEngine.secondsPerDay
    }
}

public struct VocabTagSummary: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let entryCount: Int
    public let cramCount: Int
    public let lastCrammedAt: Date?
    public let handedOffAt: Date?
    public let createdAt: Date
    public let updatedAt: Date

    public var handoffMeta: TagHandoffMeta {
        TagHandoffMeta(lastCrammedAt: lastCrammedAt, handedOffAt: handedOffAt, createdAt: createdAt)
    }

    public init(
        id: String,
        name: String,
        entryCount: Int,
        cramCount: Int = 0,
        lastCrammedAt: Date? = nil,
        handedOffAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.entryCount = entryCount
        self.cramCount = cramCount
        self.lastCrammedAt = lastCrammedAt
        self.handedOffAt = handedOffAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func isHandedOff(at now: Date = Date()) -> Bool {
        handoffMeta.isHandedOff(at: now)
    }
}

public enum VocabTagFilter: Hashable, Sendable {
    case all
    case untagged
    case tag(name: String)
}

public struct BatchImportWordCandidate: Identifiable, Hashable, Sendable {
    public var id: String { lemma }
    public let lemma: String
    public let displayForm: String
    public let alreadyExists: Bool

    public init(lemma: String, displayForm: String, alreadyExists: Bool) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.alreadyExists = alreadyExists
    }
}

public struct BatchImportPreview: Hashable, Sendable {
    public let parsedWords: [BatchImportWordCandidate]
    public let newCount: Int
    public let existingCount: Int

    public var totalCount: Int { parsedWords.count }

    public init(parsedWords: [BatchImportWordCandidate] = [], newCount: Int = 0, existingCount: Int = 0) {
        self.parsedWords = parsedWords
        self.newCount = newCount
        self.existingCount = existingCount
    }
}

public struct BatchImportResult: Hashable, Sendable {
    public let tagName: String?
    public let newEntries: [VocabEntry]
    public let existingTaggedEntries: [VocabEntry]

    public var totalCount: Int { newEntries.count + existingTaggedEntries.count }

    public init(tagName: String?, newEntries: [VocabEntry], existingTaggedEntries: [VocabEntry]) {
        self.tagName = tagName
        self.newEntries = newEntries
        self.existingTaggedEntries = existingTaggedEntries
    }
}

public enum VocabDateFilter: Hashable, Sendable {
    case all
    case today
    case yesterday
    case last7Days
    case olderThan7Days
    case custom(from: Date, to: Date)
}

public enum VocabOriginFilter: String, CaseIterable, Hashable, Sendable {
    case all
    case article
    case extended
    case manual
    case root

    public var displayTitle: String {
        switch self {
        case .all: return "全部出處"
        case .article: return "文章加入"
        case .extended: return "延伸帶入"
        case .manual: return "手動加入"
        case .root: return "詞素庫"
        }
    }
}

public enum VocabArticleFilter: Hashable, Sendable {
    case all
    case article(id: String)
    case none
}

public struct VocabListCriteria: Hashable, Sendable {
    public var searchQuery: String
    public var dateFilter: VocabDateFilter
    public var originFilter: VocabOriginFilter
    public var articleFilter: VocabArticleFilter
    public var tagFilter: VocabTagFilter
    public var formFilter: VocabFormFilter

    public init(
        searchQuery: String = "",
        dateFilter: VocabDateFilter = .all,
        originFilter: VocabOriginFilter = .all,
        articleFilter: VocabArticleFilter = .all,
        tagFilter: VocabTagFilter = .all,
        formFilter: VocabFormFilter = .all
    ) {
        self.searchQuery = searchQuery
        self.dateFilter = dateFilter
        self.originFilter = originFilter
        self.articleFilter = articleFilter
        self.tagFilter = tagFilter
        self.formFilter = formFilter
    }

    public var isSecondaryFilterActive: Bool {
        formFilter != .all || dateFilter != .all || originFilter != .all || articleFilter != .all || tagFilter != .all
    }
}

public struct VocabListSnapshot: Hashable, Sendable {
    public let items: [VocabSummaryItem]
    public let counts: VocabFilterCounts

    public init(items: [VocabSummaryItem] = [], counts: VocabFilterCounts = .init()) {
        self.items = items
        self.counts = counts
    }
}

public struct DictionarySearchCandidate: Identifiable, Hashable, Sendable {
    public var id: String { lemma }
    public let lemma: String
    public let displayForm: String
    public let zhBrief: String
    public let primaryPos: String
    public let matchedFromSurface: String?
    public let inflectionLabel: String?
    public let isInReferenceDictionary: Bool

    public init(
        lemma: String,
        displayForm: String,
        zhBrief: String,
        primaryPos: String,
        matchedFromSurface: String? = nil,
        inflectionLabel: String? = nil,
        isInReferenceDictionary: Bool
    ) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.zhBrief = zhBrief
        self.primaryPos = primaryPos
        self.matchedFromSurface = matchedFromSurface
        self.inflectionLabel = inflectionLabel
        self.isInReferenceDictionary = isInReferenceDictionary
    }
}

public struct SourceSentenceMatch: Identifiable, Hashable, Sendable {
    public var id: String { "\(articleId)#\(focusIndex)" }
    public let articleId: String
    public let articleTitle: String
    public let focusIndex: Int
    public let isTitle: Bool
    public let sentenceText: String
    public let matchedSurfaceForms: [String]

    public init(
        articleId: String,
        articleTitle: String,
        focusIndex: Int,
        isTitle: Bool,
        sentenceText: String,
        matchedSurfaceForms: [String]
    ) {
        self.articleId = articleId
        self.articleTitle = articleTitle
        self.focusIndex = focusIndex
        self.isTitle = isTitle
        self.sentenceText = sentenceText
        self.matchedSurfaceForms = matchedSurfaceForms
    }
}

public struct SourceArticleGroup: Identifiable, Hashable, Sendable {
    public var id: String { articleId }
    public let articleId: String
    public let articleTitle: String
    public let isOriginArticle: Bool
    public let primarySentence: SourceSentenceMatch
    public let isPrimaryOriginSentence: Bool
    public let remainingSentences: [SourceSentenceMatch]

    public init(
        articleId: String,
        articleTitle: String,
        isOriginArticle: Bool,
        primarySentence: SourceSentenceMatch,
        isPrimaryOriginSentence: Bool,
        remainingSentences: [SourceSentenceMatch]
    ) {
        self.articleId = articleId
        self.articleTitle = articleTitle
        self.isOriginArticle = isOriginArticle
        self.primarySentence = primarySentence
        self.isPrimaryOriginSentence = isPrimaryOriginSentence
        self.remainingSentences = remainingSentences
    }
}

public struct VocabDetail: Hashable, Sendable {
    public let lemma: String
    public let displayForm: String
    public let isProperNoun: Bool
    public let entry: VocabEntry?
    public let linkedProperNoun: VocabEntry?
    public let dictionaryEntry: DictionaryEntry?
    public let sourceSentences: [SourceSentenceMatch]
    public let relatedGroups: RelatedWordGroups
    public let hasStaleFallbackCache: Bool
    public let originArticleTitle: String?
    public let tags: [String]

    public init(
        lemma: String,
        displayForm: String,
        isProperNoun: Bool,
        entry: VocabEntry?,
        linkedProperNoun: VocabEntry? = nil,
        dictionaryEntry: DictionaryEntry?,
        sourceSentences: [SourceSentenceMatch],
        relatedGroups: RelatedWordGroups,
        hasStaleFallbackCache: Bool = false,
        originArticleTitle: String? = nil,
        tags: [String] = []
    ) {
        self.lemma = lemma
        self.displayForm = displayForm
        self.isProperNoun = isProperNoun
        self.entry = entry
        self.linkedProperNoun = linkedProperNoun
        self.dictionaryEntry = dictionaryEntry
        self.sourceSentences = sourceSentences
        self.relatedGroups = relatedGroups
        self.hasStaleFallbackCache = hasStaleFallbackCache
        self.originArticleTitle = originArticleTitle
        self.tags = tags
    }
}

// MARK: - Preferences

public enum AppTheme: String, Codable, CaseIterable, Hashable, Sendable {
    case paper
    case light
    case dark

    public var displayTitle: String {
        switch self {
        case .paper: return "暖紙"
        case .light: return "淺色"
        case .dark: return "深色"
        }
    }
}

public enum ReaderFontSize: String, Codable, CaseIterable, Hashable, Sendable {
    case small
    case standard
    case large
    case xlarge

    public var displayTitle: String {
        switch self {
        case .small: return "小"
        case .standard: return "標準"
        case .large: return "大"
        case .xlarge: return "特大"
        }
    }
}

public enum SpeechRate: String, Codable, CaseIterable, Hashable, Sendable {
    case slow
    case slightlySlow = "slightly_slow"
    case standard
    case slightlyFast = "slightly_fast"
    case fast

    public var displayTitle: String {
        switch self {
        case .slow: return "慢速"
        case .slightlySlow: return "稍慢"
        case .standard: return "標準"
        case .slightlyFast: return "稍快"
        case .fast: return "快速"
        }
    }

    /// Multiplier relative to AVSpeechUtteranceDefaultSpeechRate (standard preserves existing 0.96 baseline).
    public var rateMultiplier: Float {
        switch self {
        case .slow: return 0.72
        case .slightlySlow: return 0.84
        case .standard: return 0.96
        case .slightlyFast: return 1.08
        case .fast: return 1.22
        }
    }
}

public enum SpeechEngineKind: String, Codable, CaseIterable, Hashable, Sendable {
    case system
    case localNeural = "local_neural"

    public var displayTitle: String {
        switch self {
        case .system: return "系統朗讀"
        case .localNeural: return "TTS 朗讀"
        }
    }
}

/// Phase 7-3.3 (#170 / ADR-0016): 整體介面縮放比例（80%–130%，每階 10%，預設 100%），
/// 與僅調整文章內文的 `ReaderFontSize` 完全獨立互不覆蓋。
public enum InterfaceZoom: Int, CaseIterable, Codable, Comparable, Hashable, Sendable, Identifiable {
    case p80 = 80
    case p90 = 90
    case p100 = 100
    case p110 = 110
    case p120 = 120
    case p130 = 130

    public static let `default`: InterfaceZoom = .p100
    public static let minimum: InterfaceZoom = .p80
    public static let maximum: InterfaceZoom = .p130
    public static let stepPercent: Int = 10

    public var id: Int { rawValue }
    public var percent: Int { rawValue }
    public var scaleFactor: Double { Double(rawValue) / 100.0 }
    public var label: String { "\(rawValue)%" }

    public var canZoomIn: Bool { self < .maximum }
    public var canZoomOut: Bool { self > .minimum }
    public var isDefault: Bool { self == .default }

    public static func < (lhs: InterfaceZoom, rhs: InterfaceZoom) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public func zoomedIn() -> InterfaceZoom {
        Self.clamped(percent: rawValue + Self.stepPercent)
    }

    public func zoomedOut() -> InterfaceZoom {
        Self.clamped(percent: rawValue - Self.stepPercent)
    }

    public static func clamped(percent: Int) -> InterfaceZoom {
        let bounded = min(Self.maximum.rawValue, max(Self.minimum.rawValue, percent))
        let rounded = ((bounded + (Self.stepPercent / 2)) / Self.stepPercent) * Self.stepPercent
        return InterfaceZoom(rawValue: min(Self.maximum.rawValue, max(Self.minimum.rawValue, rounded))) ?? .default
    }
}

public struct AppPreferences: Codable, Hashable, Sendable {
    public static let defaultNeuralSpeechVoiceId = "af_heart"

    public var theme: AppTheme
    public var interfaceZoom: InterfaceZoom
    public var fontSize: ReaderFontSize
    public var showExtendedHighlights: Bool
    public var speechRate: SpeechRate
    public var speechEngine: SpeechEngineKind
    public var systemSpeechVoiceId: String?
    public var neuralSpeechVoiceId: String
    public var showEnglishDefinitions: Bool
    public var desiredRetention: Double
    public var autoSpeakOnLookup: Bool
    public var autoSpeakOnQuiz: Bool

    public init(
        theme: AppTheme = .paper,
        interfaceZoom: InterfaceZoom = .default,
        fontSize: ReaderFontSize = .standard,
        showExtendedHighlights: Bool = true,
        speechRate: SpeechRate = .standard,
        speechEngine: SpeechEngineKind = .system,
        systemSpeechVoiceId: String? = nil,
        neuralSpeechVoiceId: String = AppPreferences.defaultNeuralSpeechVoiceId,
        showEnglishDefinitions: Bool = false,
        desiredRetention: Double = 0.85,
        autoSpeakOnLookup: Bool = false,
        autoSpeakOnQuiz: Bool = false
    ) {
        self.theme = theme
        self.interfaceZoom = interfaceZoom
        self.fontSize = fontSize
        self.showExtendedHighlights = showExtendedHighlights
        self.speechRate = speechRate
        self.speechEngine = speechEngine
        let trimmedSystemVoice = systemSpeechVoiceId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.systemSpeechVoiceId = (trimmedSystemVoice?.isEmpty == false) ? trimmedSystemVoice : nil
        let trimmedNeuralVoice = neuralSpeechVoiceId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.neuralSpeechVoiceId = trimmedNeuralVoice.isEmpty ? Self.defaultNeuralSpeechVoiceId : trimmedNeuralVoice
        self.showEnglishDefinitions = showEnglishDefinitions
        self.desiredRetention = desiredRetention
        self.autoSpeakOnLookup = autoSpeakOnLookup
        self.autoSpeakOnQuiz = autoSpeakOnQuiz
    }

    private enum CodingKeys: String, CodingKey {
        case theme
        case interfaceZoom
        case fontSize
        case showExtendedHighlights
        case speechRate
        case speechEngine
        case systemSpeechVoiceId
        case neuralSpeechVoiceId
        case showEnglishDefinitions
        case desiredRetention
        case autoSpeakOnLookup
        case autoSpeakOnQuiz
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.theme = try container.decodeIfPresent(AppTheme.self, forKey: .theme) ?? .paper
        if let rawZoom = try container.decodeIfPresent(Int.self, forKey: .interfaceZoom) {
            self.interfaceZoom = InterfaceZoom.clamped(percent: rawZoom)
        } else {
            self.interfaceZoom = .default
        }
        self.fontSize = try container.decodeIfPresent(ReaderFontSize.self, forKey: .fontSize) ?? .standard
        self.showExtendedHighlights = try container.decodeIfPresent(Bool.self, forKey: .showExtendedHighlights) ?? true
        self.speechRate = try container.decodeIfPresent(SpeechRate.self, forKey: .speechRate) ?? .standard
        self.speechEngine = try container.decodeIfPresent(SpeechEngineKind.self, forKey: .speechEngine) ?? .system
        let decodedSystem = try container.decodeIfPresent(String.self, forKey: .systemSpeechVoiceId)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.systemSpeechVoiceId = (decodedSystem?.isEmpty == false) ? decodedSystem : nil
        let decodedNeural = try container.decodeIfPresent(String.self, forKey: .neuralSpeechVoiceId)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.neuralSpeechVoiceId = (decodedNeural?.isEmpty == false) ? decodedNeural! : Self.defaultNeuralSpeechVoiceId
        self.showEnglishDefinitions = try container.decodeIfPresent(Bool.self, forKey: .showEnglishDefinitions) ?? false
        self.desiredRetention = try container.decodeIfPresent(Double.self, forKey: .desiredRetention) ?? 0.85
        self.autoSpeakOnLookup = try container.decodeIfPresent(Bool.self, forKey: .autoSpeakOnLookup) ?? false
        self.autoSpeakOnQuiz = try container.decodeIfPresent(Bool.self, forKey: .autoSpeakOnQuiz) ?? false
    }
}

public typealias UserPreferences = AppPreferences
