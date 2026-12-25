import Foundation

// MARK: - Shared Unfinished Quiz Session Expiry Policy (#139, #147, #160, #166)

/// Single source of truth for unfinished quiz retention (`max(endOfLocalDay, exitedAt + 1 hour)`)
/// shared across Daily Quiz, Tag Cram Quiz, Root Quiz, and Morpheme Quiz.
public enum QuizSessionExpiryPolicy {
    public static let midnightGraceSeconds: TimeInterval = 3_600

    /// Computes unfinished session retention deadline: `max(endOfLocalDay, exitedAt + 1 hour)`.
    /// Returns `isMidnightGraceActive = true` when exiting within 1 hour of midnight (e.g. `23:49 -> 00:49`).
    public static func computeExpiry(
        exitedAt: Date,
        calendar: Calendar = .current
    ) -> (expiresAt: Date, isMidnightGraceActive: Bool) {
        let startOfDay = calendar.startOfDay(for: exitedAt)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)
            ?? exitedAt.addingTimeInterval(midnightGraceSeconds)
        let graceDeadline = exitedAt.addingTimeInterval(midnightGraceSeconds)
        if graceDeadline > endOfDay {
            return (graceDeadline, true)
        }
        return (endOfDay, false)
    }

    /// Returns true when `expiresAt` extends strictly past the end of `savedAt`'s local calendar day
    /// (handles `23:00:01 -> 00:00:01` as well as `23:49 -> 00:49` without minute heuristics).
    public static func isMidnightGrace(
        savedAt: Date,
        expiresAt: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let startOfDay = calendar.startOfDay(for: savedAt)
        guard let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) else {
            return false
        }
        return expiresAt > endOfDay
    }

    public static func isActive(expiresAt: Date, at now: Date) -> Bool {
        expiresAt > now
    }

    public static func formatClockHHmm(_ date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }
}

/// Backwards-compatible alias kept for callers referencing the original Phase 6-2 name.
public typealias RootQuizSessionPolicy = QuizSessionExpiryPolicy

/// Shared expiry helpers for persisted unfinished quiz sessions across all quiz modes.
public protocol UnfinishedQuizSessionExpiring {
    var updatedAt: Date { get }
    var expiresAt: Date { get }
}

public extension UnfinishedQuizSessionExpiring {
    func isMidnightGrace(calendar: Calendar = .current) -> Bool {
        QuizSessionExpiryPolicy.isMidnightGrace(savedAt: updatedAt, expiresAt: expiresAt, calendar: calendar)
    }

    func expiryClockHHmm(calendar: Calendar = .current) -> String {
        QuizSessionExpiryPolicy.formatClockHHmm(expiresAt, calendar: calendar)
    }

    func isActive(at now: Date) -> Bool {
        QuizSessionExpiryPolicy.isActive(expiresAt: expiresAt, at: now)
    }
}

/// Stage of the centered flashcard quiz flow.
public enum QuizStage: String, Codable, Hashable, Sendable {
    case home
    case card
    case checkpoint
    case wrapup
    case done
}

/// User-selected scope checkboxes on the quiz home screen.
public struct QuizScopeOptions: Hashable, Sendable {
    public var includePosFamily: Bool
    public var includeRelated: Bool

    public init(includePosFamily: Bool = false, includeRelated: Bool = false) {
        self.includePosFamily = includePosFamily
        self.includeRelated = includeRelated
    }
}

/// Summary metrics shown on the quiz home screen and sidebar badge.
public struct QuizHomeSummary: Hashable, Sendable {
    public let dueActiveCount: Int
    public let handedOffCramCount: Int
    public let posFamilyAvailableCount: Int
    public let relatedAvailableCount: Int
    public let nextRoundCount: Int
    public let earlyPracticeAvailableCount: Int
    public let inProgressDailySession: FormalQuizSessionRecord?
    public let inProgressTagCramSessions: [FormalQuizSessionRecord]

    /// Total daily due count shared by the sidebar badge and Quiz Home daily review card
    /// (due active words + capped handed-off cram words, with identical same-day Root Quiz dedup).
    public var totalDailyDueCount: Int {
        dueActiveCount + handedOffCramCount
    }

