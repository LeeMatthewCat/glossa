import AppKit
import Foundation
import XCTest

final class AppIconPackagingTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // GuardsAndPerf
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testLayeredIconBundleStructureAndSingleSourceAssets() throws {
        let sourceDir = repoRoot.appendingPathComponent("Resources/AppIconSource", isDirectory: true)
        let iconBundle = repoRoot.appendingPathComponent("Resources/AppIcon.icon", isDirectory: true)
        let iconJSONURL = iconBundle.appendingPathComponent("icon.json")
        let assetsDir = iconBundle.appendingPathComponent("Assets", isDirectory: true)

        XCTAssertTrue(FileManager.default.fileExists(atPath: iconJSONURL.path), "缺少 Resources/AppIcon.icon/icon.json")

        let data = try Data(contentsOf: iconJSONURL)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        // 驗證支援平台涵蓋 macOS（支援 "shared" 或明確列舉 ["macOS"]）
        let platforms = try XCTUnwrap(root["supported-platforms"] as? [String: Any])
        let squaresSupportsMacOS: Bool
        if let shared = platforms["squares"] as? String {
            squaresSupportsMacOS = (shared == "shared")
        } else if let list = platforms["squares"] as? [String] {
            squaresSupportsMacOS = list.contains("macOS")
        } else {
            squaresSupportsMacOS = false
        }
        XCTAssertTrue(squaresSupportsMacOS, "supported-platforms.squares 必須涵蓋 macOS")

        // 驗證底板同時定義預設與深色外觀
        let fills = try XCTUnwrap(root["fill-specializations"] as? [[String: Any]])
        XCTAssertTrue(fills.contains { $0["appearance"] == nil }, "缺少預設淺色底板定義")
        XCTAssertTrue(fills.contains { ($0["appearance"] as? String) == "dark" }, "缺少深色底板定義")

        // 驗證群組數量符合 Apple Icon Composer 上限（<= 4）且所有圖層檔案皆同步自單一來源
        let groups = try XCTUnwrap(root["groups"] as? [[String: Any]])
        XCTAssertGreaterThan(groups.count, 0)
        XCTAssertLessThanOrEqual(groups.count, 4, "Apple Icon Composer 最多支援 4 個群組")

        var referencedAssets = Set<String>()
        for group in groups {
            let layers = try XCTUnwrap(group["layers"] as? [[String: Any]])
            for layer in layers {
                let imageName = try XCTUnwrap(layer["image-name"] as? String)
                referencedAssets.insert(imageName)

                let bundleAssetURL = assetsDir.appendingPathComponent(imageName)
                let sourceAssetURL = sourceDir.appendingPathComponent(imageName)
                XCTAssertTrue(FileManager.default.fileExists(atPath: bundleAssetURL.path), "缺少分層資源：\(imageName)")
                XCTAssertTrue(FileManager.default.fileExists(atPath: sourceAssetURL.path), "缺少單一來源圖稿：\(imageName)")

                let svgContent = try String(contentsOf: bundleAssetURL, encoding: .utf8)
                XCTAssertFalse(svgContent.contains("<text"), "SVG 圖層不可依賴系統字型 <text> 標籤：\(imageName)")
            }
        }
        XCTAssertGreaterThanOrEqual(referencedAssets.count, 8)
    }

    func testMacOS15FlatIcnsUnpacksToAllTenStandardResolutions() throws {
        let icnsURL = repoRoot.appendingPathComponent("Resources/AppIcon.icns")
        XCTAssertTrue(FileManager.default.fileExists(atPath: icnsURL.path), "缺少 Resources/AppIcon.icns")

        // 驗證 16px/32px 使用相容 Finder HFS+ 代理圖示的 is32+s8mk / il32+l8mk，排除在 macOS 26 易花屏的 icp4/icp5/ic04/ic05
        let icnsData = try Data(contentsOf: icnsURL)
        var chunkTags = Set<String>()
        var offset = 8
        while offset + 8 <= icnsData.count {
            let tag = String(data: icnsData[offset..<(offset + 4)], encoding: .isoLatin1) ?? ""
            let length = Int(icnsData[(offset + 4)..<(offset + 8)].withUnsafeBytes {
                $0.loadUnaligned(as: UInt32.self).bigEndian
            })
            chunkTags.insert(tag)
            guard length >= 8 else { break }
            offset += length
        }
        XCTAssertTrue(
            Set(["is32", "s8mk", "il32", "l8mk"]).isSubset(of: chunkTags),
            "AppIcon.icns 須包含相容 macOS Finder 16/32px 代理圖示的 is32/s8mk/il32/l8mk（實際：\(chunkTags.sorted())）"
        )
        XCTAssertTrue(
            chunkTags.isDisjoint(with: ["icp4", "icp5", "ic04", "ic05"]),
            "AppIcon.icns 不應包含在 macOS 26 易造成 DMG 標題列花屏的 icp4/icp5/ic04/ic05（實際：\(chunkTags.sorted())）"
        )

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("icon-test-\(UUID().uuidString)", isDirectory: true)
        let iconsetDir = tempDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        process.arguments = ["-c", "iconset", icnsURL.path, "-o", iconsetDir.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "iconutil 無法正確解開 Resources/AppIcon.icns")

        let expectedSizes: [String: Int] = [
            "icon_16x16.png": 16,
            "icon_16x16@2x.png": 32,
            "icon_32x32.png": 32,
            "icon_32x32@2x.png": 64,
            "icon_128x128.png": 128,
            "icon_128x128@2x.png": 256,
            "icon_256x256.png": 256,
            "icon_256x256@2x.png": 512,
            "icon_512x512.png": 512,
            "icon_512x512@2x.png": 1024
        ]

        for (filename, expectedPx) in expectedSizes {
            let pngURL = iconsetDir.appendingPathComponent(filename)
            XCTAssertTrue(FileManager.default.fileExists(atPath: pngURL.path), "缺少尺寸：\(filename)")
            let pngData = try Data(contentsOf: pngURL)
            let rep = try XCTUnwrap(NSBitmapImageRep(data: pngData), "無法解碼 PNG：\(filename)")
            XCTAssertEqual(rep.pixelsWide, expectedPx, "\(filename) 寬度不符")
            XCTAssertEqual(rep.pixelsHigh, expectedPx, "\(filename) 高度不符")
        }
    }

    func testDualTrackPackagingScriptsAndAnnotationsExist() throws {
        let packageScriptURL = repoRoot.appendingPathComponent("scripts/package-mac-app.sh")
        let sandboxScriptURL = repoRoot.appendingPathComponent("scripts/run-dev-sandbox.sh")
        let compileScriptURL = repoRoot.appendingPathComponent("scripts/compile-app-icon-car.sh")
        let syncScriptURL = repoRoot.appendingPathComponent("scripts/sync-app-icons.swift")

        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: packageScriptURL.path))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: sandboxScriptURL.path))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: compileScriptURL.path))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: syncScriptURL.path))

        for scriptURL in [packageScriptURL, sandboxScriptURL] {
            let script = try String(contentsOf: scriptURL, encoding: .utf8)
            XCTAssertTrue(script.contains("CFBundleIconFile"), "\(scriptURL.lastPathComponent) 必須保留 macOS 15 用的 CFBundleIconFile")
            XCTAssertTrue(script.contains("CFBundleIconName"), "\(scriptURL.lastPathComponent) 必須支援 macOS 26+ 用的 CFBundleIconName")
            XCTAssertTrue(script.contains("Assets.car"), "\(scriptURL.lastPathComponent) 必須在 Assets.car 存在時帶入套件")
        }
    }
}
