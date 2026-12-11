import Foundation
import XCTest
@testable import ReadingCore

/// 資料庫異常還原與極端文章輸入防呆測試（#77 類別 3）。
final class DatabaseAndArticleEdgeCaseTests: XCTestCase {
    private struct SeededWorkspace {
        let dir: URL
        let dbURL: URL
        let service: ReadingService
        let articleId: String
        let expectedArticleTitle: String
        let expectedTranslation: String
    }

    /// 建立真實磁碟 SQLite（WAL 模式）並寫入文章、進度、翻譯、主動單字、片語、專有名詞與詞條標籤。
    private func makeSeededDiskWorkspace() throws -> SeededWorkspace {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("edge-db-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbURL = dir.appendingPathComponent("user.sqlite")
        let refDict = try TestFixtureBuilder.makeSampleReferenceDictionary()
        let userDB = try UserDatabase(path: dbURL.path)
        let service = ReadingService(userDB: userDB, referenceDictionary: refDict)

        let article = try service.importArticle(
            title: "Original Intact Article",
            rawBody: "Models adapt rapidly to new contexts. Engineers verify backups carefully."
        )
        _ = try service.updateFocus(articleId: article.id, focusIndex: 2)
        _ = try service.saveTranslation(
            articleId: article.id,
            focusIndex: 1,
            translatedZh: "模型能快速適應新情境。"
        )
        _ = try service.collectActiveWord(lemma: "adapt")
        _ = try service.collectActiveWord(lemma: "give up", displayForm: "give up")
        _ = try service.markAsProperNoun(lemma: "transformer", displayForm: "Transformer", note: "原始筆記")
        _ = try service.addTag("期中考", toLemma: "adapt")

        return SeededWorkspace(
            dir: dir,
            dbURL: dbURL,
            service: service,
            articleId: article.id,
            expectedArticleTitle: "Original Intact Article",
            expectedTranslation: "模型能快速適應新情境。"
        )
    }

    private func assertLiveDataCompletelyIntact(in ws: SeededWorkspace, file: StaticString = #filePath, line: UInt = #line) throws {
        let articles = try ws.service.listArticles()
        XCTAssertEqual(articles.count, 1, "文章庫數量必須維持原狀", file: file, line: line)
        XCTAssertEqual(articles.first?.id, ws.articleId, file: file, line: line)
        XCTAssertEqual(articles.first?.title, ws.expectedArticleTitle, file: file, line: line)
        XCTAssertEqual(articles.first?.lastFocusIndex, 2, file: file, line: line)

        let translation = try ws.service.cachedTranslation(articleId: ws.articleId, focusIndex: 1)
        XCTAssertEqual(translation?.translatedZh, ws.expectedTranslation, file: file, line: line)

        let counts = try ws.service.vocabCounts()
        XCTAssertEqual(counts.unknown, 2, "主動單字（含片語）數量必須維持原狀", file: file, line: line)
        XCTAssertEqual(counts.properNoun, 1, "專有名詞數量必須維持原狀", file: file, line: line)

        let properDetail = try ws.service.vocabDetail(lemma: "transformer", isProperNoun: true)
        XCTAssertEqual(properDetail.entry?.properNote, "原始筆記", file: file, line: line)

        let tags = try ws.service.tags(forLemma: "adapt")
        XCTAssertEqual(tags, ["期中考"], "詞條標籤必須維持原狀", file: file, line: line)
    }

    private func assertInvalidBackupRejected(_ action: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try action(), file: file, line: line) { error in
            guard case ReadingCoreError.invalidBackupFile = error else {
                XCTFail("預期拋出 ReadingCoreError.invalidBackupFile，實際為：\(error)", file: file, line: line)
                return
            }
        }
    }

