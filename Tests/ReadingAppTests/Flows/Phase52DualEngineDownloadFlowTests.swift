import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

/// Phase 5-2.3 (#123): 設定頁方案 B 雙引擎卡片與模型兩階段下載／編譯／取消／重試／刪除流程與 Intel 隱藏分流測試。
@MainActor
final class Phase52DualEngineDownloadFlowTests: XCTestCase {

    private final class ScriptedSystemBackend: SystemSpeechBackend {
        var spoken: [String] = []
        func availableEnglishVoices() -> [SystemVoiceDescriptor] {
            [
                SystemVoiceDescriptor(id: "en-us-samantha", name: "Samantha", language: "en-US", qualityRank: 1),
                SystemVoiceDescriptor(id: "en-gb-daniel", name: "Daniel", language: "en-GB", qualityRank: 2)
            ]
        }
        func speak(text: String, voiceIdentifier: String?, rate: Float, onFinish: @escaping @Sendable () -> Void) {
            spoken.append(text)
            onFinish()
        }
        func stopImmediately() {}
    }

    private final class ScriptedNeuralBackend: NeuralTTSBackend {
        enum Mode {
            case suspendUntilCancelled
            case failWithError(Error)
            case succeedAfterTwoStages(diskBytes: Int64)
        }

        var initialState: NeuralTTSModelState = .notDownloaded
        var mode: Mode = .succeedAfterTwoStages(diskBytes: 215_000_000)
        var downloadedVoices: Set<String> = []
        var deleteCallCount: Int = 0
        var recordedStates: [NeuralTTSModelState] = []

        func inspectInitialModelState() -> NeuralTTSModelState { initialState }
        func downloadedVoiceIds() -> Set<String> { downloadedVoices }

        func downloadAndCompileBaseModel(
            onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
        ) async throws -> Int64 {
            switch mode {
            case .suspendUntilCancelled:
                let downloading = NeuralTTSModelState.downloading(
                    progress: 0.35,
                    bytesReceived: 150_000_000,
                    bytesTotal: 425_000_000
                )
                recordedStates.append(downloading)
                onStateChange(downloading)
                try await Task.sleep(nanoseconds: 60_000_000_000)
                return 0

            case .failWithError(let err):
                let downloading = NeuralTTSModelState.downloading(
                    progress: 0.2,
                    bytesReceived: 85_000_000,
                    bytesTotal: 425_000_000
                )
                recordedStates.append(downloading)
                onStateChange(downloading)
                throw err

            case .succeedAfterTwoStages(let diskBytes):
                let step1 = NeuralTTSModelState.downloading(
                    progress: 0.6,
                    bytesReceived: 255_000_000,
                    bytesTotal: 425_000_000
                )
                recordedStates.append(step1)
                onStateChange(step1)
                await Task.yield()

                let step2 = NeuralTTSModelState.compiling(progress: 0.5)
                recordedStates.append(step2)
                onStateChange(step2)
                await Task.yield()

                downloadedVoices = ["af_heart"]
                let ready = NeuralTTSModelState.ready(diskSizeBytes: diskBytes)
                recordedStates.append(ready)
                onStateChange(ready)
                return diskBytes
            }
        }

        func deleteAllModelFiles() async throws {
            deleteCallCount += 1
            downloadedVoices = []
        }

        func ensureVoiceDownloaded(_ voiceId: String, onProgress: @escaping @MainActor (Double) -> Void) async throws {
            onProgress(1.0)
            downloadedVoices.insert(voiceId)
        }

        func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
            downloadedVoices = downloadedVoices.intersection(keptVoiceIds)
        }

        func synthesizeWAV(text: String, voiceId: String, speed: Float) async throws -> Data {
            Data("WAV:\(text)".utf8)
        }

