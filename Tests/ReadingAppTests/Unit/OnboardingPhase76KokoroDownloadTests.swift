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

        // 點右上角 ×：原地暫停導覽、顯示滑鼠與確認彈窗，且不得累加 phase42Generation 重跑當前階段
        let genBefore = controller.phase42Generation
        controller.requestCancelKokoroDownload()
        XCTAssertTrue(controller.isCancelKokoroConfirmPresented)
        XCTAssertTrue(controller.isPausedForKokoroCancelConfirm)
        XCTAssertFalse(controller.isCursorHidden)
        XCTAssertEqual(controller.phase42Generation, genBefore)

        // 選擇「繼續下載」：保留下載並從原進度續播，generation 仍維持不變
        controller.dismissCancelKokoroConfirm()
        XCTAssertFalse(controller.isCancelKokoroConfirmPresented)
        XCTAssertFalse(controller.isPausedForKokoroCancelConfirm)
        XCTAssertTrue(controller.kokoroDownloadState.isBusy)
        XCTAssertEqual(downloader.cancelCount, 0)
        XCTAssertEqual(controller.phase42Generation, genBefore)

        // 再次點 × 並選擇「確認取消下載」：中止下載並維持系統朗讀，generation 仍維持不變
        controller.requestCancelKokoroDownload()
        controller.confirmCancelKokoroDownload()
        XCTAssertEqual(downloader.cancelCount, 1)
        XCTAssertEqual(controller.kokoroDownloadState, .notInstalled)
        XCTAssertEqual(controller.selectedSpeechEngine, .system)
        XCTAssertFalse(controller.isKokoroNoticeCardVisible)
        XCTAssertFalse(controller.isCancelKokoroConfirmPresented)
        XCTAssertEqual(controller.phase42Generation, genBefore)
    }

    func testCancelConfirmFreezesAndResumesExactRemainingHoldWithoutReplay() async {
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
        let genBefore = controller.phase42Generation

        // 1. 模擬睡到一半打開取消確認（「繼續下載」後從剩餘毫秒續跑，不重跑）
        final class AtomicCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func increment() -> Int {
                lock.withLock {
                    value += 1
                    return value
                }
            }
            var current: Int { lock.withLock { value } }
        }

        let dismissCounter = AtomicCounter()
        var didAdvanceAfterWait = false
        let dismissTask = Task { @MainActor in
            let ok = await controller.sleepWhileChoreographyActive(
                phase: .vocabLookupAndLibraryDemo,
                generation: genBefore,
                milliseconds: 200,
                sliceMilliseconds: 50,
                sleep: { _ in
                    if dismissCounter.increment() == 2 {
                        await MainActor.run {
                            controller.requestCancelKokoroDownload()
                        }
                    }
                    await Task.yield()
                }
            )
            if ok {
                didAdvanceAfterWait = true
            }
        }

        for _ in 0..<20 where !controller.isPausedForKokoroCancelConfirm {
            await Task.yield()
        }
        XCTAssertTrue(controller.isPausedForKokoroCancelConfirm)
        XCTAssertEqual(dismissCounter.current, 2)
        XCTAssertFalse(didAdvanceAfterWait)
        XCTAssertEqual(controller.phase42Generation, genBefore)

        controller.dismissCancelKokoroConfirm()
        await dismissTask.value
        XCTAssertTrue(didAdvanceAfterWait)
        XCTAssertEqual(dismissCounter.current, 4, "繼續下載應只補完剩餘 2 個 slice，不從頭重跑")
        XCTAssertEqual(controller.phase42Generation, genBefore)

        // 2. 模擬暫停後選擇「確認取消下載」：立即取消下載並恢復執行
        var confirmAdvanced = false
        let confirmCounter = AtomicCounter()
        let confirmTask = Task { @MainActor in
            let ok = await controller.sleepWhileChoreographyActive(
                phase: .vocabLookupAndLibraryDemo,
                generation: genBefore,
                milliseconds: 150,
                sliceMilliseconds: 50,
                sleep: { _ in
                    if confirmCounter.increment() == 1 {
                        await MainActor.run {
                            controller.requestCancelKokoroDownload()
                        }
                    }
                    await Task.yield()
                }
            )
            confirmAdvanced = ok
        }
        for _ in 0..<20 where !controller.isPausedForKokoroCancelConfirm {
            await Task.yield()
        }
        XCTAssertTrue(controller.isPausedForKokoroCancelConfirm)
        controller.confirmCancelKokoroDownload()
        await confirmTask.value
        XCTAssertTrue(confirmAdvanced)
        XCTAssertEqual(confirmCounter.current, 3)
        XCTAssertEqual(downloader.cancelCount, 1)
        XCTAssertEqual(controller.phase42Generation, genBefore)

        // 3. 模擬暫停期間下載已完成或失敗：自動關閉彈窗並解除凍結
        controller.startKokoroDownload()
        controller.requestCancelKokoroDownload()
        let autoUnblockTask = Task { @MainActor in
            await controller.sleepWhileChoreographyActive(
                phase: .vocabLookupAndLibraryDemo,
                generation: genBefore,
                milliseconds: 0,
                sliceMilliseconds: 50,
                sleep: { _ in }
            )
        }
        await Task.yield()
        downloader.emit(.ready(installedBeforeOnboarding: false))
        let unblocked = await autoUnblockTask.value
        XCTAssertTrue(unblocked)
        XCTAssertFalse(controller.isCancelKokoroConfirmPresented)
        XCTAssertFalse(controller.isPausedForKokoroCancelConfirm)

        // 4. 模擬暫停期間外部取消 Task：立即返回 false 不卡住
        downloader.emit(.downloading(progress: 0.4, bytesReceived: 100, bytesTotal: 250))
        controller.requestCancelKokoroDownload()
        let cancelTask = Task { @MainActor in
            await controller.sleepWhileChoreographyActive(
                phase: .vocabLookupAndLibraryDemo,
                generation: genBefore,
                milliseconds: 100,
                sliceMilliseconds: 50,
                sleep: { _ in }
            )
        }
        await Task.yield()
        cancelTask.cancel()
        let cancelledResult = await cancelTask.value
        XCTAssertFalse(cancelledResult)
        controller.dismissCancelKokoroConfirm()
    }

    func testKokoroNoticePlacementAdaptiveWidthsAndCardRenderSmoke() {
        XCTAssertEqual(OnboardingKokoroNoticePlacement.settingsSidebar.cardBaseWidth, 240)
        XCTAssertEqual(OnboardingKokoroNoticePlacement.floatingBottomLeft.cardBaseWidth, SidebarNoticeMotionTokens.cardWidth)
        XCTAssertEqual(OnboardingKokoroNoticePlacement.mainSidebar.cardBaseWidth, SidebarNoticeMotionTokens.cardWidth)
        XCTAssertEqual(OnboardingKokoroNoticePlacement.settingsSidebar.leadingPadding, 20)
        XCTAssertEqual(OnboardingKokoroNoticePlacement.floatingBottomLeft.leadingPadding, 16)
        XCTAssertEqual(OnboardingKokoroNoticePlacement.mainSidebar.leadingPadding, 12)

        NSApplication.shared.setActivationPolicy(.prohibited)
        let queue = SidebarNoticeQueue()
        OnboardingKokoroNoticeMapper.sync(
            state: .downloading(
                progress: 0.42,
                bytesReceived: 178 * 1024 * 1024,
                bytesTotal: NeuralTTSModelState.expectedDownloadBytes
            ),
            into: queue,
            noticeId: "onboarding.kokoro.width-smoke",
            readyMode: .onboardingQuiet(),
            waveToken: 0,
            shakeToken: 0,
            onCancelDownloading: {},
            onCancelFailed: {},
            onRetry: {}
        )
        let palette = ThemePalette.forTheme(.paper)
        for width in [CGFloat(240), CGFloat(192)] {
            let hosting = NSHostingView(
                rootView: SidebarNoticeStackContainerView(queue: queue, palette: palette)
                    .frame(width: width)
            )
            hosting.layoutSubtreeIfNeeded()
            XCTAssertEqual(hosting.fittingSize.width, width, accuracy: 2.0)
        }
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

    func testSharedKokoroNoticeMapperCoversAllStatesAndModes() {
        let totalBytes = NeuralTTSModelState.expectedDownloadBytes
        let totalMB = Int(Double(totalBytes) / (1024.0 * 1024.0))
        let queue = SidebarNoticeQueue()
        var cancelDownloadingCount = 0
        var cancelFailedCount = 0
        var retryCount = 0
        var primaryCount = 0

        // 1. downloading: MB rounding + canPause == false + cancelDownloading handler
        let downloading = OnboardingKokoroDownloadState.downloading(
            progress: 0.5,
            bytesReceived: totalBytes / 2,
            bytesTotal: totalBytes
        )
        XCTAssertTrue(downloading.shouldDisplayInNoticeCard)
        OnboardingKokoroNoticeMapper.sync(
            state: downloading,
            into: queue,
            noticeId: "test.kokoro",
            readyMode: .onboardingQuiet(),
            waveToken: 1,
            shakeToken: 2,
            onCancelDownloading: { cancelDownloadingCount += 1 },
            onCancelFailed: { cancelFailedCount += 1 },
            onRetry: { retryCount += 1 }
        )
        let expectedHalfMB = Int((0.5 * Double(totalMB)).rounded())
        XCTAssertEqual(
            queue.items.first?.payload,
            .task(
                title: "下載 Kokoro-82M",
                state: .downloading(progress: 0.5, remainingText: "\(expectedHalfMB)/\(totalMB) MB", canPause: false)
            )
        )
        queue.handleCancel(id: "test.kokoro")
        XCTAssertEqual(cancelDownloadingCount, 1)

        // 2. compiling: remaining text "最佳化編譯中…"
        let compiling = OnboardingKokoroDownloadState.compiling(progress: 0.92)
        XCTAssertTrue(compiling.shouldDisplayInNoticeCard)
        let compilingEntry = OnboardingKokoroNoticeMapper.makeEntry(
            state: compiling,
            noticeId: "test.kokoro",
            readyMode: .onboardingQuiet(),
            waveToken: 1,
            shakeToken: 2,
            onCancelDownloading: { cancelDownloadingCount += 1 },
            onCancelFailed: { cancelFailedCount += 1 },
            onRetry: { retryCount += 1 }
        )
        XCTAssertEqual(
            compilingEntry?.item.payload,
            .task(title: "下載 Kokoro-82M", state: .downloading(progress: 0.92, remainingText: "最佳化編譯中…", canPause: false))
        )

        // 3. failed: retry + cancelFailed handlers
        let failed = OnboardingKokoroDownloadState.failed(message: "連線逾時")
        XCTAssertTrue(failed.shouldDisplayInNoticeCard)
        OnboardingKokoroNoticeMapper.sync(
            state: failed,
            into: queue,
            noticeId: "test.kokoro",
            readyMode: .onboardingQuiet(),
            waveToken: 1,
            shakeToken: 3,
            onCancelDownloading: { cancelDownloadingCount += 1 },
            onCancelFailed: { cancelFailedCount += 1 },
            onRetry: { retryCount += 1 }
        )
        XCTAssertEqual(
            queue.items.first?.payload,
            .task(title: "下載 Kokoro-82M 失敗", state: .failed(message: "連線逾時", retryTitle: "重試", shakeToken: 3))
        )
        queue.handleRetry(id: "test.kokoro")
        queue.handleCancel(id: "test.kokoro")
        XCTAssertEqual(retryCount, 1)
        XCTAssertEqual(cancelFailedCount, 1)

        // 4. ready(false): quiet in onboarding vs interactive CTA in main app
        let readyFresh = OnboardingKokoroDownloadState.ready(installedBeforeOnboarding: false)
        XCTAssertTrue(readyFresh.shouldDisplayInNoticeCard)
        let quietEntry = OnboardingKokoroNoticeMapper.makeEntry(
            state: readyFresh,
            noticeId: "test.kokoro",
            readyMode: .onboardingQuiet(),
            waveToken: 4,
            shakeToken: 0,
            onCancelDownloading: {},
            onCancelFailed: {},
            onRetry: {}
        )
        XCTAssertEqual(
            quietEntry?.item.payload,
            .task(title: "Kokoro-82M 已就緒", state: .completedQuiet(hint: "導覽結束後即可選擇聲線", waveToken: 4))
        )

        OnboardingKokoroNoticeMapper.sync(
            state: readyFresh,
            into: queue,
            noticeId: "test.kokoro",
            readyMode: .mainAppInteractive(onPrimaryAction: { primaryCount += 1 }),
            waveToken: 5,
            shakeToken: 0,
            onCancelDownloading: {},
            onCancelFailed: {},
            onRetry: {}
        )
        XCTAssertEqual(
            queue.items.first?.payload,
            .task(title: "Kokoro-82M 已就緒", state: .completed(primaryActionTitle: "選擇朗讀聲線 ›", waveToken: 5))
        )
        queue.handlePrimaryAction(id: "test.kokoro")
        XCTAssertEqual(primaryCount, 1)

        // 5. ready(true) & notInstalled: nil entry and dismisses queue
        XCTAssertFalse(OnboardingKokoroDownloadState.ready(installedBeforeOnboarding: true).shouldDisplayInNoticeCard)
        XCTAssertFalse(OnboardingKokoroDownloadState.notInstalled.shouldDisplayInNoticeCard)
        OnboardingKokoroNoticeMapper.sync(
            state: .ready(installedBeforeOnboarding: true),
            into: queue,
            noticeId: "test.kokoro",
            readyMode: .onboardingQuiet(),
            waveToken: 5,
            shakeToken: 0,
            onCancelDownloading: {},
            onCancelFailed: {},
            onRetry: {}
        )
        XCTAssertTrue(queue.items.isEmpty)
        XCTAssertEqual(AppState.cancelKokoroDownloadConfirmSpec.title, OnboardingKokoroNoticeMapper.cancelConfirmSpec.title)
    }

    func testVoiceSelectionSidebarNeverTruncatesKokoroTitleOrBadgesAcrossAllStatesAndScales() {
        NSApplication.shared.setActivationPolicy(.prohibited)

        final class FrameBox: @unchecked Sendable {
            var frames: [OnboardingVoiceCardFrameKey: CGRect] = [:]
        }

        func measureNaturalTextWidth(
            _ text: String,
            fontSize: CGFloat,
            weight: Font.Weight,
            scale: CGFloat,
            monospacedDigit: Bool = false
        ) -> CGFloat {
            let s = InterfaceScaler(scale)
            let base = Text(text).font(s.font(fontSize, weight: weight))
            let view = (monospacedDigit ? AnyView(base.monospacedDigit()) : AnyView(base))
                .fixedSize(horizontal: true, vertical: false)
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.width
        }

        let totalBytes = NeuralTTSModelState.expectedDownloadBytes
        let states: [(label: String, state: OnboardingKokoroDownloadState, badge: String, isBusy: Bool)] = [
            ("notInstalled", .notInstalled, "↓ 下載 425 MB", false),
            ("downloading", .downloading(progress: 1.0, bytesReceived: totalBytes, bytesTotal: totalBytes), "背景下載中 100%", true),
            ("compiling", .compiling(progress: 0.95), "最佳化編譯中…", true),
            ("failed", .failed(message: "連線中斷"), "↻ 重試下載", false),
            ("ready", .ready(installedBeforeOnboarding: false), "已就緒 ✓", false)
        ]
        let scales: [CGFloat] = [0.8, 0.9, 1.0, 1.1, 1.2, 1.3]

        for scale in scales {
            let s = InterfaceScaler(scale)
            let kokoroTitleW = measureNaturalTextWidth("Kokoro-82M 神經語音", fontSize: 12.5, weight: .bold, scale: scale)
            let systemTitleW = measureNaturalTextWidth("macOS 系統朗讀", fontSize: 12.5, weight: .bold, scale: scale)

            for item in states {
                let downloader = FakeOnboardingTTSDownloadController(initialState: item.state)
                let controller = OnboardingController(
                    speechService: SpySystemVoiceSpeech(),
                    ttsDownloadController: downloader,
                    initialPhase: .voiceSelection,
                    platformCapabilities: SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
                )
                let box = FrameBox()
                let root = OnboardingSidebarView(controller: controller)
                    .environment(\.interfaceScale, scale)
                    .onPreferenceChange(OnboardingVoiceCardFramesPreferenceKey.self) { updated in
                        box.frames = updated
                    }
                let host = NSHostingView(rootView: root)
                host.frame = NSRect(x: 0, y: 0, width: s.pt(280), height: s.pt(740))
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()

                let ctx = "scale=\(Int((scale * 100).rounded()))% state=\(item.label)"
                XCTAssertEqual(host.fittingSize.width, s.pt(280), accuracy: 2.0, "側欄應維持 280pt 縮放寬度 (\(ctx))")

                if item.state.isReady {
                    let card = box.frames[.kokoroReadyCard]
                    let title = box.frames[.kokoroReadyTitle]
                    let badge = box.frames[.kokoroReadyBadge]
                    XCTAssertNotNil(card, "缺少 kokoroReadyCard (\(ctx))")
                    XCTAssertNotNil(title, "缺少 kokoroReadyTitle (\(ctx))")
                    XCTAssertNotNil(badge, "缺少 kokoroReadyBadge (\(ctx))")
                    if let card, let title, let badge {
                        let readyBadgeW = measureNaturalTextWidth("已就緒 ✓", fontSize: 10.5, weight: .bold, scale: scale)
                        XCTAssertGreaterThanOrEqual(title.width + 1.0, kokoroTitleW, "Ready 標題遭截斷 (\(ctx)): \(title.width) < \(kokoroTitleW)")
                        XCTAssertGreaterThanOrEqual(badge.width + 1.0, readyBadgeW, "Ready 徽章遭截斷 (\(ctx)): \(badge.width) < \(readyBadgeW)")
                        XCTAssertLessThanOrEqual(title.maxX, badge.minX + 0.5, "Ready 標題與徽章重疊 (\(ctx))")
                        XCTAssertLessThanOrEqual(badge.maxX, card.maxX + 0.5, "Ready 徽章超出卡片右緣 (\(ctx))")
                        XCTAssertGreaterThanOrEqual(title.minX, card.minX - 0.5, "Ready 標題超出卡片左緣 (\(ctx))")
                    }
                } else {
                    let sysCard = box.frames[.systemCard]
                    let sysTitle = box.frames[.systemTitle]
                    let sysBadge = box.frames[.systemBadge]
                    if let sysCard, let sysTitle, let sysBadge {
                        let sysBadgeText = item.isBusy ? "暫代朗讀" : "使用中 ✓"
                        let sysBadgeW = measureNaturalTextWidth(
                            sysBadgeText,
                            fontSize: 10.5,
                            weight: item.isBusy ? .regular : .bold,
                            scale: scale
                        )
                        XCTAssertGreaterThanOrEqual(sysTitle.width + 1.0, systemTitleW, "系統卡片標題遭截斷 (\(ctx))")
                        XCTAssertGreaterThanOrEqual(sysBadge.width + 1.0, sysBadgeW, "系統卡片標籤遭截斷 (\(ctx))")
                        XCTAssertLessThanOrEqual(sysTitle.maxX, sysBadge.minX + 0.5, "系統卡片標題與標籤重疊 (\(ctx))")
                        XCTAssertLessThanOrEqual(sysBadge.maxX, sysCard.maxX + 0.5, "系統卡片標籤超出卡片右緣 (\(ctx))")
                    } else {
                        XCTFail("缺少系統引擎卡片度量 (\(ctx))")
                    }

                    let card = box.frames[.kokoroEntryCard]
                    let title = box.frames[.kokoroEntryTitle]
                    let badge = box.frames[.kokoroEntryBadge]
                    XCTAssertNotNil(card, "缺少 kokoroEntryCard (\(ctx))")
                    XCTAssertNotNil(title, "缺少 kokoroEntryTitle (\(ctx))")
                    XCTAssertNotNil(badge, "缺少 kokoroEntryBadge (\(ctx))")
                    if let card, let title, let badge {
                        let badgeTextW = measureNaturalTextWidth(
                            item.badge,
                            fontSize: 10,
                            weight: item.isBusy ? .bold : .medium,
                            scale: scale,
                            monospacedDigit: item.isBusy
                        )
                        let minBadgeCapsuleW = badgeTextW + s.pt(16)
                        XCTAssertLessThanOrEqual(card.width, s.pt(240) + 1.0, "卡片寬度不得超過 240pt 可用欄寬 (\(ctx))")
                        XCTAssertGreaterThanOrEqual(title.width + 1.0, kokoroTitleW, "Kokoro 標題遭擠壓截斷 (\(ctx)): \(title.width) < \(kokoroTitleW)")
                        XCTAssertGreaterThanOrEqual(badge.width + 1.0, minBadgeCapsuleW, "Kokoro 徽章遭擠壓截斷 (\(ctx)): \(badge.width) < \(minBadgeCapsuleW)")
                        XCTAssertLessThanOrEqual(title.maxY, badge.minY + 0.5, "標題與狀態徽章應上下分行不重疊 (\(ctx))")
                        XCTAssertGreaterThanOrEqual(title.minX, card.minX - 0.5, "標題超出卡片左緣 (\(ctx))")
                        XCTAssertLessThanOrEqual(title.maxX, card.maxX + 0.5, "標題超出卡片右緣 (\(ctx))")
                        XCTAssertGreaterThanOrEqual(badge.minX, card.minX - 0.5, "徽章超出卡片左緣 (\(ctx))")
                        XCTAssertLessThanOrEqual(badge.maxX, card.maxX + 0.5, "徽章超出卡片右緣 (\(ctx))")
                    }
                }
            }
        }
    }
}
