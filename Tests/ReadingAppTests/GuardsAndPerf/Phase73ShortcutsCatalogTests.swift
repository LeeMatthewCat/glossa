import AppKit
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

/// Phase 7-3.4 (#171 / ADR-0016): 驗證「設定 → 說明與教學 → 鍵盤快捷鍵參考」
/// 完整收錄 Phase 7-3 新增之所有 macOS 選單列快捷鍵，且文案與選單列命名一致。
@MainActor
final class Phase73ShortcutsCatalogTests: XCTestCase {

    func testShortcutsCatalogIncludesAllPhase73MenuBarShortcutsWithConsistentCopy() throws {
        let items = SettingsView.shortcuts
        let allKeys = Set(items.flatMap(\.keys))

        let requiredKeys = ["⌘,", "⌘N", "⌘\\", "⌘1", "⌘2", "⌘3", "⌘4", "⌘+", "⌘-", "⌘0"]
        for key in requiredKeys {
            XCTAssertTrue(
                allKeys.contains(key),
                "「設定 → 說明與教學 → 鍵盤快捷鍵參考」缺少 Phase 7-3 快捷鍵：\(key)"
            )
        }

        // 驗證各項文案與頂部選單列命名一致
        func description(for key: String) -> String? {
            items.first(where: { $0.keys.contains(key) })?.description
        }

        XCTAssertTrue(description(for: "⌘,")?.contains("設定") == true)
        XCTAssertTrue(description(for: "⌘N")?.contains("匯入文章") == true)
        XCTAssertTrue(description(for: "⌘\\")?.contains("側邊欄") == true)

        let navDescription = try XCTUnwrap(description(for: "⌘1"))
        for tabName in ["文章庫", "單字庫", "詞素庫", "測驗"] {
            XCTAssertTrue(navDescription.contains(tabName), "切換四大主頁文案應包含「\(tabName)」")
        }
        XCTAssertEqual(description(for: "⌘2"), navDescription)
        XCTAssertEqual(description(for: "⌘3"), navDescription)
        XCTAssertEqual(description(for: "⌘4"), navDescription)

        let zoomDescription = try XCTUnwrap(description(for: "⌘+"))
        for label in ["放大介面", "縮小介面", "實際大小"] {
            XCTAssertTrue(zoomDescription.contains(label), "介面縮放文案應包含「\(label)」")
        }
        XCTAssertEqual(description(for: "⌘-"), zoomDescription)
        XCTAssertEqual(description(for: "⌘0"), zoomDescription)
    }

    func testHelpAndGuideSettingsTabRendersWithUpdatedShortcutsAcrossAllThemes() throws {
        let userDB = try UserDatabase(path: ":memory:")
        let service = ReadingService(userDB: userDB, referenceDictionary: nil)
        let appState = AppState(
            service: service,
            updateController: AppUpdateController(
                driver: NoOpUpdateDriver(),
                settingsStore: InMemoryUpdateSettingsStore(),
                periodicScheduler: { _, _ in {} }
            )
        )
        appState.destination = .settings
        appState.selectedSettingsTab = .helpAndGuide

        for theme in AppTheme.allCases {
            appState.updatePreferences { $0.theme = theme }
            let hosting = NSHostingView(rootView: SettingsView(appState: appState))
            hosting.frame = NSRect(origin: .zero, size: NSSize(width: 960, height: 760))
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
            XCTAssertGreaterThan(hosting.fittingSize.height, 0)
        }
    }
}
