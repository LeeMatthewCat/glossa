import Foundation
import XCTest

/// Phase 7-3.2 (#168 / ADR-0016): 確保正式打包與開發沙盒腳本皆宣告繁體中文套件語系與 `zh-Hant.lproj`，
/// 讓 macOS 原生系統選單（編輯、視窗、隱藏／結束、全螢幕）自動以繁體中文呈現。
final class AppLocalizationPackagingTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // GuardsAndPerf
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testPackagingAndSandboxScriptsDeclareTraditionalChineseLocalization() throws {
        let scripts = [
            repoRoot.appendingPathComponent("scripts/package-mac-app.sh"),
            repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh")
        ]

        for scriptURL in scripts {
            let content = try String(contentsOf: scriptURL, encoding: .utf8)
            XCTAssertTrue(
                content.contains("<key>CFBundleDevelopmentRegion</key><string>zh_TW</string>"),
                "\(scriptURL.lastPathComponent) 必須於 Info.plist 宣告 CFBundleDevelopmentRegion = zh_TW"
            )
            XCTAssertTrue(
                content.contains("<key>CFBundleLocalizations</key>"),
                "\(scriptURL.lastPathComponent) 必須於 Info.plist 宣告 CFBundleLocalizations"
            )
            XCTAssertTrue(
                content.contains("<string>zh-Hant</string>"),
                "\(scriptURL.lastPathComponent) 必須於 CFBundleLocalizations 包含 zh-Hant"
            )
            XCTAssertTrue(
                content.contains("zh-Hant.lproj"),
                "\(scriptURL.lastPathComponent) 必須在套件 Resources 內建立 zh-Hant.lproj 語系資源目錄"
            )
        }
    }
}
