import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Issue #221: 側邊欄開關統一收斂至各頁標題旁（移除品牌列按鈕與舊浮動按鈕，保留詞素測驗免干擾模式）。
@MainActor
final class SidebarToggleUnificationFlowTests: XCTestCase {

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func resolveSampleReferenceDBPath() throws -> String {
        let candidate = repoRoot().appendingPathComponent("data/sample_reference.sqlite")
        guard FileManager.default.fileExists(atPath: candidate.path) else {
            throw NSError(
                domain: "SidebarToggleUnificationFlowTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Cannot locate data/sample_reference.sqlite"]
            )
        }
        return candidate.path
    }

    private func makeAppState() throws -> AppState {
        let refPath = try resolveSampleReferenceDBPath()
        let service = ReadingService(
            userDB: try UserDatabase(path: ":memory:"),
            referenceDictionary: try ReferenceDictionary(path: refPath)
        )
        return AppState(service: service)
    }

    private func readSource(_ relativePath: String) throws -> String {
        try String(
            contentsOfFile: repoRoot().appendingPathComponent(relativePath).path,
            encoding: .utf8
        )
    }

    private func assertRendersCleanly<V: View>(
        _ view: V,
        size: NSSize = NSSize(width: 1120, height: 760),
        message: String
    ) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0, message)
        XCTAssertGreaterThan(host.fittingSize.height, 0, message)
    }

    // MARK: - 1. Source-Level Unification Contract

    func testRootShellRemovesBrandToggleAndFloatingRestoreAndAllSixPagesUseSharedButton() throws {
        let rootShell = try readSource("Sources/ReadingApp/Views/RootShellView.swift")
        XCTAssertFalse(rootShell.contains("sidebar.left"), "RootShellView must not render sidebar.left in brand row or floating overlay")
        XCTAssertFalse(rootShell.contains("floatingSidebarRestoreButton"))
        XCTAssertFalse(rootShell.contains("showFloatingSidebarRestore"))
        XCTAssertTrue(rootShell.contains("collapsedSidebarUpdateIndicator"), "Collapsed update indicator must remain intact")
        XCTAssertTrue(rootShell.contains("shouldHideSidebarForFocus"), "Distraction-free guard must remain intact")

        let pagesRequiringToggle = [
            "Sources/ReadingApp/Views/Library/ArticleLibraryView.swift",
            "Sources/ReadingApp/Views/Reader/FocusedReaderView.swift",
            "Sources/ReadingApp/Views/Vocab/VocabLibraryView+MasterList.swift",
            "Sources/ReadingApp/Views/RootLibrary/MorphemeHubHomeView.swift",
            "Sources/ReadingApp/Views/RootLibrary/MorphemeRootAtlasView.swift",
            "Sources/ReadingApp/Views/RootLibrary/RootHomeOverviewView.swift",
            "Sources/ReadingApp/Views/RootLibrary/RootWordCardBrowseView.swift",
            "Sources/ReadingApp/Views/RootLibrary/MorphemeAffixDetailView.swift",
            "Sources/ReadingApp/Views/Quiz/QuizView.swift",
            "Sources/ReadingApp/Views/Settings/SettingsView.swift"
        ]
        for path in pagesRequiringToggle {
            let source = try readSource(path)
            XCTAssertTrue(
                source.contains("SidebarToggleButton(appState: appState)"),
                "\(path) must render the shared SidebarToggleButton"
            )
            XCTAssertFalse(
                source.contains("sidebarCollapsed ? s.pt("),
                "\(path) must not retain legacy sidebarCollapsed left-offset workaround"
            )
            XCTAssertFalse(
                source.contains("sidebar.left"),
                "\(path) must delegate sidebar.left rendering to SidebarToggleButton"
            )
        }

        let quizSource = try readSource("Sources/ReadingApp/Views/Quiz/QuizView.swift")
        let toggleCount = quizSource.components(separatedBy: "SidebarToggleButton(appState: appState)").count - 1
        XCTAssertEqual(toggleCount, 4, "QuizView must place SidebarToggleButton in home, card, checkpoint, and done stages")

        let rootWordCardSource = try readSource("Sources/ReadingApp/Views/RootLibrary/RootWordCardBrowseView.swift")
        let browseToggleCount = rootWordCardSource.components(separatedBy: "SidebarToggleButton(appState: appState)").count - 1
        XCTAssertEqual(browseToggleCount, 2, "RootWordCardBrowseView must place SidebarToggleButton in both wide and narrow topProgressBar layouts")

        let morphemeQuizSource = try readSource("Sources/ReadingApp/Views/Quiz/MorphemeQuizView.swift")
        XCTAssertFalse(
            morphemeQuizSource.contains("SidebarToggleButton"),
            "Distraction-free MorphemeQuizView must not expose sidebar toggle"
        )
    }

    // MARK: - 2. Live Render Across All 6 Pages, Sub-Routes, Quiz Stages, Themes & Collapse States

    func testAllMainPagesAndSubRoutesRenderAcrossExpandedCollapsedAndThreeThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let appState = try makeAppState()
        let pastDue = Date(timeIntervalSince1970: 1_700_000_000)

        // Render Article Library empty state first
        appState.destination = .articles
        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            for collapsed in [false, true] {
                appState.sidebarCollapsed = collapsed
                assertRendersCleanly(
                    RootShellView(appState: appState).preferredColorScheme(appState.palette.colorScheme),
                    message: "Articles empty state should render in \(theme), collapsed=\(collapsed)"
                )
            }
        }

        // Seed article + active vocab words for list/reader/vocab/quiz coverage
        let article = try appState.service.importArticle(
            title: "Unified Chrome",
            rawBody: "We reject brittle assumptions. Understanding takes patient practice."
        )
        _ = try appState.service.setFamiliarity(lemma: "reject", familiarity: .unknown, origin: .article(articleId: article.id, focusIndex: 1), now: pastDue)
        _ = try appState.service.setFamiliarity(lemma: "project", familiarity: .learning, origin: .manual, now: pastDue)
        appState.reloadAll(now: pastDue)

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            for collapsed in [false, true] {
                appState.sidebarCollapsed = collapsed

                // 1. Articles (non-empty) & 2. Reader
                appState.destination = .articles
                assertRendersCleanly(RootShellView(appState: appState), message: "Articles list \(theme) \(collapsed)")
                appState.destination = .reader(articleId: article.id)
                assertRendersCleanly(RootShellView(appState: appState), message: "Reader \(theme) \(collapsed)")

                // 3. Vocab
                appState.destination = .vocab
                assertRendersCleanly(RootShellView(appState: appState), message: "Vocab \(theme) \(collapsed)")

                // 4. Morpheme Library (all subroutes: hub, rootAtlas, prefixAtlas, suffixAtlas, rootDetail home & cardBrowse, affixDetail)
                appState.destination = .rootLibrary
                appState.openMorphemeHub()
                assertRendersCleanly(RootShellView(appState: appState), message: "Morpheme hub \(theme) \(collapsed)")
                appState.openRootAtlas()
                assertRendersCleanly(RootShellView(appState: appState), message: "Root atlas \(theme) \(collapsed)")
                appState.openAffixAtlas(.prefix)
                assertRendersCleanly(RootShellView(appState: appState), message: "Prefix atlas \(theme) \(collapsed)")
                appState.openAffixAtlas(.suffix)
                assertRendersCleanly(RootShellView(appState: appState), message: "Suffix atlas \(theme) \(collapsed)")
                appState.openRootLibrary(allomorphId: "ject")
                assertRendersCleanly(RootShellView(appState: appState), message: "Root detail home \(theme) \(collapsed)")
                appState.openRootCardBrowse(at: 0)
                assertRendersCleanly(RootShellView(appState: appState), message: "Root detail card browse wide \(theme) \(collapsed)")
                assertRendersCleanly(RootShellView(appState: appState), size: NSSize(width: 680, height: 640), message: "Root detail card browse narrow \(theme) \(collapsed)")
                appState.openAffixDetail(affixId: "pre_re")
                assertRendersCleanly(RootShellView(appState: appState), message: "Affix detail \(theme) \(collapsed)")

                // 5. Quiz (4 stages: home, card, checkpoint, done)
                appState.destination = .quiz
                appState.returnToQuizHome(now: pastDue)
                assertRendersCleanly(RootShellView(appState: appState), message: "Quiz home \(theme) \(collapsed)")
                appState.startQuiz(now: pastDue)
                assertRendersCleanly(RootShellView(appState: appState), message: "Quiz card \(theme) \(collapsed)")
                appState.quizStage = .checkpoint
                assertRendersCleanly(RootShellView(appState: appState), message: "Quiz checkpoint \(theme) \(collapsed)")
                appState.quizStage = .done
                assertRendersCleanly(RootShellView(appState: appState), message: "Quiz done \(theme) \(collapsed)")

                // 6. Settings
                appState.destination = .settings
                assertRendersCleanly(RootShellView(appState: appState), message: "Settings \(theme) \(collapsed)")
            }
        }
    }

    // MARK: - 3. Distraction-Free Morpheme Quiz Keeps Sidebar & Toggle Hidden

    func testDistractionFreeMorphemeQuizHidesSidebarAndToggle() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let appState = try makeAppState()
        appState.destination = .quiz
        appState.sidebarCollapsed = false

        XCTAssertFalse(
            RootShellView.shouldHideSidebarForFocus(
                destination: appState.destination,
                isMorphemeQuizActive: appState.isMorphemeQuizActive
            )
        )

        let started = appState.startMorphemeQuiz(
            mode: .highFreqNew,
            scope: .all,
            launchedFromMorphemeLibrary: false
        )
        XCTAssertTrue(started)
        XCTAssertTrue(appState.isMorphemeQuizActive)
        XCTAssertTrue(
            RootShellView.shouldHideSidebarForFocus(
                destination: appState.destination,
                isMorphemeQuizActive: appState.isMorphemeQuizActive
            )
        )
        assertRendersCleanly(
            RootShellView(appState: appState).preferredColorScheme(appState.palette.colorScheme),
            message: "Distraction-free MorphemeQuizView should render cleanly without sidebar or toggle"
        )
    }
}
