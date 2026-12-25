import AppKit
import Foundation
import XCTest

/// Phase 7-3.1 (#169 / ADR-0015): 驗證 `.dmg` 暖紙聚焦句背景繪製器與全自動封裝腳本。
/// 測試不依賴網路、不操作桌面 Finder，僅驗證腳本規格與 1x/2x Retina 背景圖產出。
final class DmgPackagingGuardTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // GuardsAndPerf
            .deletingLastPathComponent() // ReadingAppTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testDmgScriptsAreExecutableAndEncodeADR0015Geometry() throws {
        let packageDmgURL = repoRoot.appendingPathComponent("scripts/package-dmg.sh")
        let rendererURL = repoRoot.appendingPathComponent("scripts/render-dmg-background.swift")

        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: packageDmgURL.path), "scripts/package-dmg.sh 必須具備可執行權限")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: rendererURL.path), "scripts/render-dmg-background.swift 必須具備可執行權限")

        let script = try String(contentsOf: packageDmgURL, encoding: .utf8)
        XCTAssertTrue(script.contains("read-version.sh"), "package-dmg.sh 必須透過 scripts/read-version.sh 讀取版本號")
        XCTAssertTrue(script.contains("ICON_SIZE=96"), "package-dmg.sh 必須鎖定 96pt 圖示尺寸（ADR-0015）")
        XCTAssertTrue(script.contains("APP_ICON_X=129"), "Glossa.app X 座標須與 Elyx 定案對齊（129）")
        XCTAssertTrue(script.contains("APPS_ICON_X=451"), "Applications X 座標須與 Elyx 定案對齊（451）")
        XCTAssertTrue(script.contains("APP_ICON_Y=254") && script.contains("APPS_ICON_Y=254"), "雙圖示 Y 座標須對齊弧線中線（254）")
        XCTAssertTrue(script.contains("WIN_WIDTH=580") && script.contains("WIN_HEIGHT=386"), "Finder 視窗尺寸必須鎖定為 580 × 386 pt（ADR-0015）")
        XCTAssertTrue(script.contains(".VolumeIcon.icns"), "package-dmg.sh 必須設定磁碟映像自訂圖示")
        XCTAssertTrue(script.contains("-format UDZO"), "package-dmg.sh 必須產出唯讀壓縮 UDZO .dmg")
        XCTAssertTrue(script.contains("\"ShowPathbar\""), "package-dmg.sh 必須於 .DS_Store 鎖定關閉 Finder 路徑列")
        XCTAssertTrue(script.contains("patch_ds_store"), "package-dmg.sh 必須修補 .DS_Store 將隱藏檔座標移出可視區")
        XCTAssertTrue(script.contains(".fseventsd"), "package-dmg.sh 必須將 .fseventsd 納入隱藏檔座標保護")
        XCTAssertTrue(script.contains("is32") && script.contains("icp4"), "package-dmg.sh 必須守門 .VolumeIcon.icns 避免花屏格式")

        let renderer = try String(contentsOf: rendererURL, encoding: .utf8)
        let assetsDir = repoRoot.appendingPathComponent(".scratch/phase7-3-dmg-installer/assets", isDirectory: true)
        for svgName in ["icon-translate.svg", "icon-speaker.svg", "arrow-coref-refined.svg", "dashed-underline-pink.svg"] {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: assetsDir.appendingPathComponent(svgName).path),
                "缺少 Elyx DMG 向量素材：\(svgName)"
            )
            XCTAssertTrue(
                renderer.contains(svgName),
                "render-dmg-background.swift 必須直接讀取 Elyx SVG 素材：\(svgName)"
            )
        }
    }

    func testDmgBackgroundRendererOutputsRetina2xPNGAndHiDPITiff() throws {
        let rendererURL = repoRoot.appendingPathComponent("scripts/render-dmg-background.swift")
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glossa-dmg-bg-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let png2xURL = tempDir.appendingPathComponent("bg@2x.png")
        let tiffURL = tempDir.appendingPathComponent("background.tiff")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["swift", rendererURL.path, "--png-2x", png2xURL.path, "--tiff", tiffURL.path]
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        XCTAssertEqual(proc.terminationStatus, 0, "背景繪製器執行失敗：\(stderr)")

        // 驗證 2x PNG 像素尺寸為 1160 × 708（580 × 354 pt @ 2x）
        let pngData = try Data(contentsOf: png2xURL)
        let pngRep = try XCTUnwrap(NSBitmapImageRep(data: pngData), "無法解碼 2x PNG")
        XCTAssertEqual(pngRep.pixelsWide, 1160)
        XCTAssertEqual(pngRep.pixelsHigh, 708)

        // 驗證 PNG 內嵌 sRGB 色彩描述檔，且左上角背景像素為暖紙白 #FAF7F0 (250, 247, 240)。
        // 注意：AppKit 的 colorAt(x:y:) 會將 sRGB 像素標記為舊版 NSCalibratedRGBColorSpace，
        // 再呼叫 usingColorSpace(.sRGB) 會重複套用 gamma 轉換造成偏移，故直接驗證 colorSpace 並讀取原始像素值。
        XCTAssertEqual(pngRep.colorSpace, .sRGB, "2x PNG 必須內嵌 sRGB 色彩空間")
        var pixel: [Int] = [0, 0, 0, 0]
        pngRep.getPixel(&pixel, atX: 10, y: 10)
        XCTAssertEqual(Double(pixel[0]), 250.0, accuracy: 2.0)
        XCTAssertEqual(Double(pixel[1]), 247.0, accuracy: 2.0)
        XCTAssertEqual(Double(pixel[2]), 240.0, accuracy: 2.0)

        // 驗證由 Elyx SVG 直接載入的指代釐清弧線區域確實有繪製非背景像素
        var arrowNonPaperPixels = 0
        for y in 490..<540 {
            for x in 445..<715 {
                pngRep.getPixel(&pixel, atX: x, y: y)
                if abs(pixel[0] - 250) > 20 || abs(pixel[1] - 247) > 20 || abs(pixel[2] - 240) > 20 {
                    arrowNonPaperPixels += 1
                }
            }
        }
        XCTAssertGreaterThan(arrowNonPaperPixels, 200, "指代釐清弧線 SVG 應在中央區域清晰繪製")

        // 驗證多解析度 HiDPI TIFF 同時包含 1x 與 2x 且邏輯點尺寸皆為 580 × 354 pt
        let tiffImage = try XCTUnwrap(NSImage(contentsOf: tiffURL), "無法載入 HiDPI TIFF")
        XCTAssertEqual(tiffImage.size.width, 580.0, accuracy: 0.5)
        XCTAssertEqual(tiffImage.size.height, 354.0, accuracy: 0.5)
        let reps = tiffImage.representations
        XCTAssertEqual(reps.count, 2, "HiDPI TIFF 應包含 1x 與 2x 兩組解析度")
        let widths = Set(reps.map(\.pixelsWide))
        let heights = Set(reps.map(\.pixelsHigh))
        XCTAssertEqual(widths, Set([580, 1160]))
        XCTAssertEqual(heights, Set([354, 708]))
        for rep in reps {
            XCTAssertEqual(rep.size.width, 580.0, accuracy: 0.5)
            XCTAssertEqual(rep.size.height, 354.0, accuracy: 0.5)
        }
    }
}
