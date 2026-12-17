import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-2.2 (#122): 本機 TTS 朗讀複合服務、50 筆／25 MB 記憶體重播快取、3 分鐘閒置卸載、
/// 英式聲線音素處理、連續中斷與異常安全降級測試（完全離線、零真實網路與音訊輸出）。
@MainActor
final class Phase52NeuralTTSEngineTests: XCTestCase {

    // MARK: - Test Doubles (Only at pre-agreed seams)

    private final class FakeSystemBackend: SystemSpeechBackend {
        var voices: [SystemVoiceDescriptor] = [
            SystemVoiceDescriptor(id: "en-us-samantha", name: "Samantha", language: "en-US", qualityRank: 2)
        ]
        var spokenTexts: [String] = []
        var stopCount: Int = 0
        var finishCallbacks: [@Sendable () -> Void] = []

        func availableEnglishVoices() -> [SystemVoiceDescriptor] { voices }

        func speak(text: String, voiceIdentifier: String?, rate: Float, onFinish: @escaping @Sendable () -> Void) {
            spokenTexts.append(text)
            finishCallbacks.append(onFinish)
        }

        func stopImmediately() {
            stopCount += 1
        }
    }

    private final class ManualTimerScheduler: SpeechTimerScheduling {
        final class Handle: SpeechCancellable {
            var isCancelled = false
            func cancel() { isCancelled = true }
        }

        struct ScheduledTimer {
            let delay: TimeInterval
            let handle: Handle
            let action: @MainActor () -> Void
        }

        var timers: [ScheduledTimer] = []

        func schedule(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) -> any SpeechCancellable {
            let handle = Handle()
            timers.append(ScheduledTimer(delay: seconds, handle: handle, action: action))
            return handle
        }

        func fireLatestActiveTimer() {
            guard let timer = timers.last(where: { !$0.handle.isCancelled }) else { return }
            timer.handle.isCancelled = true
            timer.action()
        }

        var activeTimerCount: Int {
            timers.filter { !$0.handle.isCancelled }.count
        }
    }

    private final class FakeNeuralBackend: NeuralTTSBackend {
        struct SynthRequest: Equatable {
            let text: String
            let voiceId: String
            let speed: Float
        }

        var initialState: NeuralTTSModelState = .ready(diskSizeBytes: 220_000_000)
        var downloadedVoices: Set<String> = ["af_heart", "bf_emma"]
        var synthRequests: [SynthRequest] = []
        var playedWAVs: [Data] = []
        var stopAudioCount: Int = 0
        var cleanupCallCount: Int = 0
        var shouldFailSynthesis: Bool = false
        var synthesizeHandler: ((String, String, Float) async throws -> Data)? = nil
        var pendingAudioFinish: [@Sendable () -> Void] = []

        func inspectInitialModelState() -> NeuralTTSModelState { initialState }
        func downloadedVoiceIds() -> Set<String> { downloadedVoices }

        func downloadAndCompileBaseModel(
            onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
        ) async throws -> Int64 {
            onStateChange(.ready(diskSizeBytes: 220_000_000))
            return 220_000_000
        }

        func deleteAllModelFiles() async throws {
            downloadedVoices = []
        }

        func ensureVoiceDownloaded(
            _ voiceId: String,
            onProgress: @escaping @MainActor (Double) -> Void
        ) async throws {
            onProgress(1.0)
            downloadedVoices.insert(voiceId)
        }

        func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
            downloadedVoices = downloadedVoices.intersection(keptVoiceIds)
        }

        func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
            synthRequests.append(SynthRequest(text: text, voiceId: voiceId, speed: speed))
            if let synthesizeHandler {
                return try await synthesizeHandler(text, voiceId, speed)
            }
            if shouldFailSynthesis {
                throw NSError(domain: "FakeNeural", code: 500, userInfo: [NSLocalizedDescriptionKey: "synthesis boom"])
            }
            return Data("WAV:\(voiceId):\(speed):\(text)".utf8)
        }

        func cleanupLoadedModels() async {
            cleanupCallCount += 1
        }

        func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws {
            playedWAVs.append(data)
            pendingAudioFinish.append(onFinish)
        }

        func stopAudioPlayback() {
            stopAudioCount += 1
        }
    }

    // MARK: - 1. LRU Cache Strict 50-entry & 25 MB Caps

    func testAudioCacheEnforces50EntryCapAnd25MBByteCapWithLRUEviction() {
        // Entry cap: 50 items max, LRU evicted first, MRU preserved on access
        var entryCache = NeuralTTSAudioCache(maxEntries: 50, maxBytes: 25 * 1024 * 1024)
        for i in 0..<50 {
            let key = NeuralTTSAudioCache.Key(text: "Sentence \(i)", voiceId: "af_heart", speechRate: .standard)
            entryCache.insert(Data(repeating: UInt8(i % 250), count: 128), for: key)
        }
        XCTAssertEqual(entryCache.count, 50)

        // Touch item 0 so item 1 becomes LRU
        let key0 = NeuralTTSAudioCache.Key(text: "Sentence 0", voiceId: "af_heart", speechRate: .standard)
        XCTAssertNotNil(entryCache.get(key0))

        // Insert 51st item -> item 1 evicted, item 0 retained
        let key50 = NeuralTTSAudioCache.Key(text: "Sentence 50", voiceId: "af_heart", speechRate: .standard)
        entryCache.insert(Data(repeating: 9, count: 128), for: key50)
        XCTAssertEqual(entryCache.count, 50)
        XCTAssertNotNil(entryCache.get(key0))
        let key1 = NeuralTTSAudioCache.Key(text: "Sentence 1", voiceId: "af_heart", speechRate: .standard)
        XCTAssertNil(entryCache.get(key1))

        // Byte cap: 25 MB max (e.g., 5 x 6 MB = 30 MB -> must evict oldest so total <= 25 MB)
        var byteCache = NeuralTTSAudioCache(maxEntries: 50, maxBytes: 25 * 1024 * 1024)
        let sixMB = 6 * 1024 * 1024
        for i in 0..<5 {
            let key = NeuralTTSAudioCache.Key(text: "Long \(i)", voiceId: "af_heart", speechRate: .standard)
            byteCache.insert(Data(count: sixMB), for: key)
        }
        XCTAssertLessThanOrEqual(byteCache.totalBytes, 25 * 1024 * 1024)
        XCTAssertEqual(byteCache.count, 4, "4 * 6 MB = 24 MB fits; 5th insert evicts oldest")
        XCTAssertNil(byteCache.get(.init(text: "Long 0", voiceId: "af_heart", speechRate: .standard)))
        XCTAssertNotNil(byteCache.get(.init(text: "Long 4", voiceId: "af_heart", speechRate: .standard)))

        // Distinct voice or speechRate produces distinct cache keys
        let slowKey = NeuralTTSAudioCache.Key(text: "Long 4", voiceId: "af_heart", speechRate: .slow)
        let britishKey = NeuralTTSAudioCache.Key(text: "Long 4", voiceId: "bf_emma", speechRate: .standard)
        XCTAssertNil(byteCache.get(slowKey))
        XCTAssertNil(byteCache.get(britishKey))
    }

    // MARK: - 2. 3-Minute Idle Auto-Unload & Zero-Wake Replay Cache

    func testIdleThreeMinuteAutoUnloadAndCacheHitPlaysWithoutWakingModel() async {
        let sysBackend = FakeSystemBackend()
        let neuralBackend = FakeNeuralBackend()
        let scheduler = ManualTimerScheduler()

        let service = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            timerScheduler: scheduler,
            idleUnloadTimeoutSeconds: 180
        )
        service.preferredEngine = .localNeural
        service.neuralVoiceId = "af_heart"
        service.speechRate = .slightlyFast

        // 1. First synthesis hits backend with mapped speed multiplier (1.08)
        service.speak("Hello neural world.")
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend.synthRequests.count, 1)
        XCTAssertEqual(neuralBackend.synthRequests[0].speed, SpeechRate.slightlyFast.rateMultiplier, accuracy: 1e-4)
        XCTAssertEqual(neuralBackend.playedWAVs.count, 1)
        XCTAssertTrue(service.isSpeaking)
        XCTAssertTrue(service.isNeuralModelLoadedInMemory)

        // Finish playback -> 180s idle timer starts
        neuralBackend.pendingAudioFinish.last?()
        await Task.yield()
        XCTAssertFalse(service.isSpeaking)
        XCTAssertEqual(scheduler.timers.last?.delay, 180)
        XCTAssertEqual(scheduler.activeTimerCount, 1)

        // 2. Fire 3-minute idle timer -> calls cleanupLoadedModels()
        scheduler.fireLatestActiveTimer()
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend.cleanupCallCount, 1)
        XCTAssertFalse(service.isNeuralModelLoadedInMemory)

        // 3. Replay SAME sentence -> cache hit plays directly WITHOUT calling synthesizeWAV or waking model
        service.speak("Hello neural world.")
        await Task.yield()
        XCTAssertEqual(neuralBackend.synthRequests.count, 1, "Cache hit must not call synthesizeWAV")
        XCTAssertEqual(neuralBackend.playedWAVs.count, 2, "Cache hit must play cached WAV immediately")
        XCTAssertFalse(service.isNeuralModelLoadedInMemory, "Cache hit must not wake unloaded neural model")

        neuralBackend.pendingAudioFinish.last?()
        await Task.yield()

        // 4. Uncached sentence -> automatically wakes model and synthesizes
        service.speak("Brand new sentence.")
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend.synthRequests.count, 2)
        XCTAssertTrue(service.isNeuralModelLoadedInMemory)
    }

    // MARK: - 3. Safe Fallback to System Speech on Failure or Unready Model

    func testSynthesisFailureAndUnreadyModelSafelyFallbackToSystemSpeech() async {
        let sysBackend = FakeSystemBackend()
        let neuralBackend = FakeNeuralBackend()
        neuralBackend.shouldFailSynthesis = true

        let service = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            timerScheduler: ManualTimerScheduler()
        )
        service.preferredEngine = .localNeural

        // Synthesis throws -> falls back to system speech cleanly
        service.speak("Recover gracefully.")
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend.synthRequests.count, 1)
        XCTAssertEqual(sysBackend.spokenTexts, ["Recover gracefully."])
        XCTAssertTrue(service.isSpeaking)

        // Finishing fallback system speech resets isSpeaking cleanly AND restarts idle unload timer if neural model was loaded
        sysBackend.finishCallbacks.last?()
        await Task.yield()
        XCTAssertFalse(service.isSpeaking)

        // Regression test: if neural model IS loaded in memory, then a later synthesis fails and falls back to system speech,
        // finishing that system fallback MUST still reschedule the 3-minute idle unload timer!
        let sysBackend3 = FakeSystemBackend()
        let neuralBackend3 = FakeNeuralBackend()
        let scheduler3 = ManualTimerScheduler()
        let service3 = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend3),
            neuralBackend: neuralBackend3,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            timerScheduler: scheduler3,
            idleUnloadTimeoutSeconds: 180
        )
        service3.preferredEngine = .localNeural
        service3.speak("Warm up model first.")
        await Task.yield()
        await Task.yield()
        XCTAssertTrue(service3.isNeuralModelLoadedInMemory)
        neuralBackend3.pendingAudioFinish.last?()
        await Task.yield()

        neuralBackend3.shouldFailSynthesis = true
        service3.speak("Trigger fallback.")
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(sysBackend3.spokenTexts, ["Trigger fallback."])
        sysBackend3.finishCallbacks.last?()
        await Task.yield()
        XCTAssertEqual(scheduler3.activeTimerCount, 1, "Fallback completion must reschedule 3-min idle unload timer")
        scheduler3.fireLatestActiveTimer()
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend3.cleanupCallCount, 1)
        XCTAssertFalse(service3.isNeuralModelLoadedInMemory)

        // Unready model (.notDownloaded) routes straight to system speech without calling neural synthesis
        let unreadyBackend = FakeNeuralBackend()
        unreadyBackend.initialState = .notDownloaded
        let sysBackend2 = FakeSystemBackend()
        let service2 = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend2),
            neuralBackend: unreadyBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            timerScheduler: ManualTimerScheduler()
        )
        service2.preferredEngine = .localNeural
        service2.speak("Before download.")
        await Task.yield()
        XCTAssertTrue(unreadyBackend.synthRequests.isEmpty)
        XCTAssertEqual(sysBackend2.spokenTexts, ["Before download."])
    }

    // MARK: - 4. British Voice Phonemization Distinct from American Lexicon

    func testBritishVoiceDetectionAndPhonemeConversion() async throws {
        XCTAssertTrue(NeuralVoiceCatalog.isBritish(voiceId: "bf_emma"))
        XCTAssertTrue(NeuralVoiceCatalog.isBritish(voiceId: "bm_george"))
        XCTAssertFalse(NeuralVoiceCatalog.isBritish(voiceId: "af_heart"))
        XCTAssertFalse(NeuralVoiceCatalog.isBritish(voiceId: "am_adam"))
        XCTAssertEqual(NeuralVoiceCatalog.allVoices.count, 28)

        let phonemizer = BritishEnglishPhonemizer(
            wordToPhonemes: [
                "water": ["w", "ˈ", "ɔ", "ː", "t", "ə"],
                "bath": ["b", "ˈ", "ɑ", "ː", "θ"],
                "schedule": ["ʃ", "ˈ", "ɛ", "d", "j", "u", "ː", "l"]
            ],
            caseSensitiveWordToPhonemes: [:],
            allowedPunctuation: [".", ",", "!", "?"]
        )

        let ipa = try await phonemizer.phonemize("Water and bath.") { word in
            // Simulate American BART fallback for OOV "and" -> "ænd"
            if word == "and" { return "ˈænd" }
            return nil
        }
        // "water" -> GB lexicon wˈɔːtə, "and" -> US æ rewritten to GB a ("ˈand"), "bath." -> GB bˈɑːθ.
        XCTAssertEqual(ipa, "wˈɔːtə ˈand bˈɑːθ.")

        // Non-rhotic & US->GB fallback rules check:
        XCTAssertEqual(BritishEnglishPhonemizer.convertAmericanToBritish("bˈɛɾəɹ"), "bˈɛtə")
        XCTAssertEqual(BritishEnglishPhonemizer.convertAmericanToBritish("kˈɑɹ"), "kˈɑː")
        XCTAssertEqual(BritishEnglishPhonemizer.convertAmericanToBritish("gˈO"), "gˈQ")
    }

    // MARK: - 5. Rapid Interruption Prevents Stale Synthesis From Playing

    func testRapidSecondSpeakCancelsInFlightFirstSynthesisAndPreventsOverlap() async {
        let sysBackend = FakeSystemBackend()
        let neuralBackend = FakeNeuralBackend()
        var firstContinuation: CheckedContinuation<Data, Error>?
        var callCount = 0
        neuralBackend.synthesizeHandler = { text, _, _ in
            callCount += 1
            if callCount == 1 {
                return try await withCheckedThrowingContinuation { cont in
                    firstContinuation = cont
                }
            }
            return Data("WAV:\(text)".utf8)
        }

        let service = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            timerScheduler: ManualTimerScheduler()
        )
        service.preferredEngine = .localNeural

        service.speak("First slow sentence.")
        await Task.yield()
        XCTAssertEqual(service.currentText, "First slow sentence.")

        // Immediately speak second sentence while first is still synthesizing
        service.speak("Second fast sentence.")
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend.playedWAVs, [Data("WAV:Second fast sentence.".utf8)])
        XCTAssertEqual(service.currentText, "Second fast sentence.")

        // Now resolve first synthesis late -> MUST NOT play over second sentence
        firstContinuation?.resume(returning: Data("WAV:First slow sentence.".utf8))
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(neuralBackend.playedWAVs, [Data("WAV:Second fast sentence.".utf8)])
        XCTAssertEqual(service.currentText, "Second fast sentence.")
    }
}
