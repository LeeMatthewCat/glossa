import Foundation

/// Local per-article image cache stored inside Application Support (injectable root for offline tests).
public final class ArticleImageCache: @unchecked Sendable {
    public let rootDirectory: URL
    private let fileManager: FileManager

    public static func defaultRootDirectory() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("EnglishReadingApp", isDirectory: true)
            .appendingPathComponent("article-images", isDirectory: true)
    }

    public init(rootDirectory: URL = ArticleImageCache.defaultRootDirectory()) {
        self.rootDirectory = rootDirectory
        self.fileManager = FileManager.default
    }

    public func articleDirectory(for articleId: String) -> URL {
        rootDirectory.appendingPathComponent(sanitizeSegment(articleId), isDirectory: true)
    }

    public func imageFileURL(articleId: String, fileName: String) -> URL? {
        let cleanName = sanitizeSegment(fileName)
        guard !cleanName.isEmpty else { return nil }
        let url = articleDirectory(for: articleId).appendingPathComponent(cleanName, isDirectory: false)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    public func saveImage(
        data: Data,
        articleId: String,
        sourceURL: String,
        index: Int,
        mimeType: String? = nil
    ) throws -> String {
        guard !data.isEmpty else {
            throw ReadingCoreError.invalidInput("Image data cannot be empty.")
        }
        let dir = articleDirectory(for: articleId)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = resolveFileExtension(data: data, mimeType: mimeType, sourceURL: sourceURL)
        let fileName = String(format: "img-%03d.%@", index, ext)
        let dest = dir.appendingPathComponent(fileName, isDirectory: false)
        try data.write(to: dest, options: .atomic)
        return fileName
    }

    public func deleteImages(for articleId: String) throws {
        let dir = articleDirectory(for: articleId)
        if fileManager.fileExists(atPath: dir.path) {
            try fileManager.removeItem(at: dir)
        }
    }

    /// Downloads remote images referenced by `.image` blocks concurrently (bounded at 6 workers) into the local folder.
    /// Individual image failures degrade gracefully (leaving `fileName = nil`) so article import still succeeds.
    public func cacheImages(
        for blocks: [ArticleBlock],
        articleId: String,
        fetcher: any WebContentFetching
    ) async -> [ArticleBlock] {
        struct PendingImage: Sendable {
            let blockIndex: Int
            let source: String
            let url: URL
            let caption: String?
        }

        var pending: [PendingImage] = []
        for (idx, block) in blocks.enumerated() {
            guard case .image(let source, let existingFileName, let caption) = block,
                  existingFileName == nil,
                  let url = URL(string: source),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            pending.append(PendingImage(blockIndex: idx, source: source, url: url, caption: caption))
        }
        guard !pending.isEmpty else { return blocks }

        var fetchedByBlock: [Int: WebFetchResponse] = [:]
        let maxConcurrency = 6
        await withTaskGroup(of: (Int, WebFetchResponse?).self) { group in
            var nextIdx = 0
            while nextIdx < min(maxConcurrency, pending.count) {
                let job = pending[nextIdx]
                nextIdx += 1
                group.addTask { (job.blockIndex, try? await fetcher.fetch(url: job.url)) }
            }
            while let (blockIdx, response) = await group.next() {
                if let response { fetchedByBlock[blockIdx] = response }
                if nextIdx < pending.count {
                    let job = pending[nextIdx]
                    nextIdx += 1
                    group.addTask { (job.blockIndex, try? await fetcher.fetch(url: job.url)) }
                }
            }
        }

        var updated = blocks
        var imageIndex = 1
        for job in pending {
            guard let response = fetchedByBlock[job.blockIndex] else { continue }
            if let savedName = try? saveImage(
                data: response.data, articleId: articleId, sourceURL: job.source, index: imageIndex, mimeType: response.mimeType
            ) {
                imageIndex += 1
                updated[job.blockIndex] = .image(source: job.source, fileName: savedName, caption: job.caption)
            }
        }
        return updated
    }

    // MARK: - Helpers

    private func sanitizeSegment(_ value: String) -> String {
        let cleaned = value
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned
    }

    private func resolveFileExtension(data: Data, mimeType: String?, sourceURL: String) -> String {
        // 1. Magic bytes
        if data.count >= 8, data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return "png"
        }
        if data.count >= 3, data.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "jpg"
        }
        if data.count >= 6, let head = String(data: data.prefix(6), encoding: .ascii),
           head == "GIF87a" || head == "GIF89a" {
            return "gif"
        }
        if data.count >= 12,
           String(data: data.prefix(4), encoding: .ascii) == "RIFF",
           String(data: data.dropFirst(8).prefix(4), encoding: .ascii) == "WEBP" {
            return "webp"
        }

        // 2. MIME type
        if let mime = mimeType?.lowercased() {
            if mime.contains("png") { return "png" }
            if mime.contains("jpeg") || mime.contains("jpg") { return "jpg" }
            if mime.contains("webp") { return "webp" }
            if mime.contains("gif") { return "gif" }
            if mime.contains("svg") { return "svg" }
        }

        // 3. URL path extension
        if let ext = URL(string: sourceURL)?.pathExtension.lowercased(),
           ["png", "jpg", "jpeg", "webp", "gif", "svg"].contains(ext) {
            return ext == "jpeg" ? "jpg" : ext
        }
        return "png"
    }
}
