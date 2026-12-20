import AVFoundation
import Foundation
import ReadingCore
#if arch(arm64)
import FluidAudio
#endif

/// 可取消計時器控制柄（供閒置 3 分鐘自動卸載使用）。
@MainActor
public protocol SpeechCancellable: AnyObject {
    func cancel()
}

/// 可注入時鐘／計時器排程接縫，讓單元測試可於毫秒內確定性觸發 3 分鐘閒置逾時。
@MainActor
public protocol SpeechTimerScheduling: AnyObject {
    func schedule(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) -> any SpeechCancellable
}

@MainActor
public final class TaskSpeechTimerScheduler: SpeechTimerScheduling {
    private final class TaskHandle: SpeechCancellable {
        private let task: Task<Void, Never>
        init(task: Task<Void, Never>) { self.task = task }
        func cancel() { task.cancel() }
    }

    public init() {}

    public func schedule(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) -> any SpeechCancellable {
        let clamped = max(0, seconds)
        let nanos = UInt64(clamped * 1_000_000_000)
        let task = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled else { return }
                action()
            } catch {
                // Cancelled
            }
        }
        return TaskHandle(task: task)
    }
}

/// 本機 TTS 朗讀底層引擎與音訊播放唯一接縫（對齊 Spec #120 Testing Decisions）。
@MainActor
public protocol NeuralTTSBackend: AnyObject {
    func inspectInitialModelState() -> NeuralTTSModelState
    func downloadedVoiceIds() -> Set<String>
    func downloadAndCompileBaseModel(
        onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
    ) async throws -> Int64
    func deleteAllModelFiles() async throws
    func ensureVoiceDownloaded(
        _ voiceId: String,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws
    func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>)
    func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data
    func cleanupLoadedModels() async
    func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws
    func stopAudioPlayback()
}

/// 本機 TTS 朗讀引擎型別化錯誤（供使用者介面顯示淺顯中文提示）。
public enum NeuralTTSError: LocalizedError, Sendable {
    case unsupportedPlatform
    case modelNotReady
    case invalidVoiceURL(String)
    case httpStatus(Int)
    case invalidVoiceFormat(Int)
    case playbackStartFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            return "此裝置不支援本機神經加速，請使用系統朗讀。"
        case .modelNotReady:
            return "本機 TTS 朗讀模型尚未就緒，請先下載基礎模型。"
        case .invalidVoiceURL(let id):
            return "無效的聲線下載網址（\(id)）。"
        case .httpStatus(let code):
            return "下載聲線失敗（HTTP \(code)）。"
        case .invalidVoiceFormat(let row):
            return "聲線檔格式驗證失敗（第 \(row) 列）。"
        case .playbackStartFailed:
            return "無法播放本機 TTS 朗讀音訊。"
        }
    }
}

/// Intel 機型或未啟用本機神經引擎時的降級空後端（不載入 FluidAudio）。
@MainActor
public final class UnsupportedNeuralTTSBackend: NeuralTTSBackend {
    public init() {}

    public func inspectInitialModelState() -> NeuralTTSModelState { .notDownloaded }
    public func downloadedVoiceIds() -> Set<String> { [] }

    public func downloadAndCompileBaseModel(
        onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
    ) async throws -> Int64 {
        throw NeuralTTSError.unsupportedPlatform
    }

    public func deleteAllModelFiles() async throws {}

    public func ensureVoiceDownloaded(
        _ voiceId: String,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        throw NeuralTTSError.unsupportedPlatform
    }

    public func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {}

    public func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
        throw NeuralTTSError.unsupportedPlatform
    }

    public func cleanupLoadedModels() async {}
    public func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws {}
    public func stopAudioPlayback() {}
}

// MARK: - AVAudioPlayer Wrapper

@MainActor
private final class WAVAudioPlayerDelegateProxy: NSObject, AVAudioPlayerDelegate {
    var onFinished: (@MainActor () -> Void)?

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.onFinished?()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        Task { @MainActor [weak self] in
            self?.onFinished?()
        }
    }
}

// MARK: - Apple Silicon Real FluidAudio Kokoro-82M ANE-v3 Backend

#if arch(arm64)
@MainActor
public final class FluidAudioKokoroBackend: NeuralTTSBackend {
    public static let expectedDownloadBytes: Int64 = NeuralTTSModelState.expectedDownloadBytes
    private static let readyMarkerFileName = ".glossa-kokoro-v3-ready"
    private static let voiceBaseRevision = "006395f65025af251858b1ab0a7178a6a1e73f9f"
    private static let voiceRepo = "FluidInference/kokoro-82m-coreml"

