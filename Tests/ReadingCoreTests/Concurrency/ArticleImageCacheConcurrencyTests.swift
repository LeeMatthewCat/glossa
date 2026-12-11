import Foundation
import XCTest
@testable import ReadingCore

// MARK: - Private Synchronization Helpers

private actor ImageFetchGate {
    private var startedCount = 0
    private var arrivalWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var isOpen = false
    private var failWithCancellation = false
    private var releaseWaiters: [CheckedContinuation<Bool, Never>] = []

    func enterAndWait() async -> Bool {
        startedCount += 1
        let ready = arrivalWaiters.filter { startedCount >= $0.target }
        arrivalWaiters.removeAll { startedCount >= $0.target }
        for item in ready {
            item.continuation.resume()
        }
        if isOpen { return failWithCancellation }
        return await withCheckedContinuation { continuation in
            releaseWaiters.append(continuation)
        }
    }

    func waitUntilStarted(_ count: Int) async {
        if startedCount >= count { return }
        await withCheckedContinuation { continuation in
            arrivalWaiters.append((count, continuation))
        }
    }

    func open(cancelError: Bool = false) {
        isOpen = true
        failWithCancellation = cancelError
        let pending = releaseWaiters
        releaseWaiters.removeAll()
        for continuation in pending {
            continuation.resume(returning: cancelError)
        }
    }
}

private final class GatedImageWebFetcher: WebContentFetching, @unchecked Sendable {
    private let gate: ImageFetchGate?
    private let gatedPrefix: String?
    private let payload: Data

    init(payload: Data, gate: ImageFetchGate? = nil, gatedPrefix: String? = nil) {
        self.payload = payload
        self.gate = gate
        self.gatedPrefix = gatedPrefix
    }

    func fetch(url: URL) async throws -> WebFetchResponse {
        if let gate, gatedPrefix == nil || url.absoluteString.contains(gatedPrefix!) {
            let shouldThrowCancel = await gate.enterAndWait()
            if shouldThrowCancel || Task.isCancelled {
                throw CancellationError()
            }
        }
        return WebFetchResponse(data: payload, finalURL: url, mimeType: "image/png")
    }
}

// MARK: - Article Image Cache & Deletion Concurrency Tests (#76)

final class ArticleImageCacheConcurrencyTests: XCTestCase {
    private static let samplePNG = Data([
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

    private func makeImageBlocks(prefix: String, count: Int) -> [ArticleBlock] {
        var blocks: [ArticleBlock] = [.paragraph(sentences: ["Article \(prefix) intro sentence."])]
        for i in 1...count {
            blocks.append(.image(
                source: "https://cdn.example.test/\(prefix)/img-\(i).png",
                fileName: nil,
                caption: "Figure \(i)"
            ))
        }
        return blocks
    }

    /// 多張圖片在背景並發下載期間刪除目標文章，驗證不會發生檔案系統崩潰、死鎖或波及同目錄的其他文章圖片。
    func testConcurrentMultiImageDownloadsAndArticleDeleteDoNotCrashOrCorruptSiblingArticle() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("img-concurrency-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let dbPath = tempRoot.appendingPathComponent("user.sqlite").path
        let cacheRoot = tempRoot.appendingPathComponent("images", isDirectory: true)
        let cache = ArticleImageCache(rootDirectory: cacheRoot)
        let service = try ReadingService(userDBPath: dbPath, imageCache: cache)

        let victim = try service.importArticle(title: "Victim Article", rawBody: "First sentence. Second sentence.")
        let survivor = try service.importArticle(title: "Survivor Article", rawBody: "Safe sentence one. Safe sentence two.")

        let victimBlocks = makeImageBlocks(prefix: "victim", count: 10)
        let survivorBlocks = makeImageBlocks(prefix: "survivor", count: 8)
        let victimGate = ImageFetchGate()
        let fetcher = GatedImageWebFetcher(payload: Self.samplePNG, gate: victimGate, gatedPrefix: "/victim/")

        let victimDownload = Task {
            await cache.cacheImages(for: victimBlocks, articleId: victim.id, fetcher: fetcher)
        }
        let survivorDownload = Task {
            await cache.cacheImages(for: survivorBlocks, articleId: survivor.id, fetcher: fetcher)
        }

        // Wait until the 6-worker download pool for the victim article is actively saturated.
        await victimGate.waitUntilStarted(6)

        // Concurrently delete the victim article and hammer deleteImages while downloads release and write.
        let deleter = Task {
            try service.deleteArticle(id: victim.id)
            await victimGate.open()
            for _ in 0..<6 {
                try? cache.deleteImages(for: victim.id)
                await Task.yield()
            }
        }

        _ = await victimDownload.value
        let survivorCachedBlocks = await survivorDownload.value
        try await deleter.value

        // Victim article is removed from SQLite.
        XCTAssertNil(try service.getArticle(id: victim.id))

        // Survivor article and all 8 of its cached images must remain completely intact.
        XCTAssertNotNil(try service.getArticle(id: survivor.id))
        let savedNames: [String] = survivorCachedBlocks.compactMap { block in
            if case .image(_, let fileName?, _) = block { return fileName }
            return nil
        }
        XCTAssertEqual(savedNames.count, 8, "All 8 survivor images must be saved despite concurrent victim deletion")
        for fileName in savedNames {
            let fileURL = try XCTUnwrap(service.cachedImageURL(articleId: survivor.id, fileName: fileName))
            XCTAssertEqual(try Data(contentsOf: fileURL), Self.samplePNG)
        }
    }

    /// 壓力測試：多執行緒同時寫入同一篇文章圖片與重複呼叫刪圖目錄，驗證無閃退且最終可乾淨清除。
    func testConcurrentSaveImageAndDeleteImagesHammerDoesNotCrash() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("img-hammer-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let cache = ArticleImageCache(rootDirectory: tempRoot)
        let targetId = "race-article-1"
        let untouchedId = "safe-article-2"

        let safeFile = try cache.saveImage(
            data: Self.samplePNG,
            articleId: untouchedId,
            sourceURL: "https://example.test/safe.png",
            index: 1,
            mimeType: "image/png"
        )

        await withTaskGroup(of: Void.self) { group in
            for idx in 1...16 {
                group.addTask {
                    for round in 0..<3 {
                        _ = try? cache.saveImage(
                            data: Self.samplePNG,
                            articleId: targetId,
                            sourceURL: "https://example.test/img-\(idx)-\(round).png",
                            index: idx,
                            mimeType: "image/png"
                        )
                    }
                }
            }
            for _ in 0..<6 {
                group.addTask {
                    for _ in 0..<4 {
                        try? cache.deleteImages(for: targetId)
                        await Task.yield()
                    }
                }
            }
            await group.waitForAll()
        }

        // Final cleanup must succeed cleanly without throwing or leaving residuals.
        try cache.deleteImages(for: targetId)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: targetId).path))

