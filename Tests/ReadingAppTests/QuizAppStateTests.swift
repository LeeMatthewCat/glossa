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

        // Back (flipped): 1/2 still rate immediately; Space & E pass through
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
            .passthrough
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
    }
}
