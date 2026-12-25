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

    func testPackagingAndSandboxScriptsShareTraditionalChineseLocalizationAndInstallHelpers() throws {
        let commonURL = repoRoot.appendingPathComponent("scripts/app-bundle-common.sh")
        XCTAssertTrue(FileManager.default.fileExists(atPath: commonURL.path), "缺少共用打包輔助腳本 scripts/app-bundle-common.sh")

        let common = try String(contentsOf: commonURL, encoding: .utf8)
        XCTAssertTrue(
            common.contains("<key>CFBundleDevelopmentRegion</key><string>zh_TW</string>"),
            "app-bundle-common.sh 必須宣告 CFBundleDevelopmentRegion = zh_TW"
        )
        XCTAssertTrue(
            common.contains("<key>CFBundleLocalizations</key>"),
            "app-bundle-common.sh 必須宣告 CFBundleLocalizations"
        )
        XCTAssertTrue(
            common.contains("<string>zh-Hant</string>"),
            "app-bundle-common.sh 必須包含 zh-Hant"
        )
        XCTAssertTrue(
            common.contains("zh-Hant.lproj"),
            "app-bundle-common.sh 必須建立 zh-Hant.lproj 語系資源目錄"
        )
        XCTAssertTrue(common.contains("write_zh_hant_lproj()"))
        XCTAssertTrue(common.contains("zh_hant_info_plist_fragment()"))
        XCTAssertTrue(common.contains("stop_running_app_bundle()"))
        XCTAssertTrue(common.contains("install_and_relaunch_app_bundle()"))

        let scripts = [
            repoRoot.appendingPathComponent("scripts/package-mac-app.sh"),
            repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh")
        ]

        for scriptURL in scripts {
            let content = try String(contentsOf: scriptURL, encoding: .utf8)
            XCTAssertTrue(
                content.contains("app-bundle-common.sh"),
                "\(scriptURL.lastPathComponent) 必須引用共用腳本 app-bundle-common.sh"
            )
            XCTAssertTrue(
                content.contains("write_zh_hant_lproj"),
                "\(scriptURL.lastPathComponent) 必須呼叫共用函式 write_zh_hant_lproj"
            )
            XCTAssertTrue(
                content.contains("zh_hant_info_plist_fragment"),
                "\(scriptURL.lastPathComponent) 必須呼叫共用函式 zh_hant_info_plist_fragment"
            )
            XCTAssertTrue(
                content.contains("install_and_relaunch_app_bundle"),
                "\(scriptURL.lastPathComponent) 必須呼叫共用函式 install_and_relaunch_app_bundle"
            )
            XCTAssertTrue(
                content.contains("<key>NSHighResolutionCapable</key><true/>"),
                "\(scriptURL.lastPathComponent) 必須使用布林值 <true/> 宣告 NSHighResolutionCapable"
            )
        }
    }
}
