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

        let forbiddenImports = ["import SwiftUI", "import AppKit", "import UIKit"]
        for file in files {
            let content = try String(contentsOf: file, encoding: .utf8)
            for line in content.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                for forbidden in forbiddenImports {
                    XCTAssertFalse(
                        trimmed == forbidden || trimmed.hasPrefix(forbidden + " "),
                        "\(file.lastPathComponent) must not contain '\(forbidden)' (ADR-0001: ReadingCore stays UI-independent)"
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
            "example_translations"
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