        // Unrelated article's cached image remains untouched.
        let safeURL = try XCTUnwrap(cache.imageFileURL(articleId: untouchedId, fileName: safeFile))
        XCTAssertEqual(try Data(contentsOf: safeURL), Self.samplePNG)
    }

    /// 驗證已知併發競態：當背景 `cacheImages` 正在下載多張圖片時使用者刪除了該篇文章，
    /// 圖片下載完成後 `saveImage` 仍會重新建立該文章目錄並寫入孤兒圖片檔，造成硬碟殘留異常狀態。
    func testDeletingArticleMidImageDownloadDoesNotResurrectOrphanImageDirectory() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("img-orphan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let cache = ArticleImageCache(rootDirectory: tempRoot.appendingPathComponent("images", isDirectory: true))
        let service = try ReadingService(
            userDBPath: tempRoot.appendingPathComponent("user.sqlite").path,
            imageCache: cache
        )

        let article = try service.importArticle(title: "Transient Article", rawBody: "Body sentence.")
        let blocks = makeImageBlocks(prefix: "orphan", count: 8)
        let gate = ImageFetchGate()
        let fetcher = GatedImageWebFetcher(payload: Self.samplePNG, gate: gate)

        let downloadTask = Task {
            await cache.cacheImages(for: blocks, articleId: article.id, fetcher: fetcher)
        }

        // Wait until all 6 concurrent download slots are actively fetching.
        await gate.waitUntilStarted(6)

        // User deletes the article while image downloads are still in flight.
        try service.deleteArticle(id: article.id)
        XCTAssertNil(try service.getArticle(id: article.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.articleDirectory(for: article.id).path))

        // Release downloads so they finish after deletion.
        await gate.open()
        _ = await downloadTask.value

        XCTExpectFailure("已知併發漏洞：文章刪除後，在途的 ArticleImageCache.cacheImages 完成下載時仍會透過 createDirectory 重建目錄並殘留孤兒圖片檔（待修清單 #3）")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: cache.articleDirectory(for: article.id).path),
            "Deleted article must not have its image cache directory resurrected with orphaned files"
        )
    }

    /// 驗證已知併發競態：網頁匯入期間若在多圖下載階段取消匯入任務，
    /// 因 `cacheImages` 吞掉 `CancellationError` 且 `importWebArticle` 未檢查取消狀態，仍會將文章寫入 SQLite。
    func testCancellingWebImportDuringImageDownloadAbortsWithoutPersistingArticle() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("img-cancel-import-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let gate = ImageFetchGate()
        let fetcher = GatedImageWebFetcher(payload: Self.samplePNG, gate: gate)
        let cache = ArticleImageCache(rootDirectory: tempRoot.appendingPathComponent("images", isDirectory: true))
        let service = try ReadingService(
            userDBPath: tempRoot.appendingPathComponent("user.sqlite").path,
            webFetcher: fetcher,
            imageCache: cache
        )

        let blocks = makeImageBlocks(prefix: "cancel", count: 6)
        let preview = ArticleImportPreview(
            title: "Cancelled Import",
            rawBody: "Cancelled import body.",
            blocks: blocks,
            sourceURL: "https://example.test/cancelled",
            sentenceCount: 1,
            imageURLs: (1...6).map { "https://cdn.example.test/cancel/img-\($0).png" }
        )

        let importTask = Task {
            try await service.importWebArticle(preview: preview)
        }

        await gate.waitUntilStarted(6)
        importTask.cancel()
        await gate.open(cancelError: true)

        let importedArticle = try? await importTask.value

        XCTExpectFailure("已知併發漏洞：ArticleImageCache.cacheImages 以 try? 吞掉 CancellationError 且 importWebArticle 未檢查 Task.isCancelled，取消匯入後文章仍會被寫入資料庫（待修清單 #4）")
        XCTAssertNil(importedArticle, "Cancelled importWebArticle should throw CancellationError rather than returning an article")
        XCTAssertTrue(try service.listArticles().isEmpty, "Cancelled web import must not persist an article to SQLite")
    }
}
