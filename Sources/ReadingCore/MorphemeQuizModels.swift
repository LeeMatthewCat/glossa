import Foundation

// MARK: - Morpheme Quiz Engine Models (Phase 6-3.4, ADR-0013, #147)

/// Quiz entry mode for the independent Morpheme Quiz.
public enum MorphemeQuizMode: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case dueReview
    case highFreqNew

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .dueReview: return "到期複習"
        case .highFreqNew: return "高頻新詞素抽考"
        }
    }
}

/// Morpheme category filter for a Morpheme Quiz round.
public enum MorphemeQuizScope: String, Codable, Hashable, CaseIterable, Sendable, Identifiable {
    case all
    case roots
    case prefixes
    case suffixes

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .all: return "全部詞素"
        case .roots: return "字根"
        case .prefixes: return "前綴"
        case .suffixes: return "後綴"
        }
    }

    public func matches(_ kind: MorphemeKind) -> Bool {
        switch self {
        case .all: return true
        case .roots: return kind == .root
        case .prefixes: return kind == .prefix
        case .suffixes: return kind == .suffix
        }
    }
}

/// Single choice option in a 4-choice Morpheme Quiz question.
public struct MorphemeQuizOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let text: String
    public let isCorrect: Bool
    public let sourceMorphemeId: String

    public init(
        id: String? = nil,
        text: String,
        isCorrect: Bool,
        sourceMorphemeId: String
    ) {
        self.id = id ?? sourceMorphemeId
        self.text = text
        self.isCorrect = isCorrect
        self.sourceMorphemeId = sourceMorphemeId
    }
}

/// Self-contained 4-choice Morpheme Quiz question with post-answer explanation metadata.
public struct MorphemeQuizQuestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: MorphemeKind
    public let morphemeId: String
    public let stem: String
    public let originDisplayZh: String
    public let promptLineZh: String
    public let options: [MorphemeQuizOption]
    public let correctIndex: Int
    public let variantLineZh: String
    public let exampleSummaryZh: String
    public let coreMeaningZh: String
    public let allMeaningsZh: [String]

    public var identifier: MorphemeIdentifier {
        MorphemeIdentifier(kind: kind, morphemeId: morphemeId)
    }

    public var fullMeaningsLineZh: String {
        let cleaned = allMeaningsZh
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleaned.isEmpty {
            return "完整多義：\(cleaned.joined(separator: "；"))"
        }
        let fallback = coreMeaningZh.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? "" : "完整多義：\(fallback)"
    }

    public init(
        id: String? = nil,
        kind: MorphemeKind,
        morphemeId: String,
        stem: String,
        originDisplayZh: String,
        promptLineZh: String,
        options: [MorphemeQuizOption],
        correctIndex: Int,
        variantLineZh: String,
        exampleSummaryZh: String,
        coreMeaningZh: String,
        allMeaningsZh: [String] = []
    ) {
        self.id = id ?? "\(kind.rawValue):\(morphemeId)"
        self.kind = kind
        self.morphemeId = morphemeId
        self.stem = stem
        self.originDisplayZh = originDisplayZh
        self.promptLineZh = promptLineZh
        self.options = options
        self.correctIndex = correctIndex
        self.variantLineZh = variantLineZh
        self.exampleSummaryZh = exampleSummaryZh
        self.coreMeaningZh = coreMeaningZh
        self.allMeaningsZh = allMeaningsZh
    }
}

/// Persisted unfinished Morpheme Quiz session supporting same-day and midnight +1h grace resume.
public struct MorphemeQuizSessionRecord: Identifiable, Hashable, Sendable {
    public static let activeSessionKey = "active"

    public let id: String
    public let mode: MorphemeQuizMode
    public let scope: MorphemeQuizScope
    public let totalCount: Int
    public let answeredCount: Int
    public let correctCount: Int
    public let remainingItems: [MorphemeIdentifier]
    public let expiresAt: Date
    public let createdAt: Date
    public let updatedAt: Date

    public var remainingCount: Int { remainingItems.count }

    /// Returns true when `expiresAt` extends strictly past midnight of the day the session was saved.
    public func isMidnightGrace(calendar: Calendar = .current) -> Bool {
        RootQuizSessionPolicy.isMidnightGrace(savedAt: updatedAt, expiresAt: expiresAt, calendar: calendar)
    }

    public func expiryClockHHmm(calendar: Calendar = .current) -> String {
        RootQuizSessionPolicy.formatClockHHmm(expiresAt, calendar: calendar)
    }

