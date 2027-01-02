import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
final class VocabTagsAndCramAppStateTests: XCTestCase {
    private func makeAppState() throws -> AppState {
        let userDB = try UserDatabase(path: ":memory:")
        let refDB = try makeInMemoryRefDict()
        let service = ReadingService(userDB: userDB, referenceDictionary: refDB)
        return AppState(service: service)
    }

    private func makeInMemoryRefDict() throws -> ReferenceDictionary {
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
        let defs = #"[{"pos":"動","zh":"適應；調整","en":"make suitable"}]"#
        let ex = #"[{"en":"Species adapt quickly.","zh":"物種迅速適應。"}]"#
        try db.execute(
            """
            INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
            VALUES ('adapt', '/əˈdæpt/', '動', '適應；調整', ?, ?, '[]', 5.1);
            """,
            bindings: [.text(defs), .text(ex)]
        )
        try db.execute(
            """
            INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
            VALUES ('reshape', '/ˌriːˈʃeɪp/', '動', '重塑', ?, '[]', '[]', 4.3);
            """,
            bindings: [.text(defs)]
        )
        try db.execute(
            """
            INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
            VALUES ('go', '/ɡoʊ/', '動', '去', ?, '[]', '[]', 6.5);
            """,
            bindings: [.text(defs)]
        )
        try db.execute(
            """
            INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
            VALUES ('adaptation', '/ˌæd.æpˈteɪ.ʃən/', '名', '適應；改編', ?, '[]', '[]', 4.5);
            """,
            bindings: [.text(defs)]
        )
        try db.execute(
            """
            INSERT INTO entries (lemma, ipa, primary_pos, zh_brief, definitions_json, examples_json, inflections_json, word_freq)
            VALUES ('adopt', '/əˈdɒpt/', '動', '採用；收養', ?, '[]', '[]', 5.2);
            """,
            bindings: [.text(defs)]
        )
        try db.execute("INSERT INTO relations VALUES ('adapt', 'adaptation', 'pos_family', 1);")
        try db.execute("INSERT INTO relations VALUES ('adapt', 'adopt', 'confusable', 1);")
        return ReferenceDictionary(database: db)
    }

    // MARK: - #49 AppState Tag CRUD

    func testAppStateTagAddRemoveRenameDeleteKeepsVocabTagsSynchronized() throws {
        let appState = try makeAppState()
        _ = try appState.service.collectActiveWord(lemma: "adapt")
        _ = try appState.service.collectActiveWord(lemma: "reshape")
        appState.reloadAll()

        let added = appState.addTag("第一課", toLemma: "adapt")
        XCTAssertEqual(added, ["第一課"])
        XCTAssertEqual(appState.vocabTags.map(\.name), ["第一課"])
        XCTAssertEqual(appState.vocabTags.first?.entryCount, 1)

        _ = appState.addTag("第一課", toLemma: "reshape")
        XCTAssertEqual(appState.vocabTags.first?.entryCount, 2)

        appState.renameTag(from: "第一課", to: "Unit 1")
        XCTAssertEqual(appState.vocabTags.map(\.name), ["Unit 1"])

        let afterRemove = appState.removeTag("Unit 1", fromLemma: "adapt")
        XCTAssertTrue(afterRemove.isEmpty)
        XCTAssertEqual(appState.vocabTags.first?.entryCount, 1)

        appState.deleteTag(named: "Unit 1")
        XCTAssertTrue(appState.vocabTags.isEmpty)
    }

    // MARK: - #50 AppState Batch Import, Cram Highlight & 4-Way Control

    func testAppStateBatchImportCreatesCramStagedAndFourWayTransitionsSyncDueBadge() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        let imported = try XCTUnwrap(
            appState.batchImportCramWords(rawText: "1. adapt\n2. reshape", tagName: "期中考", now: now)
        )
        XCTAssertEqual(imported.newEntries.count, 2)
        XCTAssertEqual(appState.vocabCounts.cramStaged, 2)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
        XCTAssertEqual(appState.vocabTags.first?.name, "期中考")
        XCTAssertEqual(appState.vocabTags.first?.cramCount, 2)
        XCTAssertEqual(try appState.service.highlightStyle(forSurfaceForm: "adapt"), .cramStaged)

