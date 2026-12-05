import Foundation

/// Binary quiz rating aligned with ADR-0003 (2-button quiz: `Again` / `Good`).
public enum FSRSRating: String, Codable, Hashable, CaseIterable, Sendable {
    case again
    case good
}

/// First-time 3-key initial rating for extended words (`pos_family` / `related`) in Phase 2.5 (#41).
public enum ExtendedInitialRating: String, Codable, Hashable, CaseIterable, Sendable {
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

/// Snapshot of a vocabulary entry's FSRS memory state and 3-tier familiarity.
public struct FSRSCardState: Hashable, Sendable {
    public let entryKind: VocabEntryKind
    public let familiarity: Familiarity?
    public let stability: Double
    public let difficulty: Double
    public let dueAt: Date?
    public let reps: Int
    public let lapses: Int
    public let lastReviewAt: Date?

    public init(
        entryKind: VocabEntryKind = .active,
        familiarity: Familiarity? = .unknown,
        stability: Double = 0,
        difficulty: Double = 0,
        dueAt: Date? = nil,
        reps: Int = 0,
        lapses: Int = 0,
        lastReviewAt: Date? = nil
    ) {
        self.entryKind = entryKind
        self.familiarity = familiarity
        self.stability = stability
        self.difficulty = difficulty
        self.dueAt = dueAt
        self.reps = reps
        self.lapses = lapses
        self.lastReviewAt = lastReviewAt
    }

    public init(entry: VocabEntry) {
        self.entryKind = entry.entryKind
        self.familiarity = entry.familiarity
        self.stability = entry.fsrsStability
        self.difficulty = entry.fsrsDifficulty
        self.dueAt = entry.fsrsDueAt
        self.reps = entry.fsrsReps
        self.lapses = entry.fsrsLapses
        self.lastReviewAt = entry.fsrsLastReviewAt
    }
}

/// Result of applying a binary FSRS review to a card.
public struct FSRSReviewOutcome: Hashable, Sendable {
    public let card: FSRSCardState
    public let entryKind: VocabEntryKind
    public let familiarity: Familiarity
    public let intervalDays: Double
    public let retrievabilityBefore: Double

    public init(
        card: FSRSCardState,
        entryKind: VocabEntryKind,
        familiarity: Familiarity,
        intervalDays: Double,
        retrievabilityBefore: Double
    ) {
        self.card = card
        self.entryKind = entryKind
        self.familiarity = familiarity
        self.intervalDays = intervalDays
        self.retrievabilityBefore = retrievabilityBefore
    }
}

/// Pure Swift FSRS-6 spaced repetition scheduler aligned with ADR-0003.
public enum FSRSEngine {
    public static let secondsPerDay: TimeInterval = 86_400

    /// Official FSRS-6 default parameters (21 weights: w0...w20).
    public static let defaultWeights: [Double] = [
        0.212, 1.2931, 2.3065, 8.2956,
        6.4133, 0.8334, 3.0194, 0.001,
        1.8722, 0.1666, 0.796, 1.4835,
        0.0614, 0.2629, 1.6483, 0.6014,
        1.8729, 0.5425, 0.0912, 0.0658,
        0.1542
    ]

    public static let defaultDesiredRetention: Double = 0.85
    public static let supportedRetentions: [Double] = [0.80, 0.85, 0.90]

    private static var decay: Double { -defaultWeights[20] }
    private static var factor: Double { pow(0.9, 1.0 / decay) - 1.0 }

    // MARK: - 1. Retrievability R(t, S)

    /// Computes probability of recall R(t, S) after `elapsedDays` given `stability` (in days).
    public static func retrievability(elapsedDays: Double, stability: Double) -> Double {
        guard stability > 0 else { return 0.0 }
        let t = max(0.0, elapsedDays)
        if t == 0 { return 1.0 }
        let r = pow(1.0 + factor * (t / stability), decay)
        return clamp(r, min: 0.0, max: 1.0)
    }

    // MARK: - 2. Binary Quiz Review (Again / Good)

