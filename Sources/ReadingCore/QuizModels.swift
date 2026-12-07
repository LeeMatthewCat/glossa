import Foundation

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

    public init(
        dueActiveCount: Int = 0,
        handedOffCramCount: Int = 0,
        posFamilyAvailableCount: Int = 0,
        relatedAvailableCount: Int = 0,
        nextRoundCount: Int = 0,
        earlyPracticeAvailableCount: Int = 0
    ) {
        self.dueActiveCount = dueActiveCount
        self.handedOffCramCount = handedOffCramCount
        self.posFamilyAvailableCount = posFamilyAvailableCount
        self.relatedAvailableCount = relatedAvailableCount
        self.nextRoundCount = nextRoundCount
        self.earlyPracticeAvailableCount = earlyPracticeAvailableCount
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

    public init(
        entry: VocabEntry,
        dictionaryEntry: DictionaryEntry?,
        hintSentence: QuizHintSentence?,
        isAnchor: Bool = false
    ) {
        self.entry = entry
        self.dictionaryEntry = dictionaryEntry
        self.hintSentence = hintSentence
        self.isAnchor = isAnchor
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

