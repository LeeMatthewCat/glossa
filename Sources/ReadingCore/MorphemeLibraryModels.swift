import Foundation

// MARK: - Morpheme Library & Independent Morpheme FSRS Models (Phase 6-3, ADR-0013, #144)

/// Unified morpheme category covering roots, prefixes, and suffixes.
public enum MorphemeKind: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case root
    case prefix
    case suffix

    public var id: String { rawValue }

    public var labelZh: String {
        switch self {
        case .root: return "字根"
        case .prefix: return "前綴"
        case .suffix: return "後綴"
        }
    }

    public init(affixKind: WordAffixKind) {
        switch affixKind {
        case .prefix: self = .prefix
        case .suffix: self = .suffix
        }
    }

    public var affixKind: WordAffixKind? {
        switch self {
        case .root: return nil
        case .prefix: return .prefix
        case .suffix: return .suffix
        }
    }
}

/// Canonical identifier for a morpheme across roots (`allomorphId`) and affixes (`affixId`).
public struct MorphemeIdentifier: Hashable, Codable, Sendable, Identifiable {
    public let kind: MorphemeKind
    public let morphemeId: String

    public var id: String { storageKey }
    public var storageKey: String { "\(kind.rawValue):\(morphemeId)" }

    public init(kind: MorphemeKind, morphemeId: String) {
        self.kind = kind
        self.morphemeId = morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Encodes/decodes vocab first-origin references pointing to the Morpheme Library (`root` or `affix`).
/// Backward-compatible with legacy Phase 6-2 plain `allomorphId` values stored in `origin_source_lemma`.
public enum MorphemeOriginRef: Hashable, Sendable {
    case root(allomorphId: String)
    case affix(kind: WordAffixKind, affixId: String)

    public var storageValue: String {
        switch self {
        case let .root(allomorphId):
            return allomorphId
        case let .affix(kind, affixId):
            return "morpheme:\(kind.rawValue):\(affixId)"
        }
    }

    /// Parses either `morpheme:<kind>:<idOrSpelling>` or a legacy plain root `allomorphId`.
    public static func parse(_ raw: String?) -> MorphemeOriginRef? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("morpheme:") {
            let parts = trimmed.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            let kindToken = String(parts[1]).lowercased()
            let target = String(parts[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else { return nil }
            switch kindToken {
            case "prefix":
                return .affix(kind: .prefix, affixId: target)
            case "suffix":
                return .affix(kind: .suffix, affixId: target)
            case "root":
                return .root(allomorphId: target)
            default:
                return nil
            }
        }
        return .root(allomorphId: trimmed)
    }
}

/// Independent morpheme familiarity & FSRS scheduling record (completely isolated from `vocab_entries`).
public struct MorphemeFSRSState: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: MorphemeKind
    public let morphemeId: String
    public let familiarity: Familiarity
    public let fsrsStability: Double
    public let fsrsDifficulty: Double
    public let fsrsDueAt: Date?
    public let fsrsReps: Int
    public let fsrsLapses: Int
    public let fsrsLastReviewAt: Date?
    public let createdAt: Date
    public let updatedAt: Date

    public var identifier: MorphemeIdentifier {
        MorphemeIdentifier(kind: kind, morphemeId: morphemeId)
    }

    public var fsrsCardState: FSRSCardState {
        FSRSCardState(
            entryKind: .active,
            familiarity: familiarity,
            stability: fsrsStability,
            difficulty: fsrsDifficulty,
            dueAt: fsrsDueAt,
            reps: fsrsReps,
            lapses: fsrsLapses,
            lastReviewAt: fsrsLastReviewAt
        )
    }

    public func isDue(at now: Date = Date()) -> Bool {
        guard let dueAt = fsrsDueAt else { return false }
        return dueAt <= now
    }

    public func scheduleSummaryZh(now: Date = Date()) -> String {
        guard let dueAt = fsrsDueAt else {
            return "未排程"
        }
        let deltaSeconds = dueAt.timeIntervalSince(now)
        if deltaSeconds <= 0 {
            return "今日待複習"
        }
        let days = max(1, Int(ceil(deltaSeconds / FSRSEngine.secondsPerDay)))
        return "\(days) 天後複習"
    }

    public init(
        id: String? = nil,
        kind: MorphemeKind,
        morphemeId: String,
        familiarity: Familiarity,
        fsrsStability: Double,
        fsrsDifficulty: Double,
        fsrsDueAt: Date?,
        fsrsReps: Int,
        fsrsLapses: Int,
        fsrsLastReviewAt: Date?,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        let trimmedId = morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id ?? "\(kind.rawValue):\(trimmedId)"
        self.kind = kind
        self.morphemeId = trimmedId
        self.familiarity = familiarity
        self.fsrsStability = fsrsStability
        self.fsrsDifficulty = fsrsDifficulty
        self.fsrsDueAt = fsrsDueAt
        self.fsrsReps = max(0, fsrsReps)
        self.fsrsLapses = max(0, fsrsLapses)
        self.fsrsLastReviewAt = fsrsLastReviewAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Tracks recently visited morphemes (roots, prefixes, suffixes) for the Hub "繼續學習" shelf.
public struct MorphemeRecentVisit: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: MorphemeKind
    public let morphemeId: String
    public let visitedAt: Date
    public let updatedAt: Date

    public init(
        id: String? = nil,
        kind: MorphemeKind,
        morphemeId: String,
        visitedAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        let trimmedId = morphemeId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id ?? "\(kind.rawValue):\(trimmedId)"
        self.kind = kind
        self.morphemeId = trimmedId
        self.visitedAt = visitedAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Active Affix Catalog & Grouping Policy

public enum MorphemeCategoryPolicy {
    /// Canonical semantic groups for prefixes (aligned with `affixes.categories_zh_json` and ADR-0013).
    public static let prefixCategoryOrder: [String] = [
        "否定／相反",
        "方向／位置",
        "時間／順序",
        "程度／數量",
        "共同／關係",
        "使動"
    ]

    /// Canonical POS groups for suffixes (aligned with `affixes.categories_zh_json` and ADR-0013).
    public static let suffixCategoryOrder: [String] = [
        "名詞",
        "形容詞",
        "動詞",
        "副詞",
        "數詞"
    ]

    public static func canonicalOrder(for kind: WordAffixKind) -> [String] {
        switch kind {
        case .prefix: return prefixCategoryOrder
        case .suffix: return suffixCategoryOrder
        }
    }

    public static func displayTitle(for categoryKey: String, kind: WordAffixKind) -> String {
        switch kind {
        case .prefix:
            switch categoryKey {
            case "否定／相反": return "否定與相反"
            case "方向／位置": return "方向與位置"
            case "時間／順序": return "時間與順序"
            case "程度／數量": return "程度與數量"
            case "共同／關係": return "共同與關係"
            case "使動": return "使動"
            default: return categoryKey
            }
        case .suffix:
            switch categoryKey {
            case "名詞": return "名詞後綴"
            case "形容詞": return "形容詞後綴"
            case "動詞": return "動詞後綴"
            case "副詞": return "副詞後綴"
            case "數詞": return "數詞後綴"
            default: return categoryKey
            }
        }
    }

    public static func highFrequencyDerivativeCount(for words: [WordRootCognateRecord]) -> Int {
        words.filter { $0.wordFreq >= WordRootLibraryPolicy.commonFrequencyThreshold }.count
    }

    public static func isHigherFrequencyAffixOrder(
        lhsHighFreq: Int,
        lhsTotal: Int,
        lhsMaxFreq: Double,
        lhsCanonical: String,
        lhsId: String,
        rhsHighFreq: Int,
        rhsTotal: Int,
        rhsMaxFreq: Double,
        rhsCanonical: String,
        rhsId: String
    ) -> Bool {
        if lhsHighFreq != rhsHighFreq { return lhsHighFreq > rhsHighFreq }
        if lhsTotal != rhsTotal { return lhsTotal > rhsTotal }
        if abs(lhsMaxFreq - rhsMaxFreq) > 1e-6 { return lhsMaxFreq > rhsMaxFreq }
        if lhsCanonical != rhsCanonical { return lhsCanonical < rhsCanonical }
        return lhsId < rhsId
    }
}

/// Cached immutable reference-dictionary catalog entry for a single active affix (≥ 1 non-opaque word).
public struct WordAffixCatalogEntry: Identifiable, Hashable, Sendable {
    public var id: String { affix.affixId }
    public let affix: WordAffixInfo
    /// Non-opaque dictionary words using this affix, sorted by `wordFreq DESC, lemma ASC`.
    public let words: [WordRootCognateRecord]
    public let highFreqWordCount: Int
    public let maxWordFreq: Double

    public var totalWordCount: Int { words.count }

    public var displayForm: String {
        let formatted = affix.kind.formattedSurface(affix.canonicalForm)
        return formatted.isEmpty ? (affix.surfaceForms.first ?? affix.canonicalForm) : formatted
    }

    /// Compact tile heading showing up to 3 assimilated forms (e.g. `in- / im- / il-`).
    public var compactTileTitle: String {
        let forms = affix.surfaceForms.isEmpty ? [displayForm] : affix.surfaceForms
        return Array(forms.prefix(3)).joined(separator: " / ")
    }

    public init(
        affix: WordAffixInfo,
        words: [WordRootCognateRecord],
        highFreqWordCount: Int? = nil
    ) {
        self.affix = affix
        self.words = words
        self.highFreqWordCount = highFreqWordCount ?? MorphemeCategoryPolicy.highFrequencyDerivativeCount(for: words)
        self.maxWordFreq = words.first?.wordFreq ?? 0.0
    }
}

public struct MorphemeAffixLibraryItem: Identifiable, Hashable, Sendable {
    public var id: String { affixId }
    public let affixId: String
    public let kind: WordAffixKind
    public let canonicalForm: String
    public let displayForm: String
    public let compactTileTitle: String
    public let surfaceForms: [String]
    public let origin: String
    public let originDisplayZh: String
    public let categoriesZh: [String]
    public let coreMeaningZh: String
    public let allMeaningsZh: [String]
    public let explanationZh: String
    public let totalWordCount: Int
    public let highFreqWordCount: Int
    public let savedWordCount: Int
    public let maxWordFreq: Double
    public let fsrsState: MorphemeFSRSState?

    public var familiarity: Familiarity? { fsrsState?.familiarity }

    public init(
        affixId: String,
        kind: WordAffixKind,
        canonicalForm: String,
        displayForm: String,
        compactTileTitle: String,
        surfaceForms: [String],
        origin: String,
        originDisplayZh: String,
        categoriesZh: [String],
        coreMeaningZh: String,
        allMeaningsZh: [String],
        explanationZh: String,
        totalWordCount: Int,
        highFreqWordCount: Int,
        savedWordCount: Int,
        maxWordFreq: Double,
        fsrsState: MorphemeFSRSState?
    ) {
        self.affixId = affixId
        self.kind = kind
        self.canonicalForm = canonicalForm
        self.displayForm = displayForm
        self.compactTileTitle = compactTileTitle
        self.surfaceForms = surfaceForms
        self.origin = origin
        self.originDisplayZh = originDisplayZh
        self.categoriesZh = categoriesZh
        self.coreMeaningZh = coreMeaningZh
        self.allMeaningsZh = allMeaningsZh
        self.explanationZh = explanationZh
        self.totalWordCount = totalWordCount
        self.highFreqWordCount = highFreqWordCount
        self.savedWordCount = savedWordCount
        self.maxWordFreq = maxWordFreq
        self.fsrsState = fsrsState
    }
}

public struct MorphemeAffixCategoryGroup: Identifiable, Hashable, Sendable {
    public var id: String { categoryKey }
    public let categoryKey: String
    public let displayTitle: String
    public let items: [MorphemeAffixLibraryItem]
    public let masteredCount: Int

    public init(
        categoryKey: String,
        displayTitle: String,
        items: [MorphemeAffixLibraryItem],
        masteredCount: Int
    ) {
        self.categoryKey = categoryKey
        self.displayTitle = displayTitle
        self.items = items
        self.masteredCount = masteredCount
    }
}

public struct MorphemeAffixAtlasSnapshot: Hashable, Sendable {
    public let kind: WordAffixKind
    public let groups: [MorphemeAffixCategoryGroup]
    public let allItems: [MorphemeAffixLibraryItem]
    public let totalActiveCount: Int
    public let masteredCount: Int
    public let learningCount: Int
    public let unknownCount: Int
    public let dueCount: Int

    public init(
        kind: WordAffixKind,
        groups: [MorphemeAffixCategoryGroup] = [],
        allItems: [MorphemeAffixLibraryItem] = [],
        totalActiveCount: Int = 0,
        masteredCount: Int = 0,
        learningCount: Int = 0,
        unknownCount: Int = 0,
        dueCount: Int = 0
    ) {
        self.kind = kind
        self.groups = groups
        self.allItems = allItems
        self.totalActiveCount = totalActiveCount
        self.masteredCount = masteredCount
        self.learningCount = learningCount
        self.unknownCount = unknownCount
        self.dueCount = dueCount
    }
}

// MARK: - Affix Full-Width Study Page Models

public struct MorphemeAffixMeaningCard: Identifiable, Hashable, Sendable {
    public let id: String
    public let index: Int
    public let title: String
    public let detail: String

    public init(id: String? = nil, index: Int, title: String, detail: String) {
        self.id = id ?? "meaning-\(index)"
        self.index = index
        self.title = title
        self.detail = detail
    }
}

public struct MorphemeAffixDetailWordItem: Identifiable, Hashable, Sendable {
    public var id: String { lemma }
    public let rank: Int
    public let lemma: String
    public let displayForm: String
    public let primaryPos: String
    public let zhBrief: String
    public let wordFreq: Double
    public let breakdown: WordRootBreakdown?
    public let vocabEntry: VocabEntry?

    public var isCollectedInVocab: Bool {
        vocabEntry?.entryKind == .active
    }

    public init(
        rank: Int,
        lemma: String,
        displayForm: String? = nil,
        primaryPos: String,
        zhBrief: String,
        wordFreq: Double,
        breakdown: WordRootBreakdown?,
        vocabEntry: VocabEntry?
    ) {
        self.rank = rank
        self.lemma = lemma
        self.displayForm = displayForm ?? vocabEntry?.displayForm ?? lemma
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.wordFreq = wordFreq
        self.breakdown = breakdown
        self.vocabEntry = vocabEntry
    }
}

public struct MorphemeAffixDetailSnapshot: Hashable, Sendable {
    public let affix: WordAffixInfo
    public let displayForm: String
    public let totalWordCount: Int
    public let fsrsState: MorphemeFSRSState?
    public let meaningCards: [MorphemeAffixMeaningCard]
    public let savedWords: [MorphemeAffixDetailWordItem]
    public let highFrequencyWords: [MorphemeAffixDetailWordItem]

    public var familiarity: Familiarity? { fsrsState?.familiarity }

    public init(
        affix: WordAffixInfo,
        displayForm: String,
        totalWordCount: Int,
        fsrsState: MorphemeFSRSState?,
        meaningCards: [MorphemeAffixMeaningCard],
        savedWords: [MorphemeAffixDetailWordItem],
        highFrequencyWords: [MorphemeAffixDetailWordItem]
    ) {
        self.affix = affix
        self.displayForm = displayForm
        self.totalWordCount = totalWordCount
        self.fsrsState = fsrsState
        self.meaningCards = meaningCards
        self.savedWords = savedWords
        self.highFrequencyWords = highFrequencyWords
    }
}

// MARK: - Hub Overview & Global Morpheme Search Models

public enum MorphemeStatusTone: String, Hashable, Sendable {
    case unknown
    case learning
    case mastered
    case neutral
}

public struct MorphemePillarSummary: Hashable, Sendable {
    public let kind: MorphemeKind
    public let totalCount: Int
    public let masteredCount: Int
    public let learningCount: Int
    public let unknownCount: Int
    public let dueCount: Int
    /// Root-only metrics (0 for prefix/suffix).
    public let rootUnlockedCount: Int
    public let rootInProgressCount: Int

    public var progressFraction: Double {
        guard totalCount > 0 else { return 0 }
        let numerator: Int
        switch kind {
        case .root:
            numerator = max(masteredCount, rootUnlockedCount)
        case .prefix, .suffix:
            numerator = masteredCount
        }
        return min(1.0, max(0.0, Double(numerator) / Double(totalCount)))
    }

    public init(
        kind: MorphemeKind,
        totalCount: Int = 0,
        masteredCount: Int = 0,
        learningCount: Int = 0,
        unknownCount: Int = 0,
        dueCount: Int = 0,
        rootUnlockedCount: Int = 0,
        rootInProgressCount: Int = 0
    ) {
        self.kind = kind
        self.totalCount = totalCount
        self.masteredCount = masteredCount
        self.learningCount = learningCount
        self.unknownCount = unknownCount
        self.dueCount = dueCount
        self.rootUnlockedCount = rootUnlockedCount
        self.rootInProgressCount = rootInProgressCount
    }
}

public struct MorphemeContinueItem: Identifiable, Hashable, Sendable {
    public var id: String { "\(kind.rawValue):\(morphemeId)" }
    public let kind: MorphemeKind
    public let morphemeId: String
    public let displayTitle: String
    public let coreMeaningZh: String
    public let statusSubtitle: String
    public let statusTone: MorphemeStatusTone
    public let lastActivityAt: Date

    public init(
        kind: MorphemeKind,
        morphemeId: String,
        displayTitle: String,
        coreMeaningZh: String,
        statusSubtitle: String,
        statusTone: MorphemeStatusTone,
        lastActivityAt: Date
    ) {
        self.kind = kind
        self.morphemeId = morphemeId
        self.displayTitle = displayTitle
        self.coreMeaningZh = coreMeaningZh
        self.statusSubtitle = statusSubtitle
        self.statusTone = statusTone
        self.lastActivityAt = lastActivityAt
    }
}

public struct MorphemeHubSnapshot: Hashable, Sendable {
    public let rootPillar: MorphemePillarSummary
    public let prefixPillar: MorphemePillarSummary
    public let suffixPillar: MorphemePillarSummary
    public let continueItems: [MorphemeContinueItem]

    public var totalActiveMorphemeCount: Int {
        rootPillar.totalCount + prefixPillar.totalCount + suffixPillar.totalCount
    }

    public var totalDueMorphemeCount: Int {
        rootPillar.dueCount + prefixPillar.dueCount + suffixPillar.dueCount
    }

    public init(
        rootPillar: MorphemePillarSummary = MorphemePillarSummary(kind: .root),
        prefixPillar: MorphemePillarSummary = MorphemePillarSummary(kind: .prefix),
        suffixPillar: MorphemePillarSummary = MorphemePillarSummary(kind: .suffix),
        continueItems: [MorphemeContinueItem] = []
    ) {
        self.rootPillar = rootPillar
        self.prefixPillar = prefixPillar
        self.suffixPillar = suffixPillar
        self.continueItems = continueItems
    }
}

public struct MorphemeSearchHit: Identifiable, Hashable, Sendable {
    public var id: String { "\(kind.rawValue):\(morphemeId)" }
    public let kind: MorphemeKind
    public let morphemeId: String
    public let displayTitle: String
    public let variantSummary: String
    public let coreMeaningZh: String
    public let totalWordCount: Int
    public let familiarity: Familiarity?
    public let matchedExampleLemma: String?
    public let relevanceScore: Int

    public init(
        kind: MorphemeKind,
        morphemeId: String,
        displayTitle: String,
        variantSummary: String,
        coreMeaningZh: String,
        totalWordCount: Int,
        familiarity: Familiarity?,
        matchedExampleLemma: String? = nil,
        relevanceScore: Int = 0
    ) {
        self.kind = kind
        self.morphemeId = morphemeId
        self.displayTitle = displayTitle
        self.variantSummary = variantSummary
        self.coreMeaningZh = coreMeaningZh
        self.totalWordCount = totalWordCount
        self.familiarity = familiarity
        self.matchedExampleLemma = matchedExampleLemma
        self.relevanceScore = relevanceScore
    }
}

public struct MorphemeSearchSnapshot: Hashable, Sendable {
    public let query: String
    public let roots: [MorphemeSearchHit]
    public let prefixes: [MorphemeSearchHit]
    public let suffixes: [MorphemeSearchHit]

    public var totalCount: Int {
        roots.count + prefixes.count + suffixes.count
    }

    public var isEmpty: Bool {
        totalCount == 0
    }

    public init(
        query: String = "",
        roots: [MorphemeSearchHit] = [],
        prefixes: [MorphemeSearchHit] = [],
        suffixes: [MorphemeSearchHit] = []
    ) {
        self.query = query
        self.roots = roots
        self.prefixes = prefixes
        self.suffixes = suffixes
    }
}
