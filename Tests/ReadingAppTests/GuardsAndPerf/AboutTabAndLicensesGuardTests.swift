import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

@MainActor
final class AboutTabAndLicensesGuardTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // GuardsAndPerf
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testSettingsTabsIncludeAboutAsSixthTab() {
        XCTAssertEqual(SettingsTab.allCases.map(\.displayTitle), [
            "外觀與閱讀",
            "朗讀與測驗",
            "AI 模型",
            "資料與備份",
            "說明與教學",
            "關於"
        ])
        XCTAssertEqual(SettingsTab.allCases.last, .about)
    }

    func testAboutOpenSourceCatalogHasExactNineteenItemsWithGlossaFirstAndAlignedWithThirdPartyNotices() throws {
        let sections = AboutLicenseCatalog.sections(dictionaryLicenses: [])
        XCTAssertEqual(sections.count, 5)
        XCTAssertEqual(sections.map(\.items.count), [1, 1, 5, 8, 4])

        let allItems = sections.flatMap(\.items)
        XCTAssertEqual(allItems.count, 19, "「關於 → 開源授權」必須完整列出全部 19 項，不可省略或合併")

        // 第 1 項必須為 Glossa 本專案
        let first = try XCTUnwrap(allItems.first)
        XCTAssertEqual(first.name, "Glossa")
        XCTAssertEqual(first.license, "GNU GPL v3")
        XCTAssertEqual(first.url, "https://github.com/LeeMatthewCat/glossa")
        XCTAssertTrue((first.note ?? "").contains("LeeMatthewCat"))

        // 第 2 項必須為 Sparkle 2
        let sparkle = allItems[1]
        XCTAssertTrue(sparkle.name.contains("Sparkle"))
        XCTAssertTrue(sparkle.license.contains("MIT"))
        XCTAssertEqual(sparkle.url, "https://github.com/sparkle-project/Sparkle")

        // 每一項皆須有授權名稱與合法來源連結
        for item in allItems {
            XCTAssertFalse(item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(item.license.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            let urlString = try XCTUnwrap(item.url, "項目缺少來源連結：\(item.name)")
            let parsedURL = try XCTUnwrap(URL(string: urlString), "項目來源連結格式無效：\(item.name) -> \(urlString)")
            XCTAssertTrue(parsedURL.scheme == "https", "來源連結應使用 https：\(urlString)")
        }

        // 逐項驗證與 THIRD-PARTY-NOTICES.md 對齊
        let noticesPath = repoRoot.appendingPathComponent("THIRD-PARTY-NOTICES.md")
        let noticesContent = try String(contentsOf: noticesPath, encoding: .utf8)
        let requiredNoticeTokens = [
            "GNU General Public License v3.0",
            "Sparkle",
            "https://github.com/sparkle-project/Sparkle",
            "FluidAudio",
            "NemoTextProcessing",
            "Kokoro-82M",
            "FastClusterWrapper",
            "LuxTtsG2pResources",
            "Kaikki.org (English Wiktionary)",
            "Kaikki.org (Chinese Wiktionary",
            "Open English Wordnet",
            "Chinese Open Wordnet",
            "colingoldberg/morphemes",
            "lemminflect",
            "wordfreq",
            "OpenCC",
            "KaTeX",
            "Mermaid",
            "FSRS (FSRS-6)",
            "FxTwitter"
        ]
        for token in requiredNoticeTokens {
            XCTAssertTrue(
                noticesContent.contains(token),
                "THIRD-PARTY-NOTICES.md 缺少對應項目：\(token)"
            )
        }
    }

    func testAboutTabRendersAcrossPaperLightAndDarkThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(userDB: userDB, referenceDictionary: nil)
        let appState = AppState(service: service, speechService: FakeAboutSpeechSynthesizer())
        appState.selectedSettingsTab = .about

        for theme in [AppTheme.paper, AppTheme.light, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            let hosting = NSHostingView(
                rootView: SettingsView(appState: appState)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
            hosting.frame = NSRect(origin: .zero, size: NSSize(width: 960, height: 800))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
            XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        }
    }
}

@MainActor
private final class FakeAboutSpeechSynthesizer: SpeechSynthesizing {
    var isSpeaking: Bool = false
    var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    func speak(_ text: String) {}
    func toggleSpeak(_ text: String) {}
    func stop() {}
}
