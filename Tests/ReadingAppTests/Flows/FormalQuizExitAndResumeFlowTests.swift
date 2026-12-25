import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore
import ReadingTestSupport

@MainActor
final class FormalQuizExitAndResumeFlowTests: XCTestCase {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        let components = DateComponents(
            calendar: utcCalendar,
            timeZone: TimeZone(secondsFromGMT: 0),
            year: year, month: month, day: day, hour: hour, minute: minute
        )
        return utcCalendar.date(from: components)!
    }

    private func makeAppState() throws -> (AppState, ReadingService, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("formal-quiz-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let dbPath = tempDir.appendingPathComponent("user.sqlite").path
        let service = try ReadingService(userDBPath: dbPath)
        let appState = AppState(service: service)
        return (appState, service, tempDir)
    }

    func testDailyQuizUnfinishedExitConfirmationSidebarGuardFSRSWriteAndMidnightGraceResume() throws {
        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let t2330 = makeDate(year: 2026, month: 6, day: 10, hour: 23, minute: 30)
        for lemma in ["amber", "beacon", "cobalt"] {
            _ = try service.collectActiveWord(lemma: lemma, now: t2330)
        }

        appState.destination = .quiz
        appState.startQuiz(now: t2330, calendar: utcCalendar)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizRoundCards.count, 3)

        let firstLemma = appState.currentQuizCard!.lemma
        let feedback = appState.rateCurrentQuizCard(.good, now: t2330)
        XCTAssertNotNil(feedback)

        // Immediate FSRS write: answered word already upgraded to learning in SQLite
        let persistedFirst = try service.vocabEntry(lemma: firstLemma)
        XCTAssertEqual(persistedFirst?.familiarity, .learning)
        XCTAssertEqual(persistedFirst?.fsrsReps, 1)

        // Attempting to leave via sidebar tab switch triggers confirmation modal without leaving quiz
        appState.requestNavigateFromSidebar(to: .articles, now: t2330, calendar: utcCalendar)
        XCTAssertTrue(appState.showQuizExitConfirmModal)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertEqual(appState.pendingQuizExitDestination, .articles)

        // Cancelling modal keeps user on the exact same card
        let secondLemmaBeforeCancel = appState.currentQuizCard?.lemma
        appState.cancelExitActiveQuiz()
        XCTAssertFalse(appState.showQuizExitConfirmModal)
        XCTAssertNil(appState.pendingQuizExitDestination)
        XCTAssertEqual(appState.currentQuizCard?.lemma, secondLemmaBeforeCancel)

        // Confirming exit via sidebar switch saves remaining 2 cards with 00:30 grace and navigates to .articles
        appState.requestNavigateFromSidebar(to: .articles, now: t2330, calendar: utcCalendar)
        let saved = appState.confirmExitActiveQuizAndSaveProgress(now: t2330, calendar: utcCalendar)
        XCTAssertEqual(appState.destination, .articles)
        XCTAssertEqual(appState.quizStage, .home)
        XCTAssertEqual(saved?.answeredCount, 1)
        XCTAssertEqual(saved?.totalCount, 3)
        XCTAssertEqual(saved?.remainingCount, 2)
        XCTAssertFalse(saved?.remainingSlots.map(\.lemma).contains(firstLemma) ?? true)
        XCTAssertTrue(saved?.isMidnightGrace(calendar: utcCalendar) ?? false)
        XCTAssertEqual(saved?.expiryClockHHmm(calendar: utcCalendar), "00:30")

        // Render Quiz Home + Exit Modal smoke at 23:30 across all 3 themes
        appState.destination = .quiz
        appState.refreshQuizSummary(now: t2330, calendar: utcCalendar)
        XCTAssertNotNil(appState.quizHomeSummary.inProgressDailySession)

        // Resume at 00:20 next day (within 1h grace) -> picks up only remaining 2 cards, no duplicate firstLemma
        let t0020 = makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 20)
        XCTAssertTrue(appState.resumeDailyQuizSession(now: t0020, calendar: utcCalendar))
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.activeQuizOverallAnsweredCount, 1)
        XCTAssertEqual(appState.activeQuizOverallTotalCount, 3)
        XCTAssertEqual(appState.quizRoundCards.count, 2)
        XCTAssertFalse(appState.quizRoundCards.map(\.lemma).contains(firstLemma))

        // Finish remaining 2 cards -> reaches checkpoint and clears saved unfinished session
        _ = appState.rateCurrentQuizCard(.good, now: t0020)
        _ = appState.rateCurrentQuizCard(.good, now: t0020)
        XCTAssertEqual(appState.quizStage, .checkpoint)
        appState.refreshQuizSummary(now: t0020, calendar: utcCalendar)
        XCTAssertNil(appState.quizHomeSummary.inProgressDailySession)
    }

    func testTagCramQuizExitProtectionResumeAndExpirationCleanup() throws {
        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let t2340 = makeDate(year: 2026, month: 6, day: 10, hour: 23, minute: 40)
        _ = try service.batchImportCramWords(rawText: "quartz\nvelvet\nzenith", tagName: "期末考", now: t2340)
        appState.refreshVocabTags()

        appState.destination = .quiz
        appState.startTagCramQuiz(tagName: "期末考", now: t2340, calendar: utcCalendar)
        XCTAssertTrue(appState.isTagCramMode)
        XCTAssertEqual(appState.quizRoundCards.count, 3)

        let firstLemma = appState.currentQuizCard!.lemma
        _ = appState.rateCurrentQuizCard(.good, now: t2340)

        // Back button exit request opens confirmation modal
        appState.requestExitActiveQuiz(now: t2340, calendar: utcCalendar)
        XCTAssertTrue(appState.showQuizExitConfirmModal)

        // Confirm saves remaining 2 cards with 00:40 grace
        let saved = appState.confirmExitActiveQuizAndSaveProgress(now: t2340, calendar: utcCalendar)
        XCTAssertEqual(saved?.kind, .tagCram)
        XCTAssertEqual(saved?.tagName, "期末考")
        XCTAssertEqual(saved?.answeredCount, 1)
        XCTAssertEqual(saved?.remainingCount, 2)
        XCTAssertEqual(saved?.expiryClockHHmm(calendar: utcCalendar), "00:40")

        // Resume at 00:35 still works and skips answered card
        let t0035 = makeDate(year: 2026, month: 6, day: 11, hour: 0, minute: 35)
        appState.refreshQuizSummary(now: t0035, calendar: utcCalendar)
        XCTAssertEqual(appState.quizHomeSummary.inProgressTagCramSessions.count, 1)
        XCTAssertTrue(appState.resumeTagCramQuizSession(tagName: "期末考", now: t0035, calendar: utcCalendar))
        XCTAssertEqual(appState.quizRoundCards.count, 2)
        XCTAssertFalse(appState.quizRoundCards.map(\.lemma).contains(firstLemma))

        // Exit again at 00:35 -> expires at end of day 2 (23:59), then advance to day 3 -> auto-clears cleanly
        appState.requestExitActiveQuiz(now: t0035, calendar: utcCalendar)
        _ = appState.confirmExitActiveQuizAndSaveProgress(now: t0035, calendar: utcCalendar)

        let tExpired = makeDate(year: 2026, month: 6, day: 12, hour: 0, minute: 10)
        appState.refreshQuizSummary(now: tExpired, calendar: utcCalendar)
        XCTAssertTrue(appState.quizHomeSummary.inProgressTagCramSessions.isEmpty)
        XCTAssertFalse(appState.resumeTagCramQuizSession(tagName: "期末考", now: tExpired, calendar: utcCalendar))
        XCTAssertEqual(appState.quizStage, .home)
    }

    func testKeyboardRouterEscAndModalGuardAndViewsRenderAcrossThemes() throws {
        // Esc requests exit while active; Esc dismisses and other keys are swallowed when modal is open
        XCTAssertEqual(
            QuizKeyboardRouter.route(
                keyCode: 53, charactersIgnoringModifiers: nil, modifiers: [],
                stage: .card, isFlipped: false, hasCurrentCard: true, isExitModalPresented: false
            ),
            .requestExit
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(
                keyCode: 53, charactersIgnoringModifiers: nil, modifiers: [],
                stage: .card, isFlipped: false, hasCurrentCard: true, isExitModalPresented: true
            ),
            .dismissExitModal
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(
                keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [],
                stage: .card, isFlipped: true, hasCurrentCard: true, isExitModalPresented: true
            ),
            .swallowWhileModalOpen
        )

        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let t2330 = makeDate(year: 2026, month: 6, day: 10, hour: 23, minute: 30)
        _ = try service.collectActiveWord(lemma: "aurora", now: t2330)
        _ = try service.collectActiveWord(lemma: "solstice", now: t2330)
        _ = try service.batchImportCramWords(rawText: "meridian\nequinox", tagName: "天文", now: t2330)

        appState.startQuiz(now: t2330, calendar: utcCalendar)
        _ = appState.rateCurrentQuizCard(.good, now: t2330)
        appState.requestExitActiveQuiz(now: t2330, calendar: utcCalendar)

        // Render active exit confirmation modal across all 3 themes
        for theme in AppTheme.allCases {
            appState.preferences.theme = theme
            let hosting = NSHostingView(rootView: QuizView(appState: appState, referenceDate: t2330))
            hosting.frame = NSRect(x: 0, y: 0, width: 1120, height: 760)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
        }

        // Save daily + tag sessions and render Home resume banners across all 3 themes
        _ = appState.confirmExitActiveQuizAndSaveProgress(now: t2330, calendar: utcCalendar)
        appState.startTagCramQuiz(tagName: "天文", now: t2330, calendar: utcCalendar)
        _ = appState.rateCurrentQuizCard(.good, now: t2330)
        appState.requestExitActiveQuiz(now: t2330, calendar: utcCalendar)
        _ = appState.confirmExitActiveQuizAndSaveProgress(now: t2330, calendar: utcCalendar)

        for theme in AppTheme.allCases {
            appState.preferences.theme = theme
            let hosting = NSHostingView(rootView: QuizView(appState: appState, referenceDate: t2330))
            hosting.frame = NSRect(x: 0, y: 0, width: 1120, height: 760)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
        }
    }

    func testFormalQuizSourceBadgeMatchesRootQuizFrontVsFlippedHierarchyAndRendersAcrossWidths() throws {
        let now = makeDate(year: 2026, month: 6, day: 10, hour: 15, minute: 0)
        let activeEntry = VocabEntry(
            id: "v-active",
            lemma: "ephemeral",
            displayForm: "ephemeral",
            isProperNoun: false,
            entryKind: .active,
            familiarity: .learning,
            properNote: "",
            extendedSourceLemma: nil,
            createdAt: now,
            updatedAt: now
        )
        let cramEntry = VocabEntry(
            id: "v-cram",
            lemma: "transient",
            displayForm: "transient",
            isProperNoun: false,
            entryKind: .cramStaged,
            familiarity: nil,
            properNote: "",
            extendedSourceLemma: nil,
            createdAt: now,
            updatedAt: now
        )
        let activeCard = QuizCardItem(entry: activeEntry, dictionaryEntry: nil, hintSentence: nil)
        let cramCard = QuizCardItem(entry: cramEntry, dictionaryEntry: nil, hintSentence: nil)

        // Daily Quiz front -> flipped
        let dailyFront = QuizView.sourceBadgeText(card: activeCard, isFlipped: false, isRootQuizMode: false)
        let dailyBack = QuizView.sourceBadgeText(card: activeCard, isFlipped: true, isRootQuizMode: false)
        XCTAssertTrue(dailyFront.contains("每日複習"))
        XCTAssertTrue(dailyFront.contains("不熟"))
        XCTAssertTrue(dailyBack.contains("主動單字"))
        XCTAssertTrue(dailyBack.contains("直接進 FSRS"))

        // Tag Cram active & cramStaged front -> flipped
        let tagActiveFront = QuizView.sourceBadgeText(
            card: activeCard, isFlipped: false, isRootQuizMode: false, isTagCramMode: true, tagName: "期中考"
        )
        let tagActiveBack = QuizView.sourceBadgeText(
            card: activeCard, isFlipped: true, isRootQuizMode: false, isTagCramMode: true, tagName: "期中考"
        )
        XCTAssertTrue(tagActiveFront.contains("標籤刷題 #期中考"))
        XCTAssertTrue(tagActiveBack.contains("同步進 FSRS"))

        let tagCramFront = QuizView.sourceBadgeText(
            card: cramCard, isFlipped: false, isRootQuizMode: false, isTagCramMode: true, tagName: "期中考"
        )
        let tagCramBack = QuizView.sourceBadgeText(
            card: cramCard, isFlipped: true, isRootQuizMode: false, isTagCramMode: true, tagName: "期中考"
        )
        XCTAssertTrue(tagCramFront.contains("考前暫存"))
        XCTAssertTrue(tagCramBack.contains("不寫入 FSRS"))

        // Render flipped and unflipped formal cards across 3 themes and narrow/wide viewports
        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        _ = try service.collectActiveWord(lemma: "ephemeral", now: now)
        _ = try service.collectActiveWord(lemma: "transient", now: now)
        appState.startQuiz(now: now, calendar: utcCalendar)

        for width in [840.0, 1280.0] {
            for flipped in [false, true] {
                appState.quizFlipped = flipped
                for theme in AppTheme.allCases {
                    appState.preferences.theme = theme
                    let hosting = NSHostingView(rootView: QuizView(appState: appState, referenceDate: now))
                    hosting.frame = NSRect(x: 0, y: 0, width: width, height: 760)
                    hosting.layoutSubtreeIfNeeded()
                    XCTAssertGreaterThan(hosting.fittingSize.width, 0)
                }
            }
        }
    }

    func testNoticeCTASettingsNavigationProtectsUnfinishedQuizAndLandsOnTargetTabAfterConfirm() throws {
        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = makeDate(year: 2026, month: 6, day: 10, hour: 15, minute: 0)
        _ = try service.collectActiveWord(lemma: "cipher", now: now)
        _ = try service.collectActiveWord(lemma: "matrix", now: now)

        appState.destination = .quiz
        appState.selectedSettingsTab = .appearance
        appState.startQuiz(now: now, calendar: utcCalendar)

        // Clicking "前往設定" from persistent API key notice during an active quiz triggers exit confirmation
        appState.openAISettings()
        XCTAssertTrue(appState.showQuizExitConfirmModal)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertEqual(appState.pendingQuizExitDestination, .settings)
        XCTAssertEqual(appState.pendingQuizExitSettingsTab, .ai)

        // Confirming saves remaining progress and lands on Settings -> AI Model tab
        let saved = appState.confirmExitActiveQuizAndSaveProgress(now: now, calendar: utcCalendar)
        XCTAssertNotNil(saved)
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .ai)

        // Same protection applies to openAboutUpdateSettings()
        appState.destination = .quiz
        XCTAssertTrue(appState.resumeDailyQuizSession(now: now, calendar: utcCalendar))
        appState.openAboutUpdateSettings()
        XCTAssertTrue(appState.showQuizExitConfirmModal)
        XCTAssertEqual(appState.pendingQuizExitSettingsTab, .about)
        _ = appState.confirmExitActiveQuizAndSaveProgress(now: now, calendar: utcCalendar)
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .about)
    }

    func testConfirmExitSaveFailureShowsErrorToastAndStaysInActiveQuiz() throws {
        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbPath = tempDir.appendingPathComponent("user.sqlite").path

        let now = makeDate(year: 2026, month: 6, day: 10, hour: 20, minute: 0)
        for lemma in ["quartz", "velvet", "zenith"] {
            _ = try service.collectActiveWord(lemma: lemma, now: now)
        }
        _ = try service.batchImportCramWords(rawText: "amber\nbeacon\ncobalt", tagName: "期末考", now: now)
        appState.refreshVocabTags()

        // Inject a real SQLite write failure on formal_quiz_sessions.
        let faultDB = try SQLiteDatabase(path: dbPath, readOnly: false)
        try faultDB.execute("""
            CREATE TRIGGER fail_formal_quiz_save
            BEFORE INSERT ON formal_quiz_sessions
            BEGIN
                SELECT RAISE(ABORT, 'simulated disk error');
            END;
        """)

        // 1. Daily Quiz save failure -> error toast shown, stays on active quiz card without leaving to target tab.
        appState.destination = .quiz
        appState.startQuiz(now: now, calendar: utcCalendar)
        _ = appState.rateCurrentQuizCard(.good, now: now)
        let activeLemmaBeforeFail = appState.currentQuizCard?.lemma

        appState.requestNavigateFromSidebar(to: .articles, now: now, calendar: utcCalendar)
        XCTAssertTrue(appState.showQuizExitConfirmModal)

        let failedDailySave = appState.confirmExitActiveQuizAndSaveProgress(now: now, calendar: utcCalendar)
        XCTAssertNil(failedDailySave)
        XCTAssertFalse(appState.showQuizExitConfirmModal)
        XCTAssertNil(appState.pendingQuizExitDestination)
        XCTAssertEqual(appState.destination, .quiz, "Save failure must not navigate away to sidebar target")
        XCTAssertEqual(appState.quizStage, .card, "Save failure must keep user on active quiz stage")
        XCTAssertEqual(appState.quizActiveIndex, 1)
        XCTAssertEqual(appState.currentQuizCard?.lemma, activeLemmaBeforeFail)
        if case .toast(let badge, let title, _, _, _) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .error)
            XCTAssertEqual(title, "儲存進度失敗")
        } else {
            XCTFail("Expected error sidebar toast on daily quiz save failure")
        }

        // 2. Tag Cram Quiz save failure -> error toast shown, stays in active tag cram session.
        appState.returnToQuizHome(now: now, calendar: utcCalendar)
        appState.startTagCramQuiz(tagName: "期末考", now: now, calendar: utcCalendar)
        _ = appState.rateCurrentQuizCard(.good, now: now)
        let cramLemmaBeforeFail = appState.currentQuizCard?.lemma

        appState.requestExitActiveQuiz(now: now, calendar: utcCalendar)
        let failedTagSave = appState.confirmExitActiveQuizAndSaveProgress(now: now, calendar: utcCalendar)
        XCTAssertNil(failedTagSave)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertTrue(appState.isTagCramMode)
        XCTAssertEqual(appState.currentQuizCard?.lemma, cramLemmaBeforeFail)
        if case .toast(let badge, let title, _, _, _) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(badge, .error)
            XCTAssertEqual(title, "儲存進度失敗")
        } else {
            XCTFail("Expected error sidebar toast on tag cram save failure")
        }

        // 3. Removing the write fault allows immediate retry to succeed and return home cleanly.
        try faultDB.execute("DROP TRIGGER fail_formal_quiz_save;")
        appState.requestExitActiveQuiz(now: now, calendar: utcCalendar)
        let recoveredSave = appState.confirmExitActiveQuizAndSaveProgress(now: now, calendar: utcCalendar)
        XCTAssertEqual(recoveredSave?.kind, .tagCram)
        XCTAssertEqual(recoveredSave?.remainingCount, 2)
        XCTAssertEqual(appState.quizStage, .home)
    }
}