    /// Applies a 2-button (`again` / `good`) review using FSRS-6 parameters,
    /// desired retention, 3-tier familiarity step transitions, and same-day retry safeguards.
    public static func review(
        card: FSRSCardState,
        rating: FSRSRating,
        desiredRetention: Double = defaultDesiredRetention,
        failedToday: Bool = false,
        now: Date = Date()
    ) -> FSRSReviewOutcome {
        let retention = clamp(desiredRetention, min: 0.70, max: 0.97)
        let elapsedDays: Double
        if let last = card.lastReviewAt {
            elapsedDays = max(0.0, now.timeIntervalSince(last) / secondsPerDay)
        } else {
            elapsedDays = 0.0
        }
        let rBefore = card.stability > 0 ? retrievability(elapsedDays: elapsedDays, stability: card.stability) : 0.0

        let nextFamiliarity = nextFamiliarityTier(
            entryKind: card.entryKind,
            current: card.familiarity,
            rating: rating,
            failedToday: failedToday
        )

        let isNewCard = (card.reps == 0 || card.stability <= 0 || card.difficulty <= 0 || card.entryKind.isExtended)
        let nextStability: Double
        let nextDifficulty: Double
        let nextReps = card.reps + 1
        let nextLapses: Int
        let intervalDays: Double

        switch rating {
        case .again:
            nextLapses = card.lapses + 1
            if isNewCard {
                nextStability = initialStability(for: .again)
                nextDifficulty = initialDifficulty(for: .again)
            } else {
                nextDifficulty = updatedDifficulty(current: card.difficulty, rating: .again)
                if elapsedDays < 1.0 && card.lastReviewAt != nil {
                    nextStability = clamp(sameDayStability(stability: card.stability, rating: .again), min: 0.1, max: card.stability)
                } else {
                    nextStability = nextForgetStability(
                        difficulty: nextDifficulty,
                        stability: card.stability,
                        retrievability: rBefore
                    )
                }
            }
            // Phase 2.5 (#41): newly failed extended words do not reflow into today's due count.
            intervalDays = card.entryKind.isExtended ? 1.0 : 0.0

        case .good:
            nextLapses = card.lapses
            if failedToday {
                // Phase 2.5 (#41): same-day pass after earlier failure stays `.unknown` (red) and schedules fixed +1 day.
                nextDifficulty = card.difficulty > 0 ? clamp(card.difficulty, min: 1.0, max: 10.0) : initialDifficulty(for: .good)
                nextStability = max(1.0, min(card.stability > 0 ? card.stability : 1.0, 1.5))
                intervalDays = 1.0
            } else {
                if isNewCard {
                    nextStability = initialStability(for: .good)
                    nextDifficulty = initialDifficulty(for: .good)
                } else if elapsedDays < 1.0 && card.lastReviewAt != nil {
                    nextDifficulty = updatedDifficulty(current: card.difficulty, rating: .good)
                    nextStability = max(0.1, sameDayStability(stability: card.stability, rating: .good))
                } else {
                    nextDifficulty = updatedDifficulty(current: card.difficulty, rating: .good)
                    nextStability = nextRecallStability(
                        difficulty: nextDifficulty,
                        stability: card.stability,
                        retrievability: rBefore
                    )
                }
                intervalDays = nextIntervalDays(stability: nextStability, desiredRetention: retention)
            }
        }

        let dueAt = now.addingTimeInterval(intervalDays * secondsPerDay)
        let updatedCard = FSRSCardState(
            entryKind: .active,
            familiarity: nextFamiliarity,
            stability: nextStability,
            difficulty: nextDifficulty,
            dueAt: dueAt,
            reps: nextReps,
            lapses: nextLapses,
            lastReviewAt: now
        )

        return FSRSReviewOutcome(
            card: updatedCard,
            entryKind: .active,
            familiarity: nextFamiliarity,
            intervalDays: intervalDays,
            retrievabilityBefore: rBefore
        )
    }

    // MARK: - 2b. Extended Word First-Time 3-Key Rating (#41)