    public init(
        dueActiveCount: Int = 0,
        handedOffCramCount: Int = 0,
        posFamilyAvailableCount: Int = 0,
        relatedAvailableCount: Int = 0,
        nextRoundCount: Int = 0,
        earlyPracticeAvailableCount: Int = 0,
        inProgressDailySession: FormalQuizSessionRecord? = nil,
        inProgressTagCramSessions: [FormalQuizSessionRecord] = []
    ) {
        self.dueActiveCount = dueActiveCount
        self.handedOffCramCount = handedOffCramCount
        self.posFamilyAvailableCount = posFamilyAvailableCount
        self.relatedAvailableCount = relatedAvailableCount
        self.nextRoundCount = nextRoundCount
        self.earlyPracticeAvailableCount = earlyPracticeAvailableCount
        self.inProgressDailySession = inProgressDailySession
        self.inProgressTagCramSessions = inProgressTagCramSessions
    }
}

/// Session mode for persisted unfinished formal flashcard quizzes (Daily Quiz & Tag Cram, Phase 7-2 #160).
public enum FormalQuizSessionKind: String, Codable, Hashable, Sendable {
    case daily = "daily"
    case tagCram = "tag_cram"
}

/// One remaining unanswered card slot in a persisted formal quiz session.
public struct FormalQuizRemainingSlot: Codable, Hashable, Sendable {
    public let lemma: String
    public let isAnchor: Bool

    public init(lemma: String, isAnchor: Bool = false) {
        self.lemma = lemma
        self.isAnchor = isAnchor
    }
}

/// Persisted unfinished session for Daily Quiz (`字卡測驗`) or Tag Cram Quiz (`標籤刷題`) (#160).
/// Uses the same expiry policy as Root Quiz: `max(endOfLocalDay, exitedAt + 1 hour)`.
public struct FormalQuizSessionRecord: Identifiable, Hashable, Sendable, UnfinishedQuizSessionExpiring {
    public static let dailySessionKey = "daily"

    public static func tagCramSessionKey(tagName: String) -> String {
        "tag:\(ReadingService.normalizeTagName(tagName).lowercased())"
    }

    public let id: String
    public let sessionKey: String
    public let kind: FormalQuizSessionKind
    public let tagName: String?
    public let isEarlyPractice: Bool
    public let stage: QuizStage
    public let scope: QuizScopeOptions
    public let roundNumber: Int
    public let totalCount: Int
    public let answeredCount: Int
    public let againCount: Int
    public let goodCount: Int
    public let totalReviewed: Int
    public let handedOffCramCount: Int
    public let remainingSlots: [FormalQuizRemainingSlot]
    public let roundWrongLemmas: [String]
    public let accumulatedWrongLemmas: [String]
    public let sessionGoodLemmas: [String]
    public let expiresAt: Date
    public let createdAt: Date
    public let updatedAt: Date

    public var remainingCount: Int { remainingSlots.count }

