import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-3.5 (#148): 無側欄專注詞素測驗介面、鍵盤路由、退出二次確認與續考持久化、
/// 測驗首頁整合與紅點隔離、以及三主題渲染冒煙測試。
@MainActor
final class MorphemeQuizAppFlowTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_767_100_000)

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var comps = DateComponents()
        comps.calendar = utcCalendar
        comps.timeZone = TimeZone(secondsFromGMT: 0)!
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return comps.date!
    }

    private func resolveSampleReferenceDBPath() throws -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("data/sample_reference.sqlite")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate.path
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(
            domain: "MorphemeQuizAppFlowTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeAppState() throws -> AppState {
        let refPath = try resolveSampleReferenceDBPath()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        return AppState(service: service)
    }

    // MARK: - 1. Launch Modes, Origin Return Labels, Focus Sidebar Hiding & Red Badge Isolation

    func testLaunchDueReviewAndHighFreqNewFromLibraryAndQuizHomeWithRedBadgeIsolation() throws {
        let appState = try makeAppState()

        // Cold start: 0 due morphemes, 0 daily vocab quiz badge, no active session
        appState.refreshQuizSummary(now: baseNow)
        XCTAssertEqual(appState.morphemeQuizHomeSummary.dueTotalCount, 0)
        XCTAssertNil(appState.morphemeQuizHomeSummary.activeSession)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertFalse(
            RootShellView.shouldHideSidebarForFocus(
                destination: appState.destination,
                isMorphemeQuizActive: appState.isMorphemeQuizActive
            )
        )

        // Attempting due review when 0 due returns false cleanly
        let startedEmptyDue = appState.startMorphemeQuiz(
            mode: .dueReview,
            scope: .all,
            launchedFromMorphemeLibrary: false,
            now: baseNow
        )
        XCTAssertFalse(startedEmptyDue)
        XCTAssertFalse(appState.isMorphemeQuizActive)

        // Launch high-frequency new prefix quiz from Morpheme Library
        let startedNewPrefixes = appState.startMorphemeQuiz(
            mode: .highFreqNew,
            scope: .prefixes,
            launchedFromMorphemeLibrary: true,
            now: baseNow,
            limit: 4,
            seed: 101
        )
        XCTAssertTrue(startedNewPrefixes)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertTrue(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.morphemeQuizStage, .question)
        XCTAssertEqual(appState.morphemeQuizQuestions.count, 4)
        XCTAssertEqual(appState.morphemeQuizBackButtonLabel, "‹ 返回詞素庫")
        XCTAssertEqual(appState.morphemeQuizModePillText, "高頻新詞素抽考 · 前綴")
        XCTAssertTrue(
            RootShellView.shouldHideSidebarForFocus(
                destination: appState.destination,
                isMorphemeQuizActive: appState.isMorphemeQuizActive
            ),
            "Active Morpheme Quiz must hide the left 216px sidebar for distraction-free focus"
        )

        // Finish back to Morpheme Library
        appState.finishMorphemeQuizAndReturn(now: baseNow)
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertFalse(
            RootShellView.shouldHideSidebarForFocus(
                destination: appState.destination,
                isMorphemeQuizActive: appState.isMorphemeQuizActive
            )
        )

        // Seed 3 due morphemes (prefix, suffix, root) -> left sidebar quiz red badge MUST stay 0!
        let firstRoot = try XCTUnwrap(appState.service.queryRootLibrary().items.first)
        _ = try appState.service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_in", familiarity: .unknown, now: baseNow.addingTimeInterval(-600))
        _ = try appState.service.setMorphemeFamiliarity(kind: .suffix, morphemeId: "suf_tion", familiarity: .unknown, now: baseNow.addingTimeInterval(-300))
        _ = try appState.service.setMorphemeFamiliarity(kind: .root, morphemeId: firstRoot.allomorphId, familiarity: .unknown, now: baseNow.addingTimeInterval(-100))

        appState.refreshQuizSummary(now: baseNow)
        XCTAssertEqual(appState.morphemeQuizHomeSummary.dueTotalCount, 3)
        XCTAssertEqual(appState.morphemeQuizHomeSummary.duePrefixCount, 1)
        XCTAssertEqual(appState.morphemeQuizHomeSummary.dueSuffixCount, 1)
        XCTAssertEqual(appState.morphemeQuizHomeSummary.dueRootCount, 1)
        XCTAssertEqual(
            appState.dueActiveQuizCount,
            0,
            "Independent morpheme due counts must NEVER affect the left sidebar Quiz red badge"
        )

        // Launch due review from Quiz Home
        let startedDue = appState.startMorphemeQuiz(
            mode: .dueReview,
            scope: .all,
            launchedFromMorphemeLibrary: false,
            now: baseNow,
            seed: 202
        )
        XCTAssertTrue(startedDue)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertEqual(appState.morphemeQuizQuestions.count, 3)
        XCTAssertEqual(appState.morphemeQuizBackButtonLabel, "‹ 返回測驗首頁")
        XCTAssertEqual(appState.morphemeQuizModePillText, "到期複習 · 全部詞素")
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
    }

    // MARK: - 2. Keyboard Router

    func testKeyboardRouterHandlesChoicesEnterEscModifiersAndTextInputFocus() {
        // Question stage: 1–4 top row & numpad + Esc
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(0)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(1)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 20, charactersIgnoringModifiers: "3", modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(2)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 21, charactersIgnoringModifiers: "4", modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(3)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 83, charactersIgnoringModifiers: nil, modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(0)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 84, charactersIgnoringModifiers: nil, modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(1)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 85, charactersIgnoringModifiers: nil, modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(2)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 86, charactersIgnoringModifiers: nil, modifiers: [], stage: .question, isTextInputFocused: false),
            .selectOption(3)
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 53, charactersIgnoringModifiers: nil, modifiers: [], stage: .question, isTextInputFocused: false),
            .requestExit
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 36, charactersIgnoringModifiers: "\r", modifiers: [], stage: .question, isTextInputFocused: false),
            .passthrough
        )

        // Feedback stage: Enter (36 / 76) & Esc; 1–4 ignored
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 36, charactersIgnoringModifiers: "\r", modifiers: [], stage: .feedback, isTextInputFocused: false),
            .nextQuestion
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 76, charactersIgnoringModifiers: nil, modifiers: [], stage: .feedback, isTextInputFocused: false),
            .nextQuestion
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 53, charactersIgnoringModifiers: nil, modifiers: [], stage: .feedback, isTextInputFocused: false),
            .requestExit
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .feedback, isTextInputFocused: false),
            .passthrough
        )

        // Modifiers & focused text input must always passthrough
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [.command], stage: .question, isTextInputFocused: false),
            .passthrough
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .question, isTextInputFocused: true),
            .passthrough
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 36, charactersIgnoringModifiers: "\r", modifiers: [], stage: .feedback, isTextInputFocused: true),
            .passthrough
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 53, charactersIgnoringModifiers: nil, modifiers: [], stage: .question, isTextInputFocused: true),
            .passthrough
        )

        // Summary & inactive stages passthrough
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 36, charactersIgnoringModifiers: "\r", modifiers: [], stage: .summary, isTextInputFocused: false),
            .passthrough
        )
        XCTAssertEqual(
            MorphemeQuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .inactive, isTextInputFocused: false),
            .passthrough
        )
    }

    // MARK: - 3. Answer -> Feedback -> Advance -> Summary Flow

    func testAnswerFeedbackSummaryFlowUpdatesIndependentMorphemeFSRS() throws {
        let appState = try makeAppState()
        let firstRoot = try XCTUnwrap(appState.service.queryRootLibrary().items.first)
        _ = try appState.service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_in", familiarity: .unknown, now: baseNow.addingTimeInterval(-600))
        _ = try appState.service.setMorphemeFamiliarity(kind: .suffix, morphemeId: "suf_tion", familiarity: .unknown, now: baseNow.addingTimeInterval(-300))
        _ = try appState.service.setMorphemeFamiliarity(kind: .root, morphemeId: firstRoot.allomorphId, familiarity: .unknown, now: baseNow.addingTimeInterval(-100))

        XCTAssertTrue(
            appState.startMorphemeQuiz(
                mode: .dueReview,
                scope: .all,
                launchedFromMorphemeLibrary: true,
                now: baseNow,
                seed: 303
            )
        )
        XCTAssertEqual(appState.morphemeQuizOverallTotalCount, 3)

        // Q1: Correct answer
        let q1 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
        let r1 = try XCTUnwrap(appState.answerCurrentMorphemeQuizQuestion(optionIndex: q1.correctIndex, now: baseNow))
        XCTAssertTrue(r1.isCorrect)
        XCTAssertEqual(appState.morphemeQuizStage, .feedback)
        XCTAssertEqual(appState.morphemeQuizLastAnswerResult, r1)
        XCTAssertEqual(appState.morphemeQuizOverallAnsweredCount, 1)
        XCTAssertEqual(appState.morphemeQuizOverallCorrectCount, 1)
        XCTAssertEqual(appState.morphemeQuizRemainingCount, 2)
        XCTAssertFalse(appState.isLastMorphemeQuizQuestion)

        // Advance to Q2
        appState.advanceMorphemeQuizQuestion()
        XCTAssertEqual(appState.morphemeQuizStage, .question)
        XCTAssertEqual(appState.morphemeQuizCurrentIndex, 1)
        XCTAssertEqual(appState.morphemeQuizDisplayQuestionNumber, 2)

        // Q2: Wrong answer
        let q2 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
        let wrongIdx = (q2.correctIndex + 1) % q2.options.count
        let r2 = try XCTUnwrap(appState.answerCurrentMorphemeQuizQuestion(optionIndex: wrongIdx, now: baseNow))
        XCTAssertFalse(r2.isCorrect)
        XCTAssertEqual(appState.morphemeQuizStage, .feedback)
        XCTAssertEqual(appState.morphemeQuizOverallAnsweredCount, 2)
        XCTAssertEqual(appState.morphemeQuizOverallCorrectCount, 1)

        // Advance to Q3 (last question)
        appState.advanceMorphemeQuizQuestion()
        XCTAssertTrue(appState.isLastMorphemeQuizQuestion)
        XCTAssertEqual(appState.morphemeQuizDisplayQuestionNumber, 3)

        // Q3: Correct answer
        let q3 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
        let r3 = try XCTUnwrap(appState.answerCurrentMorphemeQuizQuestion(optionIndex: q3.correctIndex, now: baseNow))
        XCTAssertTrue(r3.isCorrect)
        XCTAssertEqual(appState.morphemeQuizRemainingCount, 0)
        XCTAssertFalse(appState.hasUnfinishedMorphemeQuizProgress)

        // Advance enters summary
        appState.advanceMorphemeQuizQuestion()
        XCTAssertEqual(appState.morphemeQuizStage, .summary)
        XCTAssertEqual(appState.morphemeQuizOverallAnsweredCount, 3)
        XCTAssertEqual(appState.morphemeQuizOverallCorrectCount, 2)
        XCTAssertEqual(appState.morphemeQuizAccuracyPercent, 67)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)

        // Return to Morpheme Library
        appState.finishMorphemeQuizAndReturn(now: baseNow)
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .rootLibrary)
    }

    // MARK: - 4. Unfinished Exit Confirmation Modal & Midnight +1h Grace Resume Persistence

    func testUnfinishedExitConfirmSavesAndResumesAcrossMidnightGrace() throws {
        let appState = try makeAppState()
        let cal = utcCalendar
        let t2349 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 49)

        XCTAssertTrue(
            appState.startMorphemeQuiz(
                mode: .highFreqNew,
                scope: .all,
                launchedFromMorphemeLibrary: false,
                now: t2349,
                limit: 4,
                seed: 404
            )
        )

        // Answer Q1 correctly -> now in feedback (1 answered, 3 remaining)
        let q1 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
        let r1 = try XCTUnwrap(appState.answerCurrentMorphemeQuizQuestion(optionIndex: q1.correctIndex, now: t2349))
        XCTAssertTrue(r1.isCorrect)
        XCTAssertEqual(appState.morphemeQuizStage, .feedback)
        XCTAssertTrue(appState.hasUnfinishedMorphemeQuizProgress)

        // Request exit during feedback -> opens confirmation modal, does NOT exit silently
        appState.requestExitMorphemeQuiz()
        XCTAssertTrue(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertTrue(appState.isMorphemeQuizActive)

        // Cancel exit keeps us on feedback
        appState.cancelExitMorphemeQuiz()
        XCTAssertFalse(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertEqual(appState.morphemeQuizStage, .feedback)

        // Advance to Q2, then request & confirm exit at 23:49 UTC -> midnight +1h grace expires at 00:49 next day
        appState.advanceMorphemeQuizQuestion()
        XCTAssertEqual(appState.morphemeQuizStage, .question)
        appState.requestExitMorphemeQuiz()
        XCTAssertTrue(appState.showMorphemeQuizExitConfirmModal)

        let savedSession = try XCTUnwrap(appState.confirmExitMorphemeQuiz(now: t2349, calendar: cal))
        XCTAssertFalse(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertEqual(savedSession.answeredCount, 1)
        XCTAssertEqual(savedSession.correctCount, 1)
        XCTAssertEqual(savedSession.totalCount, 4)
        XCTAssertEqual(savedSession.remainingCount, 3)
        XCTAssertEqual(savedSession.expiresAt, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 49))
        XCTAssertTrue(savedSession.isMidnightGrace(calendar: cal))

        // At 00:20 next day, Quiz Home summary still shows active unfinished session
        let t0020 = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 20)
        appState.refreshQuizSummary(now: t0020, calendar: cal)
        XCTAssertNotNil(appState.morphemeQuizHomeSummary.activeSession)
        XCTAssertEqual(appState.morphemeQuizHomeSummary.activeSession?.remainingCount, 3)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)

        // Resume unfinished session at 00:20
        XCTAssertTrue(appState.resumeMorphemeQuiz(launchedFromMorphemeLibrary: false, now: t0020, seed: 505))
        XCTAssertEqual(appState.morphemeQuizStage, .question)
        XCTAssertEqual(appState.morphemeQuizQuestions.count, 3)
        XCTAssertEqual(appState.morphemeQuizPriorAnsweredCount, 1)
        XCTAssertEqual(appState.morphemeQuizPriorCorrectCount, 1)
        XCTAssertEqual(appState.morphemeQuizOverallTotalCount, 4)
        XCTAssertEqual(appState.morphemeQuizDisplayQuestionNumber, 2)

        // Complete the remaining 3 questions -> active unfinished session is automatically cleared
        for _ in 0..<3 {
            let q = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
            _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: q.correctIndex, now: t0020)
            appState.advanceMorphemeQuizQuestion()
        }
        XCTAssertEqual(appState.morphemeQuizStage, .summary)
        XCTAssertEqual(appState.morphemeQuizOverallAnsweredCount, 4)
        XCTAssertEqual(appState.morphemeQuizOverallCorrectCount, 4)
        XCTAssertEqual(appState.morphemeQuizAccuracyPercent, 100)

        appState.finishMorphemeQuizAndReturn(now: t0020, calendar: cal)
        XCTAssertNil(appState.morphemeQuizHomeSummary.activeSession)
        XCTAssertEqual(appState.destination, .quiz)
    }

    // MARK: - 5. Three-Theme Rendering Smoke Test (Question / Feedback / Exit Modal / Summary / Quiz Home)

    func testThreeThemesRenderSmokeAcrossMorphemeQuizAndQuizHome() throws {
        let appState = try makeAppState()
        let cal = utcCalendar
        let t2349 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 49)

        _ = try appState.service.setMorphemeFamiliarity(kind: .prefix, morphemeId: "pre_in", familiarity: .unknown, now: t2349.addingTimeInterval(-300))

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }

            // Seed an unfinished session for every theme so Quiz Home renders BOTH the unfinished resume banner and due review controls
            _ = try appState.service.saveUnfinishedMorphemeQuizSession(
                mode: .highFreqNew,
                scope: .all,
                totalCount: 3,
                answeredCount: 1,
                correctCount: 1,
                remainingItems: [
                    MorphemeIdentifier(kind: .prefix, morphemeId: "pre_in"),
                    MorphemeIdentifier(kind: .suffix, morphemeId: "suf_tion")
                ],
                exitedAt: t2349,
                calendar: cal
            )
            appState.refreshQuizSummary(now: t2349, calendar: cal)
            XCTAssertNotNil(appState.morphemeQuizHomeSummary.activeSession)
            appState.destination = .quiz

            // 1. Quiz Home with Morpheme Quiz section + unfinished resume banner
            let homeHost = NSHostingView(rootView: RootShellView(appState: appState))
            homeHost.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
            homeHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(homeHost.fittingSize.width, 0)

            // 2. Question stage (sidebar hidden)
            XCTAssertTrue(
                appState.startMorphemeQuiz(
                    mode: .highFreqNew,
                    scope: .all,
                    launchedFromMorphemeLibrary: true,
                    now: t2349,
                    limit: 2,
                    seed: 707
                )
            )
            let quizHost = NSHostingView(rootView: RootShellView(appState: appState))
            quizHost.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
            quizHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(quizHost.fittingSize.width, 0)

            // 3. Feedback stage (correct)
            let q1 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
            _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: q1.correctIndex, now: t2349)
            quizHost.layoutSubtreeIfNeeded()

            // 4. Exit confirm modal overlay
            appState.requestExitMorphemeQuiz()
            XCTAssertTrue(appState.showMorphemeQuizExitConfirmModal)
            quizHost.layoutSubtreeIfNeeded()
            appState.cancelExitMorphemeQuiz()

            // 5. Feedback stage (wrong) on Q2
            appState.advanceMorphemeQuizQuestion()
            let q2 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
            let wrongIdx = (q2.correctIndex + 1) % q2.options.count
            _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: wrongIdx, now: t2349)
            quizHost.layoutSubtreeIfNeeded()

            // 6. Summary stage
            appState.advanceMorphemeQuizQuestion()
            XCTAssertEqual(appState.morphemeQuizStage, .summary)
            quizHost.layoutSubtreeIfNeeded()

            appState.finishMorphemeQuizAndReturn(now: t2349, calendar: cal)
        }
    }

    // MARK: - 6. Sidebar Navigation Target Preservation on Morpheme Quiz Exit (#166)

    func testMorphemeQuizSidebarNavigationRecordsTargetDestinationAndJumpsAfterConfirm() throws {
        let appState = try makeAppState()
        let cal = utcCalendar
        let t2349 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 49)

        XCTAssertTrue(
            appState.startMorphemeQuiz(
                mode: .highFreqNew,
                scope: .all,
                launchedFromMorphemeLibrary: false,
                now: t2349,
                limit: 3,
                seed: 606
            )
        )
        let q1 = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
        _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: q1.correctIndex, now: t2349)

        // Clicking a sidebar tab opens exit confirm modal and records pending action without leaving quiz.
        appState.requestNavigateFromSidebar(to: .vocab, now: t2349, calendar: cal)
        XCTAssertTrue(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertTrue(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertEqual(appState.pendingQuizExitAction, .navigate(.vocab))

        // Cancelling clears pending action and stays in morpheme quiz.
        appState.cancelExitMorphemeQuiz()
        XCTAssertFalse(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertNil(appState.pendingQuizExitAction)
        XCTAssertTrue(appState.isMorphemeQuizActive)

        // Requesting import sheet then cancelling and switching to .articles must NOT leak import sheet trigger.
        appState.requestOpenImportArticleSheet(now: t2349, calendar: cal)
        XCTAssertEqual(appState.pendingQuizExitAction, .openImportArticleSheet)
        appState.cancelExitMorphemeQuiz()
        XCTAssertNil(appState.pendingQuizExitAction)

        // Requesting navigation to .articles and confirming saves progress AND jumps straight to .articles.
        appState.requestNavigateFromSidebar(to: .articles, now: t2349, calendar: cal)
        let saved = try XCTUnwrap(appState.confirmExitMorphemeQuiz(now: t2349, calendar: cal))
        XCTAssertEqual(saved.answeredCount, 1)
        XCTAssertEqual(saved.remainingCount, 2)
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .articles)
        XCTAssertFalse(appState.isShowingImportArticleSheet)

        // When launched from Morpheme Library, clicking a sidebar tab still jumps to the clicked tab (not .rootLibrary).
        XCTAssertTrue(appState.resumeMorphemeQuiz(launchedFromMorphemeLibrary: true, now: t2349, seed: 607))
        appState.openAISettings()
        XCTAssertTrue(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertEqual(appState.pendingQuizExitAction, .openSettingsTab(.ai))

        _ = try XCTUnwrap(appState.confirmExitMorphemeQuiz(now: t2349, calendar: cal))
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .ai)

        // On summary stage (no unfinished progress), sidebar navigation exits cleanly and lands on target tab.
        XCTAssertTrue(appState.resumeMorphemeQuiz(launchedFromMorphemeLibrary: false, now: t2349, seed: 608))
        while appState.morphemeQuizStage != .summary {
            let q = try XCTUnwrap(appState.currentMorphemeQuizQuestion)
            _ = appState.answerCurrentMorphemeQuizQuestion(optionIndex: q.correctIndex, now: t2349)
            appState.advanceMorphemeQuizQuestion()
        }
        appState.requestNavigateFromSidebar(to: .vocab, now: t2349, calendar: cal)
        XCTAssertFalse(appState.showMorphemeQuizExitConfirmModal)
        XCTAssertFalse(appState.isMorphemeQuizActive)
        XCTAssertEqual(appState.destination, .vocab)
    }
}
