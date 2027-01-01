import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

/// Phase 7-6 (#214): 主畫面無縫接手導覽 Kokoro-82M 下載小卡與 312px 精簡聲線選擇浮層完整流程測試。
@MainActor
final class Phase76MainAppKokoroNoticeFlowTests: XCTestCase {

    private final class FakeSystemSpeechBackend: SystemSpeechBackend {
        var spokenVoiceIds: [String?] = []
        var stopCount: Int = 0

        func availableEnglishVoices() -> [SystemVoiceDescriptor] {
            [
                SystemVoiceDescriptor(id: "sys.samantha", name: "Samantha", language: "en-US", qualityRank: 2),
                SystemVoiceDescriptor(id: "sys.daniel", name: "Daniel", language: "en-GB", qualityRank: 2)
            ]
        }

        func speak(text: String, voiceIdentifier: String?, rate: Float, onFinish: @escaping @Sendable () -> Void) {
            spokenVoiceIds.append(voiceIdentifier)
        }

        func stopImmediately() {
            stopCount += 1
        }
    }

    private final class ScriptedNeuralBackend: NeuralTTSBackend {
        var downloadedVoices: Set<String> = [NeuralVoiceCatalog.defaultVoiceId]
        var suspendedVoiceDownloads: Set<String> = []
        var failingVoiceErrors: [String: Error] = [:]
        var activeVoiceContinuations: [String: CheckedContinuation<Void, Error>] = [:]
        var ensureDownloadCallCounts: [String: Int] = [:]
        var synthesizedVoiceIds: [String] = []
        var playedWAVCount: Int = 0
        var stopAudioCount: Int = 0
        var cleanupKeptSets: [Set<String>] = []

        func inspectInitialModelState() -> NeuralTTSModelState {
            .ready(diskSizeBytes: NeuralTTSModelState.expectedDownloadBytes)
        }

        func downloadedVoiceIds() -> Set<String> {
            downloadedVoices
        }

        func downloadAndCompileBaseModel(
            onStateChange: @escaping @MainActor (NeuralTTSModelState) -> Void
        ) async throws -> Int64 {
            NeuralTTSModelState.expectedDownloadBytes
        }

        func deleteAllModelFiles() async throws {
            downloadedVoices = []
        }

        func ensureVoiceDownloaded(
            _ voiceId: String,
            onProgress: @escaping @MainActor (Double) -> Void
        ) async throws {
            ensureDownloadCallCounts[voiceId, default: 0] += 1
            onProgress(0.35)

            if let error = failingVoiceErrors[voiceId] {
                throw error
            }

            if suspendedVoiceDownloads.contains(voiceId) {
                try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                        activeVoiceContinuations[voiceId] = cont
                    }
                } onCancel: {
                    Task { @MainActor [weak self] in
                        self?.activeVoiceContinuations.removeValue(forKey: voiceId)?.resume(throwing: CancellationError())
                    }
                }
            }

