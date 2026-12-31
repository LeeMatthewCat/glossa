import AppKit
import Foundation
import ReadingCore
import SwiftUI
import XCTest
@testable import ReadingApp

@MainActor
private final class SpySystemVoiceSpeech: SpeechSynthesizing, OnboardingSystemVoiceProviding {
    var isSpeaking: Bool = false
    var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil
    var selectedSystemVoiceId: String? = nil

    private(set) var systemVoiceSpeakCalls: [(text: String, voiceId: String?)] = []
    private(set) var genericSpeakCalls: [String] = []

    func availableOnboardingSystemVoices() -> [SystemVoiceDescriptor] {
        [
            SystemVoiceDescriptor(id: "sys.samantha", name: "Samantha", language: "en-US", qualityRank: 2),
            SystemVoiceDescriptor(id: "sys.daniel", name: "Daniel", language: "en-GB", qualityRank: 2)
        ]
    }

    func speakWithSystemVoice(_ text: String, voiceIdentifier: String?) {
        isSpeaking = true
        currentText = text
        selectedSystemVoiceId = voiceIdentifier
        systemVoiceSpeakCalls.append((text, voiceIdentifier))
        onSpeakingStateChanged?(true)
    }

    func speak(_ text: String) {
        isSpeaking = true
        currentText = text
        genericSpeakCalls.append(text)
        onSpeakingStateChanged?(true)
    }

    func toggleSpeak(_ text: String) {
        if isSpeaking && currentText == text { stop() } else { speak(text) }
    }

    func stop() {
        isSpeaking = false
        currentText = nil
        onSpeakingStateChanged?(false)
    }
}

@MainActor
private final class FakeOnboardingTTSDownloadController: OnboardingTTSDownloadControlling {
    var downloadState: OnboardingKokoroDownloadState
    var onDownloadStateChanged: (@MainActor (OnboardingKokoroDownloadState) -> Void)? = nil

    private(set) var refreshCount: Int = 0
    private(set) var startCount: Int = 0
    private(set) var retryCount: Int = 0
    private(set) var cancelCount: Int = 0

    init(initialState: OnboardingKokoroDownloadState = .notInstalled) {
        self.downloadState = initialState
    }

    func refreshInstalledState() {
        refreshCount += 1
    }

    func startDownload() {
        startCount += 1
        emit(.downloading(progress: 0.25, bytesReceived: 106_250_000, bytesTotal: NeuralTTSModelState.expectedDownloadBytes))
    }

