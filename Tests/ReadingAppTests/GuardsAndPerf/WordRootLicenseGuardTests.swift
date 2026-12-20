import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 6-1.3 (#130): 驗證設定頁「說明與教學 → 授權鳴謝」與離線詞典 SQLite 已完整納入 `colingoldberg/morphemes`（MIT）。
@MainActor
final class WordRootLicenseGuardTests: XCTestCase {

    private func resolveRepoRoot() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                return dir
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(
            domain: "WordRootLicenseGuardTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Cannot locate repo root"]
        )
    }

    func testMorphemesMITLicenseIsPresentInSampleDBSettingsAndThirdPartyNotices() throws {
        let repoRoot = try resolveRepoRoot()
        let sampleDBPath = repoRoot.appendingPathComponent("data/sample_reference.sqlite").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleDBPath))

        // 1. Offline sample_reference.sqlite metadata.licenses includes colingoldberg/morphemes (MIT)
        let refDict = try ReferenceDictionary(path: sampleDBPath)
        let dbLicenses = refDict.licenses()
        let dbMorphemes = try XCTUnwrap(
            dbLicenses.first(where: { $0.name.lowercased().contains("colingoldberg/morphemes") }),
            "data/sample_reference.sqlite metadata.licenses 必須包含 colingoldberg/morphemes"
        )
        XCTAssertTrue(dbMorphemes.license.uppercased().contains("MIT"))
        XCTAssertEqual(dbMorphemes.url, "https://github.com/colingoldberg/morphemes")

        // 2. SettingsView.combinedLicenses preserves colingoldberg/morphemes both with DB licenses and fallback
        let combinedFromDB = SettingsView.combinedLicenses(dictionaryLicenses: dbLicenses)
        XCTAssertTrue(
            combinedFromDB.contains(where: { $0.name.lowercased().contains("colingoldberg/morphemes") && $0.license.uppercased().contains("MIT") }),
            "設定頁授權鳴謝（讀自資料庫）必須包含 colingoldberg/morphemes (MIT)"
        )

        let combinedFallback = SettingsView.combinedLicenses(dictionaryLicenses: [])
        XCTAssertTrue(
            combinedFallback.contains(where: { $0.name.lowercased().contains("colingoldberg/morphemes") && $0.license.uppercased().contains("MIT") }),
            "設定頁授權鳴謝（fallback 清單）也必須包含 colingoldberg/morphemes (MIT)"
        )

        // 3. THIRD-PARTY-NOTICES.md lists colingoldberg/morphemes (MIT)
        let noticesMDPath = repoRoot.appendingPathComponent("THIRD-PARTY-NOTICES.md")
        let noticesContent = try String(contentsOf: noticesMDPath, encoding: .utf8)
        XCTAssertTrue(noticesContent.contains("colingoldberg/morphemes"))
        XCTAssertTrue(noticesContent.contains("https://github.com/colingoldberg/morphemes"))
    }
}