    public init(
        id: String? = nil,
        mode: MorphemeQuizMode,
        scope: MorphemeQuizScope,
        totalCount: Int,
        answeredCount: Int,
        correctCount: Int,
        remainingItems: [MorphemeIdentifier],
        expiresAt: Date,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id ?? Self.activeSessionKey
        self.mode = mode
        self.scope = scope
        self.totalCount = max(0, totalCount)
        self.answeredCount = max(0, answeredCount)
        self.correctCount = max(0, correctCount)
        self.remainingItems = remainingItems
        self.expiresAt = expiresAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Materialized quiz round ready to be presented by the UI.
public struct MorphemeQuizRoundPlan: Hashable, Sendable {
    public let mode: MorphemeQuizMode
    public let scope: MorphemeQuizScope
    public let questions: [MorphemeQuizQuestion]
    public let totalCount: Int
    public let priorAnsweredCount: Int
    public let priorCorrectCount: Int
    public let isResumed: Bool

    public var isEmpty: Bool { questions.isEmpty }

    public init(
        mode: MorphemeQuizMode,
        scope: MorphemeQuizScope,
        questions: [MorphemeQuizQuestion],
        totalCount: Int,
        priorAnsweredCount: Int = 0,
        priorCorrectCount: Int = 0,
        isResumed: Bool = false
    ) {
        self.mode = mode
        self.scope = scope
        self.questions = questions
        self.totalCount = max(0, totalCount)
        self.priorAnsweredCount = max(0, priorAnsweredCount)
        self.priorCorrectCount = max(0, priorCorrectCount)
        self.isResumed = isResumed
    }
}

/// Immediate outcome of answering a single Morpheme Quiz question.
public struct MorphemeQuizAnswerResult: Hashable, Sendable {
    public let question: MorphemeQuizQuestion
    public let selectedIndex: Int
    public let isCorrect: Bool
    public let updatedState: MorphemeFSRSState
    public let fsrsSummaryZh: String

    public init(
        question: MorphemeQuizQuestion,
        selectedIndex: Int,
        isCorrect: Bool,
        updatedState: MorphemeFSRSState,
        fsrsSummaryZh: String
    ) {
        self.question = question
        self.selectedIndex = selectedIndex
        self.isCorrect = isCorrect
        self.updatedState = updatedState
        self.fsrsSummaryZh = fsrsSummaryZh
    }
}

/// Entry summary for the Morpheme Quiz section in Morpheme Hub and Quiz Home.
public struct MorphemeQuizHomeSummary: Hashable, Sendable {
    public static let defaultNewQuizBatchCount = 10

    public let dueTotalCount: Int
    public let dueRootCount: Int
    public let duePrefixCount: Int
    public let dueSuffixCount: Int
    public let activeSession: MorphemeQuizSessionRecord?
    public let defaultNewQuizCount: Int

    public var hasDueMorphemes: Bool { dueTotalCount > 0 }

    public init(
        dueTotalCount: Int = 0,
        dueRootCount: Int = 0,
        duePrefixCount: Int = 0,
        dueSuffixCount: Int = 0,
        activeSession: MorphemeQuizSessionRecord? = nil,
        defaultNewQuizCount: Int = MorphemeQuizHomeSummary.defaultNewQuizBatchCount
    ) {
        self.dueTotalCount = max(0, dueTotalCount)
        self.dueRootCount = max(0, dueRootCount)
        self.duePrefixCount = max(0, duePrefixCount)
        self.dueSuffixCount = max(0, dueSuffixCount)
        self.activeSession = activeSession
        self.defaultNewQuizCount = max(1, defaultNewQuizCount)
    }
}

// MARK: - Anti-Collision Policy Helpers

public enum MorphemeQuizDistractorPolicy {
    /// Delimiters used to tokenize Chinese core meanings when checking semantic overlap.
    private static let meaningDelimiters = CharacterSet(charactersIn: "、；;，,（）() \t\n\r")

    /// Splits a Chinese core meaning into non-empty normalized tokens.
    public static func meaningTokens(from raw: String) -> Set<String> {
        let parts = raw.components(separatedBy: meaningDelimiters)
        var result: Set<String> = []
        result.reserveCapacity(parts.count)
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmed.isEmpty {
                result.insert(trimmed)
            }
        }
        return result
    }

    public static func hasMeaningOverlap(_ lhs: String, _ rhs: String) -> Bool {
        let lhsTokens = meaningTokens(from: lhs)
        let rhsTokens = meaningTokens(from: rhs)
        guard !lhsTokens.isEmpty, !rhsTokens.isEmpty else { return false }
        return !lhsTokens.isDisjoint(with: rhsTokens)
    }

    public static func hasCategoryOverlap(_ lhs: [String], _ rhs: [String]) -> Bool {
        let lhsSet = Set(lhs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        let rhsSet = Set(rhs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        guard !lhsSet.isEmpty, !rhsSet.isEmpty else { return false }
        return !lhsSet.isDisjoint(with: rhsSet)
    }
}
