import Foundation
import ReadingCore

// MARK: - Independent Morpheme Quiz State & Actions (Phase 6-3.5, ADR-0013, #148)

public enum MorphemeQuizStage: Equatable, Sendable {
    case inactive
    case question
    case feedback
    case summary
}

extension AppState {
    public var isMorphemeQuizActive: Bool {
        morphemeQuizStage != .inactive
    }

    public var currentMorphemeQuizQuestion: MorphemeQuizQuestion? {
        guard morphemeQuizQuestions.indices.contains(morphemeQuizCurrentIndex) else { return nil }
        return morphemeQuizQuestions[morphemeQuizCurrentIndex]
    }

    public var morphemeQuizOverallAnsweredCount: Int {
        morphemeQuizPriorAnsweredCount + morphemeQuizSessionAnsweredCount
    }

    public var morphemeQuizOverallCorrectCount: Int {
        morphemeQuizPriorCorrectCount + morphemeQuizSessionCorrectCount
    }

    public var morphemeQuizOverallTotalCount: Int {
        max(morphemeQuizTotalCount, morphemeQuizPriorAnsweredCount + morphemeQuizQuestions.count)
    }

    public var morphemeQuizDisplayQuestionNumber: Int {
        min(
            morphemeQuizPriorAnsweredCount + morphemeQuizCurrentIndex + 1,
            max(1, morphemeQuizOverallTotalCount)
        )
    }

    var morphemeQuizNextUnansweredIndex: Int {
        switch morphemeQuizStage {
        case .question:
            return morphemeQuizCurrentIndex
        case .feedback:
            return morphemeQuizCurrentIndex + 1
        case .summary, .inactive:
            return morphemeQuizQuestions.count
        }
    }

    public var morphemeQuizRemainingCount: Int {
        max(0, morphemeQuizQuestions.count - morphemeQuizNextUnansweredIndex)
    }

    public var hasUnfinishedMorphemeQuizProgress: Bool {
        (morphemeQuizStage == .question || morphemeQuizStage == .feedback) && morphemeQuizRemainingCount > 0
    }

    public var isLastMorphemeQuizQuestion: Bool {
        !morphemeQuizQuestions.isEmpty && morphemeQuizCurrentIndex >= morphemeQuizQuestions.count - 1
    }

    public var morphemeQuizModePillText: String {
        "\(morphemeQuizMode.displayTitle) · \(morphemeQuizScope.displayTitle)"
    }

    public var morphemeQuizBackButtonLabel: String {
        morphemeQuizLaunchedFromLibrary ? "‹ 返回詞素庫" : "‹ 返回測驗首頁"
    }

    public var morphemeQuizAccuracyPercent: Int {
        let answered = morphemeQuizOverallAnsweredCount
        guard answered > 0 else { return 0 }
        return Int((Double(morphemeQuizOverallCorrectCount) / Double(answered) * 100.0).rounded())
    }

    // MARK: - Launch & Resume

