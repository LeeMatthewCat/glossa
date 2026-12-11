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
                index: 1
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
        let result = try await cache.cacheImages(for: blocks, articleId: "art-mixed", fetcher: fetcher)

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

        XCTAssertThrowsError(
            try cache.saveImage(
                data: randomGarbage,
                articleId: "art-garbage",
                index: 1
            ),
            "無法辨識的亂碼位元組應被拒絕，不可直接存成 .png"
        )
        XCTAssertThrowsError(
            try cache.saveImage(
                data: htmlErrorPage,
                articleId: "art-html",
                index: 1
            ),
            "伺服器誤回傳 HTML 錯誤頁時應被拒絕，不可直接存成 .png"
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: "art-garbage").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: "art-html").path))

        // 批次快取也應對無法辨識的亂碼降級（不寫壞檔）
        let fetcher = EdgeCaseImageWebFetcher()
        let badURL = "https://example.com/corrupt"
        fetcher.responses[badURL] = .success(
            WebFetchResponse(data: randomGarbage, finalURL: URL(string: badURL)!, mimeType: "text/plain")
        )
        let cached = try await cache.cacheImages(
            for: [.image(source: badURL, fileName: nil, caption: nil)],
            articleId: "art-batch-garbage",
            fetcher: fetcher
        )
        if case .image(_, let fileName, _) = cached[0] {
            XCTAssertNil(fileName)
        } else {
            XCTFail("Expected image block")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: "art-batch-garbage").path))
    }

    func testSpoofedImageMimeHeaderWithGarbageBytesIsRejected() async throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ArticleImageCache(rootDirectory: root)

        let payloads: [Data] = [
            Data([0xDE, 0xAD, 0xBE, 0xEF, 0x13, 0x37, 0x42, 0x99, 0x00, 0x11, 0x22, 0x33]),
            Data("not really an image payload".utf8)
        ]
        let spoofedMimes = ["image/png", "image/jpeg", "image/webp", "image/gif", "image/svg+xml", "image/avif", "image/bmp"]

        for (pIdx, payload) in payloads.enumerated() {
            XCTAssertThrowsError(
                try cache.saveImage(data: payload, articleId: "art-raw-spoof-\(pIdx)", index: 1),
                "無合法圖片特徵碼的亂碼資料必須拒收"
            )
            let fetcher = EdgeCaseImageWebFetcher()
            var blocks: [ArticleBlock] = []
            for (mIdx, mime) in spoofedMimes.enumerated() {
                let url = "https://example.com/spoof-\(pIdx)-\(mIdx).img"
                fetcher.responses[url] = .success(
                    WebFetchResponse(data: payload, finalURL: URL(string: url)!, mimeType: mime)
                )
                blocks.append(.image(source: url, fileName: nil, caption: mime))
            }
            let articleId = "art-batch-spoof-\(pIdx)"
            let cached = try await cache.cacheImages(for: blocks, articleId: articleId, fetcher: fetcher)
            for (mIdx, block) in cached.enumerated() {
                if case .image(_, let fileName, _) = block {
                    XCTAssertNil(fileName, "假造 \(spoofedMimes[mIdx]) 標頭的亂碼應拒收並維持 fileName 為 nil")
                } else {
                    XCTFail("Expected image block")
                }
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: articleId).path))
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
                index: idx + 1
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
            index: 1
        )
        XCTAssertNotNil(cache.imageFileURL(articleId: "healthy-article", fileName: healthyFile))

        let rootPath = root.standardizedFileURL.path

        for invalidId in ["", "   ", ".", ".."] {
            XCTAssertNotEqual(
                cache.articleDirectory(for: invalidId).standardizedFileURL.path,
                rootPath,
                "非法文章 ID '\(invalidId)' 不可解析成整個快取根目錄"
            )
            XCTAssertThrowsError(
                try cache.saveImage(
                    data: Self.validPNG,
                    articleId: invalidId,
                    index: 1
                ),
                "非法文章 ID '\(invalidId)' 存圖應拋出錯誤"
            )
            XCTAssertNil(cache.imageFileURL(articleId: invalidId, fileName: healthyFile))
            try cache.deleteImages(for: invalidId)
            XCTAssertNotNil(
                cache.imageFileURL(articleId: "healthy-article", fileName: healthyFile),
                "刪除非法文章 ID '\(invalidId)' 時絕不可波及其他正常文章的圖片快取"
            )
        }
        XCTAssertNil(
            cache.imageFileURL(articleId: "healthy-article", fileName: "."),
            "單點 '.' 檔名不可誤把文章資料夾本身當作圖片檔回傳"
        )
        XCTAssertNil(
            cache.imageFileURL(articleId: "healthy-article", fileName: ".."),
            "雙點 '..' 檔名不可回傳任何路徑"
        )
    }

    func testDuplicateIndexSaveOverwritesCleanlyAndArticleDeletionRemovesAllResidue() async throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = ArticleImageCache(rootDirectory: root)

        // 1. 同一索引重複儲存同格式圖片：覆寫不留殘檔，內容為最新寫入
        let firstName = try cache.saveImage(
            data: Self.validPNG,
            articleId: "dup-art",
            index: 1
        )
        let secondName = try cache.saveImage(
            data: Self.validPNGVariant,
            articleId: "dup-art",
            index: 1
        )
        XCTAssertEqual(firstName, secondName)
        let dupDir = cache.articleDirectory(for: "dup-art")
        let filesInDupDir = try FileManager.default.contentsOfDirectory(atPath: dupDir.path)
        XCTAssertEqual(filesInDupDir, [secondName])
        let storedURL = try XCTUnwrap(cache.imageFileURL(articleId: "dup-art", fileName: secondName))
        XCTAssertEqual(try Data(contentsOf: storedURL), Self.validPNGVariant)

        // 1b. 同索引改存不同副檔名（例如 .jpg 改 .png）：清理舊副檔名避免留下同索引殘檔
        let jpgFirst = try cache.saveImage(
            data: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]),
            articleId: "dup-ext-art",
            index: 1
        )
        let pngSecond = try cache.saveImage(
            data: Self.validPNG,
            articleId: "dup-ext-art",
            index: 1
        )
        XCTAssertNotEqual(jpgFirst, pngSecond)
        let dupExtFiles = try FileManager.default.contentsOfDirectory(
            atPath: cache.articleDirectory(for: "dup-ext-art").path
        )
        XCTAssertEqual(dupExtFiles, [pngSecond], "同索引更換圖片格式後不應殘留舊格式檔案")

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