    func retryDownload() {
        retryCount += 1
        emit(.downloading(progress: 0.10, bytesReceived: 42_500_000, bytesTotal: NeuralTTSModelState.expectedDownloadBytes))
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

/// Phase 7-6 (#211): Kokoro-82M 非阻塞背景下載、跨畫面位移小卡、取消確認、失敗降級與沙盒模擬劇本單元測試。
@MainActor
final class OnboardingPhase76KokoroDownloadTests: XCTestCase {

    func testNonBlockingDownloadTransitionsAcrossPlacementsAndKeepsQuietReadyCard() {
        let speech = SpySystemVoiceSpeech()
        let downloader = FakeOnboardingTTSDownloadController()
        let controller = OnboardingController(
            speechService: speech,
            ttsDownloadController: downloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )

        XCTAssertFalse(controller.isKokoroNoticeCardVisible)
        XCTAssertEqual(controller.kokoroNoticePlacement, .settingsSidebar)

        // 步驟 ④ 啟動非阻塞下載
        controller.startKokoroDownload()
        XCTAssertEqual(downloader.startCount, 1)
        XCTAssertTrue(controller.isKokoroNoticeCardVisible)
        XCTAssertEqual(controller.kokoroNoticePlacement, .settingsSidebar)

        // 不等待下載即直接完成設定 → 全寬閱讀階段（低處）
        controller.finish()
        controller.completeClosingDemo()
        controller.advanceFromPhase41HoldToPhase42()
        XCTAssertEqual(controller.phase, .interactiveTranslatePrompt)
        XCTAssertEqual(controller.kokoroNoticePlacement, .floatingBottomLeft)
        XCTAssertTrue(controller.isKokoroNoticeCardVisible)

        // 導覽中途提前完成下載：維持顯示靜態完成態，且不切換語音引擎、Unit 7 仍走系統朗讀
        downloader.emit(.ready(installedBeforeOnboarding: false))
        XCTAssertTrue(controller.isKokoroNoticeCardVisible)
        XCTAssertEqual(controller.kokoroDownloadState, .ready(installedBeforeOnboarding: false))
        XCTAssertEqual(controller.selectedSpeechEngine, .system)

        controller.toggleInteractiveUnit7Speech()
        XCTAssertEqual(speech.systemVoiceSpeakCalls.count, 1)
        XCTAssertEqual(speech.systemVoiceSpeakCalls.first?.text, OnboardingPhase42Fixtures.unit7English)
        XCTAssertTrue(speech.genericSpeakCalls.isEmpty)

        // 進入 Unit 8 主側欄滑出 → 小卡回到主側欄「設定」分隔線上方（高處）
        controller.triggerInteractiveUnit7Translation()
        controller.advanceFromInteractiveUnit7ToUnit8()
        controller.applyVocabDemoBeat(.mainSidebarSlidingOut)
        XCTAssertEqual(controller.kokoroNoticePlacement, .mainSidebar)
        XCTAssertTrue(controller.isKokoroNoticeCardVisible)
    }

    func testCancelConfirmPausesChoreographyDismissKeepsDownloadingAndConfirmFallsBack() {
        let speech = SpySystemVoiceSpeech()
        let downloader = FakeOnboardingTTSDownloadController()
        let controller = OnboardingController(
            speechService: speech,
            ttsDownloadController: downloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )

        controller.startKokoroDownload()
        controller.finish()
        controller.completeClosingDemo()
        controller.advanceFromPhase41HoldToPhase42()
        controller.triggerInteractiveUnit7Translation()
        controller.advanceFromInteractiveUnit7ToUnit8()
        XCTAssertTrue(controller.isCursorHidden)

        // 點右上角 ×：暫停導覽、顯示滑鼠與確認彈窗
        let genBefore = controller.phase42Generation
        controller.requestCancelKokoroDownload()
        XCTAssertTrue(controller.isCancelKokoroConfirmPresented)
        XCTAssertTrue(controller.isPausedForKokoroCancelConfirm)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertEqual(controller.phase42Generation, genBefore + 1)

        // 選擇「繼續下載」：保留下載並恢復導覽節奏
        controller.dismissCancelKokoroConfirm()
        XCTAssertFalse(controller.isCancelKokoroConfirmPresented)
        XCTAssertFalse(controller.isPausedForKokoroCancelConfirm)
        XCTAssertTrue(controller.kokoroDownloadState.isBusy)
        XCTAssertEqual(downloader.cancelCount, 0)
        XCTAssertEqual(controller.phase42Generation, genBefore + 2)

        // 再次點 × 並選擇「確認取消下載」：中止下載並維持系統朗讀
        controller.requestCancelKokoroDownload()
        controller.confirmCancelKokoroDownload()
        XCTAssertEqual(downloader.cancelCount, 1)
        XCTAssertEqual(controller.kokoroDownloadState, .notInstalled)
        XCTAssertEqual(controller.selectedSpeechEngine, .system)
        XCTAssertFalse(controller.isKokoroNoticeCardVisible)
        XCTAssertFalse(controller.isCancelKokoroConfirmPresented)
    }

    func testFailureFallsBackToSystemAndRetryRestartsDownload() {
        let speech = SpySystemVoiceSpeech()
        let downloader = FakeOnboardingTTSDownloadController()
        let controller = OnboardingController(
            speechService: speech,
            ttsDownloadController: downloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )

        controller.startKokoroDownload()
        downloader.emit(.failed(message: "連線中斷，已自動退回系統朗讀。"))
        XCTAssertEqual(controller.selectedSpeechEngine, .system)
        XCTAssertTrue(controller.isKokoroNoticeCardVisible)
        XCTAssertTrue(controller.kokoroDownloadState.isFailed)

        controller.retryKokoroDownload()
        XCTAssertEqual(downloader.retryCount, 1)
        XCTAssertTrue(controller.kokoroDownloadState.isBusy)
    }

    func testReplayWithPreinstalledKokoroDoesNotRedownload() {
        let speech = SpySystemVoiceSpeech()
        let downloader = FakeOnboardingTTSDownloadController(initialState: .ready(installedBeforeOnboarding: true))
        let controller = OnboardingController(
            speechService: speech,
            ttsDownloadController: downloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true),
            isReplayMode: true
        )

        XCTAssertEqual(controller.kokoroDownloadState, .ready(installedBeforeOnboarding: true))
        XCTAssertFalse(controller.isKokoroNoticeCardVisible, "已安裝於導覽前之重播不顯示下載進度小卡")

        controller.startKokoroDownload()
        XCTAssertEqual(downloader.startCount, 0, "本機已安裝 Kokoro-82M 時不應重複觸發 425 MB 下載")
    }

    func testMockSandboxScriptFailsAt50PercentAfter2sThenSucceedsAfter4sOnRetry() async {
        final class SleepRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var totalNs: UInt64 = 0
            private var ticks: Int = 0
            func record(_ ns: UInt64) {
                lock.withLock {
                    totalNs += ns
                    ticks += 1
                }
            }
            func snapshot() -> (totalNs: UInt64, ticks: Int) {
                lock.withLock { (totalNs, ticks) }
            }
            func reset() {
                lock.withLock {
                    totalNs = 0
                    ticks = 0
                }
            }
        }

        let recorder = SleepRecorder()
        let mock = MockSandboxOnboardingTTSDownloadController { ns in
            recorder.record(ns)
        }

        var observedStates: [OnboardingKokoroDownloadState] = []
        mock.onDownloadStateChanged = { state in
            observedStates.append(state)
        }

        // 首次點擊：20 × 100ms = 2.0s，到達 50% 後失敗
        mock.startDownload()
        for _ in 0..<200 where !mock.downloadState.isFailed {
            await Task.yield()
        }
        let firstRun = recorder.snapshot()
        XCTAssertTrue(mock.downloadState.isFailed)
        XCTAssertEqual(firstRun.totalNs, 2_000_000_000, "首次模擬劇本總時長應為 2.0 秒")
        XCTAssertEqual(firstRun.ticks, 20)
        let peakFirstProgress = observedStates.compactMap { state -> Double? in
            if case .downloading(let p, _, _) = state { return p }
            return nil
        }.max() ?? 0
        XCTAssertEqual(peakFirstProgress, 0.50, accuracy: 0.001)

        // 點擊「重試」：34 下載 + 6 編譯 = 40 × 100ms = 4.0s，最後完成
        recorder.reset()
        observedStates.removeAll()
        mock.retryDownload()
        for _ in 0..<400 where !mock.downloadState.isReady {
            await Task.yield()
        }
        let retryRun = recorder.snapshot()
        XCTAssertEqual(mock.downloadState, .ready(installedBeforeOnboarding: false))
        XCTAssertEqual(retryRun.totalNs, 4_000_000_000, "重試模擬劇本總時長應為 4.0 秒")
        XCTAssertEqual(retryRun.ticks, 40)
        XCTAssertTrue(observedStates.contains(where: { if case .compiling = $0 { return true } else { return false } }))
    }

