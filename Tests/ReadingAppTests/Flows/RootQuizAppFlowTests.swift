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
        XCTAssertEqual(appState.activeCrossPageReturnEntry?.quizBackButtonLabel, "‹ 返回字根庫：ject")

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
}
