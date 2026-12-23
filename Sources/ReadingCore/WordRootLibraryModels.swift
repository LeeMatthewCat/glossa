import Foundation

// MARK: - Root Library Policy & Models (Phase 6-2, ADR-0012, #135)

public enum WordRootLibraryPolicy {
    /// Maximum number of words in a root's dynamic "common" zone before unlocking the root quiz.
    public static let maxCommonWordCount: Int = 25
    /// Zipf word frequency threshold (`entries.word_freq`) for dynamic common/uncommon cutoff.
    public static let commonFrequencyThreshold: Double = 3.3
    /// Minimum fallback common count when all words in a root fall below `commonFrequencyThreshold`.
    public static let fallbackMinimumCommonCount: Int = 5

    /// Dynamically partitions a frequency-sorted cognate list into common vs. uncommon words.
    /// - Always returns `0` for an empty list.
    /// - Caps the common zone at `maxCommonWordCount` (25).
    /// - Guarantees at least `min(total, fallbackMinimumCommonCount)` when no word meets `commonFrequencyThreshold`.
    public static func commonWordCount(for sortedWords: [WordRootCognateRecord]) -> Int {
        let total = sortedWords.count
        guard total > 0 else { return 0 }
        let highFreqCount = sortedWords
            .prefix(maxCommonWordCount)
            .filter { $0.wordFreq >= commonFrequencyThreshold }
            .count
        if highFreqCount > 0 {
            return highFreqCount
        }
        return min(total, fallbackMinimumCommonCount)
    }

    /// Deterministic high-frequency ordering shared by `ReferenceDictionary.rootLibraryCatalog()`
    /// and `ReadingService.queryRootLibrary(sort: .highFrequency)`.
    public static func isHigherFrequencyOrder(
        lhsCommon: Int,
        lhsTotal: Int,
        lhsMaxFreq: Double,
        lhsSurface: String,
        lhsId: String,
        rhsCommon: Int,
        rhsTotal: Int,
        rhsMaxFreq: Double,
        rhsSurface: String,
        rhsId: String
    ) -> Bool {
        if lhsCommon != rhsCommon { return lhsCommon > rhsCommon }
        if lhsTotal != rhsTotal { return lhsTotal > rhsTotal }
        if abs(lhsMaxFreq - rhsMaxFreq) > 1e-6 { return lhsMaxFreq > rhsMaxFreq }
        if lhsSurface != rhsSurface { return lhsSurface < rhsSurface }
        return lhsId < rhsId
    }
}

public enum WordRootLibraryFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case all
    case quizUnlocked = "quiz_unlocked"
    case inProgress = "in_progress"
    case notStarted = "not_started"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .all: return "全部"
        case .quizUnlocked: return "可測驗"
        case .inProgress: return "學習中"
        case .notStarted: return "未開始"
        }
    }
}

public enum WordRootLibrarySort: String, CaseIterable, Hashable, Sendable, Identifiable {
    case highFrequency = "high_frequency"
    case totalWordCount = "total_word_count"
    case alphabetical = "alphabetical"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .highFrequency: return "高頻優先"
        case .totalWordCount: return "收錄最多"
        case .alphabetical: return "字母排序"
        }
    }
}

public enum WordRootProgressStatus: String, Codable, Hashable, Sendable {
    case notStarted = "not_started"
    case inProgress = "in_progress"
    case quizUnlocked = "quiz_unlocked"
}

public struct WordRootBrowseProgress: Identifiable, Hashable, Sendable {
    public let id: String
    public let allomorphId: String
    public let rootId: String
    /// Monotonic high-water count of viewed words (`0...totalWordCount`).
    public let viewedCount: Int
    /// Last card index visited (0-based).
    public let lastViewedIndex: Int
    /// Snapshot of dynamic common cutoff when progress was last saved.
    public let commonWordCount: Int
    public let isQuizUnlocked: Bool
    public let unlockedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String? = nil,
        allomorphId: String,
        rootId: String,
        viewedCount: Int,
        lastViewedIndex: Int,
        commonWordCount: Int,
        isQuizUnlocked: Bool,
        unlockedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id ?? allomorphId
        self.allomorphId = allomorphId
        self.rootId = rootId
        self.viewedCount = max(0, viewedCount)
        self.lastViewedIndex = max(0, lastViewedIndex)
        self.commonWordCount = max(0, commonWordCount)
        self.isQuizUnlocked = isQuizUnlocked
        self.unlockedAt = unlockedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Cached immutable reference-dictionary catalog entry for a single active same-spelling root allomorph.
public struct WordRootCatalogEntry: Identifiable, Hashable, Sendable {
    public var id: String { allomorph.allomorphId }
    public let root: WordRootInfo
    public let allomorph: WordRootAllomorph
    /// Non-opaque words sharing this exact spelling, sorted by `wordFreq DESC, lemma ASC`.
    public let words: [WordRootCognateRecord]
    public let commonWordCount: Int
    public let maxWordFreq: Double

