import Foundation
import XCTest
@testable import ReadingCore

/// Mechanically enforces core architecture invariants from ADR-0001 and ADR-0002.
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
