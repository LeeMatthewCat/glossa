import Foundation
import ReadingCore

/// Snapshot captured right before answering a quiz slot so `←` rewind-and-revise (#39)
/// can roll back SQLite FSRS state and in-memory counters without double-counting.
public struct QuizAnswerRecord: Equatable, Sendable {
    public let slotIndex: Int
    public let card: QuizCardItem
    public let preEntry: VocabEntry?
    public let chosenRating: QuizRating
    public let preFailedDate: Date?
    public let preWasInRoundWrong: Bool
    public let preWasInAccumulatedWrong: Bool
    public let preWasInSessionGood: Bool
    public let appendedWrapupSlotIndex: Int?
    public let answeredAt: Date

    public init(
        slotIndex: Int,
        card: QuizCardItem,
        preEntry: VocabEntry?,
        chosenRating: QuizRating,
        preFailedDate: Date?,
        preWasInRoundWrong: Bool,
        preWasInAccumulatedWrong: Bool,
        preWasInSessionGood: Bool,
        appendedWrapupSlotIndex: Int?,
        answeredAt: Date
    ) {
        self.slotIndex = slotIndex
        self.card = card
        self.preEntry = preEntry
        self.chosenRating = chosenRating
        self.preFailedDate = preFailedDate
        self.preWasInRoundWrong = preWasInRoundWrong
        self.preWasInAccumulatedWrong = preWasInAccumulatedWrong
        self.preWasInSessionGood = preWasInSessionGood
        self.appendedWrapupSlotIndex = appendedWrapupSlotIndex
        self.answeredAt = answeredAt
    }
}

/// Unified active mode descriptor for flashcard-based quizzes (Daily, Early Practice, Wrapup, Tag Cram, Root Quiz).
public enum ActiveFlashcardQuizMode: Equatable, Sendable {
    case root(allomorphId: String, surfaceForm: String)
    case tagCram(tagName: String)
    case dailyWrapup
    case dailyEarlyPractice
    case daily(roundNumber: Int)
}

extension AppState {
    public var isTagCramMode: Bool { quizActiveTagName != nil }
    public var isRootQuizMode: Bool { quizActiveRootAllomorphId != nil }
    public var activeFlashcardQuizMode: ActiveFlashcardQuizMode {
        if let allomorphId = quizActiveRootAllomorphId {
            return .root(allomorphId: allomorphId, surfaceForm: quizActiveRootSurfaceForm ?? "")
        }
        if let tagName = quizActiveTagName {
            return .tagCram(tagName: tagName)
        }
        if quizStage == .wrapup {
            return .dailyWrapup
        }
        if quizIsEarlyPractice {
            return .dailyEarlyPractice
        }
        return .daily(roundNumber: quizRoundNumber)
    }
    public var hasUnfinishedRootQuizProgress: Bool {
        isRootQuizMode && quizStage == .card && quizActiveIndex < quizRoundCards.count
    }
    public var hasUnfinishedFormalQuizProgress: Bool {
        !isRootQuizMode && (quizStage == .card || quizStage == .wrapup) && quizActiveIndex < quizRoundCards.count
    }
    public var hasUnfinishedActiveQuizProgress: Bool {
        hasUnfinishedRootQuizProgress || hasUnfinishedFormalQuizProgress
    }
    public var quizActiveRootPriorAnsweredCount: Int {
        isRootQuizMode ? quizActivePriorAnsweredCount : 0
    }
    public var activeQuizOverallAnsweredCount: Int {
        quizActivePriorAnsweredCount + quizActiveIndex
    }
    public var activeQuizOverallTotalCount: Int {
        quizActivePriorAnsweredCount + quizRoundCards.count
    }
    public var activeQuizRemainingCount: Int {
        max(0, quizRoundCards.count - quizActiveIndex)
    }
    public var rootQuizOverallAnsweredCount: Int { activeQuizOverallAnsweredCount }
    public var rootQuizOverallTotalCount: Int { activeQuizOverallTotalCount }
    public var rootQuizRemainingCount: Int { activeQuizRemainingCount }

    public var quizFailedTodayLemmas: Set<String> {
        let now = Date()
        return Set(quizFailedDates.compactMap { lemma, date in
            Calendar.current.isDate(date, inSameDayAs: now) ? lemma : nil
        })
    }

    /// Remaining unanswered cards in the current round (preserved for compatibility with existing callers/tests).
    public var quizQueue: [QuizCardItem] {
        guard quizActiveIndex < quizRoundCards.count else { return [] }
        return Array(quizRoundCards[quizActiveIndex...])
    }

    public var currentQuizCard: QuizCardItem? {
        guard quizRoundCards.indices.contains(quizViewIndex) else { return nil }
        return quizRoundCards[quizViewIndex]
    }

    public var quizRoundTotal: Int { quizRoundCards.count }

    public var isRevisingQuizCard: Bool {
        (quizStage == .card || quizStage == .wrapup) && quizViewIndex < quizActiveIndex
    }

    public var canRewindQuizCard: Bool {
        (quizStage == .card || quizStage == .wrapup) && quizViewIndex > 0
    }

    public var canJumpToActiveQuizCard: Bool {
        isRevisingQuizCard
    }

    public var currentQuizCardHistory: QuizAnswerRecord? {
        quizRoundHistory[quizViewIndex]
    }

    // MARK: - Flashcard Quiz Operations (#36)

    func syncQuizSummaries(now: Date = Date(), calendar: Calendar = .current) {
        let summary = (try? service.quizHomeSummary(scope: quizScope, now: now, calendar: calendar)) ?? .init()
        quizHomeSummary = summary
        dueActiveQuizCount = summary.totalDailyDueCount
        rootQuizHomeSummary = (try? service.rootQuizHomeSummary(now: now, calendar: calendar)) ?? .init()
        morphemeQuizHomeSummary = (try? service.morphemeQuizHomeSummary(now: now)) ?? .init()
    }

    public func refreshQuizSummary(now: Date = Date(), calendar: Calendar = .current) {
        refreshVocabTags()
        syncQuizSummaries(now: now, calendar: calendar)
    }

    public func setQuizIncludePosFamily(_ included: Bool, now: Date = Date()) {
        quizScope.includePosFamily = included
        refreshQuizSummary(now: now)
    }

    public func setQuizIncludeRelated(_ included: Bool, now: Date = Date()) {
        quizScope.includeRelated = included
        refreshQuizSummary(now: now)
    }

