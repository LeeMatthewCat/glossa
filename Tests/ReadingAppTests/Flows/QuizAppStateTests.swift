import XCTest
import AppKit
import SwiftUI
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class QuizAppStateTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_760_000_000)

    private static func makeApp() -> NSApplication {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        return app
    }

    private func makeAppState(withSampleDict: Bool = true) throws -> (appState: AppState, userDB: UserDatabase, service: ReadingService) {
        let userDB = try UserDatabase(path: ":memory:")
        let refDict: ReferenceDictionary?
        if withSampleDict {
            refDict = try makeMiniReferenceDictionary()
        } else {
            refDict = nil
        }
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)
        let appState = AppState(service: service)
        return (appState, userDB, service)
    }

    private func makeMiniReferenceDictionary() throws -> ReferenceDictionary {
        let db = try SQLiteDatabase(path: ":memory:", readOnly: false)
        try db.execute(
            """
            CREATE TABLE entries (
                lemma TEXT PRIMARY KEY,
                ipa TEXT NOT NULL DEFAULT '',
                primary_pos TEXT NOT NULL,
                zh_brief TEXT NOT NULL,
                definitions_json TEXT NOT NULL,
                examples_json TEXT NOT NULL,
                inflections_json TEXT NOT NULL,
                word_freq REAL NOT NULL DEFAULT 0.0
            );
            CREATE TABLE inflections (
                form TEXT NOT NULL,
                lemma TEXT NOT NULL,
                form_label TEXT NOT NULL,
                PRIMARY KEY (form, lemma)
            );
            CREATE TABLE relations (
                source_lemma TEXT NOT NULL,
                target_lemma TEXT NOT NULL,
                relation_type TEXT NOT NULL,
                rank INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (source_lemma, target_lemma, relation_type)
            );
            CREATE TABLE metadata (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );
            """
        )

        let seedRows: [(String, String, String, String, String, Double)] = [
            ("adapt", "/əˈdæpt/", "動", "適應；調整", "Species adapt quickly to change.", 5.1),
            ("adaptation", "/ˌæd.æpˈteɪ.ʃən/", "名", "適應；改編", "Adaptation takes time.", 4.5),
            ("adopt", "/əˈdɒpt/", "動", "採用；收養", "Teams adopt new tools.", 5.2),
            ("go", "/ɡoʊ/", "動", "去；進行", "They went home early.", 6.5),
            ("model", "/ˈmɒd.əl/", "名", "模型", "The model runs locally.", 5.8)
        ]

        for (lemma, ipa, pos, zh, ex, freq) in seedRows {
            let defsJSON = #"[{"pos":"\#(pos)","zh":"\#(zh)","en":"English gloss for \#(lemma)"}]"#
            let exJSON = #"[{"en":"\#(ex)","zh":"例句翻譯"}]"#
            try db.execute(
                """
                INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
                VALUES (?, ?, ?, ?, ?, ?, '[]', ?);
                """,
                bindings: [.text(lemma), .text(ipa), .text(pos), .text(zh), .text(defsJSON), .text(exJSON), .real(freq)]
            )
        }
        try db.execute("INSERT INTO relations VALUES ('adapt', 'adaptation', 'pos_family', 1);")
        try db.execute("INSERT INTO relations VALUES ('adapt', 'adopt', 'confusable', 1);")
        return ReferenceDictionary(database: db)
    }

    // MARK: - #36 Keyboard Routing Tests

    func testQuizKeyboardRouterFrontBackAndGuards() {
        // Front (unflipped): 1/2 rate, Space reveals, E toggles hint
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true),
            .rateAgain
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true),
            .rateGood
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 49, charactersIgnoringModifiers: " ", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true),
            .revealAnswer
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 14, charactersIgnoringModifiers: "e", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true),
            .toggleHint
        )

        // Back (flipped): 1/2 still rate immediately; Space passes through; E still toggles hint
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .card, isFlipped: true, hasCurrentCard: true),
            .rateAgain
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [], stage: .card, isFlipped: true, hasCurrentCard: true),
            .rateGood
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 49, charactersIgnoringModifiers: " ", modifiers: [], stage: .card, isFlipped: true, hasCurrentCard: true),
            .passthrough
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 14, charactersIgnoringModifiers: "e", modifiers: [], stage: .card, isFlipped: true, hasCurrentCard: true),
            .toggleHint
        )

        // Phase 2.5 (#39, #41): T requires E hint visible; 3 requires extended card; ←/→ require rewind/jump
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, isHintVisible: false),
            .passthrough
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, isHintVisible: true),
            .toggleHintTranslation
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 20, charactersIgnoringModifiers: "3", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, isExtendedCard: false),
            .passthrough
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 20, charactersIgnoringModifiers: "3", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, isExtendedCard: true),
            .rateThird
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 123, charactersIgnoringModifiers: nil, modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, canRewind: true),
            .goPreviousCard
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 124, charactersIgnoringModifiers: nil, modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, canJumpToActive: true),
            .jumpToActiveCard
        )

        // Wrapup stage supports the same shortcuts
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 19, charactersIgnoringModifiers: "2", modifiers: [], stage: .wrapup, isFlipped: false, hasCurrentCard: true),
            .rateGood
        )

        // Non-card stages, modifiers, and text inputs pass through
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: [], stage: .home, isFlipped: false, hasCurrentCard: true),
            .passthrough
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: .command, stage: .card, isFlipped: false, hasCurrentCard: true),
            .passthrough
        )
        XCTAssertEqual(
            QuizKeyboardRouter.route(keyCode: 14, charactersIgnoringModifiers: "e", modifiers: [], stage: .card, isFlipped: false, hasCurrentCard: true, isEditingTextInput: true),
            .passthrough
        )
    }

    // MARK: - #36 Home Scope, Badge, Hint Reset, Unflipped 1/2 Rating & Persistence

    func testQuizHomeScopeCheckboxesEarlyPracticeAndHintResetOnAdvance() throws {
        let (appState, userDB, service) = try makeAppState()

        // Import article containing "adapt" for source sentence hint
        _ = try service.importArticle(title: "AI Study", rawBody: "Models adapt rapidly when fine-tuned.", now: baseNow)

        // Collect "adapt" (due now, creates pos_family "adaptation" and related "adopt") and "go" (due now)
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        _ = try service.collectActiveWord(lemma: "go", now: baseNow)
        appState.refreshQuizSummary(now: baseNow)

        // Sidebar badge counts ONLY active due (2), NOT extended words
        XCTAssertEqual(appState.dueActiveQuizCount, 2)
        XCTAssertEqual(appState.quizHomeSummary.dueActiveCount, 2)
        XCTAssertEqual(appState.quizHomeSummary.posFamilyAvailableCount, 1)
        XCTAssertEqual(appState.quizHomeSummary.relatedAvailableCount, 1)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 2)

        // Start quiz -> 2 cards ("go" before "adapt" because equal R and go has higher wordFreq 6.5 > 5.1)
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizQueue.count, 2)
        XCTAssertEqual(appState.currentQuizCard?.lemma, "go")
        XCTAssertFalse(appState.quizFlipped)
        XCTAssertFalse(appState.quizShowHint)

        // Press E -> hint expands; then rate `2 Good` directly WITHOUT flipping!
        appState.toggleQuizHint()
        XCTAssertTrue(appState.quizShowHint)
        let firstFeedback = try XCTUnwrap(appState.rateCurrentQuizCard(.good, now: baseNow))
        XCTAssertEqual(firstFeedback.lemma, "go")
        XCTAssertEqual(firstFeedback.updatedEntry?.familiarity, .learning)

        // Next card ("adapt") MUST reset hint & flip back to collapsed!
        XCTAssertFalse(appState.quizShowHint, "Hint must reset to collapsed when moving to the next card")
        XCTAssertFalse(appState.quizFlipped, "Flip must reset to front when moving to the next card")
        XCTAssertEqual(appState.currentQuizCard?.lemma, "adapt")
        XCTAssertEqual(appState.currentQuizCard?.hintSentence?.isFromArticle, true)
        XCTAssertEqual(appState.dueActiveQuizCount, 1, "Badge decrements immediately after rating 'go' Good")

        // Flip second card with Space, then rate `2 Good`
        appState.revealQuizAnswer()
        XCTAssertTrue(appState.quizFlipped)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)

        // Round complete -> checkpoint, badge is now 0
        XCTAssertEqual(appState.quizStage, .checkpoint)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
        XCTAssertEqual(appState.quizRoundAnswered, 2)
        XCTAssertEqual(appState.quizRoundGoodCount, 2)

        // Return home -> 0 due active, checking posFamily enables extended quiz; unchecking shows early practice
        appState.returnToQuizHome(now: baseNow)
        XCTAssertEqual(appState.quizStage, .home)
        XCTAssertEqual(appState.quizHomeSummary.dueActiveCount, 0)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 0)
        XCTAssertEqual(appState.quizHomeSummary.earlyPracticeAvailableCount, 2)

        // Toggle posFamily on -> nextRoundCount becomes 1 ("adaptation"), rating promotes to active in SQLite!
        appState.setQuizIncludePosFamily(true, now: baseNow)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 1)
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.currentQuizCard?.lemma, "adaptation")
        XCTAssertEqual(appState.currentQuizCard?.entry.entryKind, .posFamily)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)

        let promoted = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "adaptation", isProperNoun: false))
        XCTAssertEqual(promoted.entryKind, .active)
        XCTAssertEqual(promoted.familiarity, .learning)

        // Uncheck extended -> 0 due -> startEarlyPracticeQuiz draws upcoming cards (sibling dispersion keeps adapt & adaptation apart -> 2 cards)
        appState.returnToQuizHome(now: baseNow)
        appState.setQuizIncludePosFamily(false, now: baseNow)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 0)
        appState.startEarlyPracticeQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertTrue(appState.quizIsEarlyPractice)
        XCTAssertEqual(appState.quizQueue.count, 2)
        let earlyLemmas = Set(appState.quizQueue.map(\.lemma))
        XCTAssertFalse(earlyLemmas.contains("adapt") && earlyLemmas.contains("adaptation"))
    }

    func testQuizViewRendersWithoutCrashingAndSettingsListsQuizShortcuts() throws {
        _ = Self.makeApp()
        let (appState, _, service) = try makeAppState()
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        appState.refreshQuizSummary(now: baseNow)
        appState.destination = .quiz

        // Render RootShellView with quiz tab & badge
        let hosting = NSHostingView(rootView: RootShellView(appState: appState))
        hosting.frame = NSRect(x: 0, y: 0, width: 1120, height: 760)
        hosting.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hosting.fittingSize.width, 0)

        // Render card front + hint + back
        appState.startQuiz(now: baseNow)
        appState.toggleQuizHint()
        hosting.layoutSubtreeIfNeeded()
        appState.revealQuizAnswer()
        hosting.layoutSubtreeIfNeeded()

        // SettingsView shortcuts include quiz keys
        let keys = SettingsView.shortcuts.flatMap(\.keys)
        XCTAssertTrue(keys.contains("Space"))
        XCTAssertTrue(keys.contains("E"))
        XCTAssertTrue(keys.contains("1"))
        XCTAssertTrue(keys.contains("2"))

        // Also render checkpoint & done stages without crashing
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.quizStage, .checkpoint)
        hosting.layoutSubtreeIfNeeded()
        appState.stopAndWrapupQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .done)
        hosting.layoutSubtreeIfNeeded()
    }

    // MARK: - #37 Infinite Continuation Rounds (20-card Checkpoint Loop)

    func testInfiniteContinuationRoundsAcrossThreeRounds() throws {
        let (appState, _, service) = try makeAppState(withSampleDict: false)

        // Seed 45 due active words
        for i in 1...45 {
            _ = try service.collectActiveWord(lemma: String(format: "word%02d", i), now: baseNow)
        }
        appState.refreshQuizSummary(now: baseNow)
        XCTAssertEqual(appState.dueActiveQuizCount, 45)

        // Round 1: 20 cards (answer first 3 Again, remaining 17 Good)
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizRoundNumber, 1)
        XCTAssertEqual(appState.quizQueue.count, 20)

        for i in 0..<20 {
            _ = appState.rateCurrentQuizCard(i < 3 ? .again : .good, now: baseNow)
        }
        XCTAssertEqual(appState.quizStage, .checkpoint)
        XCTAssertEqual(appState.quizRoundAnswered, 20)
        XCTAssertEqual(appState.quizRoundAgainCount, 3)
        XCTAssertEqual(appState.quizRoundGoodCount, 17)
        XCTAssertEqual(appState.quizAccumulatedWrongLemmas.count, 3)

        // Round 2: continue -> 3 carry-over + 17 fresh = 20 cards; answer all 20 Good
        appState.continueNextQuizRound(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizRoundNumber, 2)
        XCTAssertEqual(appState.quizQueue.count, 20)

        for _ in 0..<20 {
            _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        }
        XCTAssertEqual(appState.quizStage, .checkpoint)
        XCTAssertEqual(appState.quizAccumulatedWrongLemmas.count, 0)

        // Round 3: continue -> remaining 45 - 17 - 17 - 3 = 8 fresh due cards
        appState.continueNextQuizRound(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizRoundNumber, 3)
        XCTAssertEqual(appState.quizQueue.count, 8)

        for _ in 0..<8 {
            _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        }
        XCTAssertEqual(appState.quizStage, .checkpoint)
        XCTAssertEqual(appState.quizTotalReviewed, 48)

        // Stop with 0 wrong -> straight to .done
        appState.stopAndWrapupQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .done)
    }

    // MARK: - #37 Wrapup Mode: Anchor Good Does NOT Extend FSRS; Anchor Again Becomes Wrong

    func testWrapupModeAnchorGoodPreservesFSRSAndAnchorAgainJoinsWrongPool() throws {
        let (appState, userDB, service) = try makeAppState(withSampleDict: false)
        let reviewTime = baseNow.addingTimeInterval(120)

        for lemma in ["alpha", "beta", "gamma", "delta"] {
            _ = try service.collectActiveWord(lemma: lemma, now: baseNow)
        }

        // Round 1: alpha & beta -> Again (wrong), delta & gamma -> Good (familiar anchors)
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizQueue.map(\.lemma), ["alpha", "beta", "delta", "gamma"])
        _ = appState.rateCurrentQuizCard(.again, now: baseNow) // alpha wrong
        _ = appState.rateCurrentQuizCard(.again, now: baseNow) // beta wrong
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)  // delta anchor
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)  // gamma anchor
        XCTAssertEqual(appState.quizStage, .checkpoint)

        // Snapshot gamma's FSRS fields before wrapup (gamma was most recent good -> first anchor)
        let anchorLemma = appState.quizSessionGoodLemmas[0]
        XCTAssertEqual(anchorLemma, "gamma")
        let gammaBeforeWrapup = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "gamma", isProperNoun: false))

        // Enter wrapup: [W1, W2, gamma(anchor)]
        appState.stopAndWrapupQuiz(now: reviewTime)
        XCTAssertEqual(appState.quizStage, .wrapup)
        XCTAssertEqual(appState.quizQueue.count, 3)
        XCTAssertEqual(appState.quizQueue[2].lemma, "gamma")
        XCTAssertTrue(appState.quizQueue[2].isAnchor)

        // Wrong #1 rated Again -> re-enqueued at end of wrapup queue!
        let firstWrongLemma = try XCTUnwrap(appState.currentQuizCard?.lemma)
        _ = appState.rateCurrentQuizCard(.again, now: reviewTime)
        XCTAssertEqual(appState.quizStage, .wrapup)
        XCTAssertEqual(appState.quizQueue.last?.lemma, firstWrongLemma)
        XCTAssertFalse(appState.quizQueue.last?.isAnchor ?? true)

        // Wrong #2 rated Good -> cleared from accumulated wrong pool
        let secondWrongLemma = try XCTUnwrap(appState.currentQuizCard?.lemma)
        _ = appState.rateCurrentQuizCard(.good, now: reviewTime)
        XCTAssertFalse(appState.quizAccumulatedWrongLemmas.contains(secondWrongLemma))

        // Anchor "gamma" rated Good -> FSRS fields in SQLite MUST remain completely unchanged!
        XCTAssertEqual(appState.currentQuizCard?.lemma, "gamma")
        XCTAssertTrue(appState.currentQuizCard?.isAnchor ?? false)
        let anchorFeedback = try XCTUnwrap(appState.rateCurrentQuizCard(.good, now: reviewTime))
        XCTAssertTrue(anchorFeedback.wasAnchor)
        XCTAssertNil(anchorFeedback.updatedEntry)
        let gammaAfterWrapup = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "gamma", isProperNoun: false))
        XCTAssertEqual(gammaAfterWrapup.fsrsDueAt, gammaBeforeWrapup.fsrsDueAt, "Anchor Good must NOT extend FSRS due date")
        XCTAssertEqual(gammaAfterWrapup.fsrsStability, gammaBeforeWrapup.fsrsStability, accuracy: 1e-9)
        XCTAssertEqual(gammaAfterWrapup.fsrsReps, gammaBeforeWrapup.fsrsReps)
        XCTAssertEqual(gammaAfterWrapup.fsrsLastReviewAt, gammaBeforeWrapup.fsrsLastReviewAt)

        // Pass re-enqueued firstWrongLemma -> wrapup ends -> .done!
        XCTAssertEqual(appState.currentQuizCard?.lemma, firstWrongLemma)
        _ = appState.rateCurrentQuizCard(.good, now: reviewTime)
        XCTAssertEqual(appState.quizStage, .done)
        XCTAssertTrue(appState.quizAccumulatedWrongLemmas.isEmpty)

        // Scenario 2: Anchor rated Again in wrapup -> normal FSRS lapse + added to wrong pool + re-enqueued
        let (appState2, userDB2, service2) = try makeAppState(withSampleDict: false)
        for lemma in ["w1", "w2", "anchor1"] {
            _ = try service2.collectActiveWord(lemma: lemma, now: baseNow)
        }
        appState2.startQuiz(now: baseNow)
        // Queue order: anchor1, w1, w2 (alphabetical tie-break)
        _ = appState2.rateCurrentQuizCard(.good, now: baseNow)  // anchor1 -> Good
        _ = appState2.rateCurrentQuizCard(.again, now: baseNow) // w1 -> Again
        _ = appState2.rateCurrentQuizCard(.again, now: baseNow) // w2 -> Again
        let anchorBeforeFail = try XCTUnwrap(try userDB2.fetchVocabEntry(lemma: "anchor1", isProperNoun: false))

        appState2.stopAndWrapupQuiz(now: reviewTime)
        XCTAssertEqual(appState2.quizStage, .wrapup)
        XCTAssertEqual(appState2.quizQueue.map(\.isAnchor), [false, false, true])

        _ = appState2.rateCurrentQuizCard(.good, now: reviewTime) // w1 cleared
        _ = appState2.rateCurrentQuizCard(.good, now: reviewTime) // w2 cleared
        XCTAssertEqual(appState2.currentQuizCard?.lemma, "anchor1")
        XCTAssertTrue(appState2.currentQuizCard?.isAnchor ?? false)

        // Fail anchor1 -> must persist lapse to SQLite, add to wrong pool, and re-enqueue as non-anchor!
        _ = appState2.rateCurrentQuizCard(.again, now: reviewTime)
        XCTAssertEqual(appState2.quizStage, .wrapup)
        XCTAssertTrue(appState2.quizAccumulatedWrongLemmas.contains("anchor1"))
        XCTAssertEqual(appState2.currentQuizCard?.lemma, "anchor1")
        XCTAssertFalse(appState2.currentQuizCard?.isAnchor ?? true)
        let anchorAfterFail = try XCTUnwrap(try userDB2.fetchVocabEntry(lemma: "anchor1", isProperNoun: false))
        XCTAssertEqual(anchorAfterFail.fsrsLapses, anchorBeforeFail.fsrsLapses + 1)
        XCTAssertEqual(anchorAfterFail.familiarity, .unknown)

        // Pass anchor1 -> now reaches .done
        _ = appState2.rateCurrentQuizCard(.good, now: reviewTime)
        XCTAssertEqual(appState2.quizStage, .done)
    }

    // MARK: - #37 Done Screen "再次測驗" & No-Breakpoint Rule

    func testDoneScreenRestartAndNoBreakpointOnExitOrAppRestart() throws {
        let (appState, _, service) = try makeAppState(withSampleDict: false)

        // Seed 25 due words -> Round 1 finishes 20, 5 due still remain
        for i in 1...25 {
            _ = try service.collectActiveWord(lemma: String(format: "item%02d", i), now: baseNow)
        }
        appState.startQuiz(now: baseNow)
        for _ in 0..<20 {
            _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        }
        appState.stopAndWrapupQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .done)

        // Case A: Due words still exist -> "再次測驗" starts a fresh due round (5 cards, NOT early practice)
        appState.restartQuizFromDone(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertFalse(appState.quizIsEarlyPractice)
        XCTAssertEqual(appState.quizQueue.count, 5)
        for _ in 0..<5 {
            _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        }
        appState.stopAndWrapupQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .done)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)

        // Case B: 0 due words remain -> "再次測驗" immediately starts early practice (20 cards)
        appState.restartQuizFromDone(now: baseNow)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertTrue(appState.quizIsEarlyPractice)
        XCTAssertEqual(appState.quizQueue.count, 20)

        // Mid-round exit via returnToQuizHome -> clears session queue cleanly (no breakpoint saved)
        appState.returnToQuizHome(now: baseNow)
        XCTAssertEqual(appState.quizStage, .home)
        XCTAssertTrue(appState.quizQueue.isEmpty)
        XCTAssertEqual(appState.quizRoundAnswered, 0)

        // Mid-round app restart simulation: rate 1 due card, then construct fresh AppState
        _ = try service.collectActiveWord(lemma: "freshword1", now: baseNow)
        _ = try service.collectActiveWord(lemma: "freshword2", now: baseNow)
        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizQueue.count, 2)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)

        let relaunched = AppState(service: service)
        relaunched.refreshQuizSummary(now: baseNow)
        XCTAssertEqual(relaunched.quizStage, .home, "Reopening app must start cleanly at quiz home with no unfinished breakpoint")
        XCTAssertTrue(relaunched.quizQueue.isEmpty)
        XCTAssertEqual(relaunched.dueActiveQuizCount, 1, "Previously rated card was already persisted immediately to SQLite")
    }

    func testSameDayRetryGuardPersistsAcrossRestartAndExpiresNextDay() throws {
        let (appState, _, service) = try makeAppState(withSampleDict: false)
        _ = try service.collectActiveWord(lemma: "persist", now: baseNow)
        _ = try service.setFamiliarity(lemma: "persist", familiarity: .learning, now: baseNow)
        // Make due immediately so we can test Again -> restart -> Good on same day
        appState.startQuiz(now: baseNow.addingTimeInterval(2 * 86_400))
        let day1 = baseNow.addingTimeInterval(2 * 86_400)
        _ = appState.rateCurrentQuizCard(.again, now: day1)

        // Simulate app restart 10 minutes later on the same calendar day
        let sameDayLater = day1.addingTimeInterval(600)
        let restarted = AppState(service: service)
        restarted.startQuiz(now: sameDayLater)
        let sameDayFeedback = try XCTUnwrap(restarted.rateCurrentQuizCard(.good, now: sameDayLater))
        XCTAssertEqual(sameDayFeedback.updatedEntry?.familiarity, .unknown, "Phase 2.5 (#41): same-day pass stays unknown (red)")
        XCTAssertEqual(sameDayFeedback.intervalLabel, "1 天後驗證")

        // Next calendar day: same-day guard expires and unknown upgrades to learning
        let nextDay = sameDayLater.addingTimeInterval(86_400 + 60)
        restarted.startQuiz(now: nextDay)
        let nextDayFeedback = try XCTUnwrap(restarted.rateCurrentQuizCard(.good, now: nextDay))
        XCTAssertEqual(nextDayFeedback.updatedEntry?.familiarity, .learning)
        XCTAssertNotEqual(nextDayFeedback.intervalLabel, "1 天後驗證")
    }

    // MARK: - #39 & #41: E->T Cloze, Rewind-and-Revise Rollback, Extended 3-Key

    func testQuizExampleClozeToggleAndResetRules() throws {
        let (appState, _, service) = try makeAppState()
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        _ = try service.collectActiveWord(lemma: "go", now: baseNow)
        appState.startQuiz(now: baseNow)

        // Pressing T before E does nothing
        _ = appState.toggleQuizHintTranslation()
        XCTAssertFalse(appState.quizShowHintTranslation)

        // E -> T expands both
        appState.toggleQuizHint()
        XCTAssertTrue(appState.quizShowHint)
        _ = appState.toggleQuizHintTranslation()
        XCTAssertTrue(appState.quizShowHintTranslation)

        // Collapsing E automatically resets T
        appState.toggleQuizHint()
        XCTAssertFalse(appState.quizShowHint)
        XCTAssertFalse(appState.quizShowHintTranslation)

        // Re-expand E + T, then rate -> next card resets both E and T
        appState.toggleQuizHint()
        _ = appState.toggleQuizHintTranslation()
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertFalse(appState.quizShowHint)
        XCTAssertFalse(appState.quizShowHintTranslation)
    }

    func testQuizRewindReviseRollsBackSnapshotWithoutDoubleCountingAndJumpsBack() throws {
        let (appState, userDB, service) = try makeAppState()
        _ = try service.collectActiveWord(lemma: "go", now: baseNow)
        _ = try service.collectActiveWord(lemma: "model", now: baseNow)
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)

        appState.startQuiz(now: baseNow)
        XCTAssertEqual(appState.quizRoundCards.map(\.lemma), ["go", "model", "adapt"])

        // Answer slot 0 ("go") Again, slot 1 ("model") Good -> now at slot 2 ("adapt")
        _ = appState.rateCurrentQuizCard(.again, now: baseNow)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.quizActiveIndex, 2)
        XCTAssertEqual(appState.quizViewIndex, 2)
        XCTAssertEqual(appState.quizRoundAgainCount, 1)
        XCTAssertEqual(appState.quizRoundGoodCount, 1)

        let goAfterAgain = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "go", isProperNoun: false))
        XCTAssertEqual(goAfterAgain.fsrsReps, 1)
        XCTAssertEqual(goAfterAgain.fsrsLapses, 1)

        // Press ← twice to reach slot 0 ("go")
        appState.goToPreviousQuizCard()
        XCTAssertEqual(appState.quizViewIndex, 1)
        appState.goToPreviousQuizCard()
        XCTAssertEqual(appState.quizViewIndex, 0)
        XCTAssertTrue(appState.isRevisingQuizCard)
        XCTAssertEqual(appState.currentQuizCard?.lemma, "go")

        // Revise slot 0 ("go") from Again -> Good: must roll back snapshot so reps == 1, lapses == 0, familiarity == .learning!
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.quizViewIndex, 0, "Revising must stay on the revised card until user presses →")
        XCTAssertEqual(appState.quizRoundAgainCount, 0)
        XCTAssertEqual(appState.quizRoundGoodCount, 2)
        XCTAssertFalse(appState.quizAccumulatedWrongLemmas.contains("go"))

        let goAfterRevise = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "go", isProperNoun: false))
        XCTAssertEqual(goAfterRevise.fsrsReps, 1, "Snapshot rollback must prevent double-counting reps")
        XCTAssertEqual(goAfterRevise.fsrsLapses, 0, "Snapshot rollback must clear the rolled-back lapse")
        XCTAssertEqual(goAfterRevise.familiarity, .learning)

        // Press → jumps directly back to active slot 2 ("adapt"), skipping slot 1
        appState.jumpToActiveQuizCard()
        XCTAssertEqual(appState.quizViewIndex, 2)
        XCTAssertFalse(appState.isRevisingQuizCard)
        XCTAssertEqual(appState.currentQuizCard?.lemma, "adapt")
    }

    func testQuizExtendedThreeKeyNoSameDayReflowAndRewindRevise() throws {
        let (appState, userDB, service) = try makeAppState()
        _ = try service.collectActiveWord(lemma: "adapt", now: baseNow)
        _ = try service.setFamiliarity(lemma: "adapt", familiarity: .mastered, now: baseNow)
        _ = try service.collectActiveWord(lemma: "go", now: baseNow)

        appState.setQuizIncludePosFamily(true, now: baseNow)
        appState.startQuiz(now: baseNow)
        // Queue: ["go" (active), "adaptation" (posFamily)]
        XCTAssertEqual(appState.quizRoundCards.map(\.lemma), ["go", "adaptation"])
        XCTAssertEqual(appState.dueActiveQuizCount, 1)

        // Rate "go" Good -> dueActiveQuizCount becomes 0
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
        XCTAssertEqual(appState.currentQuizCard?.lemma, "adaptation")
        XCTAssertEqual(appState.currentQuizCard?.entry.entryKind, .posFamily)

        // Rate extended "adaptation" with 1 (unknown): enters wrong pool for wrapup, due +1d, badge stays 0!
        let extFeedback = try XCTUnwrap(appState.rateCurrentExtendedQuizCard(.unknown, now: baseNow))
        XCTAssertEqual(extFeedback.updatedEntry?.entryKind, .active)
        XCTAssertEqual(extFeedback.updatedEntry?.familiarity, .unknown)
        XCTAssertEqual(appState.dueActiveQuizCount, 0, "Newly failed extended word must NOT inflate today's due badge")
        XCTAssertTrue(appState.quizAccumulatedWrongLemmas.contains("adaptation"))

        let persisted = try XCTUnwrap(try userDB.fetchVocabEntry(lemma: "adaptation", isProperNoun: false))
        XCTAssertEqual(persisted.fsrsDueAt?.timeIntervalSince(baseNow) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)
    }

    func testWrapupRewindReviseLastCardToGoodTransitionsCleanlyToDone() throws {
        let (appState, _, service) = try makeAppState(withSampleDict: false)
        _ = try service.collectActiveWord(lemma: "onlywrong", now: baseNow)
        appState.startQuiz(now: baseNow)
        _ = appState.rateCurrentQuizCard(.again, now: baseNow)
        XCTAssertEqual(appState.quizStage, .checkpoint)

        appState.stopAndWrapupQuiz(now: baseNow)
        XCTAssertEqual(appState.quizStage, .wrapup)
        XCTAssertEqual(appState.quizRoundCards.count, 1)

        // Rate Again -> re-enqueues at index 1, activeIndex becomes 1
        _ = appState.rateCurrentQuizCard(.again, now: baseNow)
        XCTAssertEqual(appState.quizRoundCards.count, 2)
        XCTAssertEqual(appState.quizActiveIndex, 1)

        // Rewind to index 0 and revise to Good -> removes appended retry card; pressing → must enter .done
        appState.goToPreviousQuizCard()
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        XCTAssertEqual(appState.quizRoundCards.count, 1)
        appState.jumpToActiveQuizCard()
        XCTAssertEqual(appState.quizStage, .done)
    }
}