    public let modelsDirectory: URL
    private var manager: KokoroAneManager? = nil
    private var britishLexiconCache: LexiconAssetCache? = nil
    private var britishPhonemizer: BritishEnglishPhonemizer? = nil
    private var cachedVocabPunctuation: Set<Character>? = nil
    private var cachedAllowedTokens: Set<String>? = nil

    private var audioPlayer: AVAudioPlayer? = nil
    private let audioDelegate = WAVAudioPlayerDelegateProxy()

    public static func defaultModelsDirectory() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Glossa", isDirectory: true)
            .appendingPathComponent("TTSModels", isDirectory: true)
    }

    public init(modelsDirectory: URL = FluidAudioKokoroBackend.defaultModelsDirectory()) {
        self.modelsDirectory = modelsDirectory
    }

    private func ensureManager() -> KokoroAneManager {
        if let manager { return manager }
        let created = KokoroAneManager(
            variant: .english,
            defaultVoice: NeuralVoiceCatalog.defaultVoiceId,
            directory: modelsDirectory,
            version: .v3
        )
        self.manager = created
        return created
    }

    private var readyMarkerURL: URL {
        modelsDirectory.appendingPathComponent(Self.readyMarkerFileName)
    }

    /// 尋找 `<modelsDirectory>/kokoro-82m-coreml/ANE-v3/<revision>/en` 目錄（不依賴硬編碼 revision）。
    private func resolveV3EnglishRoot() -> URL? {
        let fm = FileManager.default
        let releasesDir = modelsDirectory.appendingPathComponent("kokoro-82m-coreml/ANE-v3", isDirectory: true)
        guard let entries = try? fm.contentsOfDirectory(
            at: releasesDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for entry in entries {
            let enDir = entry.appendingPathComponent("en", isDirectory: true)
            if fm.fileExists(atPath: enDir.appendingPathComponent("vocab.json").path) {
                return enDir
            }
        }
        return nil
    }

    public func inspectInitialModelState() -> NeuralTTSModelState {
        let fm = FileManager.default
        guard fm.fileExists(atPath: readyMarkerURL.path),
              let enRoot = resolveV3EnglishRoot(),
              fm.fileExists(atPath: enRoot.appendingPathComponent("fast/KokoroAlbert_32.mlmodelc/coremldata.bin").path)
        else {
            return .notDownloaded
        }
        let diskBytes = Self.computeDirectorySize(at: modelsDirectory)
        return .ready(diskSizeBytes: diskBytes)
    }

    public func downloadedVoiceIds() -> Set<String> {
        guard let enRoot = resolveV3EnglishRoot() else { return [] }
        let fm = FileManager.default
        var found: Set<String> = []
        if fm.fileExists(atPath: enRoot.appendingPathComponent("\(NeuralVoiceCatalog.defaultVoiceId).bin").path) {
            found.insert(NeuralVoiceCatalog.defaultVoiceId)
        }
        let voicesDir = enRoot.appendingPathComponent("voices", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(at: voicesDir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "bin" {
                let voiceId = file.deletingPathExtension().lastPathComponent
                if !voiceId.isEmpty {
                    found.insert(voiceId)
                }
            }
        }
        return found
    }

    public func downloadAndCompileBaseModel(
        onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
    ) async throws -> Int64 {
        let fm = FileManager.default
        try fm.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        try? fm.removeItem(at: readyMarkerURL)

        let expectedTotal = Self.expectedDownloadBytes
        onStateChange(.downloading(progress: 0.02, bytesReceived: 0, bytesTotal: expectedTotal))

        // 背景定時監看磁碟下載量與編譯進度，並綁定父任務取消（避免取消後仍覆寫狀態）。
        let monitorDir = modelsDirectory
        let monitorTask = Task { @MainActor in
            var enteredCompiling = false
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { break }

                let stats = Self.inspectDownloadAndCompileStats(in: monitorDir)
                if stats.compiledCount > 0 && stats.sourcePackageCount > 0 {
                    enteredCompiling = true
                    let compileRatio = min(0.95, max(0.08, Double(stats.compiledCount) / Double(max(stats.sourcePackageCount, 8))))
                    onStateChange(.compiling(progress: compileRatio))
                } else if !enteredCompiling {
                    let received = min(stats.totalBytes, expectedTotal)
                    let frac = min(0.95, max(0.02, Double(received) / Double(expectedTotal)))
                    onStateChange(.downloading(progress: frac, bytesReceived: received, bytesTotal: expectedTotal))
                }
            }
        }

        defer { monitorTask.cancel() }

        return try await withTaskCancellationHandler {
            let activeManager = ensureManager()
            do {
                try Task.checkCancellation()
                try await KokoroAneResourceDownloader.ensureG2PAssets(directory: modelsDirectory)
                try Task.checkCancellation()
                _ = await KokoroAneResourceDownloader.ensureEnglishLexicon(directory: modelsDirectory, british: false)
                _ = await KokoroAneResourceDownloader.ensureEnglishLexicon(directory: modelsDirectory, british: true)
                try Task.checkCancellation()

                try await activeManager.initialize(prewarm: .stages)
                try Task.checkCancellation()

                monitorTask.cancel()
                onStateChange(.compiling(progress: 0.96))

                Self.pruneCompiledSourcePackages(in: modelsDirectory)

                try Data("v3-ready\n".utf8).write(to: readyMarkerURL, options: [.atomic])
                let finalSize = Self.computeDirectorySize(at: modelsDirectory)
                onStateChange(.ready(diskSizeBytes: finalSize))
                return finalSize
            } catch is CancellationError {
                monitorTask.cancel()
                await activeManager.cleanup()
                manager = nil
                throw CancellationError()
            } catch {
                monitorTask.cancel()
                await activeManager.cleanup()
                manager = nil
                throw error
            }
        } onCancel: {
            monitorTask.cancel()
        }
    }

    public func deleteAllModelFiles() async throws {
        stopAudioPlayback()
        if let existing = manager {
            await existing.cleanup()
        }
        manager = nil
        britishLexiconCache = nil
        britishPhonemizer = nil
        cachedVocabPunctuation = nil
        cachedAllowedTokens = nil
        let fm = FileManager.default
        if fm.fileExists(atPath: modelsDirectory.path) {
            try fm.removeItem(at: modelsDirectory)
        }
    }

    public func ensureVoiceDownloaded(
        _ voiceId: String,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        guard let enRoot = resolveV3EnglishRoot() else {
            throw NeuralTTSError.modelNotReady
        }

        let fm = FileManager.default
        if voiceId == NeuralVoiceCatalog.defaultVoiceId,
           fm.fileExists(atPath: enRoot.appendingPathComponent("\(voiceId).bin").path)
        {
            onProgress(1.0)
            return
        }

        let voicesDir = enRoot.appendingPathComponent("voices", isDirectory: true)
        let localURL = voicesDir.appendingPathComponent("\(voiceId).bin")
        if fm.fileExists(atPath: localURL.path) {
            onProgress(1.0)
            return
        }

        try Task.checkCancellation()
        onProgress(0.08)

        guard let url = URL(
            string: "https://huggingface.co/\(Self.voiceRepo)/resolve/\(Self.voiceBaseRevision)/voices/\(voiceId).json"
        ) else {
            throw NeuralTTSError.invalidVoiceURL(voiceId)
        }

        // 在背景執行緒進行網路串流讀取與 JSON → 二進位轉換，避免阻塞主執行緒 UI 與迷你進度條。
        let workerTask = Task.detached(priority: .userInitiated) { () throws -> Data in
            let (bytes, response) = try await URLSession.shared.bytes(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NeuralTTSError.httpStatus(http.statusCode)
            }

            let expected = max(response.expectedContentLength, 520_000)
            var data = Data()
            data.reserveCapacity(Int(expected))
            var lastReported: Double = 0.08

            for try await byte in bytes {
                try Task.checkCancellation()
                data.append(byte)
                if data.count % 16_384 == 0 {
                    let ratio = min(0.92, max(0.10, Double(data.count) / Double(expected)))
                    if ratio - lastReported >= 0.04 {
                        lastReported = ratio
                        await MainActor.run { onProgress(ratio) }
                    }
                }
            }

            try Task.checkCancellation()
            await MainActor.run { onProgress(0.95) }
            return try Self.encodeKokoroVoiceJSONToBinary(data)
        }

        let binaryData = try await withTaskCancellationHandler {
            try await workerTask.value
        } onCancel: {
            workerTask.cancel()
        }

        try Task.checkCancellation()
        try fm.createDirectory(at: voicesDir, withIntermediateDirectories: true)
        try binaryData.write(to: localURL, options: [.atomic])
        onProgress(1.0)
    }

    public func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
        guard let enRoot = resolveV3EnglishRoot() else { return }
        let fm = FileManager.default
        let voicesDir = enRoot.appendingPathComponent("voices", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(at: voicesDir, includingPropertiesForKeys: nil) else {
            return
        }
        var protected = keptVoiceIds
        protected.insert(NeuralVoiceCatalog.defaultVoiceId)
        for file in files where file.pathExtension == "bin" {
            let id = file.deletingPathExtension().lastPathComponent
            if !protected.contains(id) {
                try? fm.removeItem(at: file)
            }
        }
    }

    public func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
        try Task.checkCancellation()
        let activeManager = ensureManager()
        if !(await activeManager.isAvailable()) {
            try await activeManager.initialize()
        }
        try Task.checkCancellation()

        if NeuralVoiceCatalog.isBritish(voiceId: voiceId),
           let phonemizer = await ensureBritishPhonemizer()
        {
            let normalized = NemoTextNormalizer.normalize(text, language: .english)
            let gbPhonemes = try await phonemizer.phonemize(normalized) { [activeManager] oovWord in
                try? await activeManager.englishPhonemes(for: oovWord)
            }
            if !gbPhonemes.isEmpty {
                let chunks = Self.chunkPhonemes(gbPhonemes, maxLength: 480)
                if chunks.count == 1 {
                    return try await activeManager.synthesizeFromPhonemes(chunks[0], voice: voiceId, speed: speed)
                } else if chunks.count > 1 {
                    var wavChunks: [Data] = []
                    for chunk in chunks {
                        try Task.checkCancellation()
                        wavChunks.append(try await activeManager.synthesizeFromPhonemes(chunk, voice: voiceId, speed: speed))
                    }
                    return Self.concatenatePCM16WAVs(wavChunks)
                }
            }
        }

        return try await activeManager.synthesize(text: text, voice: voiceId, speed: speed)
    }

    public func cleanupLoadedModels() async {
        if let existing = manager {
            await existing.cleanup()
        }
        manager = nil
        britishLexiconCache = nil
        britishPhonemizer = nil
        cachedVocabPunctuation = nil
        cachedAllowedTokens = nil
    }

    public func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws {
        stopAudioPlayback()
        let player = try AVAudioPlayer(data: data)
        audioDelegate.onFinished = { [weak self] in
            Task { @MainActor [weak self] in
                self?.audioPlayer = nil
            }
            onFinish()
        }
        player.delegate = audioDelegate
        player.prepareToPlay()
        audioPlayer = player
        guard player.play() else {
            audioPlayer = nil
            throw NeuralTTSError.playbackStartFailed
        }
    }

    public func stopAudioPlayback() {
        audioDelegate.onFinished = nil
        if let player = audioPlayer {
            if player.isPlaying {
                player.stop()
            }
            audioPlayer = nil
        }
    }

    // MARK: - British Lexicon Helper

    private func ensureBritishPhonemizer() async -> BritishEnglishPhonemizer? {
        if let cached = britishPhonemizer { return cached }
        guard let enRoot = resolveV3EnglishRoot() else { return nil }
        let vocabURL = enRoot.appendingPathComponent("vocab.json")
        guard let vocab = try? KokoroAneVocab.load(from: vocabURL) else { return nil }

        let allowedTokens: Set<String>
        let punctuation: Set<Character>
        if let cachedAllowedTokens, let cachedVocabPunctuation {
            allowedTokens = cachedAllowedTokens
            punctuation = cachedVocabPunctuation
        } else {
            allowedTokens = Set(vocab.map.keys.map(String.init))
            punctuation = Set(vocab.map.keys.filter { !$0.isLetter && !$0.isNumber && !$0.isWhitespace })
            cachedAllowedTokens = allowedTokens
            cachedVocabPunctuation = punctuation
        }

        guard let kokoroDir = await KokoroAneResourceDownloader.ensureEnglishLexicon(
            directory: modelsDirectory,
            british: true
        ) else {
            return nil
        }

        let lexiconCache: LexiconAssetCache
        if let existing = britishLexiconCache {
            lexiconCache = existing
        } else {
            let created = LexiconAssetCache()
            britishLexiconCache = created
            lexiconCache = created
        }

        do {
            try await lexiconCache.ensureLoaded(
                kokoroDirectory: kokoroDir,
                allowedTokens: allowedTokens,
                fileName: LexiconAssetCache.englishFileName(british: true)
            )
            let maps = await lexiconCache.lexicons()
            let phonemizer = BritishEnglishPhonemizer(
                wordToPhonemes: maps.word,
                caseSensitiveWordToPhonemes: maps.caseSensitive,
                allowedPunctuation: punctuation
            )
            britishPhonemizer = phonemizer
            return phonemizer
        } catch {
            return nil
        }
    }

    // MARK: - Static Disk & Format Helpers

    private nonisolated static func encodeKokoroVoiceJSONToBinary(_ json: Data) throws -> Data {
        let rows = try JSONDecoder().decode([String: [Float]].self, from: json)
        let expectedRows = KokoroAneConstants.voicePackRows
        let expectedCols = KokoroAneConstants.voicePackCols
        var output = Data(capacity: expectedRows * expectedCols * 4)
        for index in 1...expectedRows {
            guard let row = rows[String(index)],
                  row.count == expectedCols,
                  row.allSatisfy(\.isFinite)
            else {
                throw NeuralTTSError.invalidVoiceFormat(index)
            }
            for value in row {
                var bits = value.bitPattern.littleEndian
                withUnsafeBytes(of: &bits) { output.append(contentsOf: $0) }
            }
        }
        return output
    }

    private struct DiskStats {
        var totalBytes: Int64 = 0
        var sourcePackageCount: Int = 0
        var compiledCount: Int = 0
    }

    private static func inspectDownloadAndCompileStats(in root: URL) -> DiskStats {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return DiskStats()
        }
        var stats = DiskStats()
        for case let url as URL in enumerator {
            let ext = url.pathExtension
            if ext == "mlpackage" {
                stats.sourcePackageCount += 1
            } else if ext == "mlmodelc" {
                if fm.fileExists(atPath: url.appendingPathComponent("coremldata.bin").path) {
                    stats.compiledCount += 1
                }
            }
            if let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]),
               values.isDirectory != true,
               let size = values.fileSize
            {
                stats.totalBytes += Int64(size)
            }
        }
        return stats
    }

    /// 編譯完成後移除已有對應 `.mlmodelc/coremldata.bin` 的原始 `.mlpackage`，節省約一半磁碟空間（ADR-0009）。
    public static func pruneCompiledSourcePackages(in root: URL) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        var candidates: [URL] = []
        for case let url as URL in enumerator {
            if url.pathExtension == "mlpackage" {
                candidates.append(url)
                enumerator.skipDescendants()
            }
        }
        for pkgURL in candidates {
            let compiledURL = pkgURL.deletingPathExtension().appendingPathExtension("mlmodelc")
            if fm.fileExists(atPath: compiledURL.appendingPathComponent("coremldata.bin").path) {
                try? fm.removeItem(at: pkgURL)
            }
        }
    }

    public static func computeDirectorySize(at root: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]),
               values.isDirectory != true,
               let size = values.fileSize
            {
                total += Int64(size)
            }
        }
        return total
    }

    private static func chunkPhonemes(_ phonemes: String, maxLength: Int) -> [String] {
        guard phonemes.unicodeScalars.count > maxLength else { return [phonemes] }
        let words = phonemes.split(separator: " ")
        var chunks: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? String(word) : "\(current) \(word)"
            if candidate.unicodeScalars.count > maxLength, !current.isEmpty {
                chunks.append(current)
                current = String(word)
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// 串接多段同格式 24 kHz 16-bit PCM WAV（44-byte 標準標頭）。
    private static func concatenatePCM16WAVs(_ wavs: [Data]) -> Data {
        guard let first = wavs.first, first.count >= 44 else { return wavs.first ?? Data() }
        var pcm = Data()
        for wav in wavs where wav.count > 44 {
            pcm.append(wav.subdata(in: 44..<wav.count))
        }
        var header = first.subdata(in: 0..<44)
        var dataSize = UInt32(clamping: pcm.count).littleEndian
        var riffSize = UInt32(clamping: 36 + pcm.count).littleEndian
        header.replaceSubrange(4..<8, with: withUnsafeBytes(of: &riffSize) { Data($0) })
        header.replaceSubrange(40..<44, with: withUnsafeBytes(of: &dataSize) { Data($0) })
        header.append(pcm)
        return header
    }
}
#endif