    func testCompletedQuietNoticeItemHidesCloseButtonAndUsesSuccessBadge() {
        let item = SidebarNoticeItem(
            id: "onboarding.kokoro.download",
            payload: .task(
                title: "Kokoro-82M 已就緒",
                state: .completedQuiet(hint: "導覽結束後即可選擇聲線", waveToken: 1)
            )
        )
        XCTAssertEqual(item.badgeKind, .success)
        XCTAssertFalse(item.showsCloseButton)
        XCTAssertFalse(item.isDownloadBadgePulsing)

        // 確認 downloading / compiling / ready 三態搭配主舞台皆可安全排版
        NSApplication.shared.setActivationPolicy(.prohibited)
        let downloader = FakeOnboardingTTSDownloadController()
        let controller = OnboardingController(
            speechService: SpySystemVoiceSpeech(),
            ttsDownloadController: downloader,
            initialPhase: .voiceSelection,
            platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        )
        let host = NSHostingView(rootView: OnboardingPreviewRootView(controller: controller))
        host.frame = NSRect(x: 0, y: 0, width: 1140, height: 740)
        for state: OnboardingKokoroDownloadState in [
            .downloading(progress: 0.68, bytesReceived: 289 * 1024 * 1024, bytesTotal: NeuralTTSModelState.expectedDownloadBytes),
            .compiling(progress: 0.94),
            .failed(message: "網路中斷"),
            .ready(installedBeforeOnboarding: false)
        ] {
            downloader.emit(state)
            host.layoutSubtreeIfNeeded()
        }
        XCTAssertEqual(host.frame.width, 1140)
    }
}
