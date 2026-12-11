import Foundation
import XCTest
@testable import ReadingCore

private final class EdgeCaseImageWebFetcher: WebContentFetching, @unchecked Sendable {
    var responses: [String: Result<WebFetchResponse, Error>] = [:]

    func fetch(url: URL) async throws -> WebFetchResponse {
        if let result = responses[url.absoluteString] {
            return try result.get()
        }
        throw WebImportError.httpStatus(404)
    }
}

/// 文章圖片快取壞資料、路徑淨化與刪除殘留防呆測試（#77 類別 2）。
final class ArticleImageCacheEdgeCaseTests: XCTestCase {
    private static let validPNG = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82
    ])

    private static let validPNGVariant = validPNG + Data([0x00])

    private func makeTempRoot() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("edge-img-cache-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testZeroByteImageIsRejectedBySaveAndDegradesInBatchCache() async throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ArticleImageCache(rootDirectory: root)

        // 1. 直接存 0 bytes 必須拒絕
        XCTAssertThrowsError(
            try cache.saveImage(
                data: Data(),
                articleId: "art-empty",
                sourceURL: "https://example.com/empty.png",
                index: 1,
                mimeType: "image/png"
            )
        ) { error in
            guard case ReadingCoreError.invalidInput = error else {
                XCTFail("預期 invalidInput，實際得到 \(error)")
                return
            }
        }
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: cache.articleDirectory(for: "art-empty").path),
            "0 bytes 圖片被拒絕時不應殘留空資料夾"
        )

        // 2. 批次快取遇到 0 bytes 應優雅降級（fileName 維持 nil）且不影響其他正常圖片
        let fetcher = EdgeCaseImageWebFetcher()
        let emptyURL = "https://example.com/zero.png"
        let okURL = "https://example.com/ok.png"
        fetcher.responses[emptyURL] = .success(
            WebFetchResponse(data: Data(), finalURL: URL(string: emptyURL)!, mimeType: "image/png")
        )
        fetcher.responses[okURL] = .success(
            WebFetchResponse(data: Self.validPNG, finalURL: URL(string: okURL)!, mimeType: "image/png")
        )

        let blocks: [ArticleBlock] = [
            .image(source: emptyURL, fileName: nil, caption: "Zero"),
            .image(source: okURL, fileName: nil, caption: "Valid")
        ]
        let result = await cache.cacheImages(for: blocks, articleId: "art-mixed", fetcher: fetcher)

        if case .image(_, let emptyFileName, _) = result[0] {
            XCTAssertNil(emptyFileName, "0 bytes 圖片快取後 fileName 應維持 nil")
        } else {
            XCTFail("Expected image block at index 0")
        }
        if case .image(_, let okFileName, _) = result[1] {
            XCTAssertNotNil(okFileName, "同一篇文章中的正常圖片仍應成功快取")
        } else {
            XCTFail("Expected image block at index 1")
        }
    }

    func testUnrecognizableGarbageBytesAndHtmlErrorPagesShouldBeRejected() async throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ArticleImageCache(rootDirectory: root)

        let randomGarbage = Data([0xDE, 0xAD, 0xBE, 0xEF, 0x13, 0x37, 0x42, 0x99, 0x00, 0x11])
        let htmlErrorPage = Data("<!DOCTYPE html><html><body>404 Not Found</body></html>".utf8)

        // 真實產品防呆缺口 #2：
        // ArticleImageCache.saveImage 目前只檢查 `!data.isEmpty`，未驗證圖片 magic bytes 或非圖片 MIME，
        // 遇到隨機亂碼位元組或 text/html 錯誤頁時，會默默 fallback 成 `.png` 並寫入快取。
        try XCTExpectFailure("待修缺口：ArticleImageCache.saveImage 未拒絕無法辨識的亂碼位元組與 text/html 非圖片內容") {
            XCTAssertThrowsError(
                try cache.saveImage(
                    data: randomGarbage,
                    articleId: "art-garbage",
                    sourceURL: "https://example.com/asset",
                    index: 1,
                    mimeType: "application/octet-stream"
                ),
                "無法辨識的亂碼位元組應被拒絕，不可直接存成 .png"
            )
            XCTAssertThrowsError(
                try cache.saveImage(
                    data: htmlErrorPage,
                    articleId: "art-html",
                    sourceURL: "https://example.com/login-redirect",
                    index: 1,
                    mimeType: "text/html"
                ),
                "伺服器誤回傳 HTML 錯誤頁時應被拒絕，不可直接存成 .png"
            )
        }

        // 批次快取也應對無法辨識的亂碼降級（不寫壞檔）
        let fetcher = EdgeCaseImageWebFetcher()
        let badURL = "https://example.com/corrupt"
        fetcher.responses[badURL] = .success(
            WebFetchResponse(data: randomGarbage, finalURL: URL(string: badURL)!, mimeType: "text/plain")
        )
        let cached = await cache.cacheImages(
            for: [.image(source: badURL, fileName: nil, caption: nil)],
            articleId: "art-batch-garbage",
            fetcher: fetcher
        )
        XCTExpectFailure("待修缺口：cacheImages 應略過亂碼位元組而非寫入壞 .png 檔") {
            if case .image(_, let fileName, _) = cached[0] {
                XCTAssertNil(fileName)
            } else {
                XCTFail("Expected image block")
            }
        }
    }

    func testPathTraversalAndSpecialCharactersInArticleIdAndFileNameStayInsideRoot() throws {
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("edge-img-sandbox-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }

        let root = sandbox.appendingPathComponent("cache-root", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        // 在快取根目錄外面放一個誘餌檔案，確認任何路徑穿越都無法讀到或覆寫它
        let outsideDecoy = sandbox.appendingPathComponent("secret.png")
        let decoyData = Data("OUTSIDE_SECRET".utf8)
        try decoyData.write(to: outsideDecoy)

        let cache = ArticleImageCache(rootDirectory: root)
        let canonicalRoot = root.standardizedFileURL.path + "/"

        let trickyIds = [
            "../escape",
            "../../etc/passwd",
            "nested/slash\\backslash..id",
            "art:id?name*<>|\"test"
        ]

        for (idx, articleId) in trickyIds.enumerated() {
            let savedName = try cache.saveImage(
                data: Self.validPNG,
                articleId: articleId,
                sourceURL: "https://example.com/img.png",
                index: idx + 1,
                mimeType: "image/png"
            )
            let dir = cache.articleDirectory(for: articleId).standardizedFileURL
            XCTAssertTrue(
                dir.path.hasPrefix(canonicalRoot),
                "淨化後的文章目錄必須嚴格位於 rootDirectory 內：\(dir.path)"
            )
            let resolved = try XCTUnwrap(cache.imageFileURL(articleId: articleId, fileName: savedName))
            XCTAssertTrue(resolved.standardizedFileURL.path.hasPrefix(canonicalRoot))
            XCTAssertEqual(try Data(contentsOf: resolved), Self.validPNG)

            // 嘗試用路徑穿越檔名讀取誘餌檔案，必須回傳 nil
            XCTAssertNil(cache.imageFileURL(articleId: articleId, fileName: "../../secret.png"))
            XCTAssertNil(cache.imageFileURL(articleId: articleId, fileName: "../secret.png"))
            XCTAssertNil(cache.imageFileURL(articleId: articleId, fileName: "..\\..\\secret.png"))
        }

        // 確認外部誘餌檔完好無損
        XCTAssertEqual(try Data(contentsOf: outsideDecoy), decoyData)
    }

    func testEmptyWhitespaceAndDotArticleIdOrFileNameShouldNotTargetRootOrDirectory() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ArticleImageCache(rootDirectory: root)

        // 先放一篇正常文章的圖片作為保護目標
        let healthyFile = try cache.saveImage(
            data: Self.validPNG,
            articleId: "healthy-article",
            sourceURL: "https://example.com/ok.png",
            index: 1,
            mimeType: "image/png"
        )
        XCTAssertNotNil(cache.imageFileURL(articleId: "healthy-article", fileName: healthyFile))

        let rootPath = root.standardizedFileURL.path

        // 真實產品防呆缺口 #3：
        // `sanitizeSegment("")` / `sanitizeSegment("   ")` 回傳空字串、`sanitizeSegment(".")` 回傳 `"."`，
        // 造成 `articleDirectory(for:)` 直接指向 `rootDirectory` 本身：
        // 呼叫 `deleteImages(for: "")` 或 `deleteImages(for: ".")` 會把整個快取根目錄（含其他文章圖片）全數刪光；
        // 且 `imageFileURL(articleId: "healthy-article", fileName: ".")` 會誤把資料夾當成圖片檔回傳。
        XCTExpectFailure("待修缺口：空字串／空白／單點 '.' 文章 ID 會指到根目錄，且 fileName='.' 會誤回傳資料夾路徑") {
            XCTAssertNotEqual(
                cache.articleDirectory(for: "").standardizedFileURL.path,
                rootPath,
                "空字串文章 ID 不可解析成整個快取根目錄"
            )
            XCTAssertNotEqual(
                cache.articleDirectory(for: "   ").standardizedFileURL.path,
                rootPath,
                "純空白文章 ID 不可解析成整個快取根目錄"
            )
            XCTAssertNotEqual(
                cache.articleDirectory(for: ".").standardizedFileURL.path,
                rootPath,
                "單點 '.' 文章 ID 不可解析成整個快取根目錄"
            )
            XCTAssertNil(
                cache.imageFileURL(articleId: "healthy-article", fileName: "."),
                "單點 '.' 檔名不可誤把文章資料夾本身當作圖片檔回傳"
            )

            try? cache.deleteImages(for: ".")
            XCTAssertNotNil(
                cache.imageFileURL(articleId: "healthy-article", fileName: healthyFile),
                "刪除非法文章 ID '.' 時絕不可波及其他正常文章的圖片快取"
            )
        }
    }

    func testDuplicateIndexSaveOverwritesCleanlyAndArticleDeletionRemovesAllResidue() async throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ArticleImageCache(rootDirectory: root)

        // 1. 同一索引重複儲存同格式圖片：覆寫不留殘檔，內容為最新寫入
        let firstName = try cache.saveImage(
            data: Self.validPNG,
            articleId: "dup-art",
            sourceURL: "https://example.com/a.png",
            index: 1,
            mimeType: "image/png"
        )
        let secondName = try cache.saveImage(
            data: Self.validPNGVariant,
            articleId: "dup-art",
            sourceURL: "https://example.com/a.png",
            index: 1,
            mimeType: "image/png"
        )
        XCTAssertEqual(firstName, secondName)
        let dupDir = cache.articleDirectory(for: "dup-art")
        let filesInDupDir = try FileManager.default.contentsOfDirectory(atPath: dupDir.path)
        XCTAssertEqual(filesInDupDir, [secondName])
        let storedURL = try XCTUnwrap(cache.imageFileURL(articleId: "dup-art", fileName: secondName))
        XCTAssertEqual(try Data(contentsOf: storedURL), Self.validPNGVariant)

        // 1b. 同索引改存不同副檔名（例如 .jpg 改 .png）：理想應清理舊副檔名避免留下同索引殘檔
        // 真實產品防呆缺口：saveImage 僅依新副檔名覆寫 img-001.<ext>，未刪除同索引舊副檔名檔案。
        let jpgFirst = try cache.saveImage(
            data: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]),
            articleId: "dup-ext-art",
            sourceURL: "https://example.com/a.jpg",
            index: 1,
            mimeType: "image/jpeg"
        )
        let pngSecond = try cache.saveImage(
            data: Self.validPNG,
            articleId: "dup-ext-art",
            sourceURL: "https://example.com/a.png",
            index: 1,
            mimeType: "image/png"
        )
        XCTAssertNotEqual(jpgFirst, pngSecond)
        let dupExtFiles = try FileManager.default.contentsOfDirectory(
            atPath: cache.articleDirectory(for: "dup-ext-art").path
        )
        XCTExpectFailure("待修缺口：同索引重複存圖若更換副檔名（.jpg -> .png），未清理舊副檔名檔案會留殘檔") {
            XCTAssertEqual(dupExtFiles, [pngSecond], "同索引更換圖片格式後不應殘留舊格式檔案")
        }

        // 2. 透過 ReadingService 匯入兩篇帶圖文章，刪除文章 A 後，A 的圖片資料夾完全移除，B 完好無缺
        let fetcher = EdgeCaseImageWebFetcher()
        let img1 = "https://example.com/one.png"
        let img2 = "https://example.com/two.png"
        let img3 = "https://example.com/three.png"
        for u in [img1, img2, img3] {
            fetcher.responses[u] = .success(
                WebFetchResponse(data: Self.validPNG, finalURL: URL(string: u)!, mimeType: "image/png")
            )
        }

        let service = try ReadingService(
            userDBPath: ":memory:",
            referenceDBPath: nil,
            webFetcher: fetcher,
            imageCache: cache
        )

        let previewA = ArticleImportPreview(
            title: "Article A",
            rawBody: "Sentence A.",
            blocks: [
                .paragraph(sentences: ["Sentence A."]),
                .image(source: img1, fileName: nil, caption: "A1"),
                .image(source: img2, fileName: nil, caption: "A2")
            ],
            sourceURL: "https://example.com/a"
        )
        let previewB = ArticleImportPreview(
            title: "Article B",
            rawBody: "Sentence B.",
            blocks: [
                .paragraph(sentences: ["Sentence B."]),
                .image(source: img3, fileName: nil, caption: "B1")
            ],
            sourceURL: "https://example.com/b"
        )

        let articleA = try await service.importWebArticle(preview: previewA)
        let articleB = try await service.importWebArticle(preview: previewB)

        let dirA = cache.articleDirectory(for: articleA.id)
        let dirB = cache.articleDirectory(for: articleB.id)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dirA.path).count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dirB.path).count, 1)

        try service.deleteArticle(id: articleA.id)

        XCTAssertNil(try service.getArticle(id: articleA.id))
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: dirA.path),
            "刪除文章後對應圖片資料夾應徹底移除，不可殘留空資料夾或圖片檔"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: dirB.path), "其他文章的圖片資料夾必須維持完整")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dirB.path).count, 1)
    }
}