            try Task.checkCancellation()
            onProgress(1.0)
            downloadedVoices.insert(voiceId)
        }

        func resolveVoiceDownload(_ voiceId: String) {
            activeVoiceContinuations.removeValue(forKey: voiceId)?.resume()
        }

        func cleanupUnusedVoices(keeping keptVoiceIds: Set<String>) {
            var protected = keptVoiceIds
            protected.insert(NeuralVoiceCatalog.defaultVoiceId)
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

    private final class FakeHandoffDownloadController: OnboardingTTSDownloadControlling {
        var downloadState: OnboardingKokoroDownloadState
        var onDownloadStateChanged: (@MainActor (OnboardingKokoroDownloadState) -> Void)? = nil

        private(set) var startCount: Int = 0
        private(set) var retryCount: Int = 0
        private(set) var cancelCount: Int = 0

        init(initialState: OnboardingKokoroDownloadState = .notInstalled) {
            self.downloadState = initialState
        }

        func refreshInstalledState() {}

        func startDownload() {
            startCount += 1
            emit(.downloading(progress: 0.40, bytesReceived: 170 * 1024 * 1024, bytesTotal: NeuralTTSModelState.expectedDownloadBytes))
        }

        func retryDownload() {
            retryCount += 1
            emit(.downloading(progress: 0.20, bytesReceived: 85 * 1024 * 1024, bytesTotal: NeuralTTSModelState.expectedDownloadBytes))
        }

        func cancelDownload() {
            cancelCount += 1
            emit(.notInstalled)
        }

        func emit(_ next: OnboardingKokoroDownloadState) {
            downloadState = next
            onDownloadStateChanged?(next)
        }
    }

    private static func makeAppState(
        neuralBackend: ScriptedNeuralBackend = ScriptedNeuralBackend(),
        systemBackend: FakeSystemSpeechBackend = FakeSystemSpeechBackend()
    ) throws -> (ReadingService, AppState, CompositeSpeechService, ScriptedNeuralBackend) {
        let service = ReadingService(userDB: try UserDatabase(path: ":memory:"))
        let composite = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: systemBackend),
            neuralBackend: neuralBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let appState = AppState(service: service, speechService: composite)
        return (service, appState, composite, neuralBackend)
    }

    private static func drainMainActorTasks(_ iterations: Int = 10) async {
        for _ in 0..<iterations {
            await Task.yield()
        }
    }

    // MARK: - 1. Seamless Handoff While Downloading + Cancel Confirm + Failure/Retry + Completion

    func testSeamlessHandoffWhileDownloadingCancelConfirmFailureRetryAndCompletion() throws {
        let (_, appState, _, _) = try Self.makeAppState()
        let fakeDownloader = FakeHandoffDownloadController()
        let controller = OnboardingController(
            speechService: appState.speechService,
            ttsDownloadController: fakeDownloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let host = OnboardingSandboxHost(
            sandboxDirectory: FileManager.default.temporaryDirectory,
            controller: controller,
            sandboxAppState: appState,
            cleanupDirectoryOnDeinit: false,
            persistOnboardingCompletion: false
        )

        // 導覽中啟動背景下載，尚未完成即進入主畫面
        controller.startKokoroDownload()
        XCTAssertTrue(controller.shouldHandOffKokoroDownloadToMainApp)

        host.syncOnboardingChoicesToSandboxIfNeeded()
        XCTAssertTrue(appState.isTrackingOnboardingKokoroHandoff)
        XCTAssertEqual(appState.preferences.speechEngine, .system)

        guard let downloadingCard = appState.sidebarNotices.items.first(where: { $0.id == AppState.kokoroOnboardingNoticeId }) else {
            return XCTFail("進入主畫面後應立即接手下載進度小卡")
        }
        guard case .task(let title, .downloading(let progress, _, let canPause)) = downloadingCard.payload else {
            return XCTFail("預期為下載中模板 B-1 小卡，實際為 \(downloadingCard.payload)")
        }
        XCTAssertEqual(title, "下載 Kokoro-82M")
        XCTAssertEqual(progress, 0.40, accuracy: 0.001)
        XCTAssertFalse(canPause)

        // 點擊右上角 × -> 跳出二次確認；選擇「繼續下載」後維持下載狀態
        appState.sidebarNotices.handleCancel(id: AppState.kokoroOnboardingNoticeId)
        XCTAssertTrue(appState.isCancelKokoroDownloadConfirmPresented)
        appState.dismissCancelKokoroDownloadConfirmFromMainApp()
        XCTAssertFalse(appState.isCancelKokoroDownloadConfirmPresented)
        XCTAssertEqual(fakeDownloader.cancelCount, 0)
        XCTAssertTrue(appState.isTrackingOnboardingKokoroHandoff)

        // 模擬下載失敗 -> 小卡轉錯誤態且提供「重試」
        fakeDownloader.emit(.failed(message: "連線中斷，已自動退回系統朗讀。"))
        if case .task(let failTitle, .failed(let message, let retryTitle, _)) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(failTitle, "下載 Kokoro-82M 失敗")
            XCTAssertEqual(message, "連線中斷，已自動退回系統朗讀。")
            XCTAssertEqual(retryTitle, "重試")
        } else {
            XCTFail("預期失敗態小卡")
        }

        // 點擊「重試」-> 恢復下載 -> 編譯中 -> 就緒態顯示「選擇朗讀聲線 ›」
        appState.sidebarNotices.handleRetry(id: AppState.kokoroOnboardingNoticeId)
        XCTAssertEqual(fakeDownloader.retryCount, 1)

        fakeDownloader.emit(.compiling(progress: 0.94))
        if case .task(_, .downloading(let p, let remainingText, let canPause)) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(p, 0.94, accuracy: 0.001)
            XCTAssertEqual(remainingText, "最佳化編譯中…")
            XCTAssertFalse(canPause)
        } else {
            XCTFail("預期編譯中進度態小卡")
        }

        fakeDownloader.emit(.ready(installedBeforeOnboarding: false))
        guard let readyCard = appState.sidebarNotices.items.first(where: { $0.id == AppState.kokoroOnboardingNoticeId }) else {
            return XCTFail("預期顯示 Kokoro-82M 已就緒小卡")
        }
        XCTAssertFalse(readyCard.showsCloseButton)
        if case .task(let readyTitle, .completed(let ctaTitle, _)) = readyCard.payload {
            XCTAssertEqual(readyTitle, "Kokoro-82M 已就緒")
            XCTAssertEqual(ctaTitle, "選擇朗讀聲線 ›")
        } else {
            XCTFail("預期完成態小卡附帶「選擇朗讀聲線 ›」按鈕")
        }

        // 另測確認取消流程：會中止下載、移除小卡並維持系統朗讀
        let (_, cancelState, _, _) = try Self.makeAppState()
        let cancelDownloader = FakeHandoffDownloadController()
        cancelDownloader.emit(.downloading(progress: 0.30, bytesReceived: 100, bytesTotal: 300))
        cancelState.beginOnboardingKokoroHandoff(downloadController: cancelDownloader)
        cancelState.requestCancelKokoroDownloadFromMainApp()
        XCTAssertTrue(cancelState.isCancelKokoroDownloadConfirmPresented)
        cancelState.confirmCancelKokoroDownloadFromMainApp()
        XCTAssertEqual(cancelDownloader.cancelCount, 1)
        XCTAssertFalse(cancelState.isTrackingOnboardingKokoroHandoff)
        XCTAssertFalse(cancelState.isCancelKokoroDownloadConfirmPresented)
        XCTAssertNil(cancelState.sidebarNotices.items.first(where: { $0.id == AppState.kokoroOnboardingNoticeId }))
        XCTAssertEqual(cancelState.preferences.speechEngine, .system)
    }

    // MARK: - 2. Already Ready During Onboarding / Preinstalled / Not Started / Replay

    func testAlreadyReadyPreinstalledNotStartedAndReplayHandoff() throws {
        // (a) 導覽中途就已下載完成 -> 導覽內維持系統朗讀；進入主畫面後立即出現「選擇朗讀聲線 ›」
        let (_, appState, _, _) = try Self.makeAppState()
        let downloader = FakeHandoffDownloadController()
        let controller = OnboardingController(
            speechService: appState.speechService,
            ttsDownloadController: downloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let host = OnboardingSandboxHost(
            sandboxDirectory: FileManager.default.temporaryDirectory,
            controller: controller,
            sandboxAppState: appState,
            cleanupDirectoryOnDeinit: false
        )

        controller.startKokoroDownload()
        downloader.emit(.ready(installedBeforeOnboarding: false))
        XCTAssertEqual(controller.selectedSpeechEngine, .system)
        XCTAssertTrue(controller.shouldHandOffKokoroDownloadToMainApp)

        host.syncOnboardingChoicesToSandboxIfNeeded()
        XCTAssertEqual(appState.preferences.speechEngine, .system)
        if case .task(_, .completed(let ctaTitle, _)) = appState.sidebarNotices.items.first?.payload {
            XCTAssertEqual(ctaTitle, "選擇朗讀聲線 ›")
        } else {
            XCTFail("導覽中途完成下載者進入主畫面應直接轉為可選聲線完成態")
        }

        // 開啟浮層後觸發「重播導覽」-> 關閉浮層與小卡，且控制器重獲下載回呼
        appState.openKokoroVoicePicker()
        XCTAssertTrue(appState.isKokoroVoicePickerPresented)
        host.replayOnboarding()
        XCTAssertFalse(appState.isKokoroVoicePickerPresented)
        XCTAssertFalse(appState.isTrackingOnboardingKokoroHandoff)
        XCTAssertNil(appState.sidebarNotices.items.first(where: { $0.id == AppState.kokoroOnboardingNoticeId }))
        downloader.emit(.downloading(progress: 0.55, bytesReceived: 100, bytesTotal: 200))
        XCTAssertEqual(controller.kokoroDownloadState.progressFraction, 0.55, accuracy: 0.001)
        XCTAssertFalse(appState.isTrackingOnboardingKokoroHandoff)

        // (b) 導覽前已安裝 -> 不在主畫面顯示小卡
        let (_, preinstalledState, _, _) = try Self.makeAppState()
        let preinstalledDownloader = FakeHandoffDownloadController(initialState: .ready(installedBeforeOnboarding: true))
        preinstalledState.beginOnboardingKokoroHandoff(downloadController: preinstalledDownloader)
        XCTAssertFalse(preinstalledState.isTrackingOnboardingKokoroHandoff)
        XCTAssertTrue(preinstalledState.sidebarNotices.items.isEmpty)

        // (c) 未啟動下載 -> 不在主畫面顯示小卡
        let (_, idleState, _, _) = try Self.makeAppState()
        let idleDownloader = FakeHandoffDownloadController(initialState: .notInstalled)
        idleState.beginOnboardingKokoroHandoff(downloadController: idleDownloader)
        XCTAssertFalse(idleState.isTrackingOnboardingKokoroHandoff)
        XCTAssertTrue(idleState.sidebarNotices.items.isEmpty)
    }

    // MARK: - 3. Curated 6 Voices & Sliding Filter Preserves Selection

    func testCuratedSixVoicesAndAccentFilterPreservesSelection() throws {
        XCTAssertEqual(
            KokoroQuickVoiceOption.filtered(by: .all).map(\.displayName),
            ["Heart", "Bella", "Adam", "George", "Emma", "Michael"]
        )
        XCTAssertEqual(
            KokoroQuickVoiceOption.filtered(by: .american).map(\.displayName),
            ["Heart", "Bella", "Adam", "Michael"]
        )
        XCTAssertEqual(
            KokoroQuickVoiceOption.filtered(by: .british).map(\.displayName),
            ["George", "Emma"]
        )

        let (_, appState, _, _) = try Self.makeAppState()
        appState.openKokoroVoicePicker()
        appState.selectKokoroVoicePickerOption("af_heart")
        appState.selectKokoroVoicePickerFilter(.british)
        XCTAssertEqual(appState.kokoroVoicePickerSelectedVoiceId, "af_heart", "切換篩選不應重置已選聲線")
        appState.selectKokoroVoicePickerFilter(.american)
        XCTAssertEqual(appState.kokoroVoicePickerSelectedVoiceId, "af_heart")
    }

    // MARK: - 4. Silent Selection vs Independent Preview & In-Flight Download Upgrade

    func testSilentSelectionVsIndependentPreviewAndInFlightUpgrade() async throws {
        let backend = ScriptedNeuralBackend()
        backend.suspendedVoiceDownloads = ["af_bella", "bf_emma"]
        let (_, appState, composite, _) = try Self.makeAppState(neuralBackend: backend)
        let downloader = FakeHandoffDownloadController(initialState: .ready(installedBeforeOnboarding: false))
        appState.beginOnboardingKokoroHandoff(downloadController: downloader)

        // 點擊「選擇朗讀聲線 ›」開啟浮層
        appState.sidebarNotices.handlePrimaryAction(id: AppState.kokoroOnboardingNoticeId)
        XCTAssertTrue(appState.isKokoroVoicePickerPresented)

        // 1. 點預設 Heart 列：純靜音選取
        appState.selectKokoroVoicePickerOption("af_heart")
        await Self.drainMainActorTasks()
        XCTAssertFalse(appState.isSpeaking)
        XCTAssertEqual(backend.playedWAVCount, 0)

        // 2. 點未下載的 Bella 列：靜音下載 + 進度條顯示，下載完仍不發聲也不改 preferences
        appState.selectKokoroVoicePickerOption("af_bella")
        await Self.drainMainActorTasks()
        XCTAssertEqual(appState.kokoroVoicePickerSelectedVoiceId, "af_bella")
        XCTAssertEqual(appState.kokoroVoicePickerDownloadingVoiceId, "af_bella")
        XCTAssertGreaterThan(appState.kokoroVoicePickerDownloadProgress, 0)
        XCTAssertFalse(appState.isSpeaking)

        backend.resolveVoiceDownload("af_bella")
        await Self.drainMainActorTasks()
        XCTAssertTrue(appState.isKokoroVoiceDownloaded("af_bella"))
        XCTAssertNil(appState.kokoroVoicePickerDownloadingVoiceId)
        XCTAssertFalse(appState.isSpeaking)
        XCTAssertEqual(backend.playedWAVCount, 0)
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, NeuralVoiceCatalog.defaultVoiceId)
        XCTAssertEqual(appState.preferences.speechEngine, .system)

        // 3. 點未下載 George 的獨立喇叭鈕：試聽下載並播音，不改變已選的 Bella
        appState.previewKokoroVoicePickerOption("bm_george")
        await Self.drainMainActorTasks()
        XCTAssertEqual(appState.kokoroVoicePickerSelectedVoiceId, "af_bella", "點擊獨立試聽喇叭不可覆蓋目前選取列")
        XCTAssertEqual(backend.synthesizedVoiceIds, ["bm_george"])
        XCTAssertEqual(backend.playedWAVCount, 1)
        XCTAssertEqual(appState.kokoroVoicePickerPreviewingVoiceId, "bm_george")
        XCTAssertTrue(appState.isSpeaking)

        // 再次點擊同一顆喇叭鈕：停止播放
        appState.previewKokoroVoicePickerOption("bm_george")
        await Self.drainMainActorTasks()
        XCTAssertFalse(appState.isSpeaking)
        XCTAssertNil(appState.kokoroVoicePickerPreviewingVoiceId)

        // 4. 先靜音下載 Emma，再於下載中途按 Emma 喇叭鈕：不重起下載，完成後直接播音
        appState.selectKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertEqual(backend.ensureDownloadCallCounts["bf_emma"], 1)
        XCTAssertEqual(appState.kokoroVoicePickerDownloadingVoiceId, "bf_emma")
        XCTAssertFalse(appState.isSpeaking)

        appState.previewKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertEqual(backend.ensureDownloadCallCounts["bf_emma"], 1, "原地升級試聽不可重複啟動第二次下載")
        XCTAssertEqual(composite.downloadingVoiceId, "bf_emma")

        backend.resolveVoiceDownload("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertNil(appState.kokoroVoicePickerDownloadingVoiceId)
        XCTAssertEqual(backend.synthesizedVoiceIds.last, "bf_emma")
        XCTAssertEqual(backend.playedWAVCount, 2)
        XCTAssertEqual(appState.kokoroVoicePickerPreviewingVoiceId, "bf_emma")
    }

    // MARK: - 5. Offline Voice Download Failure Without Stuck Controls

    func testOfflineVoiceDownloadFailureShowsErrorWithoutLockingButtons() async throws {
        let backend = ScriptedNeuralBackend()
        backend.failingVoiceErrors["bf_emma"] = URLError(.notConnectedToInternet)
        let (_, appState, _, _) = try Self.makeAppState(neuralBackend: backend)
        appState.openKokoroVoicePicker()

        // 靜音點選失敗
        appState.selectKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertEqual(appState.kokoroVoicePickerFailedVoiceId, "bf_emma")
        XCTAssertNotNil(appState.kokoroVoicePickerErrorMessage)
        XCTAssertNil(appState.kokoroVoicePickerDownloadingVoiceId)
        XCTAssertFalse(appState.isSpeaking)

        // 試聽失敗
        appState.previewKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertEqual(appState.kokoroVoicePickerFailedVoiceId, "bf_emma")
        XCTAssertNotNil(appState.kokoroVoicePickerErrorMessage)
        XCTAssertNil(appState.kokoroVoicePickerDownloadingVoiceId)
        XCTAssertFalse(appState.isSpeaking)

        // 立即可試聽已就緒聲線或恢復網路後重試，按鈕不卡死
        appState.previewKokoroVoicePickerOption("af_heart")
        await Self.drainMainActorTasks()
        XCTAssertNil(appState.kokoroVoicePickerFailedVoiceId)
        XCTAssertNil(appState.kokoroVoicePickerErrorMessage)
        XCTAssertTrue(appState.isSpeaking)
        XCTAssertEqual(backend.synthesizedVoiceIds.last, "af_heart")

        backend.failingVoiceErrors.removeValue(forKey: "bf_emma")
        appState.previewKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertTrue(appState.isKokoroVoiceDownloaded("bf_emma"))
        XCTAssertNil(appState.kokoroVoicePickerFailedVoiceId)
        XCTAssertEqual(backend.synthesizedVoiceIds.last, "bf_emma")
    }

    // MARK: - 6. Dismiss Keeps Notice & Confirm Persists to SQLite

    func testDismissPreservesNoticeAndConfirmPersistsSelectionToSQLite() async throws {
        let backend = ScriptedNeuralBackend()
        let (service, appState, _, _) = try Self.makeAppState(neuralBackend: backend)
        let downloader = FakeHandoffDownloadController(initialState: .ready(installedBeforeOnboarding: false))
        appState.beginOnboardingKokoroHandoff(downloadController: downloader)
        appState.openKokoroVoicePicker()

        // 試聽並選取 Bella，但按「×」關閉：保留就緒小卡、不改 preferences、清掉未選暫存檔
        appState.selectKokoroVoicePickerOption("af_bella")
        await Self.drainMainActorTasks()
        appState.previewKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        XCTAssertEqual(backend.downloadedVoices, ["af_heart", "af_bella", "bf_emma"])

        appState.dismissKokoroVoicePicker()
        XCTAssertFalse(appState.isKokoroVoicePickerPresented)
        XCTAssertFalse(appState.isSpeaking)
        XCTAssertEqual(backend.downloadedVoices, ["af_heart"])
        XCTAssertEqual(appState.preferences.speechEngine, .system)
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, "af_heart")
        XCTAssertNotNil(appState.sidebarNotices.items.first(where: { $0.id == AppState.kokoroOnboardingNoticeId }))

        // 重新開啟浮層，試聽 Emma、最後選中 George 並按「完成」：寫入 SQLite、清理 Emma、收起小卡
        appState.openKokoroVoicePicker()
        appState.previewKokoroVoicePickerOption("bf_emma")
        await Self.drainMainActorTasks()
        appState.selectKokoroVoicePickerOption("bm_george")
        await Self.drainMainActorTasks()
        XCTAssertEqual(backend.downloadedVoices, ["af_heart", "bf_emma", "bm_george"])

        appState.confirmKokoroVoicePicker()
        XCTAssertFalse(appState.isKokoroVoicePickerPresented)
        XCTAssertFalse(appState.isTrackingOnboardingKokoroHandoff)
        XCTAssertNil(appState.sidebarNotices.items.first(where: { $0.id == AppState.kokoroOnboardingNoticeId }))
        XCTAssertEqual(appState.preferences.speechEngine, .localNeural)
        XCTAssertEqual(appState.preferences.neuralSpeechVoiceId, "bm_george")
        XCTAssertEqual(backend.downloadedVoices, ["af_heart", "bm_george"])

        let persisted = try service.getPreferences()
        XCTAssertEqual(persisted.speechEngine, .localNeural)
        XCTAssertEqual(persisted.neuralSpeechVoiceId, "bm_george")
    }

    // MARK: - 7. Preview Sandbox Handoff & Multi-Theme Layout Smoke Test

    func testPreviewSandboxHandoffAndMultiThemeLayoutSmoke() async throws {
        // 沙盒宿主無縫接手並支援離線模擬聲線下載與試聽
        let previewHost = OnboardingSandboxHost.makePreviewHost(
            initialPhase: .voiceSelection,
            loadReferenceDictionary: false
        )
        let mockDownloader = previewHost.controller.downloadControllerForHandoff
        guard let mock = mockDownloader as? MockSandboxOnboardingTTSDownloadController else {
            return XCTFail("預覽沙盒應注入 MockSandboxOnboardingTTSDownloadController")
        }
        // 使用快速 mock state 驗證交棒後模型就緒同步
        previewHost.controller.startKokoroDownload()
        previewHost.syncOnboardingChoicesToSandboxIfNeeded()
        XCTAssertTrue(previewHost.sandboxAppState.isTrackingOnboardingKokoroHandoff)
        mock.cancelDownload()

        let sandboxBackend = MockSandboxNeuralTTSBackend(sleepNanoseconds: { _ in })
        let sandboxComposite = CompositeSpeechService(
            systemSpeech: SystemSpeechService(backend: FakeSystemSpeechBackend()),
            neuralBackend: sandboxBackend,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        sandboxComposite.applySimulatedModelReadyForSandbox()
        let sandboxState = AppState(
            service: ReadingService(userDB: try UserDatabase(path: ":memory:")),
            speechService: sandboxComposite
        )
        sandboxState.openKokoroVoicePicker()
        sandboxState.selectKokoroVoicePickerOption("bm_george")
        await Self.drainMainActorTasks(20)
        XCTAssertTrue(sandboxState.isKokoroVoiceDownloaded("bm_george"))
        sandboxState.previewKokoroVoicePickerOption("bm_george")
        await Self.drainMainActorTasks(10)
        sandboxState.confirmKokoroVoicePicker()
        XCTAssertEqual(sandboxState.preferences.speechEngine, .localNeural)
        XCTAssertEqual(sandboxState.preferences.neuralSpeechVoiceId, "bm_george")

        // 三主題（Paper / Light / Dark）排版冒煙測試（含閒置、下載中、錯誤與試聽）
        NSApplication.shared.setActivationPolicy(.prohibited)
        let renderBackend = ScriptedNeuralBackend()
        renderBackend.suspendedVoiceDownloads = ["af_bella"]
        renderBackend.failingVoiceErrors["bf_emma"] = URLError(.notConnectedToInternet)
        let (_, renderState, _, _) = try Self.makeAppState(neuralBackend: renderBackend)
        let downloader = FakeHandoffDownloadController(initialState: .ready(installedBeforeOnboarding: false))
        renderState.beginOnboardingKokoroHandoff(downloadController: downloader)
        renderState.openKokoroVoicePicker()

        let rootHost = NSHostingView(rootView: RootShellView(appState: renderState))
        rootHost.frame = NSRect(x: 0, y: 0, width: 1220, height: 820)

        for theme in AppTheme.allCases {
            renderState.updatePreferences { $0.theme = theme }
            rootHost.layoutSubtreeIfNeeded()

            renderState.selectKokoroVoicePickerOption("af_bella")
            await Self.drainMainActorTasks()
            rootHost.layoutSubtreeIfNeeded()

            renderState.selectKokoroVoicePickerOption("bf_emma")
            await Self.drainMainActorTasks()
            rootHost.layoutSubtreeIfNeeded()

            renderState.previewKokoroVoicePickerOption("af_heart")
            await Self.drainMainActorTasks()
            rootHost.layoutSubtreeIfNeeded()
        }
        renderState.dismissKokoroVoicePicker()
        XCTAssertEqual(rootHost.frame.width, 1220)
    }
}
