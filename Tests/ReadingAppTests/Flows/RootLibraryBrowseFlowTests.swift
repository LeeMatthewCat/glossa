import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-2.2 (#136): 字根庫側邊欄分頁、字根主頁（含續看橫幅與同源變體切換）、
/// 滿版大字卡瀏覽、行內詞素點擊詳情抽屜、`R` 鍵朗讀與三主題渲染測試。
@MainActor
final class RootLibraryBrowseFlowTests: XCTestCase {

    private final class FakeRootSpeechSynthesizer: SpeechSynthesizing {
        var isSpeaking: Bool = false
        var currentText: String? = nil
        var speechRate: SpeechRate = .standard
        var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil
        var spokenTexts: [String] = []

        func speak(_ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            spokenTexts.append(trimmed)
            currentText = trimmed
            isSpeaking = true
            onSpeakingStateChanged?(true)
        }

        func toggleSpeak(_ text: String) {
            if isSpeaking && currentText == text {
                stop()
            } else {
                speak(text)
            }
        }

        func stop() {
            isSpeaking = false
            currentText = nil
            onSpeakingStateChanged?(false)
        }
    }

    // MARK: - Helpers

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
            domain: "RootLibraryBrowseFlowTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
        )
    }

    private func makeAppState() throws -> (AppState, FakeRootSpeechSynthesizer) {
        let refPath = try resolveSampleReferenceDBPath()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        let speech = FakeRootSpeechSynthesizer()
        let appState = AppState(service: service, speechService: speech)
        return (appState, speech)
    }

    // MARK: - 1. Root Home, Resume Banner, Variant Switching & Card Unlock Progression

    func testRootHomeResumeVariantSwitchingAndFullCardProgression() throws {
        let (appState, _) = try makeAppState()
        XCTAssertGreaterThan(appState.rootLibraryTotalCount, 0)

        // Open Root Library on `ject` (4 common words in sample_reference.sqlite)
        appState.openRootLibrary(allomorphId: "ject")
        XCTAssertEqual(appState.destination, .rootLibrary)
        XCTAssertEqual(appState.selectedRootAllomorphId, "ject")
        XCTAssertEqual(appState.rootLibraryMode, .home)

        let initialDetail = try XCTUnwrap(appState.rootDetailSnapshot)
        XCTAssertEqual(initialDetail.summary.progressStatus, .notStarted)
        XCTAssertFalse(initialDetail.summary.isQuizUnlocked)
        XCTAssertEqual(Set(initialDetail.familyAllomorphs.map(\.allomorphId)), Set(["ject", "jac", "jet"]))

        // Enter card browse at #1, then advance to #2 (2 / 4 -> inProgress)
        appState.openRootCardBrowse(at: 0)
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: 0))
        appState.goToNextRootCard()
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: 1))

        // Return to Root Home -> should show in-progress state (2 / 4, nextResumeIndex = 2 -> #3)
        appState.returnToRootHome()
        XCTAssertEqual(appState.rootLibraryMode, .home)
        let midDetail = try XCTUnwrap(appState.rootDetailSnapshot)
        XCTAssertEqual(midDetail.summary.progressStatus, .inProgress)
        XCTAssertEqual(midDetail.summary.viewedCount, 2)
        XCTAssertEqual(midDetail.summary.nextResumeIndex, 2)
        XCTAssertFalse(midDetail.summary.isQuizUnlocked)

        // Resume from banner -> lands directly at index 2 (#3), then advance to #4 -> unlocks quiz!
        appState.resumeRootCardBrowse()
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: 2))
        appState.goToNextRootCard()
        XCTAssertEqual(appState.rootLibraryMode, .cardBrowse(index: 3))
        let unlockedDetail = try XCTUnwrap(appState.rootDetailSnapshot)
        XCTAssertTrue(unlockedDetail.summary.isQuizUnlocked)
        XCTAssertEqual(unlockedDetail.summary.quizScopeWordCount, 4)

        // Switch cognate variant to `jac` -> switches root cleanly back to Root Home for `jac`
        appState.selectRootAllomorph("jac", resetToHome: true)
        XCTAssertEqual(appState.selectedRootAllomorphId, "jac")
        XCTAssertEqual(appState.rootLibraryMode, .home)
        XCTAssertEqual(appState.rootDetailSnapshot?.allomorph.surfaceForm, "jac")
        XCTAssertEqual(appState.rootDetailSnapshot?.words.map(\.lemma), ["adjacent"])
    }

    // MARK: - 2. Inline Morpheme Detail Drawer, Familiarity Grading & R-Key Speech

    func testCardMorphemeDrawerToggleFamiliarityUpdateAndKeyboardRouter() throws {
        let (appState, speech) = try makeAppState()
        appState.openRootLibrary(allomorphId: "ject")
        let detail = try XCTUnwrap(appState.rootDetailSnapshot)
        let rejectIndex = try XCTUnwrap(detail.words.firstIndex(where: { $0.lemma == "reject" }))

        appState.openRootCardBrowse(at: rejectIndex)
        let current = try XCTUnwrap(appState.currentRootCardWord)
        XCTAssertEqual(current.lemma, "reject")

        // Click prefix `re-` segment -> opens inline affix detail drawer
        let reSegment = try XCTUnwrap(current.breakdown?.segments.first(where: { $0.kind == .prefix }))
        appState.selectRootCardMorpheme(reSegment)
        XCTAssertEqual(appState.rootCardMorphemeSelection, .affix(affixId: reSegment.morphemeId, surface: reSegment.surface))
        XCTAssertNotNil(appState.rootCardAffixDetail)
        XCTAssertNil(appState.rootCardRootCognateGroup)

        // Clicking `re-` again collapses the drawer
        appState.selectRootCardMorpheme(reSegment)
        XCTAssertEqual(appState.rootCardMorphemeSelection, .none)
        XCTAssertNil(appState.rootCardAffixDetail)

        // Click root `ject` segment -> opens root cognate drawer
        let jectSegment = try XCTUnwrap(current.breakdown?.segments.first(where: { $0.kind == .root }))
        appState.selectRootCardMorpheme(jectSegment)
        XCTAssertNotNil(appState.rootCardRootCognateGroup)
        XCTAssertNil(appState.rootCardAffixDetail)

        // Collapse explicitly
        appState.collapseRootCardMorphemeDetail()
        XCTAssertEqual(appState.rootCardMorphemeSelection, .none)

        // 3-way familiarity grading updates vocab library and root stats immediately
        let saved = try XCTUnwrap(appState.setRootCardFamiliarity(.learning))
        XCTAssertEqual(saved.lemma, "reject")
        XCTAssertEqual(saved.familiarity, .learning)
        XCTAssertEqual(appState.rootDetailSnapshot?.summary.savedWordCount, 1)
        XCTAssertEqual(appState.rootDetailSnapshot?.summary.learningWordCount, 1)

        // Keyboard router: `R` speaks, arrows navigate, blocked when text input focused
        XCTAssertEqual(
            RootLibraryKeyboardRouter.route(keyCode: 15, charactersIgnoringModifiers: "r", modifiers: [], isCardBrowse: true, isTextInputFocused: false),
            .speakCurrentWord
        )
        XCTAssertEqual(
            RootLibraryKeyboardRouter.route(keyCode: 15, charactersIgnoringModifiers: "r", modifiers: [], isCardBrowse: true, isTextInputFocused: true),
            .passthrough
        )
        XCTAssertEqual(
            RootLibraryKeyboardRouter.route(keyCode: 123, charactersIgnoringModifiers: nil, modifiers: [], isCardBrowse: true, isTextInputFocused: false),
            .previousCard
        )
        XCTAssertEqual(
            RootLibraryKeyboardRouter.route(keyCode: 124, charactersIgnoringModifiers: nil, modifiers: [], isCardBrowse: true, isTextInputFocused: false),
            .nextCard
        )

        appState.speakCurrentRootCardWord()
        XCTAssertEqual(speech.spokenTexts.last, "reject")
    }

    // MARK: - 3. Multi-Theme Render Smoke (Home, Resume, Card Browse, Morpheme Detail)

    func testRootLibraryViewsRenderCleanlyAcrossAllThemesAndStates() throws {
        let (appState, _) = try makeAppState()
        appState.openRootLibrary(allomorphId: "ject")

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }

            // 1. Root Home
            appState.returnToRootHome()
            let homeHost = NSHostingView(rootView: RootShellView(appState: appState))
            homeHost.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
            homeHost.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(homeHost.fittingSize.width, 0)

            // 2. Resume state (1 / 4)
            appState.openRootCardBrowse(at: 0)
            appState.returnToRootHome()
            homeHost.layoutSubtreeIfNeeded()

            // 3. Card Browse + Expanded Morpheme Detail
            appState.openRootCardBrowse(at: 0)
            if let seg = appState.currentRootCardWord?.breakdown?.segments.first {
                appState.selectRootCardMorpheme(seg)
            }
            homeHost.layoutSubtreeIfNeeded()
        }
    }
}