    @discardableResult
    public func startMorphemeQuiz(
        mode: MorphemeQuizMode,
        scope: MorphemeQuizScope = .all,
        launchedFromMorphemeLibrary: Bool = false,
        now: Date = Date(),
        limit: Int = MorphemeQuizHomeSummary.defaultNewQuizBatchCount,
        seed: UInt64? = nil
    ) -> Bool {
        stopSpeaking()
        do {
            let plan = try service.buildMorphemeQuizRound(
                mode: mode,
                scope: scope,
                limit: limit,
                now: now,
                seed: seed
            )
            if plan.isEmpty {
                if mode == .dueReview {
                    let scopeLabel = scope == .all ? "詞素" : scope.displayTitle
                    showSidebarToast(
                        badge: .info,
                        title: "暫無到期詞素",
                        description: "今日暫無到期\(scopeLabel)，可改抽考高頻新詞素。",
                        duration: .long
                    )
                } else {
                    showSidebarToast(
                        badge: .info,
                        title: "暫無可抽考詞素",
                        description: "目前詞素庫尚無可抽考的題目。",
                        duration: .long
                    )
                }
                syncMorphemeQuizSummaries(now: now)
                return false
            }

            applyMorphemeQuizPlan(plan, launchedFromMorphemeLibrary: launchedFromMorphemeLibrary)
            destination = .quiz
            return true
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入詞素測驗失敗",
                description: "無法載入詞素測驗題目，請稍後再試。",
                duration: .long
            )
            return false
        }
    }

    @discardableResult
    public func resumeMorphemeQuiz(
        launchedFromMorphemeLibrary: Bool = false,
        now: Date = Date(),
        seed: UInt64? = nil
    ) -> Bool {
        stopSpeaking()
        do {
            guard let plan = try service.resumeMorphemeQuizRound(now: now, seed: seed),
                  !plan.isEmpty else {
                try? service.clearUnfinishedMorphemeQuizSession()
                syncMorphemeQuizSummaries(now: now)
                showSidebarToast(
                    badge: .warning,
                    title: "進度已過期",
                    description: "此未完成詞素測驗進度已過期或已全數完成。",
                    duration: .long
                )
                return false
            }

            applyMorphemeQuizPlan(plan, launchedFromMorphemeLibrary: launchedFromMorphemeLibrary)
            destination = .quiz
            return true
        } catch {
            showSidebarToast(
                badge: .error,
                title: "載入進度失敗",
                description: "無法載入未完成詞素測驗，請稍後再試。",
                duration: .long
            )
            return false
        }
    }

    // MARK: - Answer & Advance

    @discardableResult
    public func answerCurrentMorphemeQuizQuestion(
        optionIndex: Int,
        now: Date = Date()
    ) -> MorphemeQuizAnswerResult? {
        guard morphemeQuizStage == .question,
              let question = currentMorphemeQuizQuestion,
              question.options.indices.contains(optionIndex) else {
            return nil
        }

        do {
            let result = try service.recordMorphemeQuizAnswer(
                question: question,
                selectedIndex: optionIndex,
                now: now
            )
            morphemeQuizSessionAnsweredCount += 1
            if result.isCorrect {
                morphemeQuizSessionCorrectCount += 1
            }
            morphemeQuizLastAnswerResult = result
            morphemeQuizStage = .feedback

            if morphemeQuizCurrentIndex + 1 >= morphemeQuizQuestions.count {
                try? service.clearUnfinishedMorphemeQuizSession()
            }

            syncMorphemeQuizSummaries(now: now)
            return result
        } catch {
            showSidebarToast(
                badge: .error,
                title: "記錄作答失敗",
                description: "無法寫入詞素測驗作答，請再試一次。",
                duration: .long
            )
            return nil
        }
    }

    public func advanceMorphemeQuizQuestion() {
        guard morphemeQuizStage == .feedback else { return }
        if morphemeQuizCurrentIndex + 1 < morphemeQuizQuestions.count {
            morphemeQuizCurrentIndex += 1
            morphemeQuizLastAnswerResult = nil
            morphemeQuizStage = .question
        } else {
            try? service.clearUnfinishedMorphemeQuizSession()
            morphemeQuizLastAnswerResult = nil
            morphemeQuizStage = .summary
            syncMorphemeQuizSummaries()
        }
    }

    // MARK: - Exit Confirmation & Persistence

    public func requestExitMorphemeQuiz(
        targetDestination: MainDestination? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        if hasUnfinishedMorphemeQuizProgress {
            pendingQuizExitDestination = targetDestination
            showMorphemeQuizExitConfirmModal = true
        } else {
            finishMorphemeQuizAndReturn(targetDestination: targetDestination, now: now, calendar: calendar)
        }
    }

    public func cancelExitMorphemeQuiz() {
        showMorphemeQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false
    }

    @discardableResult
    public func confirmExitMorphemeQuiz(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> MorphemeQuizSessionRecord? {
        let pendingDest = pendingQuizExitDestination
        let pendingSettingsTab = pendingQuizExitSettingsTab
        let pendingImportSheet = pendingOpenImportArticleSheetAfterQuizExit
        showMorphemeQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false

        let nextIndex = morphemeQuizNextUnansweredIndex
        var savedSession: MorphemeQuizSessionRecord? = nil

        if nextIndex < morphemeQuizQuestions.count {
            let remainingItems = morphemeQuizQuestions[nextIndex...].map(\.identifier)
            do {
                savedSession = try service.saveUnfinishedMorphemeQuizSession(
                    mode: morphemeQuizMode,
                    scope: morphemeQuizScope,
                    totalCount: morphemeQuizOverallTotalCount,
                    answeredCount: morphemeQuizOverallAnsweredCount,
                    correctCount: morphemeQuizOverallCorrectCount,
                    remainingItems: remainingItems,
                    exitedAt: now,
                    calendar: calendar
                )
            } catch {
                showSidebarToast(
                    badge: .error,
                    title: "儲存進度失敗",
                    description: "無法儲存未完成詞素測驗進度，已保留目前作答畫面，請稍後再試。",
                    duration: .long
                )
                return nil
            }
        } else {
            try? service.clearUnfinishedMorphemeQuizSession()
        }

        completeMorphemeQuizExitNavigation(
            pendingDestination: pendingDest,
            pendingSettingsTab: pendingSettingsTab,
            pendingOpenImportSheet: pendingImportSheet,
            now: now,
            calendar: calendar
        )
        return savedSession
    }

    public func finishMorphemeQuizAndReturn(
        targetDestination: MainDestination? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let pendingDest = targetDestination ?? pendingQuizExitDestination
        let pendingSettingsTab = pendingQuizExitSettingsTab
        let pendingImportSheet = pendingOpenImportArticleSheetAfterQuizExit
        showMorphemeQuizExitConfirmModal = false
        pendingQuizExitDestination = nil
        pendingQuizExitSettingsTab = nil
        pendingOpenImportArticleSheetAfterQuizExit = false
        try? service.clearUnfinishedMorphemeQuizSession()
        completeMorphemeQuizExitNavigation(
            pendingDestination: pendingDest,
            pendingSettingsTab: pendingSettingsTab,
            pendingOpenImportSheet: pendingImportSheet,
            now: now,
            calendar: calendar
        )
    }

    private func completeMorphemeQuizExitNavigation(
        pendingDestination: MainDestination?,
        pendingSettingsTab: SettingsTab?,
        pendingOpenImportSheet: Bool,
        now: Date,
        calendar: Calendar
    ) {
        let returnToLibrary = morphemeQuizLaunchedFromLibrary
        resetMorphemeQuizState()
        syncQuizSummaries(now: now, calendar: calendar)
        refreshMorphemeHub(now: now)
        if let pendingDestination {
            pendingQuizExitSettingsTab = pendingSettingsTab
            pendingOpenImportArticleSheetAfterQuizExit = pendingOpenImportSheet
            performSidebarNavigation(to: pendingDestination, now: now, calendar: calendar)
        } else {
            destination = returnToLibrary ? .rootLibrary : .quiz
        }
    }

    // MARK: - Helpers

    private func applyMorphemeQuizPlan(
        _ plan: MorphemeQuizRoundPlan,
        launchedFromMorphemeLibrary: Bool
    ) {
        morphemeQuizMode = plan.mode
        morphemeQuizScope = plan.scope
        morphemeQuizQuestions = plan.questions
        morphemeQuizCurrentIndex = 0
        morphemeQuizPriorAnsweredCount = plan.priorAnsweredCount
        morphemeQuizPriorCorrectCount = plan.priorCorrectCount
        morphemeQuizSessionAnsweredCount = 0
        morphemeQuizSessionCorrectCount = 0
        morphemeQuizTotalCount = plan.totalCount
        morphemeQuizLastAnswerResult = nil
        morphemeQuizLaunchedFromLibrary = launchedFromMorphemeLibrary
        showMorphemeQuizExitConfirmModal = false
        morphemeQuizStage = .question
    }

    private func resetMorphemeQuizState() {
        morphemeQuizStage = .inactive
        morphemeQuizQuestions = []
        morphemeQuizCurrentIndex = 0
        morphemeQuizPriorAnsweredCount = 0
        morphemeQuizPriorCorrectCount = 0
        morphemeQuizSessionAnsweredCount = 0
        morphemeQuizSessionCorrectCount = 0
        morphemeQuizTotalCount = 0
        morphemeQuizLastAnswerResult = nil
        morphemeQuizLaunchedFromLibrary = false
        showMorphemeQuizExitConfirmModal = false
    }

    private func syncMorphemeQuizSummaries(now: Date = Date()) {
        morphemeQuizHomeSummary = (try? service.morphemeQuizHomeSummary(now: now)) ?? .init()
        refreshMorphemeHub(now: now)
    }
}
