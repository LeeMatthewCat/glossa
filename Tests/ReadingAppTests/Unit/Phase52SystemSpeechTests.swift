import Foundation
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-2.1 (#121): 系統朗讀英文聲線分組、移除聲線自動退回、單一工作階段即時中斷與平台分流測試（零真實音訊播放）。
@MainActor
final class Phase52SystemSpeechTests: XCTestCase {

    private final class FakeSystemSpeechBackend: SystemSpeechBackend {
        struct UtteranceRecord: Equatable {
            let text: String
            let voiceIdentifier: String?
            let rate: Float
        }

        var installedVoices: [SystemVoiceDescriptor]
        var spoken: [UtteranceRecord] = []
        var stopCount: Int = 0
        var pendingFinishCallbacks: [@Sendable () -> Void] = []

        init(installedVoices: [SystemVoiceDescriptor]) {
            self.installedVoices = installedVoices
        }

        func availableEnglishVoices() -> [SystemVoiceDescriptor] {
            installedVoices
        }

        func speak(
            text: String,
            voiceIdentifier: String?,
            rate: Float,
            onFinish: @escaping @Sendable () -> Void
        ) {
            spoken.append(UtteranceRecord(text: text, voiceIdentifier: voiceIdentifier, rate: rate))
            pendingFinishCallbacks.append(onFinish)
        }

        func stopImmediately() {
            stopCount += 1
        }
    }

    func testSystemVoicesGroupByAccentAndResolveFallbackWhenSavedVoiceUnavailable() {
        let voices: [SystemVoiceDescriptor] = [
            SystemVoiceDescriptor(id: "en-us-samantha", name: "Samantha", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "en-us-ava", name: "Ava (Premium)", language: "en-US", qualityRank: 3),
            SystemVoiceDescriptor(id: "en-gb-daniel", name: "Daniel", language: "en-GB", qualityRank: 2),
            SystemVoiceDescriptor(id: "en-au-karen", name: "Karen", language: "en-AU", qualityRank: 1),
            SystemVoiceDescriptor(id: "en-ie-moira", name: "Moira", language: "en-IE", qualityRank: 1)
        ]

        XCTAssertEqual(voices[0].accentGroup, .american)
        XCTAssertEqual(voices[2].accentGroup, .british)
        XCTAssertEqual(voices[3].accentGroup, .otherEnglish)
        XCTAssertEqual(voices[4].accentGroup, .otherEnglish)

        let backend = FakeSystemSpeechBackend(installedVoices: voices)
        let service = SystemSpeechService(backend: backend)
        service.speechRate = .slightlyFast

        // 1. Selected installed British voice is used directly
        service.selectedVoiceIdentifier = "en-gb-daniel"
        service.speak("Good morning.")
        XCTAssertEqual(backend.spoken.last?.voiceIdentifier, "en-gb-daniel")
        XCTAssertEqual(backend.spoken.last?.rate, SystemSpeechService.utteranceRate(for: .slightlyFast))

        // 2. Removed/missing voice safely falls back to default US English voice (never silent or crashing)
        service.selectedVoiceIdentifier = "com.apple.voice.removed.en-GB.Ghost"
        service.speak("Fallback sentence.")
        XCTAssertEqual(backend.spoken.last?.voiceIdentifier, "en-us-ava", "Should fall back to best available US English voice")

        // 3. Even when backend reports zero installed voices, speak still forwards nil identifier safely
        backend.installedVoices = []
        service.speak("Still speaks with OS default.")
        XCTAssertNil(backend.spoken.last?.voiceIdentifier)
        XCTAssertTrue(service.isSpeaking)
    }

    func testRapidPlaybackSwitchImmediatelyStopsPreviousAndIgnoresStaleFinishCallback() async {
        let voices = [
            SystemVoiceDescriptor(id: "en-us-samantha", name: "Samantha", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "en-gb-daniel", name: "Daniel", language: "en-GB", qualityRank: 2)
        ]
        let backend = FakeSystemSpeechBackend(installedVoices: voices)
        let service = SystemSpeechService(backend: backend)

        var stateChanges: [Bool] = []
        service.onSpeakingStateChanged = { stateChanges.append($0) }

        service.speak("First utterance")
        let firstCallback = backend.pendingFinishCallbacks[0]
        XCTAssertEqual(service.currentText, "First utterance")
        XCTAssertTrue(service.isSpeaking)

        // Trigger second utterance immediately -> must cut off first immediately
        service.speak("Second utterance", voiceOverride: "en-gb-daniel")
        let secondCallback = backend.pendingFinishCallbacks[1]
        XCTAssertGreaterThanOrEqual(backend.stopCount, 1)
        XCTAssertEqual(service.currentText, "Second utterance")
        XCTAssertEqual(backend.spoken.last?.voiceIdentifier, "en-gb-daniel")

        // Firing stale callback from first utterance MUST NOT flip isSpeaking to false
        firstCallback()
        await Task.yield()
        XCTAssertTrue(service.isSpeaking)
        XCTAssertEqual(service.currentText, "Second utterance")

        // Firing active second callback cleanly finishes playback
        secondCallback()
        await Task.yield()
        XCTAssertFalse(service.isSpeaking)
        XCTAssertNil(service.currentText)
        XCTAssertEqual(stateChanges.last, false)
    }

    func testPlatformCapabilitiesSupportsInjectionForAppleSiliconAndIntel() {
        let arm = SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        let intel = SpeechPlatformCapabilities(supportsLocalNeuralTTS: false)
        XCTAssertTrue(arm.supportsLocalNeuralTTS)
        XCTAssertFalse(intel.supportsLocalNeuralTTS)
        #if arch(arm64)
        XCTAssertTrue(SpeechPlatformCapabilities.current.supportsLocalNeuralTTS)
        #else
        XCTAssertFalse(SpeechPlatformCapabilities.current.supportsLocalNeuralTTS)
        #endif
    }

    func testFallbackExcludesNoveltyVoicesAndPrefersSamanthaOnEqualQualityPool() {
        let stockVoices: [SystemVoiceDescriptor] = [
            SystemVoiceDescriptor(id: "v.albert", name: "Albert", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.badnews", name: "Bad News", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.bahh", name: "Bahh", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.bells", name: "Bells", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.boing", name: "Boing", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.bubbles", name: "Bubbles", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.cellos", name: "Cellos", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.eddy", name: "Eddy", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.fred", name: "Fred", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.goodnews", name: "Good News", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.jester", name: "Jester", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.organ", name: "Organ", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.superstar", name: "Superstar", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.trinoids", name: "Trinoids", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.whisper", name: "Whisper", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.wobble", name: "Wobble", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.zarvox", name: "Zarvox", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.samantha", name: "Samantha", language: "en-US", qualityRank: 1)
        ]

        let backend = FakeSystemSpeechBackend(installedVoices: stockVoices)
        let service = SystemSpeechService(backend: backend)

        XCTAssertEqual(service.resolvedVoiceIdentifier(preferred: nil), "v.samantha")
        XCTAssertEqual(service.resolvedVoiceIdentifier(preferred: "com.apple.voice.missing"), "v.samantha")

        // 高品質等級的特效聲線與標記 isNovelty 的未知聲線仍必須被排除
        backend.installedVoices = [
            SystemVoiceDescriptor(id: "v.albert.hi", name: "Albert (Enhanced)", language: "en-US", qualityRank: 3),
            SystemVoiceDescriptor(id: "v.custom.novelty", name: "ZanyVoice", language: "en-US", qualityRank: 3, isNovelty: true),
            SystemVoiceDescriptor(id: "v.alex", name: "Alex", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.daniel", name: "Daniel", language: "en-GB", qualityRank: 2)
        ]
        XCTAssertEqual(service.resolvedVoiceIdentifier(preferred: nil), "v.alex")

        // 若所有美式英文聲線皆為特效聲線，應跨口音退回自然的英式人聲而非特效聲線
        backend.installedVoices = [
            SystemVoiceDescriptor(id: "v.albert", name: "Albert", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.zarvox", name: "Zarvox", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "v.daniel", name: "Daniel", language: "en-GB", qualityRank: 1)
        ]
        XCTAssertEqual(service.resolvedVoiceIdentifier(preferred: nil), "v.daniel")
    }
}