    /// Applies Phase 2.5 first-time 3-key rating (`1 不會` / `2 不熟` / `3 已掌握`) for an extended word:
    /// - `.unknown`: promotes to active `.unknown`, due tomorrow (+1 day, no same-day reflow into due badge)
    /// - `.learning`: promotes to active `.learning`, due in 1...3 days (respecting desired retention)
    /// - `.mastered`: promotes to active `.mastered`, due in 30 days
    public static func reviewExtendedInitial(
        rating: ExtendedInitialRating,
        desiredRetention: Double = defaultDesiredRetention,
        now: Date = Date()
    ) -> FSRSReviewOutcome {
        let retention = clamp(desiredRetention, min: 0.70, max: 0.97)
        let familiarity: Familiarity
        let stability: Double
        let difficulty: Double
        let lapses: Int
        let intervalDays: Double

        switch rating {
        case .unknown:
            familiarity = .unknown
            stability = initialStability(for: .again)
            difficulty = initialDifficulty(for: .again)
            lapses = 1
            intervalDays = 1.0

        case .learning:
            familiarity = .learning
            stability = 1.2
            difficulty = initialDifficulty(for: .good)
            lapses = 0
            intervalDays = clamp(nextIntervalDays(stability: stability, desiredRetention: retention), min: 1.0, max: 3.0)

        case .mastered:
            familiarity = .mastered
            stability = 30.0
            difficulty = 3.0
            lapses = 0
            intervalDays = 30.0
        }

        let dueAt = now.addingTimeInterval(intervalDays * secondsPerDay)
        let updatedCard = FSRSCardState(
            entryKind: .active,
            familiarity: familiarity,
            stability: stability,
            difficulty: difficulty,
            dueAt: dueAt,
            reps: 1,
            lapses: lapses,
            lastReviewAt: now
        )

        return FSRSReviewOutcome(
            card: updatedCard,
            entryKind: .active,
            familiarity: familiarity,
            intervalDays: intervalDays,
            retrievabilityBefore: 0.0
        )
    }

    // MARK: - 3. Manual 3-Tier Familiarity Calibration

    /// Synchronizes manual familiarity adjustments from the Reader or Vocab Library with FSRS scheduling:
    /// - `.unknown`  -> due immediately (`now`)
    /// - `.learning` -> due in ~1 day
    /// - `.mastered` -> deferred ~30 days
    public static func calibrateManualFamiliarity(
        _ familiarity: Familiarity,
        current: FSRSCardState? = nil,
        now: Date = Date()
    ) -> FSRSCardState {
        let existingReps = current?.reps ?? 0
        let existingLapses = current?.lapses ?? 0
        let existingDifficulty = current?.difficulty ?? 0
        let existingStability = current?.stability ?? 0

        switch familiarity {
        case .unknown:
            let difficulty = existingDifficulty > 0
                ? clamp(max(existingDifficulty, initialDifficulty(for: .again)), min: 1.0, max: 10.0)
                : initialDifficulty(for: .again)
            let stability = existingStability > 0
                ? min(existingStability, initialStability(for: .again))
                : initialStability(for: .again)
            return FSRSCardState(
                entryKind: .active,
                familiarity: .unknown,
                stability: max(0.1, stability),
                difficulty: difficulty,
                dueAt: now,
                reps: existingReps,
                lapses: existingLapses,
                lastReviewAt: now
            )

        case .learning:
            let difficulty = existingDifficulty > 0
                ? clamp(existingDifficulty, min: 1.0, max: 10.0)
                : 5.0
            let stability = 1.0
            return FSRSCardState(
                entryKind: .active,
                familiarity: .learning,
                stability: stability,
                difficulty: difficulty,
                dueAt: now.addingTimeInterval(1.0 * secondsPerDay),
                reps: max(existingReps, 1),
                lapses: existingLapses,
                lastReviewAt: now
            )

        case .mastered:
            let difficulty = existingDifficulty > 0
                ? clamp(min(existingDifficulty, 4.0), min: 1.0, max: 10.0)
                : 3.0
            let stability = max(existingStability, 30.0)
            return FSRSCardState(
                entryKind: .active,
                familiarity: .mastered,
                stability: stability,
                difficulty: difficulty,
                dueAt: now.addingTimeInterval(30.0 * secondsPerDay),
                reps: max(existingReps, 1),
                lapses: existingLapses,
                lastReviewAt: now
            )
        }
    }

