import Foundation

/// Local per-article image cache stored inside Application Support (injectable root for offline tests).
public final class ArticleImageCache: @unchecked Sendable {
    public let rootDirectory: URL
    private let fileManager: FileManager
    private let stateLock = NSLock()
    private var deletionEpochs: [String: UInt64] = [:]
    private var activeDownloads: [String: [UUID: () -> Void]] = [:]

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
        let segment = validatedSegment(articleId) ?? "_invalid"
        return rootDirectory.appendingPathComponent(segment, isDirectory: true)
    }

    public func imageFileURL(articleId: String, fileName: String) -> URL? {
        guard let cleanArticle = validatedSegment(articleId),
              let cleanName = validatedSegment(fileName) else {
            return nil
        }
        let dir = rootDirectory.appendingPathComponent(cleanArticle, isDirectory: true)
        let url = dir.appendingPathComponent(cleanName, isDirectory: false)
        guard isStrictlyInsideRoot(url) else { return nil }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return nil
        }
        return url
    }

    public func saveImage(
        data: Data,
        articleId: String,
        sourceURL: String,
        index: Int,
        mimeType: String? = nil
    ) throws -> String {
        _ = sourceURL
        return try saveImageInternal(
            data: data,
            articleId: articleId,
            index: index,
            mimeType: mimeType,
            expectedEpoch: nil
        )
    }

    public func deleteImages(for articleId: String) throws {
        guard let cleanArticle = validatedSegment(articleId) else {
            return
        }
        let dir = rootDirectory.appendingPathComponent(cleanArticle, isDirectory: true)
        guard isStrictlyInsideRoot(dir) else {
            return
        }
        let cancelCallbacks: [() -> Void] = try stateLock.withLock {
            deletionEpochs[cleanArticle, default: 0] &+= 1
            let callbacks = activeDownloads.removeValue(forKey: cleanArticle).map { Array($0.values) } ?? []
            if fileManager.fileExists(atPath: dir.path) {
                try fileManager.removeItem(at: dir)
            }
            return callbacks
        }
        for cancel in cancelCallbacks {
            cancel()
        }
    }

    /// Downloads remote images referenced by `.image` blocks concurrently (bounded at 6 workers) into the local folder.
    /// Individual image failures degrade gracefully (leaving `fileName = nil`) so article import still succeeds.
    /// Propagates `CancellationError` when cancelled or aborted by article deletion.
    public func cacheImages(
        for blocks: [ArticleBlock],
        articleId: String,
        fetcher: any WebContentFetching
    ) async throws -> [ArticleBlock] {
        try Task.checkCancellation()
        guard let cleanArticle = validatedSegment(articleId) else {
            throw ReadingCoreError.invalidInput("Invalid article identifier.")
        }

        struct PendingImage: Sendable {
            let blockIndex: Int
            let source: String
            let url: URL
            let caption: String?
        }

        enum FetchOutcome: Sendable {
            case fetched(Int, WebFetchResponse)
            case failed
            case cancelled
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
        let pendingJobs = pending

        let token = UUID()
        let startEpoch = stateLock.withLock { deletionEpochs[cleanArticle] ?? 0 }

        let downloadTask = Task<[Int: WebFetchResponse], Error> {
            var fetchedByBlock: [Int: WebFetchResponse] = [:]
            let maxConcurrency = 6
            try await withThrowingTaskGroup(of: FetchOutcome.self) { group in
                var nextIdx = 0
                func enqueueNext() {
                    guard nextIdx < pendingJobs.count else { return }
                    let job = pendingJobs[nextIdx]
                    nextIdx += 1
                    group.addTask {
                        if Task.isCancelled { return .cancelled }
                        do {
                            let response = try await fetcher.fetch(url: job.url)
                            if Task.isCancelled { return .cancelled }
                            return .fetched(job.blockIndex, response)
                        } catch is CancellationError {
                            return .cancelled
                        } catch {
                            return .failed
                        }
                    }
                }

                while nextIdx < min(maxConcurrency, pendingJobs.count) {
                    enqueueNext()
                }

                while let outcome = try await group.next() {
                    switch outcome {
                    case .cancelled:
                        group.cancelAll()
                        throw CancellationError()
                    case .fetched(let blockIdx, let response):
                        fetchedByBlock[blockIdx] = response
                    case .failed:
                        break
                    }
                    if Task.isCancelled {
                        group.cancelAll()
                        throw CancellationError()
                    }
                    enqueueNext()
                }
            }
            return fetchedByBlock
        }

        let cancelledBeforeRegister: Bool = stateLock.withLock {
            if (deletionEpochs[cleanArticle] ?? 0) != startEpoch {
                return true
            }
            activeDownloads[cleanArticle, default: [:]][token] = {
                downloadTask.cancel()
            }
            return false
        }
        if cancelledBeforeRegister {
            downloadTask.cancel()
            throw CancellationError()
        }

        defer {
            stateLock.withLock {
                activeDownloads[cleanArticle]?[token] = nil
                if activeDownloads[cleanArticle]?.isEmpty == true {
                    activeDownloads.removeValue(forKey: cleanArticle)
                }
            }
        }

        let fetchedByBlock = try await withTaskCancellationHandler {
            try await downloadTask.value
        } onCancel: {
            downloadTask.cancel()
        }

        try Task.checkCancellation()

        var updated = blocks
        var imageIndex = 1
        for job in pendingJobs {
            try Task.checkCancellation()
            guard let response = fetchedByBlock[job.blockIndex] else { continue }
            do {
                let savedName = try saveImageInternal(
                    data: response.data,
                    articleId: articleId,
                    index: imageIndex,
                    mimeType: response.mimeType,
                    expectedEpoch: startEpoch
                )
                imageIndex += 1
                updated[job.blockIndex] = .image(source: job.source, fileName: savedName, caption: job.caption)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Individual invalid/corrupt image degrades gracefully.
            }
        }
        return updated
    }

    // MARK: - Helpers

    private func saveImageInternal(
        data: Data,
        articleId: String,
        index: Int,
        mimeType: String?,
        expectedEpoch: UInt64?
    ) throws -> String {
        guard let cleanArticle = validatedSegment(articleId) else {
            throw ReadingCoreError.invalidInput("Invalid article identifier.")
        }
        guard !data.isEmpty else {
            throw ReadingCoreError.invalidInput("Image data cannot be empty.")
        }
        guard let ext = resolveFileExtension(data: data, mimeType: mimeType) else {
            throw ReadingCoreError.invalidInput("Unsupported or invalid image data.")
        }

        let dir = rootDirectory.appendingPathComponent(cleanArticle, isDirectory: true)
        guard isStrictlyInsideRoot(dir) else {
            throw ReadingCoreError.invalidInput("Resolved image path escapes cache root.")
        }

        let prefix = String(format: "img-%03d.", index)
        let fileName = "\(prefix)\(ext)"
        let dest = dir.appendingPathComponent(fileName, isDirectory: false)

        return try stateLock.withLock {
            try Task.checkCancellation()
            if let expectedEpoch, (deletionEpochs[cleanArticle] ?? 0) != expectedEpoch {
                throw CancellationError()
            }

            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: dest, options: .atomic)

            // Clean up any stale file sharing the same numeric index with a different extension.
            if let existingFiles = try? fileManager.contentsOfDirectory(atPath: dir.path) {
                for existing in existingFiles where existing.hasPrefix(prefix) && existing != fileName {
                    try? fileManager.removeItem(at: dir.appendingPathComponent(existing, isDirectory: false))
                }
            }
            return fileName
        }
    }

    private func validatedSegment(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else { return nil }
        let cleaned = trimmed
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return nil }
        return cleaned
    }

    private func isStrictlyInsideRoot(_ candidate: URL) -> Bool {
        let rootPath = rootDirectory.standardizedFileURL.path
        let candidatePath = candidate.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return candidatePath.hasPrefix(prefix) && candidatePath != rootPath
    }

    private func resolveFileExtension(data: Data, mimeType: String?) -> String? {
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

        // Check text header for SVG (and detect HTML error pages early).
        let textPrefix = String(data: data.prefix(512), encoding: .utf8)?
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
            .lowercased()
        if let textPrefix {
            if textPrefix.hasPrefix("<!doctype html") || textPrefix.hasPrefix("<html") {
                return nil
            }
            if textPrefix.hasPrefix("<svg") || (textPrefix.hasPrefix("<?xml") && textPrefix.contains("<svg")) {
                return "svg"
            }
        }

        // 2. Explicit `image/*` MIME type (only when payload is not an HTML error page)
        if let mime = mimeType {
            let mediaType = mime
                .split(separator: ";")
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() ?? ""
            guard mediaType.hasPrefix("image/") else { return nil }
            let subtype = String(mediaType.dropFirst("image/".count))
            switch subtype {
            case "png": return "png"
            case "jpeg", "jpg": return "jpg"
            case "webp": return "webp"
            case "gif": return "gif"
            case "svg+xml", "svg": return "svg"
            case "avif": return "avif"
            case "bmp": return "bmp"
            default: return nil
            }
        }

        return nil
    }
}