    public var totalWordCount: Int { words.count }
    public var uncommonWordCount: Int { max(0, words.count - commonWordCount) }

    public init(
        root: WordRootInfo,
        allomorph: WordRootAllomorph,
        words: [WordRootCognateRecord],
        commonWordCount: Int? = nil
    ) {
        self.root = root
        self.allomorph = allomorph
        self.words = words
        self.commonWordCount = commonWordCount ?? WordRootLibraryPolicy.commonWordCount(for: words)
        self.maxWordFreq = words.first?.wordFreq ?? 0.0
    }
}

public struct WordRootLibraryItem: Identifiable, Hashable, Sendable {
    public var id: String { allomorphId }
    public let allomorphId: String
    public let rootId: String
    public let familyId: String
    public let surfaceForm: String
    public let origin: String
    public let originDisplayZh: String
    public let originChipDisplayZh: String
    public let coreMeaningZh: String
    public let explanationZh: String
    public let etymologyNote: String
    public let totalWordCount: Int
    public let commonWordCount: Int
    public let savedWordCount: Int
    public let unknownWordCount: Int
    public let learningWordCount: Int
    public let masteredWordCount: Int
    public let viewedCount: Int
    public let lastViewedIndex: Int
    public let isQuizUnlocked: Bool
    public let maxWordFreq: Double
    /// Independent morpheme FSRS familiarity (Phase 6-3, ADR-0013), `nil` when not yet tracked.
    public let morphemeFamiliarity: Familiarity?

    /// Uppercase A–Z initial letter for root atlas quick-jump indexing.
    public var initialLetter: String {
        for scalar in surfaceForm.uppercased().unicodeScalars {
            if scalar.value >= 65 && scalar.value <= 90 {
                return String(scalar)
            }
        }
        return "#"
    }

    public var uncommonWordCount: Int {
        max(0, totalWordCount - commonWordCount)
    }

    public var progressStatus: WordRootProgressStatus {
        if isQuizUnlocked { return .quizUnlocked }
        if viewedCount > 0 { return .inProgress }
        return .notStarted
    }

    public var viewedCommonCount: Int {
        min(viewedCount, commonWordCount)
    }

    public var remainingCommonWordCount: Int {
        max(0, commonWordCount - viewedCommonCount)
    }

    public var commonProgressPercent: Int {
        guard commonWordCount > 0 else { return 0 }
        return Int((Double(viewedCommonCount) / Double(commonWordCount) * 100.0).rounded())
    }

    /// 0-based index of the next unread card when resuming an in-progress root (e.g. viewed 10 -> index 10 = #11).
    public var nextResumeIndex: Int {
        guard totalWordCount > 0 else { return 0 }
        if viewedCount <= 0 { return 0 }
        return min(viewedCount, totalWordCount - 1)
    }

    /// Dynamic quiz scope word count (`1...N`, where `N >= commonWordCount`) when launching quiz from Root Library.
    public var quizScopeWordCount: Int {
        guard isQuizUnlocked, totalWordCount > 0 else { return 0 }
        return min(totalWordCount, max(commonWordCount, viewedCount))
    }