    public func startQuiz(now: Date = Date(), calendar: Calendar = .current) {
        stopSpeaking()
        do {
            let cards = try service.buildQuizRound(scope: quizScope, now: now, calendar: calendar)
            try? service.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.dailySessionKey)
            resetSessionStateForNewStart(cards: cards, isEarlyPractice: false)
            if cards.isEmpty {
                showSidebarToast(
                    badge: .success,
                    title: "今日複習已完成",
                    description: "今日待複習單字已全部完成，可改開提前複習。",
                    duration: .long
                )
                refreshQuizSummary(now: now, calendar: calendar)
            }
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入測驗失敗",
                description: "無法載入測驗題目，請稍後再試。",
                duration: .long
            )
        }
    }

    public func startEarlyPracticeQuiz(now: Date = Date(), calendar: Calendar = .current) {
        stopSpeaking()
        do {
            let cards = try service.buildEarlyPracticeRound(scope: quizScope, now: now, calendar: calendar)
            if cards.isEmpty {
                showSidebarToast(
                    badge: .info,
                    title: "暫無可複習單字",
                    description: "目前單字庫還沒有可提前複習的單字。",
                    duration: .long
                )
                refreshQuizSummary(now: now, calendar: calendar)
                return
            }
            try? service.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.dailySessionKey)
            resetSessionStateForNewStart(cards: cards, isEarlyPractice: true, activeTagName: nil)
            showSidebarToast(
                badge: .info,
                title: "已開啟提前複習",
                description: "已抽出最近快到期的 \(cards.count) 題。",
                duration: .short
            )
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入提前複習失敗",
                description: "無法載入提前複習題目，請稍後再試。",
                duration: .long
            )
        }
    }

    public func startTagCramQuiz(tagName: String, now: Date = Date(), calendar: Calendar = .current) {
        stopSpeaking()
        do {
            let cards = try service.buildTagCramRound(tagName: tagName, now: now)
            if cards.isEmpty {
                showSidebarToast(
                    badge: .info,
                    title: "標籤尚無詞條",
                    description: "標籤「#\(tagName)」目前沒有可刷題的詞條。",
                    duration: .long
                )
                refreshQuizSummary(now: now, calendar: calendar)
                return
            }
            try? service.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.tagCramSessionKey(tagName: tagName))
            resetSessionStateForNewStart(cards: cards, isEarlyPractice: false, activeTagName: tagName)
            refreshVocabTags()
            showSidebarToast(
                badge: .info,
                title: "已開啟標籤刷題",
                description: "「#\(tagName)」共 \(cards.count) 題。",
                duration: .short
            )
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入標籤刷題失敗",
                description: "無法載入標籤刷題，請稍後再試。",
                duration: .long
            )
        }
    }

    // MARK: - Root Quiz Operations (Phase 6-2.4, #137)

    @discardableResult
    public func startRootQuiz(
        allomorphId: String,
        scopeMode: RootQuizScopeMode? = nil,
        browseWordLimit: Int? = nil,
        launchedFromRootLibrary: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        stopSpeaking()
        let requestedScope = scopeMode ?? (launchedFromRootLibrary ? .allWords : .collectedOnly)
        do {
            guard var plan = try service.buildRootQuizRound(
                allomorphId: allomorphId,
                scopeMode: requestedScope,
                browseWordLimit: browseWordLimit,
                launchedFromRootLibrary: launchedFromRootLibrary,
                now: now,
                calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .warning,
                    title: "尚未解鎖測驗",
                    description: "請先看完此字根的全部常用字以解鎖字根測驗。",
                    duration: .long
                )
                refreshQuizSummary(now: now, calendar: calendar)
                return false
            }

            if plan.cards.isEmpty && requestedScope == .collectedOnly && plan.allWordsAvailableCount > 0 {
                if let fallbackPlan = try service.buildRootQuizRound(
                    allomorphId: allomorphId,
                    scopeMode: .allWords,
                    browseWordLimit: browseWordLimit,
                    launchedFromRootLibrary: launchedFromRootLibrary,
                    now: now,
                    calendar: calendar
                ) {
                    plan = fallbackPlan
                }
            }

            if plan.cards.isEmpty {
                showSidebarToast(
                    badge: .info,
                    title: "暫無可測驗單字",
                    description: "「\(plan.surfaceForm)」目前沒有可測驗的單字（可能今日皆已複習）。",
                    duration: .long
                )
                refreshQuizSummary(now: now, calendar: calendar)
                return false
            }

            applyRootQuizPlan(plan)
            return true
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入字根測驗失敗",
                description: "無法載入字根測驗，請稍後再試。",
                duration: .long
            )
            return false
        }
    }

    public func switchRootQuizScopeMode(
        _ mode: RootQuizScopeMode,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        guard let allomorphId = quizActiveRootAllomorphId, mode != quizActiveRootScopeMode else { return }
        stopSpeaking()
        do {
            guard let plan = try service.buildRootQuizRound(
                allomorphId: allomorphId,
                scopeMode: mode,
                browseWordLimit: quizActiveRootFromLibrary ? quizActiveRootScopeWordLimit : nil,
                launchedFromRootLibrary: quizActiveRootFromLibrary,
                now: now,
                calendar: calendar
            ) else { return }

            if plan.cards.isEmpty {
                showSidebarToast(
                    badge: .info,
                    title: "暫無可測驗單字",
                    description: mode == .collectedOnly
                        ? "「\(plan.surfaceForm)」目前沒有可測驗的單字庫詞條。"
                        : "「\(plan.surfaceForm)」目前沒有可測驗的單字。",
                    duration: .long
                )
                return
            }
            applyRootQuizPlan(plan)
        } catch {
            showSidebarToast(
                badge: .error,
                title: "切換範圍失敗",
                description: "無法切換出題範圍，請稍後再試。",
                duration: .long
            )
        }
    }

    func applyRootQuizPlan(_ plan: RootQuizRoundPlan, priorAnsweredCount: Int = 0) {
        resetSessionStateForNewStart(cards: plan.cards, isEarlyPractice: false, activeTagName: nil)
        quizActiveRootAllomorphId = plan.allomorphId
        quizActiveRootSurfaceForm = plan.surfaceForm
        quizActiveRootScopeMode = plan.scopeMode
        quizActiveRootCommonWordCount = plan.commonWordCount
        quizActiveRootScopeWordLimit = plan.scopeWordLimit
        quizActiveRootFromLibrary = plan.launchedFromRootLibrary
        quizActiveRootCollectedCount = plan.collectedAvailableCount
        quizActiveRootAllWordsCount = plan.allWordsAvailableCount
        quizActiveRootExcludedByDailyCount = plan.excludedByDailyTodayCount
        quizActivePriorAnsweredCount = priorAnsweredCount
        quizTotalReviewed = priorAnsweredCount
        quizRoundAnswered = priorAnsweredCount
        showRootQuizExitConfirmModal = false
    }

    // MARK: - Root Quiz Quick 3-Level Collect & Exit Grace (Phase 6-2.5, #139)

    /// Collects an uncollected word directly from Root Quiz card back (`+ 不會 / + 不熟 / + 已掌握`),
    /// replacing the current card's rating in a single step with `reviewExtendedInitial` and `.root` origin.
    @discardableResult
    public func collectAndRateUncollectedRootQuizCard(
        _ rating: ExtendedInitialRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> QuizRatingFeedback? {
        guard isRootQuizMode,
              quizStage == .card,
              let allomorphId = quizActiveRootAllomorphId,
              let card = currentQuizCard,
              card.isUncollectedInRootQuiz else {
            return nil
        }
        stopSpeaking()

        let revising = isRevisingQuizCard
        let slotIndex = revising ? quizViewIndex : quizActiveIndex
        let existingRecord = revising ? quizRoundHistory[slotIndex] : nil
        let preEntry = revising ? existingRecord?.preEntry : (try? service.vocabEntry(lemma: card.lemma, isProperNoun: false))

        if revising, let record = existingRecord {
            do {
                try service.restoreVocabEntrySnapshot(record.preEntry, lemma: card.lemma)
                if record.preEntry == nil && record.chosenRating != .again && record.chosenRating != .good {
                    try? service.deleteDailyQuizReviewLog(lemma: card.lemma, channel: .rootQuiz, now: record.answeredAt, calendar: calendar)
                    quizActiveRootCollectedCount = max(0, quizActiveRootCollectedCount - 1)
                }
            } catch {
                showSidebarToast(
                    badge: .error,
                    title: "回滾快照失敗",
                    description: "無法回滾前次作答快照，請再試一次。",
                    duration: .long
                )
                return nil
            }
            if record.chosenRating.isWrong {
                quizRoundAgainCount = max(0, quizRoundAgainCount - 1)
            } else {
                quizRoundGoodCount = max(0, quizRoundGoodCount - 1)
            }
            if let appendedIdx = record.appendedWrapupSlotIndex,
               appendedIdx >= quizActiveIndex, appendedIdx < quizRoundCards.count,
               quizRoundCards[appendedIdx].lemma == card.lemma {
                quizRoundCards.remove(at: appendedIdx)
            }
        }

        do {
            let result = try service.collectAndRateUncollectedRootQuizWord(
                lemma: card.lemma,
                allomorphId: allomorphId,
                rating: rating,
                now: now,
                calendar: calendar
            )

            if !revising {
                quizTotalReviewed += 1
                quizRoundAnswered += 1
            }
            var appendedIdx: Int? = nil
            let mappedQuizRating: QuizRating
            switch rating {
            case .unknown:
                mappedQuizRating = .again
                quizRoundAgainCount += 1
                if !quizRoundWrongLemmas.contains(card.lemma) {
                    quizRoundWrongLemmas.append(card.lemma)
                }
                if result.shouldRequeueInRound, let saved = result.entry {
                    let requeued = Self.makeRequeuedRootQuizCard(from: card, updatedEntry: saved, allomorphId: allomorphId)
                    appendedIdx = quizRoundCards.count
                    quizRoundCards.append(requeued)
                }
            case .learning:
                mappedQuizRating = .extendedLearning
                quizRoundGoodCount += 1
            case .mastered:
                mappedQuizRating = .extendedMastered
                quizRoundGoodCount += 1
            }

            quizActiveRootCollectedCount += 1
            let feedback = QuizRatingFeedback(
                lemma: card.lemma,
                rating: mappedQuizRating.fsrsRating,
                quizRating: mappedQuizRating,
                wasExtended: true,
                wasAnchor: false,
                updatedEntry: result.entry,
                outcome: result.outcome,
                intervalLabel: result.intervalLabel
            )

            quizRoundHistory[slotIndex] = QuizAnswerRecord(
                slotIndex: slotIndex,
                card: card,
                preEntry: preEntry,
                chosenRating: mappedQuizRating,
                preFailedDate: existingRecord?.preFailedDate ?? quizFailedDates[card.lemma],
                preWasInRoundWrong: existingRecord?.preWasInRoundWrong ?? false,
                preWasInAccumulatedWrong: existingRecord?.preWasInAccumulatedWrong ?? false,
                preWasInSessionGood: existingRecord?.preWasInSessionGood ?? false,
                appendedWrapupSlotIndex: appendedIdx,
                answeredAt: now
            )

            reloadVocabState(includeTags: false, includeQuizSummary: false, now: now)
            showSidebarToast(
                badge: revising ? .warning : .success,
                title: revising ? "已修正並加入單字庫" : "已加入單字庫",
                description: "「\(card.displayWord)」設為「\(rating.displayTitle)」（\(result.intervalLabel)）。",
                duration: revising ? .long : .short
            )

            if !revising {
                quizActiveIndex += 1
                quizViewIndex = quizActiveIndex
                quizFlipped = false
                quizShowHint = false
                resetQuizHintTranslationState()

                if quizActiveIndex >= quizRoundCards.count {
                    try? service.deleteRootQuizSession(allomorphId: allomorphId)
                    quizStage = .done
                    refreshQuizSummary(now: now, calendar: calendar)
                } else {
                    speakCurrentQuizCardIfAutoEnabled()
                }
            }

            return feedback
        } catch {
            showSidebarToast(
                badge: .error,
                title: "加入並定級失敗",
                description: "無法加入單字庫並寫入定級，請稍後再試。",
                duration: .long
            )
            return nil
        }
    }

    private static func makeRequeuedRootQuizCard(
        from card: QuizCardItem,
        updatedEntry: VocabEntry?,
        allomorphId: String
    ) -> QuizCardItem {
        guard let updatedEntry else { return card }
        return QuizCardItem(
            entry: updatedEntry,
            dictionaryEntry: card.dictionaryEntry,
            hintSentence: card.hintSentence,
            isAnchor: false,
            isUncollectedInRootQuiz: false,
            rootAllomorphId: allomorphId,
            wordRootBreakdown: card.wordRootBreakdown,
            masteredRootAnchors: card.masteredRootAnchors
        )
    }

    public func requestExitRootQuiz(now: Date = Date()) {
        requestExitActiveQuiz(now: now)
    }

    public func cancelExitRootQuiz() {
        cancelExitActiveQuiz()
    }

    /// Unified exit request for Daily Quiz, Tag Cram Quiz, and Root Quiz (#160).
    /// Prompts exit confirmation when unfinished progress exists; otherwise exits cleanly.
    public func requestExitActiveQuiz(
        targetDestination: MainDestination? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        if hasUnfinishedActiveQuizProgress {
            pendingQuizExitDestination = targetDestination
            showQuizExitConfirmModal = true
            return
        }
        pendingQuizExitDestination = nil
        let returnToRoot = isRootQuizMode && hasRootLibraryReturnEntry && targetDestination == nil
        returnToQuizHome(now: now, calendar: calendar)
        if let targetDestination {
            performSidebarNavigation(to: targetDestination, now: now, calendar: calendar)
        } else if returnToRoot {
            _ = popCrossPageReturn()
        }
    }

    /// Sidebar tab navigation seam that protects unfinished quizzes with an exit confirmation prompt (#160, #166).
    public func requestNavigateFromSidebar(
        to target: MainDestination,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        pendingOpenImportArticleSheetAfterQuizExit = false
        if destination == .quiz && target != .quiz {
            if isMorphemeQuizActive {
                requestExitMorphemeQuiz(targetDestination: target, now: now, calendar: calendar)
                return
            }
            if hasUnfinishedActiveQuizProgress {
                requestExitActiveQuiz(targetDestination: target, now: now, calendar: calendar)
                return
            }
        }
        performSidebarNavigation(to: target, now: now, calendar: calendar)
    }

    func performSidebarNavigation(
        to target: MainDestination,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let shouldOpenImportSheet = pendingOpenImportArticleSheetAfterQuizExit
        pendingOpenImportArticleSheetAfterQuizExit = false
        clearCrossPageReturnStack()
        switch target {
        case .articles:
            stopSpeaking()
            destination = .articles
            if shouldOpenImportSheet {
                isShowingImportArticleSheet = true
            }
        case .reader:
            stopSpeaking()
            destination = target
        case .vocab:
            openVocabLibrary()
        case .rootLibrary:
            openMorphemeLibrary()
        case .quiz:
            stopSpeaking()
            if quizStage == .done {
                returnToQuizHome(now: now, calendar: calendar)
            } else if destination == .quiz {
                refreshQuizSummary(now: now, calendar: calendar)
            }
            destination = .quiz
        case .settings:
            stopSpeaking()
            if let tab = pendingQuizExitSettingsTab {
                selectedSettingsTab = tab
                pendingQuizExitSettingsTab = nil
            }
            destination = .settings
        }
    }

    public func cancelExitActiveQuiz() {
        showQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false
    }

    private func completeConfirmedQuizExit<Saved>(
        now: Date,
        calendar: Calendar,
        save: () throws -> Saved?
    ) -> Saved? {
        let pendingDest = pendingQuizExitDestination
        let pendingSettingsTab = pendingQuizExitSettingsTab
        let pendingImportSheet = pendingOpenImportArticleSheetAfterQuizExit
        showQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false

        let saved: Saved?
        do {
            saved = try save()
        } catch {
            showSidebarToast(
                badge: .error,
                title: "儲存進度失敗",
                description: "無法儲存未完成測驗進度，已保留目前作答畫面，請稍後再試。",
                duration: .long
            )
            return nil
        }

        let returnToRoot = isRootQuizMode && hasRootLibraryReturnEntry && pendingDest == nil
        returnToQuizHome(now: now, calendar: calendar)
        if let pendingDest {
            pendingQuizExitSettingsTab = pendingSettingsTab
            pendingOpenImportArticleSheetAfterQuizExit = pendingImportSheet
            performSidebarNavigation(to: pendingDest, now: now, calendar: calendar)
        } else if returnToRoot {
            _ = popCrossPageReturn()
        }
        return saved
    }

    @discardableResult
    public func confirmExitRootQuizAndSaveProgress(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> RootQuizSessionRecord? {
        completeConfirmedQuizExit(now: now, calendar: calendar) {
            guard isRootQuizMode,
                  let allomorphId = quizActiveRootAllomorphId,
                  let surfaceForm = quizActiveRootSurfaceForm,
                  quizActiveIndex < quizRoundCards.count else {
                return nil
            }
            let remainingLemmas = quizRoundCards[quizActiveIndex...].map(\.lemma)
            return try service.saveUnfinishedRootQuizSession(
                allomorphId: allomorphId,
                surfaceForm: surfaceForm,
                scopeMode: quizActiveRootScopeMode,
                scopeWordLimit: quizActiveRootScopeWordLimit,
                launchedFromRootLibrary: quizActiveRootFromLibrary,
                totalCount: activeQuizOverallTotalCount,
                answeredCount: activeQuizOverallAnsweredCount,
                remainingLemmas: remainingLemmas,
                wrongLemmas: quizRoundWrongLemmas,
                now: now,
                calendar: calendar
            )
        }
    }

    /// Confirms exiting an unfinished Daily Quiz, Tag Cram Quiz, or Root Quiz and persists remaining progress (#160, #166).
    @discardableResult
    public func confirmExitActiveQuizAndSaveProgress(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> FormalQuizSessionRecord? {
        if isRootQuizMode {
            _ = confirmExitRootQuizAndSaveProgress(now: now, calendar: calendar)
            return nil
        }

        return completeConfirmedQuizExit(now: now, calendar: calendar) {
            guard (quizStage == .card || quizStage == .wrapup), quizActiveIndex < quizRoundCards.count else {
                return nil
            }
            let remainingSlots = quizRoundCards[quizActiveIndex...].map {
                FormalQuizRemainingSlot(lemma: $0.lemma, isAnchor: $0.isAnchor)
            }
            if let tagName = quizActiveTagName {
                return try service.saveUnfinishedTagCramQuizSession(
                    tagName: tagName,
                    totalCount: activeQuizOverallTotalCount,
                    answeredCount: activeQuizOverallAnsweredCount,
                    againCount: quizRoundAgainCount,
                    goodCount: quizRoundGoodCount,
                    remainingSlots: remainingSlots,
                    now: now,
                    calendar: calendar
                )
            }
            return try service.saveUnfinishedDailyQuizSession(
                isEarlyPractice: quizIsEarlyPractice,
                stage: quizStage,
                scope: quizScope,
                roundNumber: quizRoundNumber,
                totalCount: activeQuizOverallTotalCount,
                answeredCount: activeQuizOverallAnsweredCount,
                againCount: quizRoundAgainCount,
                goodCount: quizRoundGoodCount,
                totalReviewed: quizTotalReviewed,
                handedOffCramCount: quizSessionHandedOffCramCount,
                remainingSlots: remainingSlots,
                roundWrongLemmas: quizRoundWrongLemmas,
                accumulatedWrongLemmas: quizAccumulatedWrongLemmas,
                sessionGoodLemmas: quizSessionGoodLemmas,
                now: now,
                calendar: calendar
            )
        }
    }

    private func performQuizResume<Resumed>(
        expiredDescription: String,
        errorDescription: String,
        now: Date,
        calendar: Calendar,
        load: () throws -> Resumed?,
        onExpiredCleanup: () -> Void,
        apply: (Resumed) -> Void
    ) -> Bool {
        stopSpeaking()
        do {
            guard let resumed = try load() else {
                onExpiredCleanup()
                refreshQuizSummary(now: now, calendar: calendar)
                showSidebarToast(
                    badge: .warning,
                    title: "進度已過期",
                    description: expiredDescription,
                    duration: .long
                )
                return false
            }
            apply(resumed)
            return true
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入進度失敗",
                description: errorDescription,
                duration: .long
            )
            return false
        }
    }

    private func resumeFormalQuiz(
        sessionKey: String,
        fallbackTagName: String?,
        expiredDescription: String,
        errorDescription: String,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        performQuizResume(
            expiredDescription: expiredDescription,
            errorDescription: errorDescription,
            now: now,
            calendar: calendar,
            load: {
                try service.resumeFormalQuizSession(
                    sessionKey: sessionKey,
                    now: now,
                    calendar: calendar
                ).flatMap { $0.cards.isEmpty ? nil : $0 }
            },
            onExpiredCleanup: {
                try? service.deleteFormalQuizSession(sessionKey: sessionKey)
            },
            apply: { resumed in
                let session = resumed.session
                clearRootQuizState()
                quizActivePriorAnsweredCount = session.answeredCount
                quizRoundAnswered = session.answeredCount
                quizRoundAgainCount = session.againCount
                quizRoundGoodCount = session.goodCount
                quizTotalReviewed = session.totalReviewed
                if let fallbackTagName {
                    quizIsEarlyPractice = false
                    quizActiveTagName = session.tagName ?? fallbackTagName
                    quizRoundNumber = 1
                    quizSessionHandedOffCramCount = 0
                    quizRoundWrongLemmas = []
                    quizAccumulatedWrongLemmas = []
                    quizSessionGoodLemmas = []
                    resetRoundCards(resumed.cards, stage: .card)
                } else {
                    quizActiveTagName = nil
                    quizScope = session.scope
                    quizIsEarlyPractice = session.isEarlyPractice
                    quizRoundNumber = max(1, session.roundNumber)
                    quizSessionHandedOffCramCount = session.handedOffCramCount
                    quizRoundWrongLemmas = session.roundWrongLemmas
                    quizAccumulatedWrongLemmas = session.accumulatedWrongLemmas
                    quizSessionGoodLemmas = session.sessionGoodLemmas
                    resetRoundCards(resumed.cards, stage: session.stage == .wrapup ? .wrapup : .card)
                }
            }
        )
    }

    @discardableResult
    public func resumeDailyQuizSession(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        resumeFormalQuiz(
            sessionKey: FormalQuizSessionRecord.dailySessionKey,
            fallbackTagName: nil,
            expiredDescription: "此未完成測驗進度已過期或已全數完成。",
            errorDescription: "無法載入未完成測驗進度，請稍後再試。",
            now: now,
            calendar: calendar
        )
    }

    @discardableResult
    public func resumeTagCramQuizSession(
        tagName: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        resumeFormalQuiz(
            sessionKey: FormalQuizSessionRecord.tagCramSessionKey(tagName: tagName),
            fallbackTagName: tagName,
            expiredDescription: "此未完成標籤刷題進度已過期或已全數完成。",
            errorDescription: "無法載入未完成標籤刷題，請稍後再試。",
            now: now,
            calendar: calendar
        )
    }

    @discardableResult
    public func resumeRootQuizSession(
        allomorphId: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        performQuizResume(
            expiredDescription: "此未完成測驗進度已過期或已全數完成。",
            errorDescription: "無法載入未完成字根測驗，請稍後再試。",
            now: now,
            calendar: calendar,
            load: {
                try service.resumeRootQuizSession(
                    allomorphId: allomorphId,
                    now: now,
                    calendar: calendar
                ).flatMap { $0.plan.cards.isEmpty ? nil : $0 }
            },
            onExpiredCleanup: {
                try? service.deleteRootQuizSession(allomorphId: allomorphId)
            },
            apply: { resumed in
                applyRootQuizPlan(resumed.plan, priorAnsweredCount: resumed.session.answeredCount)
            }
        )
    }

    public func handOffTagToLongTermReview(tagName: String, now: Date = Date()) {
        do {
            try service.handOffTagToLongTermReview(tagName: tagName, now: now)
            reloadVocabState(now: now)
            showSidebarToast(
                badge: .success,
                title: "已轉入長期複習",
                description: "已將「#\(tagName)」的考前暫存詞條轉入長期複習池（每日至多帶入 2 題）。",
                duration: .long
            )
        } catch {
            showSidebarToast(
                badge: .error,
                title: "轉入長期複習失敗",
                description: "無法轉入長期複習池，請稍後再試。",
                duration: .long
            )
        }
    }

    public func toggleQuizHint() {
        guard (quizStage == .card || quizStage == .wrapup), currentQuizCard != nil else {
            return
        }
        quizShowHint.toggle()
        if !quizShowHint {
            resetQuizHintTranslationState()
        }
    }

    /// Toggles the cloze Chinese translation (`T`) beneath the expanded quiz example (`E`).
    /// Returns an `OfflineBatchTranslationRequest` when Apple offline translation is needed.
    @discardableResult
    public func toggleQuizHintTranslation() -> OfflineBatchTranslationRequest? {
        guard (quizStage == .card || quizStage == .wrapup),
              quizShowHint,
              let card = currentQuizCard,
              let hint = card.hintSentence else {
            return nil
        }

        if quizShowHintTranslation {
            resetQuizHintTranslationState()
            return nil
        }

        quizShowHintTranslation = true
        quizHintTranslationError = nil

        let trimmedEn = hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let enRanges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: trimmedEn,
            lemma: card.lemma,
            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
            resolveLemma: { [service] word in service.resolveLemma(for: word).lemma }
        )
        let maskedEn = ExampleHighlightHelper.maskEnglishSentenceForCloze(trimmedEn, ranges: enRanges)
        let clozeCacheKey = "cloze::\(maskedEn)"

        let cachedMap = (try? service.cachedExampleTranslations(for: [trimmedEn, clozeCacheKey])) ?? [:]
        let builtInZh = hint.translationZh?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedFull = (builtInZh?.isEmpty == false) ? builtInZh : cachedMap[trimmedEn]

        if let resolvedFull, !resolvedFull.isEmpty {
            quizHintFullTranslation = resolvedFull
            let literalMatches = ExampleHighlightHelper.matchChineseTargetRanges(
                in: resolvedFull,
                definitions: card.definitions,
                zhBrief: card.dictionaryEntry?.zhBrief ?? ""
            )
            if !literalMatches.isEmpty || quizFlipped || maskedEn == trimmedEn {
                quizHintClozeTranslation = nil
                quizHintTranslationLoading = false
                return nil
            }
            if let cachedCloze = cachedMap[clozeCacheKey], !cachedCloze.isEmpty {
                quizHintClozeTranslation = cachedCloze
                quizHintTranslationLoading = false
                return nil
            }
            if AppleTranslationSupport.isAvailable {
                quizHintTranslationLoading = true
                return OfflineBatchTranslationRequest(
                    lemma: card.lemma,
                    displayForm: card.displayWord,
                    items: [OfflineTranslationBatchItem(key: clozeCacheKey, sourceText: maskedEn)]
                )
            } else {
                quizHintTranslationLoading = false
                return nil
            }
        }

        var items: [OfflineTranslationBatchItem] = [
            OfflineTranslationBatchItem(key: trimmedEn, sourceText: trimmedEn)
        ]
        if maskedEn != trimmedEn {
            items.append(OfflineTranslationBatchItem(key: clozeCacheKey, sourceText: maskedEn))
        }

        if AppleTranslationSupport.isAvailable {
            quizHintTranslationLoading = true
            return OfflineBatchTranslationRequest(
                lemma: card.lemma,
                displayForm: card.displayWord,
                items: items
            )
        } else {
            quizHintTranslationError = ExampleTranslationPresentation.unsupportedSystemNotice
            quizHintTranslationLoading = false
            return nil
        }
    }

    /// Resolves the current hint translation via an injected `SentenceTranslating` (used in headless tests).
    public func resolveQuizHintTranslation(using translator: any SentenceTranslating) async {
        guard (quizStage == .card || quizStage == .wrapup),
              quizShowHint,
              let card = currentQuizCard,
              let hint = card.hintSentence else { return }

        let trimmedEn = hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let enRanges = ExampleHighlightHelper.matchEnglishTargetRanges(
            in: trimmedEn,
            lemma: card.lemma,
            surfaceForms: hint.matchedSurfaceForms + [card.displayWord],
            inflections: card.dictionaryEntry?.inflections.map(\.form) ?? [],
            resolveLemma: { [service] word in service.resolveLemma(for: word).lemma }
        )
        let maskedEn = ExampleHighlightHelper.maskEnglishSentenceForCloze(trimmedEn, ranges: enRanges)
        let clozeCacheKey = "cloze::\(maskedEn)"

        let _ = toggleQuizHintTranslation()
        guard quizShowHintTranslation else { return }

        do {
            var pairs: [(String, String)] = []
            if quizHintFullTranslation == nil {
                let fullZh = try await translator.translateToTraditionalChinese(trimmedEn)
                pairs.append((trimmedEn, fullZh))
            }
            if maskedEn != trimmedEn && quizHintClozeTranslation == nil {
                let clozeZh = try await translator.translateToTraditionalChinese(maskedEn)
                pairs.append((clozeCacheKey, clozeZh))
            }
            if !pairs.isEmpty {
                let req = OfflineBatchTranslationRequest(lemma: card.lemma, displayForm: card.displayWord, items: [])
                applyQuizHintTranslationCompletion(request: req, result: .success(pairs))
            }
        } catch {
            quizHintTranslationLoading = false
            quizHintTranslationError = ExampleTranslationPresentation.missingLanguagePackNotice
        }
    }

    public func applyQuizHintTranslationCompletion(
        request: OfflineBatchTranslationRequest,
        result: Result<[(String, String)], Error>
    ) {
        quizHintTranslationLoading = false
        switch result {
        case .success(let pairs):
            try? service.saveExampleTranslations(
                pairs.map { (sourceText: $0.0, translatedZh: $0.1) }
            )
            guard let card = currentQuizCard,
                  card.lemma.lowercased() == request.lemma.lowercased(),
                  let hint = card.hintSentence else { return }
            let trimmedEn = hint.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            for (key, value) in pairs {
                if key == trimmedEn {
                    quizHintFullTranslation = value
                } else if key.hasPrefix("cloze::") {
                    quizHintClozeTranslation = value
                }
            }
            quizHintTranslationError = nil
        case .failure(let error):
            if error is CancellationError { return }
            quizHintTranslationError = ExampleTranslationPresentation.missingLanguagePackNotice
        }
    }

    private func resetQuizHintTranslationState() {
        quizShowHintTranslation = false
        quizHintFullTranslation = nil
        quizHintClozeTranslation = nil
        quizHintTranslationLoading = false
        quizHintTranslationError = nil
    }

    public func speakCurrentQuizCardIfAutoEnabled() {
        guard preferences.autoSpeakOnQuiz,
              (quizStage == .card || quizStage == .wrapup),
              let card = currentQuizCard else {
            return
        }
        speak(card.displayWord)
    }

    public func goToPreviousQuizCard() {
        guard canRewindQuizCard else { return }
        stopSpeaking()
        quizViewIndex -= 1
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()
        speakCurrentQuizCardIfAutoEnabled()
    }

    public func jumpToActiveQuizCard() {
        guard canJumpToActiveQuizCard else { return }
        stopSpeaking()
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()
        if quizActiveIndex >= quizRoundCards.count {
            if quizStage == .wrapup {
                quizStage = .done
            } else if quizStage == .card {
                quizStage = .checkpoint
            }
            return
        }
        quizViewIndex = quizActiveIndex
        speakCurrentQuizCardIfAutoEnabled()
    }

    public func revealQuizAnswer() {
        guard (quizStage == .card || quizStage == .wrapup), currentQuizCard != nil else {
            return
        }
        quizFlipped = true
    }

    @discardableResult
    public func rateCurrentQuizCard(
        _ rating: FSRSRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> QuizRatingFeedback? {
        guard let card = currentQuizCard else { return nil }
        if !isTagCramMode && !isRootQuizMode && card.usesThreeKeyInitialRating {
            let mapped: QuizRating = (rating == .again) ? .again : .extendedLearning
            return rateCurrentQuizCard(quizRating: mapped, now: now, calendar: calendar)
        }
        return rateCurrentQuizCard(quizRating: rating == .again ? QuizRating.again : .good, now: now, calendar: calendar)
    }

    @discardableResult
    public func rateCurrentExtendedQuizCard(
        _ rating: ExtendedInitialRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> QuizRatingFeedback? {
        let mapped: QuizRating
        switch rating {
        case .unknown: mapped = .again
        case .learning: mapped = .extendedLearning
        case .mastered: mapped = .extendedMastered
        }
        return rateCurrentQuizCard(quizRating: mapped, now: now, calendar: calendar)
    }

    @discardableResult
    public func rateCurrentQuizCard(
        quizRating rating: QuizRating,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> QuizRatingFeedback? {
        guard (quizStage == .card || quizStage == .wrapup), let card = currentQuizCard else {
            return nil
        }
        stopSpeaking()

        if isRevisingQuizCard {
            return reviseViewedQuizCard(with: rating, now: now, calendar: calendar)
        }

        let slotIndex = quizActiveIndex
        let lemma = card.lemma
        let wasExtended = card.usesThreeKeyInitialRating
        let preEntry = try? service.vocabEntry(lemma: lemma, isProperNoun: card.entry.isProperNoun)
        let preFailedDate = quizFailedDates[lemma]
        let preWasInRoundWrong = quizRoundWrongLemmas.contains(lemma)
        let preWasInAccumulatedWrong = quizAccumulatedWrongLemmas.contains(lemma)
        let preWasInSessionGood = quizSessionGoodLemmas.contains(lemma)
        var appendedWrapupSlotIndex: Int? = nil

        let feedback: QuizRatingFeedback
        if isRootQuizMode, let allomorphId = quizActiveRootAllomorphId {
            guard let rootOutcome = applyRootQuizRating(
                card: card,
                allomorphId: allomorphId,
                rating: rating,
                countTowardsTotal: true,
                now: now,
                calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .error,
                    title: "記錄作答失敗",
                    description: "無法儲存字根測驗結果，請再試一次。",
                    duration: .long
                )
                return nil
            }
            appendedWrapupSlotIndex = rootOutcome.appendedSlotIndex
            feedback = rootOutcome.feedback
            reloadVocabState(includeTags: false, includeQuizSummary: false, now: now)
            showSidebarToast(
                badge: .success,
                title: "已評「\(rating.displayTitle)」",
                description: "字根測驗「\(card.displayWord)」：\(rootOutcome.feedback.intervalLabel)。",
                duration: .short
            )
        } else if isTagCramMode {
            guard let cramOutcome = applyTagCramRating(
                card: card,
                rating: rating,
                countTowardsTotal: true,
                now: now,
                calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .error,
                    title: "記錄作答失敗",
                    description: "無法儲存標籤刷題結果，請再試一次。",
                    duration: .long
                )
                return nil
            }
            appendedWrapupSlotIndex = cramOutcome.appendedSlotIndex
            feedback = cramOutcome.feedback
            reloadVocabState(includeTags: false, includeQuizSummary: false, now: now)
            showSidebarToast(
                badge: .success,
                title: "已評「\(rating.displayTitle)」",
                description: "標籤刷題「\(card.displayWord)」：\(cramOutcome.feedback.intervalLabel)。",
                duration: .short
            )
        } else if card.isAnchor && rating == .good {
            quizTotalReviewed += 1
            feedback = QuizRatingFeedback(
                lemma: lemma, rating: .good, quizRating: .good, wasExtended: false, wasAnchor: true,
                updatedEntry: nil, outcome: nil, intervalLabel: "熟詞陪考（不變動排程）"
            )
            showSidebarToast(
                badge: .info,
                title: "熟詞陪考通過",
                description: "不重複延長 FSRS 複習間隔。",
                duration: .short
            )
        } else {
            let failedBeforeToday = hasFailedSameDay(
                entry: preEntry ?? card.entry,
                preFailedDate: preFailedDate,
                now: now,
                calendar: calendar
            )
            guard let applied = applyStandardOrExtendedQuizRating(
                card: card, rating: rating, wasExtended: wasExtended,
                failedBeforeToday: failedBeforeToday, countTowardsTotal: true, now: now, calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .error,
                    title: "記錄作答失敗",
                    description: "無法儲存測驗結果，請再試一次。",
                    duration: .long
                )
                return nil
            }
            appendedWrapupSlotIndex = applied.appendedSlotIndex
            feedback = applied.feedback
            reloadVocabState(includeTags: false, includeQuizSummary: false, now: now)

            let famTitle = applied.familiarity.displayTitle
            if wasExtended {
                showSidebarToast(
                    badge: .info,
                    title: "已轉為主動單字",
                    description: "「\(card.displayWord)」設為「\(famTitle)」（\(feedback.intervalLabel)）。",
                    duration: .long
                )
            } else {
                showSidebarToast(
                    badge: .success,
                    title: "已評「\(rating.displayTitle)」",
                    description: "單字庫：\(famTitle)（\(feedback.intervalLabel)）。",
                    duration: .short
                )
            }
        }

        quizRoundHistory[slotIndex] = QuizAnswerRecord(
            slotIndex: slotIndex, card: card, preEntry: preEntry, chosenRating: rating,
            preFailedDate: preFailedDate, preWasInRoundWrong: preWasInRoundWrong,
            preWasInAccumulatedWrong: preWasInAccumulatedWrong, preWasInSessionGood: preWasInSessionGood,
            appendedWrapupSlotIndex: appendedWrapupSlotIndex, answeredAt: now
        )

        quizActiveIndex += 1
        quizViewIndex = quizActiveIndex
        quizFlipped = false
        quizShowHint = false
        resetQuizHintTranslationState()

        if quizActiveIndex >= quizRoundCards.count {
            switch activeFlashcardQuizMode {
            case .root(let allomorphId, _):
                try? service.deleteRootQuizSession(allomorphId: allomorphId)
                quizStage = .done
            case .tagCram(let tagName):
                try? service.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.tagCramSessionKey(tagName: tagName))
                quizStage = .done
            case .dailyWrapup:
                try? service.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.dailySessionKey)
                quizStage = .done
            case .dailyEarlyPractice, .daily:
                try? service.deleteFormalQuizSession(sessionKey: FormalQuizSessionRecord.dailySessionKey)
                cachedCheckpointPlan = nil
                quizStage = .checkpoint
            }
            refreshQuizSummary(now: now, calendar: calendar)
        } else {
            speakCurrentQuizCardIfAutoEnabled()
        }

        return feedback
    }

    private func applyStandardOrExtendedQuizRating(
        card: QuizCardItem,
        rating: QuizRating,
        wasExtended: Bool,
        failedBeforeToday: Bool,
        countTowardsTotal: Bool,
        now: Date,
        calendar: Calendar
    ) -> (feedback: QuizRatingFeedback, familiarity: Familiarity, appendedSlotIndex: Int?)? {
        let lemma = card.lemma
        if rating.isWrong { quizFailedDates[lemma] = now }
        do {
            let (saved, outcome): (VocabEntry, FSRSReviewOutcome)
            let intervalLabel: String
            if wasExtended {
                let extRating: ExtendedInitialRating = switch rating {
                case .again: .unknown
                case .extendedLearning, .good: .learning
                case .extendedMastered: .mastered
                }
                (saved, outcome) = try service.recordExtendedQuizReview(
                    lemma: lemma,
                    rating: extRating,
                    now: now,
                    calendar: calendar
                )
                intervalLabel = service.previewExtendedIntervalLabel(for: extRating)
            } else {
                (saved, outcome) = try service.recordQuizReview(
                    lemma: lemma,
                    rating: rating.fsrsRating,
                    failedToday: failedBeforeToday,
                    now: now,
                    calendar: calendar
                )
                if rating == .again {
                    intervalLabel = "留待重考"
                } else if failedBeforeToday {
                    intervalLabel = "1 天後驗證"
                } else {
                    intervalLabel = "\(max(1, Int(outcome.intervalDays.rounded()))) 天後"
                }
            }

            if countTowardsTotal {
                quizTotalReviewed += 1
                if quizStage == .card { quizRoundAnswered += 1 }
            }

            var appendedSlotIndex: Int? = nil
            if quizStage == .card {
                if rating.isWrong {
                    quizRoundAgainCount += 1
                    if !quizRoundWrongLemmas.contains(lemma) { quizRoundWrongLemmas.append(lemma) }
                    if !quizAccumulatedWrongLemmas.contains(lemma) { quizAccumulatedWrongLemmas.append(lemma) }
                } else {
                    quizRoundGoodCount += 1
                    quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
                    quizSessionGoodLemmas.removeAll { $0 == lemma }
                    quizSessionGoodLemmas.insert(lemma, at: 0)
                }
            } else if quizStage == .wrapup {
                if rating.isWrong {
                    if !quizAccumulatedWrongLemmas.contains(lemma) { quizAccumulatedWrongLemmas.append(lemma) }
                    quizSessionGoodLemmas.removeAll { $0 == lemma }
                    if let refreshedCard = try? service.makeQuizCard(for: saved, isAnchor: false) {
                        appendedSlotIndex = quizRoundCards.count
                        quizRoundCards.append(refreshedCard)
                    }
                } else {
                    quizAccumulatedWrongLemmas.removeAll { $0 == lemma }
                }
            }

            let feedback = QuizRatingFeedback(
                lemma: lemma, rating: rating.fsrsRating, quizRating: rating,
                wasExtended: wasExtended, wasAnchor: card.isAnchor,
                updatedEntry: saved, outcome: outcome, intervalLabel: intervalLabel
            )
            return (feedback, outcome.familiarity, appendedSlotIndex)
        } catch {
            return nil
        }
    }

    private func reviseViewedQuizCard(with newRating: QuizRating, now: Date, calendar: Calendar) -> QuizRatingFeedback? {
        let slotIndex = quizViewIndex
        guard let record = quizRoundHistory[slotIndex] else { return nil }
        let card = record.card
        let lemma = card.lemma
        let wasExtended = card.usesThreeKeyInitialRating

        do {
            try service.restoreVocabEntrySnapshot(record.preEntry, lemma: lemma)
            if isRootQuizMode && record.card.isUncollectedInRootQuiz && record.preEntry == nil {
                // Reversing a quick-collected uncollected card back to pure practice clears its daily dedup log.
                try? service.deleteDailyQuizReviewLog(lemma: lemma, channel: .rootQuiz, now: record.answeredAt, calendar: calendar)
                if record.chosenRating == .extendedLearning || record.chosenRating == .extendedMastered || (record.chosenRating == .again && record.appendedWrapupSlotIndex != nil) {
                    quizActiveRootCollectedCount = max(0, quizActiveRootCollectedCount - 1)
                }
            }
        } catch {
            showSidebarToast(
                badge: .error,
                title: "回滾快照失敗",
                description: "無法回滾前次作答快照，請再試一次。",
                duration: .long
            )
            return nil
        }

        let oldRating = record.chosenRating
        if quizStage == .card && !(card.isAnchor && oldRating == .good) {
            if oldRating.isWrong { quizRoundAgainCount = max(0, quizRoundAgainCount - 1) }
            else { quizRoundGoodCount = max(0, quizRoundGoodCount - 1) }
        }
        if let appendedIdx = record.appendedWrapupSlotIndex,
           appendedIdx >= quizActiveIndex, appendedIdx < quizRoundCards.count,
           quizRoundCards[appendedIdx].lemma == lemma {
            quizRoundCards.remove(at: appendedIdx)
            for (k, existingRec) in quizRoundHistory {
                if let laterIdx = existingRec.appendedWrapupSlotIndex, laterIdx > appendedIdx {
                    quizRoundHistory[k] = QuizAnswerRecord(
                        slotIndex: existingRec.slotIndex, card: existingRec.card, preEntry: existingRec.preEntry,
                        chosenRating: existingRec.chosenRating, preFailedDate: existingRec.preFailedDate,
                        preWasInRoundWrong: existingRec.preWasInRoundWrong,
                        preWasInAccumulatedWrong: existingRec.preWasInAccumulatedWrong,
                        preWasInSessionGood: existingRec.preWasInSessionGood,
                        appendedWrapupSlotIndex: laterIdx - 1, answeredAt: existingRec.answeredAt
                    )
                }
            }
        }

        quizFailedDates[lemma] = record.preFailedDate
        func restore(_ list: inout [String], present: Bool) {
            if !present { list.removeAll { $0 == lemma } } else if !list.contains(lemma) { list.append(lemma) }
        }
        restore(&quizRoundWrongLemmas, present: record.preWasInRoundWrong)
        restore(&quizAccumulatedWrongLemmas, present: record.preWasInAccumulatedWrong)
        restore(&quizSessionGoodLemmas, present: record.preWasInSessionGood)

        var newAppendedWrapupIdx: Int? = nil
        let feedback: QuizRatingFeedback
        if isRootQuizMode, let allomorphId = quizActiveRootAllomorphId {
            guard let rootOutcome = applyRootQuizRating(
                card: card,
                allomorphId: allomorphId,
                rating: newRating,
                countTowardsTotal: false,
                now: now,
                calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .error,
                    title: "修正作答失敗",
                    description: "無法修正字根測驗結果，請再試一次。",
                    duration: .long
                )
                return nil
            }
            newAppendedWrapupIdx = rootOutcome.appendedSlotIndex
            feedback = rootOutcome.feedback
        } else if isTagCramMode {
            guard let cramOutcome = applyTagCramRating(
                card: card,
                rating: newRating,
                countTowardsTotal: false,
                now: now,
                calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .error,
                    title: "修正作答失敗",
                    description: "無法修正標籤刷題結果，請再試一次。",
                    duration: .long
                )
                return nil
            }
            newAppendedWrapupIdx = cramOutcome.appendedSlotIndex
            feedback = cramOutcome.feedback
        } else if card.isAnchor && newRating == .good {
            feedback = QuizRatingFeedback(
                lemma: lemma, rating: .good, quizRating: .good, wasExtended: false, wasAnchor: true,
                updatedEntry: nil, outcome: nil, intervalLabel: "熟詞陪考（不變動排程）"
            )
        } else {
            let failedBeforeToday = hasFailedSameDay(
                entry: record.preEntry ?? card.entry,
                preFailedDate: record.preFailedDate,
                now: now,
                calendar: calendar
            )
            guard let applied = applyStandardOrExtendedQuizRating(
                card: card, rating: newRating, wasExtended: wasExtended,
                failedBeforeToday: failedBeforeToday, countTowardsTotal: false, now: now, calendar: calendar
            ) else {
                showSidebarToast(
                    badge: .error,
                    title: "修正作答失敗",
                    description: "無法修正測驗結果，請再試一次。",
                    duration: .long
                )
                return nil
            }
            newAppendedWrapupIdx = applied.appendedSlotIndex
            feedback = applied.feedback
        }

        quizRoundHistory[slotIndex] = QuizAnswerRecord(
            slotIndex: slotIndex, card: record.card, preEntry: record.preEntry, chosenRating: newRating,
            preFailedDate: record.preFailedDate, preWasInRoundWrong: record.preWasInRoundWrong,
            preWasInAccumulatedWrong: record.preWasInAccumulatedWrong, preWasInSessionGood: record.preWasInSessionGood,
            appendedWrapupSlotIndex: newAppendedWrapupIdx, answeredAt: now
        )
        cachedCheckpointPlan = nil
        reloadVocabState(includeTags: false, includeQuizSummary: false, now: now)
        showSidebarToast(
            badge: .warning,
            title: "已回滾並修正",
            description: "已修正第 \(quizActivePriorAnsweredCount + slotIndex + 1) 題「\(card.displayWord)」為「\(newRating.displayTitle)」。",
            duration: .long
        )
        return feedback
    }

    private func applyRootQuizRating(
        card: QuizCardItem,
        allomorphId: String,
        rating: QuizRating,
        countTowardsTotal: Bool,
        now: Date,
        calendar: Calendar
    ) -> (feedback: QuizRatingFeedback, appendedSlotIndex: Int?)? {
        do {
            let result = try service.recordRootQuizReview(
                lemma: card.lemma,
                allomorphId: allomorphId,
                isUncollected: card.isUncollectedInRootQuiz,
                rating: rating.fsrsRating,
                now: now,
                calendar: calendar
            )
            if countTowardsTotal {
                quizTotalReviewed += 1
                quizRoundAnswered += 1
            }
            var appendedIdx: Int? = nil
            if rating.isWrong {
                quizRoundAgainCount += 1
                if !quizRoundWrongLemmas.contains(card.lemma) {
                    quizRoundWrongLemmas.append(card.lemma)
                }
                if result.shouldRequeueInRound {
                    let requeuedCard = Self.makeRequeuedRootQuizCard(
                        from: card,
                        updatedEntry: card.isUncollectedInRootQuiz ? nil : result.entry,
                        allomorphId: allomorphId
                    )
                    appendedIdx = quizRoundCards.count
                    quizRoundCards.append(requeuedCard)
                }
            } else {
                quizRoundGoodCount += 1
            }

            let feedback = QuizRatingFeedback(
                lemma: card.lemma,
                rating: rating.fsrsRating,
                quizRating: rating,
                wasExtended: false,
                wasAnchor: false,
                updatedEntry: result.didMutateFSRS ? result.entry : nil,
                outcome: result.outcome,
                intervalLabel: result.intervalLabel
            )
            return (feedback, appendedIdx)
        } catch {
            return nil
        }
    }

    private func applyTagCramRating(
        card: QuizCardItem,
        rating: QuizRating,
        countTowardsTotal: Bool,
        now: Date,
        calendar: Calendar
    ) -> (feedback: QuizRatingFeedback, appendedSlotIndex: Int?)? {
        do {
            let result = try service.recordTagCramReview(
                lemma: card.lemma,
                isProperNoun: card.entry.isProperNoun,
                rating: rating.fsrsRating,
                now: now,
                calendar: calendar
            )
            if countTowardsTotal {
                quizTotalReviewed += 1
                quizRoundAnswered += 1
            }
            var appendedIdx: Int? = nil
            if rating.isWrong {
                quizRoundAgainCount += 1
                if result.shouldRequeueInRound {
                    let refreshed = (try? service.makeQuizCard(for: result.entry, isAnchor: false)) ?? card
                    appendedIdx = quizRoundCards.count
                    quizRoundCards.append(refreshed)
                }
            } else {
                quizRoundGoodCount += 1
            }
            let feedback = QuizRatingFeedback(
                lemma: card.lemma,
                rating: rating.fsrsRating,
                quizRating: rating,
                wasExtended: false,
                wasAnchor: false,
                updatedEntry: result.didMutateFSRS ? result.entry : nil,
                outcome: result.outcome,
                intervalLabel: result.intervalLabel
            )
            return (feedback, appendedIdx)
        } catch {
            return nil
        }
    }

    private func resetRoundCards(_ cards: [QuizCardItem], stage: QuizStage) {
        quizRoundCards = cards
        quizActiveIndex = 0
        quizViewIndex = 0
        quizRoundHistory = [:]
        quizFlipped = false
        quizShowHint = false
        cachedCheckpointPlan = nil
        resetQuizHintTranslationState()
        quizStage = stage
        if stage == .card || stage == .wrapup {
            speakCurrentQuizCardIfAutoEnabled()
        }
    }

    public func returnToQuizHome(now: Date = Date(), calendar: Calendar = .current) {
        stopSpeaking()
        quizRoundNumber = 1
        quizActivePriorAnsweredCount = 0
        quizRoundAnswered = 0
        quizRoundAgainCount = 0
        quizRoundGoodCount = 0
        quizTotalReviewed = 0
        quizIsEarlyPractice = false
        quizActiveTagName = nil
        clearRootQuizState()
        showQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false
        quizSessionHandedOffCramCount = 0
        quizRoundWrongLemmas = []
        quizAccumulatedWrongLemmas = []
        quizSessionGoodLemmas = []
        resetRoundCards([], stage: .home)
        refreshQuizSummary(now: now, calendar: calendar)
    }

    func clearRootQuizState() {
        quizActiveRootAllomorphId = nil
        quizActiveRootSurfaceForm = nil
        quizActiveRootScopeMode = .collectedOnly
        quizActiveRootCommonWordCount = 0
        quizActiveRootScopeWordLimit = 0
        quizActiveRootFromLibrary = false
        quizActiveRootCollectedCount = 0
        quizActiveRootAllWordsCount = 0
        quizActiveRootExcludedByDailyCount = 0
        showQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false
    }

    private func hasFailedSameDay(
        entry: VocabEntry,
        preFailedDate: Date? = nil,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        if let failedAt = preFailedDate ?? quizFailedDates[entry.lemma], calendar.isDate(failedAt, inSameDayAs: now) {
            return true
        }
        if entry.fsrsLapses > 0,
           let lastReview = entry.fsrsLastReviewAt,
           calendar.isDate(lastReview, inSameDayAs: now),
           entry.familiarity != .mastered
        {
            if let dueAt = entry.fsrsDueAt, dueAt <= now { return true }
            if entry.familiarity == .unknown { return true }
        }
        return false
    }

    // MARK: - Round 2+ Continuation, Wrapup & Done Restart (#37)

    public func previewNextQuizRoundPlan(now: Date? = nil) -> QuizContinuationPlan {
        if now == nil, let cached = cachedCheckpointPlan {
            return cached
        }
        let remainingCramBudget = max(0, ReadingService.maxHandedOffCramPerDailyRound - quizSessionHandedOffCramCount)
        let plan = (try? service.buildContinuationRound(
            roundWrongLemmas: quizRoundWrongLemmas,
            accumulatedWrongLemmas: quizAccumulatedWrongLemmas,
            sessionGoodLemmas: Set(quizSessionGoodLemmas),
            scope: quizScope,
            maxHandedOffCramPerRound: remainingCramBudget,
            now: now ?? Date()
        )) ?? QuizContinuationPlan()
        if now == nil && quizStage == .checkpoint {
            cachedCheckpointPlan = plan
        }
        return plan
    }

    public func continueNextQuizRound(now: Date = Date(), calendar: Calendar = .current) {
        stopSpeaking()
        do {
            let remainingCramBudget = max(0, ReadingService.maxHandedOffCramPerDailyRound - quizSessionHandedOffCramCount)
            let plan = try service.buildContinuationRound(
                roundWrongLemmas: quizRoundWrongLemmas,
                accumulatedWrongLemmas: quizAccumulatedWrongLemmas,
                sessionGoodLemmas: Set(quizSessionGoodLemmas),
                scope: quizScope,
                maxHandedOffCramPerRound: remainingCramBudget,
                now: now
            )
            guard !plan.cards.isEmpty else {
                quizStage = .done
                refreshQuizSummary(now: now, calendar: calendar)
                return
            }
            quizSessionHandedOffCramCount += plan.cards.filter { $0.entry.entryKind == .cramStaged }.count
            quizRoundNumber += 1
            quizActivePriorAnsweredCount = 0
            quizRoundAnswered = 0
            quizRoundAgainCount = 0
            quizRoundGoodCount = 0
            quizIsEarlyPractice = false
            quizRoundWrongLemmas = []
            resetRoundCards(plan.cards, stage: .card)
            showSidebarToast(
                badge: .info,
                title: "進入第 \(quizRoundNumber) 輪",
                description: "\(plan.freshDueLemmas.count) 題新到期＋\(plan.carryOverLemmas.count) 題上輪不會。",
                duration: .short
            )
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入下一輪失敗",
                description: "無法載入下一輪測驗，請稍後再試。",
                duration: .long
            )
        }
    }

    public func stopAndWrapupQuiz(now: Date = Date(), calendar: Calendar = .current) {
        stopSpeaking()
        guard !quizAccumulatedWrongLemmas.isEmpty else {
            resetRoundCards([], stage: .done)
            refreshQuizSummary(now: now, calendar: calendar)
            return
        }
        do {
            let wrapupQueue = try service.buildWrapupQueue(
                wrongLemmas: quizAccumulatedWrongLemmas,
                anchorLemmas: quizSessionGoodLemmas
            )
            guard !wrapupQueue.isEmpty else {
                quizStage = .done
                refreshQuizSummary(now: now, calendar: calendar)
                return
            }
            let wrongCount = wrapupQueue.filter { !$0.isAnchor }.count
            let anchorCount = wrapupQueue.filter(\.isAnchor).count
            quizActivePriorAnsweredCount = 0
            resetRoundCards(wrapupQueue, stage: .wrapup)
            showSidebarToast(
                badge: .info,
                title: "進入錯題收尾",
                description: "重考 \(wrongCount) 個不會單字（穿插 \(anchorCount) 個熟詞緩衝）。",
                duration: .short
            )
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入錯題收尾失敗",
                description: "無法進入錯題收尾模式，請稍後再試。",
                duration: .long
            )
        }
    }

    public func restartQuizFromDone(now: Date = Date(), calendar: Calendar = .current) {
        switch activeFlashcardQuizMode {
        case .root(let activeRootAllo, _):
            _ = startRootQuiz(
                allomorphId: activeRootAllo,
                scopeMode: quizActiveRootScopeMode,
                browseWordLimit: quizActiveRootFromLibrary ? quizActiveRootScopeWordLimit : nil,
                launchedFromRootLibrary: quizActiveRootFromLibrary,
                now: now,
                calendar: calendar
            )
            return
        case .tagCram(let activeTag):
            startTagCramQuiz(tagName: activeTag, now: now, calendar: calendar)
            return
        case .dailyWrapup, .dailyEarlyPractice, .daily:
            break
        }
        stopSpeaking()
        do {
            let dueCards = try service.buildQuizRound(scope: quizScope, now: now, calendar: calendar)
            if !dueCards.isEmpty {
                resetSessionStateForNewStart(cards: dueCards, isEarlyPractice: false)
                showSidebarToast(
                    badge: .info,
                    title: "已再次開始測驗",
                    description: "本輪共 \(dueCards.count) 題。",
                    duration: .short
                )
                return
            }
            let earlyCards = try service.buildEarlyPracticeRound(scope: quizScope, now: now, calendar: calendar)
            if !earlyCards.isEmpty {
                resetSessionStateForNewStart(cards: earlyCards, isEarlyPractice: true)
                showSidebarToast(
                    badge: .info,
                    title: "已開啟提前複習",
                    description: "提前複習共 \(earlyCards.count) 題。",
                    duration: .short
                )
                return
            }
            returnToQuizHome(now: now, calendar: calendar)
            showSidebarToast(
                badge: .info,
                title: "暫無可測驗單字",
                description: "目前單字庫還沒有可測驗的單字。",
                duration: .long
            )
        } catch {
            showSidebarToast(
                badge: .error,
                title: "重新開始失敗",
                description: "無法重新開始測驗，請稍後再試。",
                duration: .long
            )
        }
    }

    private func resetSessionStateForNewStart(
        cards: [QuizCardItem],
        isEarlyPractice: Bool,
        activeTagName: String? = nil
    ) {
        quizRoundNumber = 1
        quizActivePriorAnsweredCount = 0
        quizRoundAnswered = 0
        quizRoundAgainCount = 0
        quizRoundGoodCount = 0
        quizTotalReviewed = 0
        quizIsEarlyPractice = isEarlyPractice
        quizActiveTagName = activeTagName
        clearRootQuizState()
        quizSessionHandedOffCramCount = (activeTagName == nil && !isEarlyPractice)
            ? cards.filter { $0.entry.entryKind == .cramStaged }.count
            : 0
        quizRoundWrongLemmas = []
        quizAccumulatedWrongLemmas = []
        quizSessionGoodLemmas = []
        resetRoundCards(cards, stage: cards.isEmpty ? .home : .card)
    }
}
