import Foundation
import XCTest
@testable import ReadingCore

/// Mechanically enforces core architecture invariants from ADR-0001, ADR-0002, ADR-0004, and ADR-0006.
final class ArchitectureGuardTests: XCTestCase {
    func testReadingCoreDoesNotImportUIFrameworks() throws {
        let repoRoot = try resolveRepoRoot()
        let coreDir = repoRoot.appendingPathComponent("Sources/ReadingCore", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: coreDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty, "Expected Swift source files in Sources/ReadingCore")

        let forbiddenImports = ["import SwiftUI", "import AppKit", "import UIKit", "import FluidAudio"]
        for file in files {
            let content = try String(contentsOf: file, encoding: .utf8)
            for line in content.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                for forbidden in forbiddenImports {
                    XCTAssertFalse(
                        trimmed == forbidden || trimmed.hasPrefix(forbidden + " "),
                        "\(file.lastPathComponent) must not contain '\(forbidden)' (ADR-0001 / ADR-0009: ReadingCore stays UI- and external-package-independent)"
                    )
                }
            }
        }
    }

    /// `ReadingApp` 中任何 `import FluidAudio` 皆須包裹在 `#if arch(arm64)` 內，確保 Intel Mac 編譯與降級不受影響（ADR-0009）。
    func testFluidAudioImportInReadingAppIsGuardedByArm64() throws {
        let repoRoot = try resolveRepoRoot()
        let appDir = repoRoot.appendingPathComponent("Sources/ReadingApp", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: appDir,
            includingPropertiesForKeys: nil
        ) else {
            XCTFail("Expected Sources/ReadingApp directory")
            return
        }

        for case let file as URL in enumerator where file.pathExtension == "swift" {
            let content = try String(contentsOf: file, encoding: .utf8)
            var arm64GuardStack: [Bool] = []
            for line in content.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#if ") {
                    arm64GuardStack.append(trimmed.contains("arch(arm64)"))
                } else if trimmed.hasPrefix("#else") || trimmed.hasPrefix("#elseif ") {
                    if !arm64GuardStack.isEmpty {
                        arm64GuardStack[arm64GuardStack.count - 1] = trimmed.contains("arch(arm64)")
                    }
                } else if trimmed.hasPrefix("#endif") {
                    _ = arm64GuardStack.popLast()
                } else if trimmed == "import FluidAudio" || trimmed.hasPrefix("import FluidAudio ") {
                    XCTAssertTrue(
                        arm64GuardStack.contains(true),
                        "\(file.lastPathComponent) must guard 'import FluidAudio' inside #if arch(arm64) (ADR-0009)"
                    )
                }
            }
        }
    }

    func testUserDatabaseSyncReadyTablesPreserveRequiredColumns() throws {
        // Initialize schema via UserDatabase on a temporary file so we inspect the exact schema it creates.
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("arch-guard-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        _ = try UserDatabase(path: tempURL.path)
        let inspector = try SQLiteDatabase(path: tempURL.path, readOnly: true)

        let syncReadyTables = [
            "articles",
            "sentence_translations",
            "contextual_word_senses",
            "article_proper_noun_detections",
            "article_phrase_cache",
            "article_coreference_cache",
            "vocab_entries",
            "vocab_relations",
            "vocab_tags",
            "vocab_entry_tags",
            "fallback_dictionary_cache",
            "example_translations",
            "root_browse_progress",
            "daily_quiz_review_log",
            "root_quiz_sessions",
            "morpheme_fsrs_states",
            "morpheme_recent_visits",
            "morpheme_quiz_sessions",
            "formal_quiz_sessions"
        ]
        let requiredSyncColumns = ["id", "updated_at", "deleted_at"]

        for table in syncReadyTables {
            let columns = Set(try inspector.query("PRAGMA table_info(\(table));").map { $0.text(1) })
            for required in requiredSyncColumns {
                XCTAssertTrue(
                    columns.contains(required),
                    "Table '\(table)' must keep sync column '\(required)' (ADR-0002)"
                )
            }
        }
    }

    func testOfflineRichRendererHasNoExternalCDNDependencies() throws {
        let repoRoot = try resolveRepoRoot()
        let webViewFile = repoRoot.appendingPathComponent("Sources/ReadingApp/Views/Reader/OfflineRichBlockWebView.swift")
        let content = try String(contentsOf: webViewFile, encoding: .utf8).lowercased()

        let forbiddenRemotePatterns = [
            "src=\"http://",
            "src=\"https://",
            "src='http://",
            "src='https://",
            "href=\"http://",
            "href=\"https://",
            "href='http://",
            "href='https://",
            "cdn.jsdelivr.net",
            "unpkg.com",
            "cdnjs.cloudflare.com"
        ]
        for pattern in forbiddenRemotePatterns {
            XCTAssertFalse(
                content.contains(pattern),
                "OfflineRichBlockWebView.swift must not reference external CDN/asset '\(pattern)' (ADR-0006)"
            )
        }

        let katexDir = repoRoot.appendingPathComponent("Sources/ReadingApp/Resources/WebRenderer/katex", isDirectory: true)
        let mermaidDir = repoRoot.appendingPathComponent("Sources/ReadingApp/Resources/WebRenderer/mermaid", isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: katexDir.path), "Bundled local KaTeX assets must exist (ADR-0006)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: mermaidDir.path), "Bundled local Mermaid assets must exist (ADR-0006)")
    }

    func testDictBuilderExcludesForbiddenSources() throws {
        let repoRoot = try resolveRepoRoot()
        let builderFile = repoRoot.appendingPathComponent("tools/dict-builder/build_dict.py")
        let content = try String(contentsOf: builderFile, encoding: .utf8).lowercased()

        let forbiddenSources = ["oxford3000", "oxford5000", "ecdict", "catvar"]
        for source in forbiddenSources {
            XCTAssertFalse(
                content.contains(source),
                "build_dict.py must not include forbidden/copyrighted source '\(source)' (ADR-0004)"
            )
        }
    }

    // MARK: - 測試目錄與機密防線（#73）

    /// 兩個測試套件的最外層不得直接放測試檔，且子資料夾僅限既有 7 個分層目錄（防止自創如 `AI/` 等非標準目錄）。
    func testNoTestFilesSitInSuiteRootOutsideLayerFolders() throws {
        let repoRoot = try resolveRepoRoot()
        let allowedLayers: Set<String> = [
            "Support", "Unit", "Integration", "Flows", "Concurrency", "EdgeCases", "GuardsAndPerf"
        ]
        let layersDisplay = "Support／Unit／Integration／Flows／Concurrency／EdgeCases／GuardsAndPerf"
        for suite in ["ReadingCoreTests", "ReadingAppTests"] {
            let suiteDir = repoRoot.appendingPathComponent("Tests/\(suite)", isDirectory: true)
            let entries = try FileManager.default.contentsOfDirectory(
                at: suiteDir,
                includingPropertiesForKeys: [.isDirectoryKey]
            )
            let stray = entries.filter { $0.pathExtension == "swift" }.map(\.lastPathComponent)
            XCTAssertTrue(
                stray.isEmpty,
                "Tests/\(suite) 最外層不可直接放測試檔：\(stray.joined(separator: ", "))。請移進分類資料夾（\(layersDisplay)）。"
            )
            let rogueDirs = entries.compactMap { url -> String? in
                let name = url.lastPathComponent
                guard !name.hasPrefix(".") else { return nil }
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                return (isDir && !allowedLayers.contains(name)) ? name : nil
            }
            XCTAssertTrue(
                rogueDirs.isEmpty,
                "Tests/\(suite) 僅允許標準分層目錄，請移除或歸併非標準子資料夾：\(rogueDirs.joined(separator: ", "))（允許：\(layersDisplay)）。"
            )
        }
    }

    /// 本地實測金鑰檔一定要被 `.gitignore` 擋住，避免真實 API 金鑰進入 Git。
    func testGitignoreExcludesLocalTestKeyFile() throws {
        let repoRoot = try resolveRepoRoot()
        let gitignore = try String(contentsOf: repoRoot.appendingPathComponent(".gitignore"), encoding: .utf8)
        let rules = gitignore.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        XCTAssertTrue(
            rules.contains(".env.test.local") || rules.contains("/.env.test.local"),
            ".gitignore 必須明確排除 .env.test.local，否則測試用真實 API 金鑰可能被 Git 追蹤。"
        )
    }

    // MARK: - AI 快取與金鑰隔離防線（ADR-0005、ADR-0008）

    /// 本機 SQLite 備份檔不得包含任何 API 金鑰或憑證欄位（ADR-0005）。
    func testUserDatabaseSchemaNeverStoresAPIKeysOrSecrets() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("arch-guard-secrets-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        _ = try UserDatabase(path: tempURL.path)
        let inspector = try SQLiteDatabase(path: tempURL.path, readOnly: true)
        let tables = try inspector
            .query("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%';")
            .map { $0.text(0) }
        XCTAssertFalse(tables.isEmpty)

        let forbiddenFragments = [
            "api_key", "apikey", "secret", "password", "credential",
            "access_token", "refresh_token", "auth_token"
        ]
        for table in tables {
            let columns = try inspector.query("PRAGMA table_info(\(table));").map { $0.text(1).lowercased() }
            for column in columns {
                for fragment in forbiddenFragments {
                    XCTAssertFalse(
                        column.contains(fragment),
                        "Table '\(table)' column '\(column)' must not store credentials (ADR-0005: keys live in Keychain only)"
                    )
                }
            }
        }
    }

    /// 三張 AI 快取表必須各自保留 `cache_version` 欄位，確保單項升級不重跑其餘 AI（ADR-0005）。
    func testAICacheTablesPreserveIndependentCacheVersionColumns() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("arch-guard-cache-ver-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        _ = try UserDatabase(path: tempURL.path)
        let inspector = try SQLiteDatabase(path: tempURL.path, readOnly: true)

        let aiCacheTables = [
            "article_proper_noun_detections",
            "article_phrase_cache",
            "article_coreference_cache"
        ]
        for table in aiCacheTables {
            let columns = Set(try inspector.query("PRAGMA table_info(\(table));").map { $0.text(1) })
            XCTAssertTrue(
                columns.contains("cache_version"),
                "AI cache table '\(table)' must preserve 'cache_version' column (ADR-0005)"
            )
        }
    }

    /// 指代釐清快取鍵必須精確綁定 `(article_id, focus_index, token_index)`，防止同句重複代名詞覆寫（ADR-0008）。
    func testCoreferenceCacheEnforcesCompositeUniqueKey() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("arch-guard-coref-key-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        _ = try UserDatabase(path: tempURL.path)
        let inspector = try SQLiteDatabase(path: tempURL.path, readOnly: true)

        let uniqueIndexes = try inspector.query("PRAGMA index_list(article_coreference_cache);")
            .filter { $0.int(2) == 1 } // unique == 1
            .map { $0.text(1) }

        let expectedKey = ["article_id", "focus_index", "token_index"]
        let hasCompositeKey = try uniqueIndexes.contains { indexName in
            let cols = try inspector.query("PRAGMA index_info('\(indexName)');").map { $0.text(2) }
            return cols == expectedKey
        }
        XCTAssertTrue(
            hasCompositeKey,
            "article_coreference_cache must enforce UNIQUE(article_id, focus_index, token_index) (ADR-0008)"
        )
    }

    private func resolveRepoRoot() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                return dir
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(domain: "ArchitectureGuardTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not locate Package.swift"])
    }
}
