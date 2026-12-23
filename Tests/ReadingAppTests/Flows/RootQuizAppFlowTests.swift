import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-2.4 (#137): 測驗首頁字根測驗區塊、從字根庫帶入 1..N 開考、範圍切換、
/// 與每日測驗雙向去重、R 鍵朗讀及 UI 渲染測試。
@MainActor
final class RootQuizAppFlowTests: XCTestCase {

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
            domain: "RootQuizAppFlowTests",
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

    func testQuizHomeShowsUnlockedAndLockedRootsAndSupportsScopeToggleAndReturnToRootLibrary() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Unlock `ject` (all 4 words) and leave `port` partially viewed (2 / 4, locked)
        _ = try appState.service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 3, now: now)
        _ = try appState.service.recordRootBrowseProgress(allomorphId: "port", viewedIndex: 1, now: now)
        _ = try appState.service.setFamiliarity(lemma: "project", familiarity: .unknown, now: now)
        _ = try appState.service.setFamiliarity(lemma: "reject", familiarity: .unknown, now: now)
        appState.refreshQuizSummary(now: now)

        XCTAssertEqual(appState.rootQuizHomeSummary.unlockedRoots.map(\.allomorphId), ["ject"])
        XCTAssertTrue(appState.rootQuizHomeSummary.lockedRoots.map(\.allomorphId).contains("port"))

        // Launch Root Quiz directly from Root Library (`ject`, scope = 4 words)
        appState.openRootLibrary(allomorphId: "ject")
        appState.launchRootQuizFromLibrary(allomorphId: "ject", scopeWordCount: 4, now: now)
        XCTAssertEqual(appState.destination, .quiz)
        XCTAssertTrue(appState.isRootQuizMode)
        XCTAssertEqual(appState.quizActiveRootAllomorphId, "ject")
        XCTAssertEqual(appState.quizActiveRootScopeMode, .allWords)
        XCTAssertEqual(appState.quizRoundCards.count, 4)
        XCTAssertEqual(appState.quizActiveRootCollectedCount, 2)
        XCTAssertEqual(appState.quizActiveRootAllWordsCount, 4)
        XCTAssertEqual(appState.activeCrossPageReturnEntry?.quizBackButtonLabel, "‹ 返回詞素庫：ject")

        // Switch scope toggle to `僅考單字庫`
        appState.switchRootQuizScopeMode(.collectedOnly, now: now)
        XCTAssertEqual(appState.quizActiveRootScopeMode, .collectedOnly)
        XCTAssertEqual(appState.quizRoundCards.count, 2)
        XCTAssertTrue(appState.quizRoundCards.allSatisfy { !$0.isUncollectedInRootQuiz })

        // Answer first collected card with `.good` -> immediately upgrades FSRS and deducts from Daily Quiz due count
        let firstLemma = try XCTUnwrap(appState.currentQuizCard?.lemma)
        let fb = try XCTUnwrap(appState.rateCurrentQuizCard(.good, now: now))
        XCTAssertEqual(fb.updatedEntry?.familiarity, .learning)
        XCTAssertEqual(appState.dueActiveQuizCount, 1, "Word answered in Root Quiz today must be excluded from daily due badge")
        XCTAssertNotEqual(appState.currentQuizCard?.lemma, firstLemma)

        // Verify `R` keyboard shortcut maps to `.speakWord`
        XCTAssertEqual(
            QuizKeyboardRouter.route(
                keyCode: 15,
                charactersIgnoringModifiers: "r",
                modifiers: [],
                stage: .card,
                isFlipped: false,
                hasCurrentCard: true
            ),
            .speakWord
        )

        // Render QuizView in Home & Root Quiz Card Front/Back cleanly across themes
        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            let host = NSHostingView(rootView: QuizView(appState: appState, referenceDate: now))
            host.frame = NSRect(x: 0, y: 0, width: 1080, height: 800)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)
        }
    }

    // MARK: - Phase 6-2 Acceptance Fixes (#141 Items 3, 4 & 6)

    func testFlippedQuizCardHidesHintToggleButtonAndDeduplicatesDictionaryExamples() throws {
        XCTAssertTrue(QuizView.showsHintToggleButton(isFlipped: false))
        XCTAssertFalse(QuizView.showsHintToggleButton(isFlipped: true))

        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let entry = VocabEntry(
            id: "reject#general",
            lemma: "reject",
            displayForm: "reject",
            isProperNoun: false,
            entryKind: .active,
            familiarity: .unknown,
            properNote: "",
            extendedSourceLemma: nil,
            createdAt: now,
            updatedAt: now
        )
        let ex1 = DictionaryExample(en: "They rejected the proposal.", zh: "他們拒絕了提案。")
        let ex2 = DictionaryExample(en: "The machine rejects damaged coins.", zh: "機器會退回受損硬幣。")
        let dictEntry = DictionaryEntry(
            lemma: "reject",
            ipa: "/rɪˈdʒekt/",
            primaryPos: "動",
            zhBrief: "拒絕",
            definitions: [],
            examples: [ex1, ex2],
            inflections: [],
            wordFreq: 4.5,
            relatedGroups: RelatedWordGroups(),
            source: .offlineReference
        )
        let card = QuizCardItem(
            entry: entry,
            dictionaryEntry: dictEntry,
            hintSentence: QuizHintSentence(
                sentence: ex1.en,
                sourceLabel: "離線詞典例句提示",
                isFromArticle: false,
                matchedSurfaceForms: ["reject"],
                translationZh: ex1.zh
            )
        )

        // When hint was NOT shown before flipping, back displays both examples
        XCTAssertEqual(QuizView.visibleBackExamples(card: card, isHintVisible: false).map(\.en), [ex1.en, ex2.en])
        // When dictionary hint WAS shown before flipping, back omits the duplicated sentence
        XCTAssertEqual(QuizView.visibleBackExamples(card: card, isHintVisible: true).map(\.en), [ex2.en])
    }

    func testSidebarBadgeMatchesQuizHomeDueCountEvenWithConfusablePairAndRootQuizDedup() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Seed 3 due active words including a confusable/related pair (`reject` & `eject` in sample_reference.sqlite)
        // so sibling dispersion makes nextRoundCount (2) smaller than total daily due (3).
        _ = try appState.service.setFamiliarity(lemma: "reject", familiarity: .unknown, now: now)
        _ = try appState.service.setFamiliarity(lemma: "eject", familiarity: .unknown, now: now)
        _ = try appState.service.setFamiliarity(lemma: "port", familiarity: .unknown, now: now)
        appState.refreshQuizSummary(now: now)

        XCTAssertEqual(appState.dueActiveQuizCount, appState.quizHomeSummary.totalDailyDueCount)
        XCTAssertEqual(appState.dueActiveQuizCount, 3)
        XCTAssertLessThan(appState.quizHomeSummary.nextRoundCount, appState.dueActiveQuizCount)

        let subtitleBefore = QuizView.dailyReviewSubtitle(
            summary: appState.quizHomeSummary,
            excludedByRootQuizCount: appState.rootQuizHomeSummary.dailyExcludedByRootQuizCount
        )
        XCTAssertEqual(subtitleBefore, "今日到期 3 題")

        // After answering `port` in Root Quiz today, BOTH sidebar badge and Quiz Home due count drop to 2 together.
        _ = try appState.service.recordRootQuizReview(
            lemma: "port",
            allomorphId: "port",
            isUncollected: false,
            rating: .again,
            now: now
        )
        appState.refreshQuizSummary(now: now)
        XCTAssertEqual(appState.dueActiveQuizCount, 2)
        XCTAssertEqual(appState.quizHomeSummary.totalDailyDueCount, 2)

        let subtitleAfter = QuizView.dailyReviewSubtitle(
            summary: appState.quizHomeSummary,
            excludedByRootQuizCount: appState.rootQuizHomeSummary.dailyExcludedByRootQuizCount
        )
        XCTAssertTrue(subtitleAfter.hasPrefix("今日到期 2 題"))
        XCTAssertTrue(subtitleAfter.contains("自動避開今日已在字根測驗考過之單字"))

        // When 0 active due but extended scope selected, subtitle remains non-zero & clear
        let extendedOnlySummary = QuizHomeSummary(
            dueActiveCount: 0,
            handedOffCramCount: 0,
            posFamilyAvailableCount: 2,
            relatedAvailableCount: 0,
            nextRoundCount: 2,
            earlyPracticeAvailableCount: 3
        )
        XCTAssertEqual(
            QuizView.dailyReviewSubtitle(summary: extendedOnlySummary, excludedByRootQuizCount: 0),
            "本輪可測 2 題"
        )
    }

    func testRootQuizFooterScopeCaptionIncludesDailyExcludedCount() throws {
        let appState = try makeAppState()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        // Unlock `ject`, collect `reject`, and mark `reject` as reviewed in Daily Quiz today
        _ = try appState.service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 3, now: now)
        _ = try appState.service.setFamiliarity(lemma: "reject", familiarity: .mastered, now: now)
        try appState.service.recordDailyQuizReviewLog(lemma: "reject", channel: .daily, now: now)

        appState.openRootLibrary(allomorphId: "ject")
        appState.launchRootQuizFromLibrary(allomorphId: "ject", scopeWordCount: 4, now: now)

        XCTAssertEqual(appState.quizActiveRootExcludedByDailyCount, 1)
        XCTAssertEqual(appState.quizActiveRootAllWordsCount, 3)

        // Verify caption with common + uncommon + excluded
        XCTAssertEqual(
            QuizView.rootQuizScopeCaption(
                fromLibrary: true,
                commonWordCount: 15,
                scopeWordLimit: 17,
                excludedByDailyCount: 1
            ),
            "已自動帶入字根庫目前瀏覽範圍（常用 15 + 較不常用 2 = 17 字）（已排除今日複習 1 字）"
        )
        XCTAssertEqual(
            QuizView.rootQuizScopeCaption(
                fromLibrary: true,
                commonWordCount: 15,
                scopeWordLimit: 15,
                excludedByDailyCount: 0
            ),
            "已自動帶入字根庫目前瀏覽範圍（常用 15 字）"
        )
        XCTAssertNil(
            QuizView.rootQuizScopeCaption(
                fromLibrary: false,
                commonWordCount: 15,
                scopeWordLimit: 15,
                excludedByDailyCount: 0
            )
        )
        XCTAssertEqual(
            QuizView.rootQuizScopeCaption(
                fromLibrary: false,
                commonWordCount: 15,
                scopeWordLimit: 15,
                excludedByDailyCount: 2
            ),
            "已排除今日複習 2 字"
        )
    }
}