    public init(
        id: String? = nil,
        sessionKey: String,
        kind: FormalQuizSessionKind,
        tagName: String? = nil,
        isEarlyPractice: Bool = false,
        stage: QuizStage = .card,
        scope: QuizScopeOptions = .init(),
        roundNumber: Int = 1,
        totalCount: Int,
        answeredCount: Int,
        againCount: Int = 0,
        goodCount: Int = 0,
        totalReviewed: Int = 0,
        handedOffCramCount: Int = 0,
        remainingSlots: [FormalQuizRemainingSlot],
        roundWrongLemmas: [String] = [],
        accumulatedWrongLemmas: [String] = [],
        sessionGoodLemmas: [String] = [],
        expiresAt: Date,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id ?? sessionKey
        self.sessionKey = sessionKey
        self.kind = kind
        self.tagName = tagName
        self.isEarlyPractice = isEarlyPractice
        self.stage = stage
        self.scope = scope
        self.roundNumber = roundNumber
        self.totalCount = totalCount
        self.answeredCount = answeredCount
        self.againCount = againCount
        self.goodCount = goodCount
        self.totalReviewed = totalReviewed
        self.handedOffCramCount = handedOffCramCount
        self.remainingSlots = remainingSlots
        self.roundWrongLemmas = roundWrongLemmas
        self.accumulatedWrongLemmas = accumulatedWrongLemmas
        self.sessionGoodLemmas = sessionGoodLemmas
        self.expiresAt = expiresAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Unified quiz rating covering active 2-key (`again` / `good`) and extended 3-key (`again` / `extendedLearning` / `extendedMastered`).
public enum QuizRating: String, Codable, Hashable, Sendable {
    case again
    case good
    case extendedLearning = "extended_learning"
    case extendedMastered = "extended_mastered"

    public var displayTitle: String {
        switch self {
        case .again: return "不會"
        case .good: return "會"
        case .extendedLearning: return "不熟"
        case .extendedMastered: return "已掌握"
        }
    }

    public var isWrong: Bool {
        self == .again
    }

    public var fsrsRating: FSRSRating {
        self == .again ? .again : .good
    }
}

/// Contextual sentence hint shown when pressing `E` on the front of a flashcard.
public struct QuizHintSentence: Hashable, Sendable {
    public let sentence: String
    public let sourceLabel: String
    public let isFromArticle: Bool
    public let matchedSurfaceForms: [String]
    public let translationZh: String?
    public let articleId: String?
    public let focusIndex: Int?

    public init(
        sentence: String,
        sourceLabel: String,
        isFromArticle: Bool,
        matchedSurfaceForms: [String] = [],
        translationZh: String? = nil,
        articleId: String? = nil,
        focusIndex: Int? = nil
    ) {
        self.sentence = sentence
        self.sourceLabel = sourceLabel
        self.isFromArticle = isFromArticle
        self.matchedSurfaceForms = matchedSurfaceForms
        self.translationZh = translationZh
        self.articleId = articleId
        self.focusIndex = focusIndex
    }
}

/// A single flashcard queued in a quiz round or wrapup session.
public struct QuizCardItem: Identifiable, Hashable, Sendable {
    public var id: String {
        if entry.isProperNoun {
            return "\(entry.lemma)#proper"
        }
        return "\(entry.lemma)#\(isAnchor ? "anchor" : "main")"
    }
    public let entry: VocabEntry
    public let dictionaryEntry: DictionaryEntry?
    public let hintSentence: QuizHintSentence?
    public let isAnchor: Bool
    public let isUncollectedInRootQuiz: Bool
    public let rootAllomorphId: String?
    public let wordRootBreakdown: WordRootBreakdown?
    public let masteredRootAnchors: [SavedRootCognateItem]

    public init(
        entry: VocabEntry,
        dictionaryEntry: DictionaryEntry?,
        hintSentence: QuizHintSentence?,
        isAnchor: Bool = false,
        isUncollectedInRootQuiz: Bool = false,
        rootAllomorphId: String? = nil,
        wordRootBreakdown: WordRootBreakdown? = nil,
        masteredRootAnchors: [SavedRootCognateItem] = []
    ) {
        self.entry = entry
        self.dictionaryEntry = dictionaryEntry
        self.hintSentence = hintSentence
        self.isAnchor = isAnchor
        self.isUncollectedInRootQuiz = isUncollectedInRootQuiz
        self.rootAllomorphId = rootAllomorphId
        self.wordRootBreakdown = wordRootBreakdown
        self.masteredRootAnchors = masteredRootAnchors
    }

    public var lemma: String { entry.lemma }
    public var displayWord: String { entry.displayForm.isEmpty ? entry.lemma : entry.displayForm }
    public var ipa: String { dictionaryEntry?.ipa ?? "" }
    public var definitions: [DictionaryDefinition] { dictionaryEntry?.definitions ?? [] }
    public var examples: [DictionaryExample] { dictionaryEntry?.examples ?? [] }
    public var usesThreeKeyInitialRating: Bool {
        entry.entryKind.isExtended || entry.entryKind == .cramStaged
    }
}

/// Result returned when rating a quiz card in a session.
public struct QuizRatingFeedback: Hashable, Sendable {
    public let lemma: String
    public let rating: FSRSRating
    public let quizRating: QuizRating
    public let wasExtended: Bool
    public let wasAnchor: Bool
    public let updatedEntry: VocabEntry?
    public let outcome: FSRSReviewOutcome?
    public let intervalLabel: String

    public init(
        lemma: String,
        rating: FSRSRating,
        quizRating: QuizRating? = nil,
        wasExtended: Bool,
        wasAnchor: Bool,
        updatedEntry: VocabEntry?,
        outcome: FSRSReviewOutcome?,
        intervalLabel: String
    ) {
        self.lemma = lemma
        self.rating = rating
        self.quizRating = quizRating ?? (rating == .again ? .again : .good)
        self.wasExtended = wasExtended
        self.wasAnchor = wasAnchor
        self.updatedEntry = updatedEntry
        self.outcome = outcome
        self.intervalLabel = intervalLabel
    }
}

/// Plan produced for Round 2+ continuation (up to 5 carry-over wrong cards interleaved into fresh due cards).
public struct QuizContinuationPlan: Hashable, Sendable {
    public let cards: [QuizCardItem]
    public let carryOverLemmas: [String]
    public let freshDueLemmas: [String]
    public let deferredWrongLemmas: [String]

    public init(
        cards: [QuizCardItem] = [],
        carryOverLemmas: [String] = [],
        freshDueLemmas: [String] = [],
        deferredWrongLemmas: [String] = []
    ) {
        self.cards = cards
        self.carryOverLemmas = carryOverLemmas
        self.freshDueLemmas = freshDueLemmas
        self.deferredWrongLemmas = deferredWrongLemmas
    }

    public var totalCount: Int { cards.count }
}

/// Result returned when rating a card inside a Tag Cram (`標籤刷題`) session (#52).
public struct TagCramReviewResult: Hashable, Sendable {
    public let entry: VocabEntry
    public let outcome: FSRSReviewOutcome?
    public let didMutateFSRS: Bool
    public let shouldRequeueInRound: Bool
    public let intervalLabel: String

    public init(
        entry: VocabEntry,
        outcome: FSRSReviewOutcome?,
        didMutateFSRS: Bool,
        shouldRequeueInRound: Bool,
        intervalLabel: String
    ) {
        self.entry = entry
        self.outcome = outcome
        self.didMutateFSRS = didMutateFSRS
        self.shouldRequeueInRound = shouldRequeueInRound
        self.intervalLabel = intervalLabel
    }
}

// MARK: - Root Quiz Models & Bidirectional Daily Dedup (Phase 6-2.4 / 6-2.5, ADR-0012, #137, #139)

public enum DailyQuizReviewChannel: String, Codable, Hashable, Sendable {
    case daily
    case rootQuiz = "root_quiz"
}

public enum RootQuizScopeMode: String, Codable, CaseIterable, Hashable, Sendable {
    case collectedOnly = "collected_only"
    case allWords = "all_words"

    public var displayTitle: String {
        switch self {
        case .collectedOnly: return "僅考單字庫"
        case .allWords: return "全部都考"
        }
    }
}

public struct RootQuizDeckItem: Identifiable, Hashable, Sendable {
    public var id: String { allomorphId }
    public let allomorphId: String
    public let rootId: String
    public let surfaceForm: String
    public let coreMeaningZh: String
    public let totalWordCount: Int
    public let commonWordCount: Int
    public let viewedCount: Int
    public let savedWordCount: Int
    public let excludedByDailyTodayCount: Int
    public let availableCollectedCount: Int
    public let availableAllWordsCount: Int
    public let isQuizUnlocked: Bool

    public var viewedCommonCount: Int { min(viewedCount, commonWordCount) }
    public var remainingCommonWordCount: Int { max(0, commonWordCount - viewedCommonCount) }

    public init(
        allomorphId: String,
        rootId: String,
        surfaceForm: String,
        coreMeaningZh: String,
        totalWordCount: Int,
        commonWordCount: Int,
        viewedCount: Int,
        savedWordCount: Int,
        excludedByDailyTodayCount: Int,
        availableCollectedCount: Int,
        availableAllWordsCount: Int,
        isQuizUnlocked: Bool
    ) {
        self.allomorphId = allomorphId
        self.rootId = rootId
        self.surfaceForm = surfaceForm
        self.coreMeaningZh = coreMeaningZh
        self.totalWordCount = totalWordCount
        self.commonWordCount = commonWordCount
        self.viewedCount = viewedCount
        self.savedWordCount = savedWordCount
        self.excludedByDailyTodayCount = excludedByDailyTodayCount
        self.availableCollectedCount = availableCollectedCount
        self.availableAllWordsCount = availableAllWordsCount
        self.isQuizUnlocked = isQuizUnlocked
    }
}

public struct RootQuizSessionRecord: Identifiable, Hashable, Sendable, UnfinishedQuizSessionExpiring {
    public let id: String
    public let allomorphId: String
    public let surfaceForm: String
    public let scopeMode: RootQuizScopeMode
    public let scopeWordLimit: Int
    public let launchedFromRootLibrary: Bool
    public let totalCount: Int
    public let answeredCount: Int
    public let remainingLemmas: [String]
    public let wrongLemmas: [String]
    public let expiresAt: Date
    public let createdAt: Date
    public let updatedAt: Date

    public var remainingCount: Int { remainingLemmas.count }

    public init(
        id: String? = nil,
        allomorphId: String,
        surfaceForm: String,
        scopeMode: RootQuizScopeMode,
        scopeWordLimit: Int,
        launchedFromRootLibrary: Bool,
        totalCount: Int,
        answeredCount: Int,
        remainingLemmas: [String],
        wrongLemmas: [String] = [],
        expiresAt: Date,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id ?? allomorphId
        self.allomorphId = allomorphId
        self.surfaceForm = surfaceForm
        self.scopeMode = scopeMode
        self.scopeWordLimit = scopeWordLimit
        self.launchedFromRootLibrary = launchedFromRootLibrary
        self.totalCount = totalCount
        self.answeredCount = answeredCount
        self.remainingLemmas = remainingLemmas
        self.wrongLemmas = wrongLemmas
        self.expiresAt = expiresAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct RootQuizHomeSummary: Hashable, Sendable {
    public let inProgressSessions: [RootQuizSessionRecord]
    public let unlockedRoots: [RootQuizDeckItem]
    public let lockedRoots: [RootQuizDeckItem]
    public let dailyExcludedByRootQuizCount: Int

    public init(
        inProgressSessions: [RootQuizSessionRecord] = [],
        unlockedRoots: [RootQuizDeckItem] = [],
        lockedRoots: [RootQuizDeckItem] = [],
        dailyExcludedByRootQuizCount: Int = 0
    ) {
        self.inProgressSessions = inProgressSessions
        self.unlockedRoots = unlockedRoots
        self.lockedRoots = lockedRoots
        self.dailyExcludedByRootQuizCount = dailyExcludedByRootQuizCount
    }
}

public struct RootQuizRoundPlan: Hashable, Sendable {
    public let allomorphId: String
    public let surfaceForm: String
    public let coreMeaningZh: String
    public let scopeMode: RootQuizScopeMode
    public let commonWordCount: Int
    public let scopeWordLimit: Int
    public let launchedFromRootLibrary: Bool
    public let collectedAvailableCount: Int
    public let allWordsAvailableCount: Int
    public let excludedByDailyTodayCount: Int
    public let cards: [QuizCardItem]

    public init(
        allomorphId: String,
        surfaceForm: String,
        coreMeaningZh: String,
        scopeMode: RootQuizScopeMode,
        commonWordCount: Int,
        scopeWordLimit: Int,
        launchedFromRootLibrary: Bool,
        collectedAvailableCount: Int,
        allWordsAvailableCount: Int,
        excludedByDailyTodayCount: Int,
        cards: [QuizCardItem]
    ) {
        self.allomorphId = allomorphId
        self.surfaceForm = surfaceForm
        self.coreMeaningZh = coreMeaningZh
        self.scopeMode = scopeMode
        self.commonWordCount = commonWordCount
        self.scopeWordLimit = scopeWordLimit
        self.launchedFromRootLibrary = launchedFromRootLibrary
        self.collectedAvailableCount = collectedAvailableCount
        self.allWordsAvailableCount = allWordsAvailableCount
        self.excludedByDailyTodayCount = excludedByDailyTodayCount
        self.cards = cards
    }
}

public struct RootQuizReviewResult: Hashable, Sendable {
    public let entry: VocabEntry?
    public let outcome: FSRSReviewOutcome?
    public let didMutateFSRS: Bool
    public let wasNotDuePractice: Bool
    public let wasUncollectedPractice: Bool
    public let shouldRequeueInRound: Bool
    public let intervalLabel: String

    public init(
        entry: VocabEntry?,
        outcome: FSRSReviewOutcome?,
        didMutateFSRS: Bool,
        wasNotDuePractice: Bool,
        wasUncollectedPractice: Bool,
        shouldRequeueInRound: Bool,
        intervalLabel: String
    ) {
        self.entry = entry
        self.outcome = outcome
        self.didMutateFSRS = didMutateFSRS
        self.wasNotDuePractice = wasNotDuePractice
        self.wasUncollectedPractice = wasUncollectedPractice
        self.shouldRequeueInRound = shouldRequeueInRound
        self.intervalLabel = intervalLabel
    }
}

