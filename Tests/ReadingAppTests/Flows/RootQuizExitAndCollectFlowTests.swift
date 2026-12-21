import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-2.5 (#139): 未收錄單字順手 3 階入庫取代當題評分、未考完退出二次確認彈窗與續考流程測試。
@MainActor
final class RootQuizExitAndCollectFlowTests: XCTestCase {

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
            domain: "RootQuizExitAndCollectFlowTests",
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

    func testQuickCollectReplacesRatingAndUnfinishedExitConfirmSavesAndResumesSession() throws {
        let appState = try makeAppState()
        let cal = utcCalendar
        let t2349 = makeUTCDate(year: 2026, month: 12, day: 21, hour: 23, minute: 49)

        // Unlock `ject` (4 words: all uncollected initially)
        _ = try appState.service.recordRootBrowseProgress(allomorphId: "ject", viewedIndex: 3, now: t2349)
        appState.openRootLibrary(allomorphId: "ject")
        appState.launchRootQuizFromLibrary(allomorphId: "ject", scopeWordCount: 4, now: t2349, calendar: cal)

        XCTAssertEqual(appState.quizRoundCards.count, 4)
        let firstCard = try XCTUnwrap(appState.currentQuizCard)
        XCTAssertTrue(firstCard.isUncollectedInRootQuiz)

        // Card 1: quick collect as `+ 不熟` -> collects with root origin, applies reviewExtendedInitial, advances in ONE step!
        appState.revealQuizAnswer()
        let quickFeedback = try XCTUnwrap(
            appState.collectAndRateUncollectedRootQuizCard(.learning, now: t2349, calendar: cal)
        )
        XCTAssertEqual(quickFeedback.updatedEntry?.familiarity, .learning)
        XCTAssertEqual(quickFeedback.updatedEntry?.originKind, .root)
        XCTAssertEqual(quickFeedback.updatedEntry?.originSourceLemma, "ject")
        XCTAssertEqual(appState.quizActiveIndex, 1, "Quick collect must advance past card in one action without double scoring")

        // Request exit while 3 cards remain -> MUST trigger confirmation modal, NOT exit silently
        appState.requestExitRootQuiz(now: t2349)
        XCTAssertTrue(appState.showRootQuizExitConfirmModal)
        XCTAssertEqual(appState.destination, .quiz)

        // Render exit confirm modal cleanly at 23:49
        let host = NSHostingView(rootView: QuizView(appState: appState, referenceDate: t2349))
        host.frame = NSRect(x: 0, y: 0, width: 1080, height: 800)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)

        // Confirm exit -> saves remaining 3 lemmas with 00:49 expiry & returns to Root Library
        let savedSession = try XCTUnwrap(appState.confirmExitRootQuizAndSaveProgress(now: t2349, calendar: cal))
        XCTAssertFalse(appState.showRootQuizExitConfirmModal)
        XCTAssertEqual(savedSession.answeredCount, 1)
        XCTAssertEqual(savedSession.remainingCount, 3)
        XCTAssertEqual(savedSession.expiresAt, makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 49))
        XCTAssertEqual(appState.destination, .rootLibrary, "Returning from Root Quiz launched from Root Library goes back to Root Library")

        // At 00:20, Quiz Home shows the saved unfinished session and can resume the 3 remaining cards!
        let t0020 = makeUTCDate(year: 2026, month: 12, day: 22, hour: 0, minute: 20)
        appState.refreshQuizSummary(now: t0020, calendar: cal)
        XCTAssertEqual(appState.rootQuizHomeSummary.inProgressSessions.count, 1)

        let resumed = appState.resumeRootQuizSession(allomorphId: "ject", now: t0020, calendar: cal)
        XCTAssertTrue(resumed)
        XCTAssertEqual(appState.quizRoundCards.count, 3)
        XCTAssertEqual(appState.rootQuizOverallAnsweredCount, 1)
        XCTAssertEqual(appState.rootQuizOverallTotalCount, 4)

        // Rewind & revise quick-collect must NOT advance quizActiveIndex or double-count, and requeued cards preserve root breakdown!
        _ = appState.collectAndRateUncollectedRootQuizCard(.unknown, now: t0020, calendar: cal)
        XCTAssertEqual(appState.quizActiveIndex, 1)
        XCTAssertEqual(appState.quizRoundCards.count, 4, "Quick `+ 不會` requeues the card at the end of the round")
        XCTAssertNotNil(appState.quizRoundCards.last?.wordRootBreakdown, "Requeued card must preserve wordRootBreakdown")

        appState.goToPreviousQuizCard()
        XCTAssertTrue(appState.isRevisingQuizCard)
        let countBeforeRevise = appState.quizTotalReviewed
        _ = appState.collectAndRateUncollectedRootQuizCard(.mastered, now: t0020, calendar: cal)
        XCTAssertEqual(appState.quizActiveIndex, 1, "Revising a rewound card must NOT skip the active unanswered card")
        XCTAssertEqual(appState.quizTotalReviewed, countBeforeRevise, "Revising must NOT double-count total reviewed")
        XCTAssertEqual(appState.quizRoundCards.count, 3, "Changing from `+ 不會` to `+ 已掌握` removes the requeued duplicate")
    }
}
