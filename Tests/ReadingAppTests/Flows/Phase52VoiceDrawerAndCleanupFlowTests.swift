import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-2.4 (#124): 內嵌雙欄聲線抽屜篩選搜尋、28 組按需下載試聽、嚴格單聲道中斷、
/// 離開設定頁／切換分頁／收合抽屜自動清理未選暫存檔與雙引擎獨立記憶聲線測試。
@MainActor
final class Phase52VoiceDrawerAndCleanupFlowTests: XCTestCase {

    private final class FakeSystemBackend: SystemSpeechBackend {
        var voices: [SystemVoiceDescriptor] = [
            SystemVoiceDescriptor(id: "en-us-samantha", name: "Samantha", language: "en-US", qualityRank: 1),
            SystemVoiceDescriptor(id: "en-us-ava", name: "Ava", language: "en-US", qualityRank: 3),
            SystemVoiceDescriptor(id: "en-gb-daniel", name: "Daniel", language: "en-GB", qualityRank: 2),
            SystemVoiceDescriptor(id: "en-au-karen", name: "Karen", language: "en-AU", qualityRank: 1)
        ]
        var spokenVoiceIds: [String?] = []
        var stopCount: Int = 0
        var pendingFinish: [@Sendable () -> Void] = []

        func availableEnglishVoices() -> [SystemVoiceDescriptor] { voices }
        func speak(text: String, voiceIdentifier: String?, rate: Float, onFinish: @escaping @Sendable () -> Void) {
            spokenVoiceIds.append(voiceIdentifier)
            pendingFinish.append(onFinish)
        }
        func stopImmediately() { stopCount += 1 }
    }

    private final class ScriptedVoiceNeuralBackend: NeuralTTSBackend {
        var downloadedVoices: Set<String> = ["af_heart"]
        var activeVoiceDownloads: [String: CheckedContinuation<Void, Error>] = [:]
        var suspendVoiceDownloadIds: Set<String> = []
        var progressLog: [(String, Double)] = []
        var synthesizedVoiceIds: [String] = []
        var playedWAVCount: Int = 0
        var stopAudioCount: Int = 0
        var cleanupKeptSets: [Set<String>] = []

        func inspectInitialModelState() -> NeuralTTSModelState { .ready(diskSizeBytes: 210_000_000) }
        func downloadedVoiceIds() -> Set<String> { downloadedVoices }

        func downloadAndCompileBaseModel(
            onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
        ) async throws -> Int64 {
            210_000_000
        }

        func deleteAllModelFiles() async throws { downloadedVoices = [] }

        func ensureVoiceDownloaded(
            _ voiceId: String,
            onProgress: @escaping @MainActor (Double) -> Void
        ) async throws {
            progressLog.append((voiceId, 0.25))
            onProgress(0.25)
            if suspendVoiceDownloadIds.contains(voiceId) {
                try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                        activeVoiceDownloads[voiceId] = cont
                    }
                } onCancel: {
                    Task { @MainActor [weak self] in
                        self?.activeVoiceDownloads.removeValue(forKey: voiceId)?.resume(throwing: CancellationError())
                    }
                }
            }
            try Task.checkCancellation()
            progressLog.append((voiceId, 1.0))
            onProgress(1.0)
            downloadedVoices.insert(voiceId)
        }

        func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
            var protected = keptVoiceIds
            protected.insert("af_heart")
            cleanupKeptSets.append(protected)
            downloadedVoices = downloadedVoices.intersection(protected)
        }

        func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
            synthesizedVoiceIds.append(voiceId)
            return Data("WAV:\(voiceId):\(text)".utf8)
        }

        func cleanupLoadedModels() async {}

        func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws {
            playedWAVCount += 1
        }

        func stopAudioPlayback() {
            stopAudioCount += 1
        }
    }

    private static func makeService() throws -> ReadingService {
        ReadingService(userDB: try UserDatabase(path: ":memory:"))
    }

    // MARK: - 1. 28 Neural Voices Grouping & Live Search + System Voices Grouping & Search

    func testTwentyEightNeuralVoicesAndSystemVoicesFilterAndSearch() {
        XCTAssertEqual(NeuralVoiceCatalog.allVoices.count, 28)
        XCTAssertEqual(NeuralVoiceCatalog.voices(in: .americanFemale).count, 11)
        XCTAssertEqual(NeuralVoiceCatalog.voices(in: .americanMale).count, 9)
        XCTAssertEqual(NeuralVoiceCatalog.voices(in: .britishFemale).count, 4)
        XCTAssertEqual(NeuralVoiceCatalog.voices(in: .britishMale).count, 4)

        let defaultVoice = NeuralVoiceCatalog.descriptor(for: "af_heart")
        XCTAssertEqual(defaultVoice?.isDefault, true)

        // Search by display name, ID prefix, and Chinese accent label
        let emmaSearch = SpeechSettingsPresentationHelper.filterNeuralVoices(group: nil, query: "emma")
        XCTAssertEqual(emmaSearch.map(\.id), ["bf_emma"])

        let britishSearch = SpeechSettingsPresentationHelper.filterNeuralVoices(group: nil, query: "英式")
        XCTAssertEqual(britishSearch.count, 8)

        let britishMaleFiltered = SpeechSettingsPresentationHelper.filterNeuralVoices(group: .britishMale, query: "george")
        XCTAssertEqual(britishMaleFiltered.map(\.id), ["bm_george"])

        // System voices grouping & search
        let sysVoices = FakeSystemBackend().voices
        XCTAssertEqual(SpeechSettingsPresentationHelper.filterSystemVoices(sysVoices, group: .american, query: "").count, 2)
        XCTAssertEqual(SpeechSettingsPresentationHelper.filterSystemVoices(sysVoices, group: .british, query: "").count, 1)
        XCTAssertEqual(SpeechSettingsPresentationHelper.filterSystemVoices(sysVoices, group: .otherEnglish, query: "").count, 1)
        XCTAssertEqual(SpeechSettingsPresentationHelper.filterSystemVoices(sysVoices, group: nil, query: "en-AU").map(\.id), ["en-au-karen"])
    }

    // MARK: - 2. On-Demand Voice Download + Strict Single-Channel Interruption

    func testOnDemandDownloadAndStrictSingleChannelInterruptionCancelsOldDownloadAndCutsAudio() async throws {
        let service = try Self.makeService()
        let sysBackend = FakeSystemBackend()
        let neuralBackend = ScriptedVoiceNeuralBackend()
        neuralBackend.suspendVoiceDownloadIds = ["bf_emma"]

        let speech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let appState = AppState(service: service, speechService: speech)
        appState.selectSpeechEngine(.localNeural)

        // 1. Start playing default voice af_heart (no download needed)
        appState.selectNeuralSpeechVoice("af_heart", previewText: SettingsView.speechPreviewSentence)
        await Task.yield()
        await Task.yield()
        XCTAssertTrue(appState.isSpeaking)
        XCTAssertEqual(neuralBackend.playedWAVCount, 1)

        // 2. While af_heart is playing, click bf_emma (needs download -> suspends)
        // MUST immediately cut off af_heart audio AND start downloading bf_emma!
        let stopsBefore = neuralBackend.stopAudioCount
        appState.selectNeuralSpeechVoice("bf_emma", previewText: SettingsView.speechPreviewSentence)
        await Task.yield()
        XCTAssertGreaterThan(neuralBackend.stopAudioCount, stopsBefore, "Previous audio must be cut off immediately")
        XCTAssertEqual(speech.downloadingVoiceId, "bf_emma")
        XCTAssertGreaterThan(speech.voiceDownloadProgress, 0)

        // 3. While bf_emma is STILL downloading, user clicks bm_george (fast download)
        // MUST cancel bf_emma's download immediately and only synthesize/play bm_george!
        appState.selectNeuralSpeechVoice("bm_george", previewText: SettingsView.speechPreviewSentence)
        for _ in 0..<8 { await Task.yield() }
        XCTAssertNil(speech.downloadingVoiceId)
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, "bm_george")
        XCTAssertEqual(neuralBackend.synthesizedVoiceIds.last, "bm_george")
        XCTAssertFalse(neuralBackend.synthesizedVoiceIds.contains("bf_emma"), "Cancelled voice download must never synthesize or overlap")
        XCTAssertTrue(neuralBackend.downloadedVoices.contains("bm_george"))
    }

    // MARK: - 3. Temp Voice Auto-Cleanup on Collapse / Tab Switch / Leaving Settings + Dual-Engine Memory

    func testTempVoicesPreservedDuringComparisonAndAutoCleanedOnTabSwitchOrLeavePlusIndependentEngineMemory() async throws {
        let service = try Self.makeService()
        let sysBackend = FakeSystemBackend()
        let neuralBackend = ScriptedVoiceNeuralBackend()

        let speech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let appState = AppState(service: service, speechService: speech)
        appState.destination = .settings
        appState.selectedSettingsTab = .speechAndQuiz
        appState.selectSpeechEngine(.localNeural)

        // Preview 3 different voices while drawer is open (A/B comparison)
        appState.selectNeuralSpeechVoice("bf_emma", previewText: "Preview 1")
        for _ in 0..<6 { await Task.yield() }
        appState.selectNeuralSpeechVoice("bm_george", previewText: "Preview 2")
        for _ in 0..<6 { await Task.yield() }
        appState.selectNeuralSpeechVoice("af_bella", previewText: "Preview 3")
        for _ in 0..<6 { await Task.yield() }

        // All 3 + default af_heart remain cached temporarily during comparison
        XCTAssertEqual(neuralBackend.downloadedVoices, ["af_heart", "bf_emma", "bm_george", "af_bella"])
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, "af_bella")
        XCTAssertTrue(appState.isSpeaking)

        // Switch settings tab away from speechAndQuiz -> auto-cleans unused temp voices & stops preview!
        appState.selectedSettingsTab = .appearance
        XCTAssertFalse(appState.isSpeaking, "Switching settings tab must stop active preview")
        XCTAssertEqual(
            neuralBackend.downloadedVoices,
            ["af_heart", "af_bella"],
            "Only active voice (af_bella) and default (af_heart) must survive cleanup"
        )

        // Return to speech tab, preview another voice, then leave Settings completely -> cleans again!
        appState.selectedSettingsTab = .speechAndQuiz
        appState.selectNeuralSpeechVoice("bf_lily", previewText: "Preview 4")
        for _ in 0..<6 { await Task.yield() }
        XCTAssertEqual(neuralBackend.downloadedVoices, ["af_heart", "af_bella", "bf_lily"])

        appState.destination = .articles
        XCTAssertFalse(appState.isSpeaking)
        XCTAssertEqual(neuralBackend.downloadedVoices, ["af_heart", "bf_lily"])

        // Dual-engine independent voice memory:
        // TTS voice is currently bf_lily; switch to system speech and pick en-gb-daniel
        appState.selectSpeechEngine(.system)
        appState.selectSystemSpeechVoice("en-gb-daniel")
        XCTAssertEqual(appState.preferences.systemSpeechVoiceId, "en-gb-daniel")
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, "bf_lily")

        // Switch back to TTS -> automatically restores bf_lily
        appState.selectSpeechEngine(.localNeural)
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, "bf_lily")
        XCTAssertEqual(speech.neuralVoiceId, "bf_lily")

        // Switch back to system -> automatically restores en-gb-daniel
        appState.selectSpeechEngine(.system)
        XCTAssertEqual(appState.preferences.systemSpeechVoiceId, "en-gb-daniel")
        XCTAssertEqual(speech.systemVoiceId, "en-gb-daniel")
    }

    // MARK: - 4. Expanded Inline 2-Column Drawer Renders Across Themes

    func testExpandedInlineVoiceDrawerRendersForBothEnginesAcrossAllThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let service = try Self.makeService()
        let speech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: FakeSystemBackend()),
            neuralBackend: ScriptedVoiceNeuralBackend(),
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let appState = AppState(service: service, speechService: speech)

        for engine in [SpeechEngineKind.localNeural, SpeechEngineKind.system] {
            appState.selectSpeechEngine(engine)
            for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
                appState.updatePreferences { $0.theme = theme }
                let host = NSHostingView(
                    rootView: SpeechSettingsSectionView(
                        appState: appState,
                        palette: appState.palette,
                        initiallyExpanded: true
                    )
                    .preferredColorScheme(appState.palette.colorScheme)
                )
                host.frame = NSRect(origin: .zero, size: NSSize(width: 780, height: 1100))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 0)
            }
        }
    }
}