        func cleanupLoadedModels() async {}
        func playWAV(_ data: Data, onFinish: @escaping @Sendable () -> Void) throws { onFinish() }
        func stopAudioPlayback() {}
    }

    private static func makeService() throws -> ReadingService {
        ReadingService(userDB: try UserDatabase(path: ":memory:"))
    }

    func testFullModelLifecycleNotDownloadedCancelFailRetryCompileAutoSwitchManualSwitchDelete() async throws {
        let service = try Self.makeService()
        let sysBackend = ScriptedSystemBackend()
        let neuralBackend = ScriptedNeuralBackend()
        let speech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: sysBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let appState = AppState(service: service, speechService: speech)

        // 0. Initial: notDownloaded, defaults to system speech
        XCTAssertEqual(appState.neuralTTSModelState, .notDownloaded)
        XCTAssertEqual(appState.preferences.speechEngine, .system)
        XCTAssertEqual(appState.effectiveSpeechEngine, .system)

        // 1. Start downloading -> cancel mid-download -> safely returns to notDownloaded & clears partial files
        neuralBackend.mode = .suspendUntilCancelled
        appState.startNeuralTTSModelDownload()
        await Task.yield()
        await Task.yield()
        if case .downloading = appState.neuralTTSModelState {
            // expected
        } else {
            XCTFail("Expected downloading state, got \(appState.neuralTTSModelState)")
        }
        appState.cancelNeuralTTSModelDownload()
        for _ in 0..<8 { await Task.yield() }
        XCTAssertEqual(appState.neuralTTSModelState, .notDownloaded)
        XCTAssertGreaterThanOrEqual(neuralBackend.deleteCallCount, 1)

        // 1b. Cancel immediately followed by retry MUST wait for prior cleanup and succeed without race clobbering
        neuralBackend.mode = .suspendUntilCancelled
        appState.startNeuralTTSModelDownload()
        await Task.yield()
        await Task.yield()
        appState.cancelNeuralTTSModelDownload()
        neuralBackend.mode = .succeedAfterTwoStages(diskBytes: 215_000_000)
        appState.startNeuralTTSModelDownload()
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(appState.neuralTTSModelState, .ready(diskSizeBytes: 215_000_000))
        appState.deleteNeuralTTSModel()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(appState.neuralTTSModelState, .notDownloaded)

        // 2. Download fails -> shows Chinese error message; reader can still speak with system speech!
        neuralBackend.mode = .failWithError(URLError(.notConnectedToInternet))
        appState.startNeuralTTSModelDownload()
        await Task.yield()
        await Task.yield()
        if case .failed(let message) = appState.neuralTTSModelState {
            XCTAssertTrue(message.contains("網路"), "Error message should be plain Chinese: \(message)")
        } else {
            XCTFail("Expected failed state, got \(appState.neuralTTSModelState)")
        }
        appState.speak("Reader still works while failed.")
        XCTAssertEqual(sysBackend.spoken.last, "Reader still works while failed.")

        // 3. Retry succeeds -> passes through downloading -> compiling -> ready & auto-switches to localNeural
        neuralBackend.recordedStates.removeAll()
        neuralBackend.mode = .succeedAfterTwoStages(diskBytes: 215_000_000)
        appState.startNeuralTTSModelDownload()
        for _ in 0..<8 { await Task.yield() }
        XCTAssertEqual(appState.neuralTTSModelState, .ready(diskSizeBytes: 215_000_000))
        XCTAssertEqual(appState.preferences.speechEngine, .localNeural)
        XCTAssertEqual(appState.effectiveSpeechEngine, .localNeural)
        XCTAssertTrue(neuralBackend.recordedStates.contains(where: {
            if case .compiling = $0 { return true }
            return false
        }))

        // 4. User manually switches back to system speech and back to TTS speech
        appState.selectSpeechEngine(.system)
        XCTAssertEqual(appState.preferences.speechEngine, .system)
        XCTAssertEqual(appState.effectiveSpeechEngine, .system)

        appState.selectSpeechEngine(.localNeural)
        XCTAssertEqual(appState.preferences.speechEngine, .localNeural)
        XCTAssertEqual(appState.effectiveSpeechEngine, .localNeural)

        // 5. User confirms Delete Model -> removes files & falls back to system speech
        let deleteBefore = neuralBackend.deleteCallCount
        appState.deleteNeuralTTSModel()
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(appState.neuralTTSModelState, .notDownloaded)
        XCTAssertEqual(appState.preferences.speechEngine, .system)
        XCTAssertEqual(appState.effectiveSpeechEngine, .system)
        XCTAssertEqual(neuralBackend.deleteCallCount, deleteBefore + 1)
    }

    func testIntelPlatformHidesNeuralTTSAndRendersCleanSystemSettingsAcrossThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let service = try Self.makeService()
        let intelSpeech = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: ScriptedSystemBackend()),
            neuralBackend: UnsupportedNeuralTTSBackend(),
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: false)
        )
        let appState = AppState(service: service, speechService: intelSpeech)
        appState.selectedSettingsTab = .speechAndQuiz

        XCTAssertFalse(appState.supportsLocalNeuralTTS)
        XCTAssertFalse(SpeechSettingsPresentationHelper.shouldShowDualEngineCards(supportsLocalNeuralTTS: appState.supportsLocalNeuralTTS))
        appState.selectSpeechEngine(.localNeural)
        XCTAssertEqual(appState.preferences.speechEngine, .system, "Intel must never switch to localNeural")

        for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
            appState.updatePreferences { $0.theme = theme }
            let host = NSHostingView(
                rootView: SpeechSettingsSectionView(appState: appState, palette: appState.palette)
                    .preferredColorScheme(appState.palette.colorScheme)
            )
            host.frame = NSRect(origin: .zero, size: NSSize(width: 760, height: 680))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.height, 0)
        }
    }

    func testAppleSiliconSpeechSettingsRendersAcrossAllStatesAndThemes() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let service = try Self.makeService()
        let states: [NeuralTTSModelState] = [
            .notDownloaded,
            .downloading(progress: 0.42, bytesReceived: 180_000_000, bytesTotal: 425_000_000),
            .compiling(progress: 0.65),
            .ready(diskSizeBytes: 215_000_000),
            .failed(message: "無法連線至網路，請稍後重試。")
        ]

        for state in states {
            let backend = ScriptedNeuralBackend()
            backend.initialState = state
            let speech = CompositeSpeechService(
                systemSpeech: SystemSpeechService(backend: ScriptedSystemBackend()),
                neuralBackend: backend,
                platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
            )
            let appState = AppState(service: service, speechService: speech)
            XCTAssertTrue(SpeechSettingsPresentationHelper.shouldShowDualEngineCards(supportsLocalNeuralTTS: appState.supportsLocalNeuralTTS))

            for theme in [AppTheme.light, AppTheme.paper, AppTheme.dark] {
                appState.updatePreferences { $0.theme = theme }
                let host = NSHostingView(
                    rootView: SpeechSettingsSectionView(appState: appState, palette: appState.palette)
                        .preferredColorScheme(appState.palette.colorScheme)
                )
                host.frame = NSRect(origin: .zero, size: NSSize(width: 760, height: 780))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 0)
            }
        }
    }

    #if arch(arm64)
    func testPruneCompiledSourcePackagesDeletesOnlyCompiledPackages() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("phase52-prune-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let compiledPkg = dir.appendingPathComponent("fast/KokoroAlbert_32.mlpackage", isDirectory: true)
        let compiledModel = dir.appendingPathComponent("fast/KokoroAlbert_32.mlmodelc", isDirectory: true)
        let uncompiledPkg = dir.appendingPathComponent("fast/KokoroAlbert_64.mlpackage", isDirectory: true)

        try fm.createDirectory(at: compiledPkg, withIntermediateDirectories: true)
        try fm.createDirectory(at: compiledModel, withIntermediateDirectories: true)
        try fm.createDirectory(at: uncompiledPkg, withIntermediateDirectories: true)
        try Data("weights".utf8).write(to: compiledPkg.appendingPathComponent("Manifest.json"))
        try Data("coreml".utf8).write(to: compiledModel.appendingPathComponent("coremldata.bin"))
        try Data("weights".utf8).write(to: uncompiledPkg.appendingPathComponent("Manifest.json"))

        FluidAudioKokoroBackend.pruneCompiledSourcePackages(in: dir)

        XCTAssertFalse(fm.fileExists(atPath: compiledPkg.path), "Compiled .mlpackage must be pruned to halve disk usage")
        XCTAssertTrue(fm.fileExists(atPath: compiledModel.path), "Compiled .mlmodelc must be preserved")
        XCTAssertTrue(fm.fileExists(atPath: uncompiledPkg.path), "Uncompiled .mlpackage must not be deleted")
    }
    #endif
}