    // MARK: - Internal FSRS-6 Math

    private static func gradeValue(_ rating: FSRSRating) -> Double {
        switch rating {
        case .again: return 1.0
        case .good: return 3.0
        }
    }

    private static func initialStability(for rating: FSRSRating) -> Double {
        let w = defaultWeights
        switch rating {
        case .again: return max(0.1, w[0])
        case .good: return max(0.1, w[2])
        }
    }

    private static func initialDifficulty(for rating: FSRSRating) -> Double {
        let w = defaultWeights
        let g = gradeValue(rating)
        return clamp(w[4] - exp(w[5] * (g - 1.0)) + 1.0, min: 1.0, max: 10.0)
    }

    private static func updatedDifficulty(current: Double, rating: FSRSRating) -> Double {
        let w = defaultWeights
        let g = gradeValue(rating)
        let d = clamp(current, min: 1.0, max: 10.0)
        let deltaD = -w[6] * (g - 3.0)
        let damped = d + deltaD * (10.0 - d) / 9.0
        let d0Easy = clamp(w[4] - exp(w[5] * 3.0) + 1.0, min: 1.0, max: 10.0)
        let reverted = w[7] * d0Easy + (1.0 - w[7]) * damped
        return clamp(reverted, min: 1.0, max: 10.0)
    }

    private static func sameDayStability(stability: Double, rating: FSRSRating) -> Double {
        let w = defaultWeights
        let g = gradeValue(rating)
        let s = max(0.1, stability)
        return s * exp(w[17] * (g - 3.0 + w[18])) * pow(s, -w[19])
    }

    private static func nextRecallStability(
        difficulty: Double,
        stability: Double,
        retrievability: Double
    ) -> Double {
        let w = defaultWeights
        let s = max(0.1, stability)
        let d = clamp(difficulty, min: 1.0, max: 10.0)
        let r = clamp(retrievability, min: 0.0, max: 1.0)
        let gain = exp(w[8]) * (11.0 - d) * pow(s, -w[9]) * (exp(w[10] * (1.0 - r)) - 1.0)
        return max(0.1, s * (gain + 1.0))
    }

    private static func nextForgetStability(
        difficulty: Double,
        stability: Double,
        retrievability: Double
    ) -> Double {
        let w = defaultWeights
        let s = max(0.1, stability)
        let d = clamp(difficulty, min: 1.0, max: 10.0)
        let r = clamp(retrievability, min: 0.0, max: 1.0)
        let candidate = w[11] * pow(d, -w[12]) * (pow(s + 1.0, w[13]) - 1.0) * exp(w[14] * (1.0 - r))
        return max(0.1, min(s, candidate))
    }

    private static func nextIntervalDays(stability: Double, desiredRetention: Double) -> Double {
        let s = max(0.1, stability)
        let raw = (s / factor) * (pow(desiredRetention, 1.0 / decay) - 1.0)
        return max(1.0, raw)
    }

    private static func nextFamiliarityTier(
        entryKind: VocabEntryKind,
        current: Familiarity?,
        rating: FSRSRating,
        failedToday: Bool
    ) -> Familiarity {
        if entryKind.isExtended {
            return rating == .again ? .unknown : .learning
        }

        let currentTier = current ?? .unknown
        switch rating {
        case .again:
            switch currentTier {
            case .mastered: return .learning
            case .learning: return .unknown
            case .unknown: return .unknown
            }
        case .good:
            if failedToday {
                return .unknown
            }
            switch currentTier {
            case .unknown: return .learning
            case .learning: return .mastered
            case .mastered: return .mastered
            }
        }
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }
}