    func testRestoreRejectsNonSQLiteGarbageZeroByteAndMissingFilesPreservingLiveData() throws {
        let ws = try makeSeededDiskWorkspace()
        defer { try? FileManager.default.removeItem(at: ws.dir) }

        // 1. 純文字亂碼檔
        let textGarbageURL = ws.dir.appendingPathComponent("not-a-db.sqlite")
        try Data("this is definitely not a sqlite database file!".utf8).write(to: textGarbageURL)
        assertInvalidBackupRejected { try ws.service.importBackup(from: textGarbageURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 2. 隨機二進位亂碼檔
        let binaryGarbageURL = ws.dir.appendingPathComponent("binary-garbage.sqlite")
        let garbageBytes = Data((0..<4096).map { UInt8(($0 &* 73 &+ 19) & 0xFF) })
        try garbageBytes.write(to: binaryGarbageURL)
        assertInvalidBackupRejected { try ws.service.importBackup(from: binaryGarbageURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 3. 0 bytes 空檔
        let emptyFileURL = ws.dir.appendingPathComponent("empty.sqlite")
        try Data().write(to: emptyFileURL)
        assertInvalidBackupRejected { try ws.service.importBackup(from: emptyFileURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 4. 不存在的路徑
        let missingURL = ws.dir.appendingPathComponent("does-not-exist.sqlite")
        assertInvalidBackupRejected { try ws.service.importBackup(from: missingURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 確認被拒絕後原資料庫仍可正常寫入
        _ = try ws.service.collectActiveWord(lemma: "reshape")
        XCTAssertEqual(try ws.service.vocabCounts().unknown, 3)
    }

    func testRestoreRejectsTruncatedAndCorruptedBackupFilesPreservingLiveData() throws {
        let ws = try makeSeededDiskWorkspace()
        defer { try? FileManager.default.removeItem(at: ws.dir) }

        // 先匯出一份真實有效的備份檔，再刻意截斷與破壞
        let validBackupURL = ws.dir.appendingPathComponent("valid-backup.sqlite")
        try ws.service.exportBackup(to: validBackupURL)
        let fullData = try Data(contentsOf: validBackupURL)
        XCTAssertGreaterThan(fullData.count, 4096)

        // 1. 只留標頭 100 bytes 的截斷備份
        let headerOnlyURL = ws.dir.appendingPathComponent("truncated-header.sqlite")
        try fullData.prefix(100).write(to: headerOnlyURL)
        assertInvalidBackupRejected { try ws.service.importBackup(from: headerOnlyURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 2. 截斷一半的損壞備份
        let halfTruncatedURL = ws.dir.appendingPathComponent("truncated-half.sqlite")
        try fullData.prefix(fullData.count / 2).write(to: halfTruncatedURL)
        assertInvalidBackupRejected { try ws.service.importBackup(from: halfTruncatedURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 3. 檔案中段 B-tree 位元組被破壞的備份
        var corruptedData = fullData
        let corruptStart = min(corruptedData.count - 512, 4096)
        for offset in corruptStart..<min(corruptedData.count, corruptStart + 256) {
            corruptedData[offset] ^= 0xFF
        }
        let corruptedURL = ws.dir.appendingPathComponent("corrupted-mid.sqlite")
        try corruptedData.write(to: corruptedURL)
        assertInvalidBackupRejected { try ws.service.importBackup(from: corruptedURL) }
        try assertLiveDataCompletelyIntact(in: ws)
    }

    func testRestoreRejectsLegacySQLiteMissingRequiredTablesPreservingLiveData() throws {
        let ws = try makeSeededDiskWorkspace()
        defer { try? FileManager.default.removeItem(at: ws.dir) }

        // 1. 合法但完全空表的 SQLite 檔
        let noTablesURL = ws.dir.appendingPathComponent("no-tables.sqlite")
        do {
            let db = try SQLiteDatabase(path: noTablesURL.path, readOnly: false)
            try db.execute("CREATE TABLE dummy (id TEXT); DROP TABLE dummy;")
        }
        assertInvalidBackupRejected { try ws.service.importBackup(from: noTablesURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 2. 只有 articles、缺少 vocab_entries 的舊備份
        let missingVocabURL = ws.dir.appendingPathComponent("missing-vocab.sqlite")
        do {
            let db = try SQLiteDatabase(path: missingVocabURL.path, readOnly: false)
            try db.execute("CREATE TABLE articles (id TEXT PRIMARY KEY, title TEXT NOT NULL);")
        }
        assertInvalidBackupRejected { try ws.service.importBackup(from: missingVocabURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 3. 只有 vocab_entries、缺少 articles 的舊備份
        let missingArticlesURL = ws.dir.appendingPathComponent("missing-articles.sqlite")
        do {
            let db = try SQLiteDatabase(path: missingArticlesURL.path, readOnly: false)
            try db.execute("CREATE TABLE vocab_entries (id TEXT PRIMARY KEY, lemma TEXT NOT NULL);")
        }
        assertInvalidBackupRejected { try ws.service.importBackup(from: missingArticlesURL) }
        try assertLiveDataCompletelyIntact(in: ws)
    }

    func testRestoreWithIncompatibleTableColumnsShouldNotDestroyLiveDatabase() throws {
        let ws = try makeSeededDiskWorkspace()
        defer { try? FileManager.default.removeItem(at: ws.dir) }

        // 建立一個「表名吻合但缺少必要欄位」的異常 SQLite 檔
        let badSchemaURL = ws.dir.appendingPathComponent("bad-columns.sqlite")
        do {
            let db = try SQLiteDatabase(path: badSchemaURL.path, readOnly: false)
            try db.execute("CREATE TABLE articles (id TEXT PRIMARY KEY);")
            try db.execute("CREATE TABLE vocab_entries (id TEXT PRIMARY KEY);")
        }

        assertInvalidBackupRejected { try ws.service.importBackup(from: badSchemaURL) }
        try assertLiveDataCompletelyIntact(in: ws)

        // 即使備份檔偽造最新 user_version，缺少必要欄位仍應在暫存驗證階段被擋下且不傷及正式庫
        let spoofedVersionURL = ws.dir.appendingPathComponent("bad-columns-v4.sqlite")
        do {
            let db = try SQLiteDatabase(path: spoofedVersionURL.path, readOnly: false)
            try db.execute("CREATE TABLE articles (id TEXT PRIMARY KEY);")
            try db.execute("CREATE TABLE vocab_entries (id TEXT PRIMARY KEY);")
            try db.execute("PRAGMA user_version = 4;")
        }
        assertInvalidBackupRejected { try ws.service.importBackup(from: spoofedVersionURL) }
        try assertLiveDataCompletelyIntact(in: ws)
    }

    func testRestoreValidBackupSwitchesDataAndUpdatesPreferences() throws {
        let ws = try makeSeededDiskWorkspace()
        defer { try? FileManager.default.removeItem(at: ws.dir) }

        var prefs = try ws.service.getPreferences()
        prefs.showExtendedHighlights = false
        try ws.service.savePreferences(prefs)

        let backupURL = ws.dir.appendingPathComponent("good-backup.sqlite")
        try ws.service.exportBackup(to: backupURL)

        // 變更正式庫資料與偏好，再以合法備份還原
        _ = try ws.service.importArticle(title: "Temporary Extra", rawBody: "Extra sentence.")
        _ = try ws.service.collectActiveWord(lemma: "ephemeral")
        prefs.showExtendedHighlights = true
        try ws.service.savePreferences(prefs)
        XCTAssertEqual(try ws.service.listArticles().count, 2)
        XCTAssertEqual(try ws.service.vocabCounts().unknown, 3)

        try ws.service.importBackup(from: backupURL)
        try assertLiveDataCompletelyIntact(in: ws)
        XCTAssertFalse(try ws.service.getPreferences().showExtendedHighlights)
    }

    func testExtremeWhitespaceInputsAreRejectedAndProduceEmptySplits() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()
        let blankInputs = [
            "",
            " ",
            "     \t\t   ",
            "\n\n\r\n\r\n",
            "\u{3000}\u{00A0} \t\n"
        ]

        for raw in blankInputs {
            XCTAssertTrue(ArticleSplitter.splitArticle(rawBody: raw).isEmpty)
            XCTAssertEqual(ArticleSplitter.countSentences(rawBody: raw), 0)
            XCTAssertEqual(service.countSentences(rawBody: raw), 0)

            XCTAssertThrowsError(try service.importArticle(title: nil, rawBody: raw)) { error in
                guard case ReadingCoreError.invalidInput = error else {
                    XCTFail("極端空白輸入應拋出 invalidInput，實際為：\(error)")
                    return
                }
            }
        }
        XCTAssertTrue(try service.listArticles().isEmpty)
    }

    func testUltraLongSingleLineWithoutPunctuationImportsSplitsAndTokenizesStably() throws {
        let service = try TestFixtureBuilder.makeInMemoryService()

        // 1. 4,000 個單字、完全沒有句號／問號／驚嘆號的單行超長文章
        let wordCount = 4_000
        let longWords = (0..<wordCount).map { "word\($0)" }
        let ultraLongLine = longWords.joined(separator: " ")

        let paragraphs = ArticleSplitter.splitArticle(rawBody: ultraLongLine)
        XCTAssertEqual(paragraphs.count, 1)
        XCTAssertEqual(paragraphs[0].count, 1)
        XCTAssertEqual(paragraphs[0][0], ultraLongLine)

        let autoTitle = ArticleSplitter.extractTitle(from: ultraLongLine, paragraphs: paragraphs)
        XCTAssertLessThanOrEqual(autoTitle.count, 81)
        XCTAssertTrue(autoTitle.hasSuffix("…"))

        let preview = ArticleSplitter.makePreview(rawBody: ultraLongLine, paragraphs: paragraphs)
        XCTAssertLessThanOrEqual(preview.count, 161)
        XCTAssertTrue(preview.hasSuffix("…"))

        let article = try service.importArticle(title: nil, rawBody: ultraLongLine)
        XCTAssertEqual(article.sentenceCount, 1)
        XCTAssertEqual(article.focusUnits.count, 2) // title + 1 sentence

        let reloaded = try XCTUnwrap(try service.getArticle(id: article.id))
        XCTAssertEqual(reloaded.sentenceCount, 1)
        XCTAssertEqual(reloaded.focusUnits[1].text.count, ultraLongLine.count)

        let tokens = service.tokenize(unit: reloaded.focusUnits[1])
        let wordTokens = tokens.filter(\.isWord)
        XCTAssertEqual(wordTokens.count, wordCount)

        // 越界 focusIndex 應安全夾在合法區間內
        let clampedLow = try service.updateFocus(articleId: article.id, focusIndex: -99)
        XCTAssertEqual(clampedLow.lastFocusIndex, 0)
        let clampedHigh = try service.updateFocus(articleId: article.id, focusIndex: 9999)
        XCTAssertEqual(clampedHigh.lastFocusIndex, 1)

        // 2. 5,000 字元完全無空白、無標點的單一連續長字串
        let unspacedBlob = String(repeating: "a", count: 5_000)
        let blobArticle = try service.importArticle(title: nil, rawBody: unspacedBlob)
        XCTAssertEqual(blobArticle.sentenceCount, 1)
        XCTAssertTrue(blobArticle.title.hasSuffix("…"))
        XCTAssertLessThanOrEqual(blobArticle.title.count, 81)
        let blobWordTokens = service.tokenize(unit: blobArticle.focusUnits[1]).filter(\.isWord)
        XCTAssertEqual(blobWordTokens.count, 1)
        XCTAssertEqual(blobWordTokens.first?.text.count, 5_000)
    }
}