        // Promote `adapt` to `.unknown` via 4-way control -> due tomorrow, dueActiveQuizCount stays 0
        let promoted = try XCTUnwrap(appState.setVocabStatusStage(lemma: "adapt", stage: .unknown, now: now))
        XCTAssertEqual(promoted.entryKind, .active)
        XCTAssertEqual(promoted.familiarity, .unknown)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
        XCTAssertEqual(appState.vocabCounts.cramStaged, 1)
        XCTAssertEqual(appState.vocabCounts.unknown, 1)

        // Revert `adapt` back to `.cramStaged`
        let reverted = try XCTUnwrap(appState.setVocabStatusStage(lemma: "adapt", stage: .cramStaged, now: now))
        XCTAssertEqual(reverted.entryKind, .cramStaged)
        XCTAssertEqual(appState.vocabCounts.cramStaged, 2)
        XCTAssertEqual(appState.vocabCounts.unknown, 0)
    }

    // MARK: - #51 Batch Import -> Quick Preview Flow

    func testBatchImportToQuickPreviewSupportsRatingNavigationAndRevert() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        let imported = try XCTUnwrap(
            appState.batchImportCramWords(rawText: "adapt\nreshape\ngo", tagName: "第二課", now: now)
        )
        appState.startQuickPreview(from: imported)

        let session0 = try XCTUnwrap(appState.quickPreviewSession)
        XCTAssertEqual(session0.tagName, "第二課")
        XCTAssertEqual(session0.items.count, 3)
        XCTAssertEqual(session0.currentIndex, 0)
        XCTAssertEqual(session0.currentItem?.lemma, "adapt")
        XCTAssertEqual(session0.currentItem?.stage, .cramStaged)
        XCTAssertEqual(session0.currentItem?.ipa, "/əˈdæpt/")
        XCTAssertFalse(session0.currentItem?.definitions.isEmpty ?? true)
        XCTAssertFalse(session0.currentItem?.examples.isEmpty ?? true)

        // Card 1 (`adapt`): leave at `.cramStaged` -> stays cramStaged, no FSRS write
        appState.quickPreviewNext()
        XCTAssertEqual(appState.quickPreviewSession?.currentIndex, 1)
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "reshape")

        // Card 2 (`reshape`): promote to `.unknown` -> active unknown due tomorrow (+1d), today due badge stays 0
        appState.setQuickPreviewStage(.unknown, now: now)
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.stage, .unknown)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)
        let reshapeEntry = try XCTUnwrap(appState.service.vocabEntry(lemma: "reshape"))
        XCTAssertEqual(reshapeEntry.entryKind, .active)
        XCTAssertEqual(reshapeEntry.familiarity, .unknown)
        XCTAssertEqual(reshapeEntry.fsrsDueAt?.timeIntervalSince(now) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)

        // Card 3 (`go`): promote to `.mastered`
        appState.quickPreviewNext()
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "go")
        appState.setQuickPreviewStage(.mastered, now: now)
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.stage, .mastered)

        // Navigate back to Card 2 (`reshape`): chosen stage `.unknown` is preserved, then revert to `.cramStaged`
        appState.quickPreviewPrevious()
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.lemma, "reshape")
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.stage, .unknown)

        appState.setQuickPreviewStage(.cramStaged, now: now)
        XCTAssertEqual(appState.quickPreviewSession?.currentItem?.stage, .cramStaged)
        let revertedReshape = try XCTUnwrap(appState.service.vocabEntry(lemma: "reshape"))
        XCTAssertEqual(revertedReshape.entryKind, .cramStaged)
        XCTAssertNil(revertedReshape.fsrsDueAt)

        // Card 1 (`adapt`) remained untouched in cramStaged
        let adaptEntry = try XCTUnwrap(appState.service.vocabEntry(lemma: "adapt"))
        XCTAssertEqual(adaptEntry.entryKind, .cramStaged)

        // Finish quick preview
        appState.finishQuickPreview()
        XCTAssertNil(appState.quickPreviewSession)
    }

    // MARK: - #52 AppState Tag Cram Quiz Flow

    func testAppStateTagCramRequeuesWrongAnswersCompletesRoundAndRestarts() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        _ = appState.batchImportCramWords(rawText: "adapt\nreshape", tagName: "小考", now: now)
        appState.startTagCramQuiz(tagName: "小考", now: now)

        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizActiveTagName, "小考")
        XCTAssertEqual(appState.quizRoundCards.count, 2)

        // Answer card 1 with `.again` -> requeued at end of current round (total becomes 3), no FSRS write
        let firstLemma = try XCTUnwrap(appState.currentQuizCard?.lemma)
        _ = appState.rateCurrentQuizCard(.again, now: now)
        XCTAssertEqual(appState.quizRoundCards.count, 3)
        XCTAssertEqual(appState.quizRoundCards.last?.lemma, firstLemma)
        XCTAssertEqual(try appState.service.vocabEntry(lemma: firstLemma)?.entryKind, .cramStaged)

        // Answer card 2 `.good` and requeued card 3 `.good` -> transitions directly to `.done`
        _ = appState.rateCurrentQuizCard(.good, now: now)
        XCTAssertEqual(appState.quizStage, .card)
        _ = appState.rateCurrentQuizCard(.good, now: now)
        XCTAssertEqual(appState.quizStage, .done)
        XCTAssertEqual(appState.quizActiveTagName, "小考")

        // Restart from done starts another tag cram round for "小考"
        appState.restartQuizFromDone(now: now)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.quizActiveTagName, "小考")
        XCTAssertEqual(appState.quizRoundCards.count, 2)

        // Return to quiz home clears tag cram mode
        appState.returnToQuizHome(now: now)
        XCTAssertEqual(appState.quizStage, .home)
        XCTAssertNil(appState.quizActiveTagName)
    }

    // MARK: - #53 AppState Manual Handoff + Daily 3-Key Promotion

    func testAppStateManualHandoffFeedsDailyQuizWithTwoCardCapAndThreeKeyPromotion() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        _ = appState.batchImportCramWords(rawText: "adapt\nreshape\ngo", tagName: "期中考", now: now)
        XCTAssertEqual(appState.dueActiveQuizCount, 0)

        // Manually hand off tag to long-term review -> capped at 2 due cards in sidebar & summary
        appState.handOffTagToLongTermReview(tagName: "期中考", now: now)
        XCTAssertEqual(appState.dueActiveQuizCount, 2)
        XCTAssertEqual(appState.quizHomeSummary.handedOffCramCount, 2)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 2)

        // Start daily quiz -> 2 handed-off cram cards, each uses 3-key initial rating
        appState.startQuiz(now: now)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertFalse(appState.isTagCramMode)
        XCTAssertEqual(appState.quizRoundCards.count, 2)

        let card1 = try XCTUnwrap(appState.currentQuizCard)
        XCTAssertEqual(card1.entry.entryKind, .cramStaged)
        XCTAssertTrue(card1.usesThreeKeyInitialRating)

        // Rate card 1 with 3-key `.unknown` -> promotes to active `.unknown`, scheduled tomorrow (+1d)
        _ = appState.rateCurrentExtendedQuizCard(.unknown, now: now)
        let promoted1 = try XCTUnwrap(appState.service.vocabEntry(lemma: card1.lemma))
        XCTAssertEqual(promoted1.entryKind, .active)
        XCTAssertEqual(promoted1.familiarity, .unknown)
        XCTAssertEqual(promoted1.fsrsDueAt?.timeIntervalSince(now) ?? 0, FSRSEngine.secondsPerDay, accuracy: 1.0)

        // Rate card 2 with 3-key `.mastered` -> promotes to active `.mastered`, scheduled +30d
        let card2 = try XCTUnwrap(appState.currentQuizCard)
        _ = appState.rateCurrentExtendedQuizCard(.mastered, now: now)
        let promoted2 = try XCTUnwrap(appState.service.vocabEntry(lemma: card2.lemma))
        XCTAssertEqual(promoted2.entryKind, .active)
        XCTAssertEqual(promoted2.familiarity, .mastered)
        XCTAssertEqual(promoted2.fsrsDueAt?.timeIntervalSince(now) ?? 0, 30 * FSRSEngine.secondsPerDay, accuracy: 1.0)

        // Continuation Round 2 must NOT bring in the 3rd handed-off cram word in the same daily session!
        XCTAssertEqual(appState.quizStage, .checkpoint)
        let nextPlan = appState.previewNextQuizRoundPlan(now: now)
        XCTAssertFalse(
            nextPlan.cards.contains(where: { $0.entry.entryKind == .cramStaged }),
            "Session-level handed-off cram cap (max 2) must prevent Round 2 from pulling more cram entries"
        )
    }

    // MARK: - #54 Quiz Home Redesign: Tag Sync, Four Home States & Vocab Navigation

    func testRefreshQuizSummarySynchronizesVocabTagsAfterAddRenameDelete() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        _ = try appState.service.collectActiveWord(lemma: "adapt", now: now)
        appState.refreshQuizSummary(now: now)
        XCTAssertTrue(appState.vocabTags.isEmpty)

        // Mutate tags directly via service (simulating changes outside quiz home)
        _ = try appState.service.addTag("第一課", toLemma: "adapt", now: now)
        XCTAssertTrue(appState.vocabTags.isEmpty, "Stale cache before refreshQuizSummary")

        appState.refreshQuizSummary(now: now)
        XCTAssertEqual(appState.vocabTags.map(\.name), ["第一課"])
        XCTAssertEqual(appState.vocabTags.first?.entryCount, 1)

        try appState.service.renameTag(from: "第一課", to: "期中考", now: now)
        appState.refreshQuizSummary(now: now)
        XCTAssertEqual(appState.vocabTags.map(\.name), ["期中考"])

        try appState.service.deleteTag(named: "期中考")
        appState.refreshQuizSummary(now: now)
        XCTAssertTrue(appState.vocabTags.isEmpty)
    }

    func testQuizHomeFourStatesScopeUpdatesAndOpenVocabLibraryNavigation() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        func assertRenders(_ appState: AppState) {
            let hosting = NSHostingView(
                rootView: QuizView(appState: appState, referenceDate: now)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
            hosting.frame = NSRect(x: 0, y: 0, width: 1120, height: 760)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
        }

        // State 1: no-tags-due (active due + extended counts + no tags -> empty card navigates to vocab)
        // Mark `adapt` mastered so its extended siblings (`adaptation`, `adopt`) are not suppressed by sibling dispersion.
        let appState = try makeAppState()
        _ = try appState.service.collectActiveWord(lemma: "adapt", now: now)
        _ = try appState.service.setFamiliarity(lemma: "adapt", familiarity: .mastered, now: now)
        _ = try appState.service.collectActiveWord(lemma: "go", now: now)
        appState.destination = .quiz
        appState.refreshQuizSummary(now: now)

        XCTAssertTrue(appState.vocabTags.isEmpty)
        XCTAssertEqual(appState.quizHomeSummary.dueActiveCount, 1)
        XCTAssertEqual(appState.quizHomeSummary.posFamilyAvailableCount, 1)
        XCTAssertEqual(appState.quizHomeSummary.relatedAvailableCount, 1)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 1)
        assertRenders(appState)

        // Scope toggles update nextRoundCount immediately (both extended words derive from `adapt`,
        // so sibling dispersion includes at most one per round; test each toggle independently)
        appState.setQuizIncludePosFamily(true, now: now)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 2)
        appState.setQuizIncludePosFamily(false, now: now)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 1)

        appState.setQuizIncludeRelated(true, now: now)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 2)
        appState.setQuizIncludeRelated(false, now: now)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 1)

        // "前往單字庫" button action navigates directly to .vocab
        appState.openVocabLibrary()
        XCTAssertEqual(appState.destination, .vocab)
        appState.destination = .quiz

        // State 2: no-tags-done (0 due -> early practice available)
        appState.startQuiz(now: now)
        _ = appState.rateCurrentQuizCard(.good, now: now)
        appState.returnToQuizHome(now: now)

        XCTAssertTrue(appState.vocabTags.isEmpty)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 0)
        XCTAssertEqual(appState.quizHomeSummary.earlyPracticeAvailableCount, 2)
        // Even when daily due is 0, checking an extended scope immediately updates nextRoundCount
        appState.setQuizIncludePosFamily(true, now: now)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 1)
        appState.setQuizIncludePosFamily(false, now: now)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 0)
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            assertRenders(appState)
        }

        // State 3: with-tags-done (both active-only tag and cram tag + 0 due)
        _ = appState.addTag("寫作常用", toLemma: "adapt", now: now)
        _ = appState.batchImportCramWords(rawText: "reshape\ngo", tagName: "期中考", now: now)
        appState.refreshQuizSummary(now: now)

        XCTAssertEqual(appState.vocabTags.count, 2)
        let cramTag = try XCTUnwrap(appState.vocabTags.first(where: { $0.name == "期中考" }))
        let activeTag = try XCTUnwrap(appState.vocabTags.first(where: { $0.name == "寫作常用" }))
        XCTAssertEqual(cramTag.cramCount, 1)
        XCTAssertFalse(cramTag.isHandedOff(at: now))
        XCTAssertEqual(activeTag.cramCount, 0)
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 0)
        assertRenders(appState)

        // State 4: with-tags-due (manual handoff brings cram into daily due and hides handoff button)
        appState.handOffTagToLongTermReview(tagName: "期中考", now: now)
        let handedOffTag = try XCTUnwrap(appState.vocabTags.first(where: { $0.name == "期中考" }))
        XCTAssertTrue(handedOffTag.isHandedOff(at: now))
        XCTAssertEqual(appState.quizHomeSummary.nextRoundCount, 1)
        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            assertRenders(appState)
        }
    }

    // MARK: - #55 Sync Vocab Tag Counts When Leaving Quiz Mid-Session

    func testSwitchingFromQuizMidSessionToVocabSyncsTagCramCounts() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        _ = appState.batchImportCramWords(rawText: "adapt\nreshape", tagName: "期中考", now: now)
        appState.handOffTagToLongTermReview(tagName: "期中考", now: now)
        appState.destination = .quiz
        appState.startQuiz(now: now)
        XCTAssertEqual(appState.quizRoundTotal, 2)
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 2)

        // Rate only the first card (promotes 1 cram-staged word -> active); tag counts stay deferred while in quiz
        _ = appState.rateCurrentQuizCard(.good, now: now)
        XCTAssertEqual(appState.quizStage, .card)
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 2)

        // Switching mid-quiz to .vocab must immediately sync vocabTags counts
        appState.openVocabLibrary()
        XCTAssertEqual(appState.destination, .vocab)
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 1)

        // Also works when destination is assigned directly after rating the second card
        appState.destination = .quiz
        _ = appState.rateCurrentQuizCard(.good, now: now)
        appState.destination = .vocab
        XCTAssertEqual(appState.vocabTags.first(where: { $0.name == "期中考" })?.cramCount, 0)
    }

    // MARK: - #220 VocabFilter.cramStaged & AppState Counts Sync

    func testBatchImportAndStageTransitionsKeepVocabFilterCountsSynchronized() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let nonAllFilters = VocabFilter.allCases.filter { $0 != .all }

        _ = try appState.service.collectActiveWord(lemma: "go", origin: .manual, now: now)
        _ = appState.batchImportCramWords(rawText: "adapt\nreshape", tagName: "期中考", now: now)

        let cramSnap = try appState.service.queryVocab(filter: .cramStaged, now: now)
        XCTAssertEqual(Set(cramSnap.items.map(\.lemma)), Set(["adapt", "reshape"]))
        XCTAssertEqual(appState.vocabCounts.count(for: .cramStaged), 2)
        XCTAssertEqual(
            nonAllFilters.reduce(0) { $0 + appState.vocabCounts.count(for: $1) },
            appState.vocabCounts.count(for: .all)
        )

        // Promote `adapt` -> .learning: counts sync immediately and sum still equals .all
        _ = appState.setVocabStatusStage(lemma: "adapt", stage: .learning, now: now)
        XCTAssertEqual(appState.vocabCounts.count(for: .cramStaged), 1)
        XCTAssertEqual(appState.vocabCounts.count(for: .learning), 1)
        XCTAssertEqual(
            try appState.service.queryVocab(filter: .cramStaged, now: now).items.map(\.lemma),
            ["reshape"]
        )
        XCTAssertEqual(
            nonAllFilters.reduce(0) { $0 + appState.vocabCounts.count(for: $1) },
            appState.vocabCounts.count(for: .all)
        )

        // Revert `adapt` -> .cramStaged: counts sync immediately and sum still equals .all
        _ = appState.setVocabStatusStage(lemma: "adapt", stage: .cramStaged, now: now)
        XCTAssertEqual(appState.vocabCounts.count(for: .cramStaged), 2)
        XCTAssertEqual(appState.vocabCounts.count(for: .learning), 0)
        XCTAssertEqual(
            Set(try appState.service.queryVocab(filter: .cramStaged, now: now).items.map(\.lemma)),
            Set(["adapt", "reshape"])
        )
        XCTAssertEqual(
            nonAllFilters.reduce(0) { $0 + appState.vocabCounts.count(for: $1) },
            appState.vocabCounts.count(for: .all)
        )
    }
}