    public init(
        allomorphId: String,
        rootId: String,
        familyId: String,
        surfaceForm: String,
        origin: String,
        originDisplayZh: String,
        originChipDisplayZh: String,
        coreMeaningZh: String,
        explanationZh: String,
        etymologyNote: String,
        totalWordCount: Int,
        commonWordCount: Int,
        savedWordCount: Int,
        unknownWordCount: Int,
        learningWordCount: Int,
        masteredWordCount: Int,
        viewedCount: Int,
        lastViewedIndex: Int,
        isQuizUnlocked: Bool,
        maxWordFreq: Double,
        morphemeFamiliarity: Familiarity? = nil
    ) {
        self.allomorphId = allomorphId
        self.rootId = rootId
        self.familyId = familyId
        self.surfaceForm = surfaceForm
        self.origin = origin
        self.originDisplayZh = originDisplayZh
        self.originChipDisplayZh = originChipDisplayZh
        self.coreMeaningZh = coreMeaningZh
        self.explanationZh = explanationZh
        self.etymologyNote = etymologyNote
        self.totalWordCount = totalWordCount
        self.commonWordCount = commonWordCount
        self.savedWordCount = savedWordCount
        self.unknownWordCount = unknownWordCount
        self.learningWordCount = learningWordCount
        self.masteredWordCount = masteredWordCount
        self.viewedCount = min(max(0, viewedCount), totalWordCount)
        self.lastViewedIndex = totalWordCount > 0 ? min(max(0, lastViewedIndex), totalWordCount - 1) : 0
        self.isQuizUnlocked = isQuizUnlocked
        self.maxWordFreq = maxWordFreq
        self.morphemeFamiliarity = morphemeFamiliarity
    }
}

public struct WordRootLibraryCounts: Hashable, Sendable {
    public let all: Int
    public let quizUnlocked: Int
    public let inProgress: Int
    public let notStarted: Int

    public init(
        all: Int = 0,
        quizUnlocked: Int = 0,
        inProgress: Int = 0,
        notStarted: Int = 0
    ) {
        self.all = all
        self.quizUnlocked = quizUnlocked
        self.inProgress = inProgress
        self.notStarted = notStarted
    }
}

public struct WordRootLibrarySnapshot: Hashable, Sendable {
    public let items: [WordRootLibraryItem]
    public let counts: WordRootLibraryCounts
    public let totalCatalogCount: Int
    /// Distinct uppercase A–Z letters available in the current filtered set, sorted alphabetically.
    public let availableInitialLetters: [String]

    public init(
        items: [WordRootLibraryItem] = [],
        counts: WordRootLibraryCounts = .init(),
        totalCatalogCount: Int = 0,
        availableInitialLetters: [String] = []
    ) {
        self.items = items
        self.counts = counts
        self.totalCatalogCount = totalCatalogCount
        self.availableInitialLetters = availableInitialLetters
    }
}

public struct WordRootLibraryWordItem: Identifiable, Hashable, Sendable {
    public var id: String { lemma }
    /// 1-based frequency rank inside this root (`#1`, `#2`, ...).
    public let rank: Int
    public let lemma: String
    public let primaryPos: String
    public let zhBrief: String
    public let wordFreq: Double
    public let classification: WordMorphemeClassification
    public let isCommon: Bool
    public let breakdown: WordRootBreakdown?
    public let vocabEntry: VocabEntry?

    public var isCollectedInVocab: Bool {
        guard let entry = vocabEntry else { return false }
        return entry.entryKind == .active
    }

    public init(
        rank: Int,
        lemma: String,
        primaryPos: String,
        zhBrief: String,
        wordFreq: Double,
        classification: WordMorphemeClassification,
        isCommon: Bool,
        breakdown: WordRootBreakdown?,
        vocabEntry: VocabEntry?
    ) {
        self.rank = rank
        self.lemma = lemma
        self.primaryPos = primaryPos
        self.zhBrief = zhBrief
        self.wordFreq = wordFreq
        self.classification = classification
        self.isCommon = isCommon
        self.breakdown = breakdown
        self.vocabEntry = vocabEntry
    }
}

public struct WordRootDetailSnapshot: Hashable, Sendable {
    public let summary: WordRootLibraryItem
    public let root: WordRootInfo
    public let allomorph: WordRootAllomorph
    public let familyAllomorphs: [WordRootAllomorph]
    public let words: [WordRootLibraryWordItem]
    public let morphemeFSRSState: MorphemeFSRSState?

    public var commonWords: [WordRootLibraryWordItem] {
        words.filter(\.isCommon)
    }

    public var uncommonWords: [WordRootLibraryWordItem] {
        words.filter { !$0.isCommon }
    }

    public init(
        summary: WordRootLibraryItem,
        root: WordRootInfo,
        allomorph: WordRootAllomorph,
        familyAllomorphs: [WordRootAllomorph],
        words: [WordRootLibraryWordItem],
        morphemeFSRSState: MorphemeFSRSState? = nil
    ) {
        self.summary = summary
        self.root = root
        self.allomorph = allomorph
        self.familyAllomorphs = familyAllomorphs
        self.words = words
        self.morphemeFSRSState = morphemeFSRSState
    }
}
