import AppKit
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore
import ReadingTestSupport

@MainActor
final class Phase72SidebarToastMigrationFlowTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_765_000_000)

    private func makeAppState() throws -> (AppState, ReadingService, URL) {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase72-toast-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let dbPath = tempDir.appendingPathComponent("user.sqlite").path
        let service = try ReadingService(userDBPath: dbPath)
        let appState = AppState(service: service)
        return (appState, service, tempDir)
    }

    private func extractFrontToast(
        from appState: AppState,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> (item: SidebarNoticeItem, badge: SidebarNoticeBadgeKind, title: String, description: String, action: SidebarNoticeAction?, seconds: TimeInterval?)? {
        guard let front = appState.sidebarNotices.items.first else {
            XCTFail("Expected a front sidebar notice", file: file, line: line)
            return nil
        }
        guard case .toast(let badge, let title, let desc, let action, let seconds) = front.payload else {
            XCTFail("Expected toast payload, got \(front.payload)", file: file, line: line)
            return nil
        }
        return (front, badge, title, desc, action, seconds)
    }

    func testAllSixCategoriesRouteToSidebarNoticesWithSemanticBadgesAndGradedDurations() throws {
        let (appState, service, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Category 1: Reader & Article Library -> font size applied (amber bell .info, 3s, no ×)
        _ = try service.importArticle(title: "Sample", rawBody: "Ephemeral moments matter.", now: baseNow)
        appState.reloadAll(now: baseNow)
        XCTAssertTrue(appState.openInArticleFontSizeAdjustment())
        appState.preferences.fontSize = .large
        appState.confirmInArticleFontSizeAdjustment()
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .info)
            XCTAssertEqual(n.badge.symbolName, "bell.fill")
            XCTAssertEqual(n.title, "文字大小已套用")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.short.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        // Category 2: Vocab & Tags -> batch import (.success, 5s, no ×), stage transition (.info, 5s, no ×), tag rename (.success, 3s, no ×)
        _ = appState.batchImportCramWords(rawText: "ephemeral\ntransient", tagName: "期中", now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .success)
            XCTAssertEqual(n.title, "批次加入完成")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        _ = appState.setVocabStatusStage(lemma: "ephemeral", stage: .unknown, now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .info)
            XCTAssertEqual(n.title, "已轉為主動單字")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        appState.renameTag(from: "期中", to: "期中考", now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .success)
            XCTAssertEqual(n.title, "標籤已更名")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.short.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        // Category 3: Morpheme Library -> locked root quiz warning (.warning, 5s, no ×)
        appState.launchRootQuizFromLibrary(allomorphId: "nonexistent_root", scopeWordCount: 10, now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .warning)
            XCTAssertEqual(n.title, "尚未解鎖測驗")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        // Category 4: Daily / Tag / Root Quiz -> rating (.success, 3s, no ×), rewind revise (.warning, 5s, no ×) & all-done (.success, 5s, no ×)
        _ = try service.collectActiveWord(lemma: "lucid", now: baseNow)
        _ = try service.collectActiveWord(lemma: "vivid", now: baseNow)
        appState.startQuiz(now: baseNow)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .success)
            XCTAssertEqual(n.title, "已評「會」")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.short.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        appState.goToPreviousQuizCard()
        _ = appState.rateCurrentQuizCard(.again, now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .warning)
            XCTAssertEqual(n.title, "已回滾並修正")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }
        appState.jumpToActiveQuizCard()
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)

        // Clear the remaining .again word, then starting daily quiz with 0 due emits "今日複習已完成" (5s)
        appState.startQuiz(now: baseNow)
        _ = appState.rateCurrentQuizCard(.good, now: baseNow)
        appState.startQuiz(now: baseNow)
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .success)
            XCTAssertEqual(n.title, "今日複習已完成")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        // Category 5: Independent Morpheme Quiz -> no due morphemes (.info amber bell, 5s, no ×) & expired progress (.warning, 5s, no ×)
        XCTAssertFalse(appState.startMorphemeQuiz(mode: .dueReview, scope: .all, now: baseNow))
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .info)
            XCTAssertEqual(n.title, "暫無到期詞素")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }

        XCTAssertFalse(appState.resumeMorphemeQuiz(now: baseNow))
        if let n = extractFrontToast(from: appState) {
            XCTAssertEqual(n.badge, .warning)
            XCTAssertEqual(n.title, "進度已過期")
            XCTAssertEqual(n.seconds, SidebarNoticeAutoDismissDuration.long.seconds)
            XCTAssertFalse(n.item.showsCloseButton)
        }
    }

    func testInvalidAPIKeyNoticeIsPersistentNavigatesToAISettingsPreservedUnderEphemeralAndClearsOnKeyUpdate() throws {
        let (appState, _, tempDir) = try makeAppState()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        appState.destination = .articles
        appState.selectedSettingsTab = .appearance

        // Category 6: Invalid API key -> persistent error notice with × and "前往設定" secondary CTA
        appState.notifyInvalidAIProvidersIfNeeded([.openai], degradedToOffline: true)
        guard let persistent = extractFrontToast(from: appState) else { return }
        XCTAssertEqual(persistent.item.id, AppState.invalidAPIKeyNoticeId)
        XCTAssertEqual(persistent.badge, .error)
        XCTAssertEqual(persistent.title, "API 金鑰無效")
        XCTAssertTrue(persistent.description.contains("OpenAI"))
        XCTAssertEqual(persistent.action?.title, "前往設定")
        XCTAssertTrue(persistent.item.showsCloseButton)
        XCTAssertFalse(persistent.item.isAutoDismissing)
        XCTAssertNil(persistent.seconds)

        // Ephemeral toast appears briefly in front without overwriting underlying persistent invalid-key card
        appState.showSidebarToast(
            badge: .info,
            title: "文字大小已套用",
            description: "已套用「大」文字大小，可直接繼續閱讀。",
            duration: .short
        )
        XCTAssertEqual(appState.sidebarNotices.items.count, 2)
        XCTAssertEqual(appState.sidebarNotices.items[0].id, SidebarNoticeQueue.ephemeralToastNoticeId)
        XCTAssertEqual(appState.sidebarNotices.items[1].id, AppState.invalidAPIKeyNoticeId)

        // When ephemeral toast dismisses, persistent invalid-key card returns to front intact
        appState.sidebarNotices.dismiss(id: SidebarNoticeQueue.ephemeralToastNoticeId)
        XCTAssertEqual(appState.sidebarNotices.items.map(\.id), [AppState.invalidAPIKeyNoticeId])

        // Clicking "前往設定" jumps directly to Settings -> AI Model tab
        appState.sidebarNotices.handleSecondaryAction(id: AppState.invalidAPIKeyNoticeId)
        XCTAssertEqual(appState.destination, .settings)
        XCTAssertEqual(appState.selectedSettingsTab, .ai)

        // Render RootShellView with persistent invalid API key card across all 3 themes
        for theme in AppTheme.allCases {
            appState.preferences.theme = theme
            let hosting = NSHostingView(rootView: RootShellView(appState: appState))
            hosting.frame = NSRect(x: 0, y: 0, width: 1120, height: 760)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
        }

        // Saving a fresh API key automatically clears the persistent invalid-key card
        appState.saveAPIKey("sk-fresh-key", for: .openai)
        XCTAssertNil(appState.sidebarNotices.items.first { $0.id == AppState.invalidAPIKeyNoticeId })

        // Multi-provider invalid key notice merges both names and refreshes when only one is fixed
        appState.notifyInvalidAIProvidersIfNeeded([.openai], degradedToOffline: false)
        appState.notifyInvalidAIProvidersIfNeeded([.google], degradedToOffline: true)
        if let merged = extractFrontToast(from: appState) {
            XCTAssertTrue(merged.description.contains("OpenAI"))
            XCTAssertTrue(merged.description.contains("Google"))
        }
        // Fixing OpenAI refreshes the persistent notice to mention only Google (no stale OpenAI mention)
        appState.saveAPIKey("sk-fixed-openai", for: .openai)
        if let refreshed = extractFrontToast(from: appState) {
            XCTAssertFalse(refreshed.description.contains("OpenAI"))
            XCTAssertTrue(refreshed.description.contains("Google"))
        }
        // Fixing Google clears the persistent notice completely
        appState.saveAPIKey("AIza-fixed-google", for: .google)
        XCTAssertNil(appState.sidebarNotices.items.first { $0.id == AppState.invalidAPIKeyNoticeId })
    }
}
