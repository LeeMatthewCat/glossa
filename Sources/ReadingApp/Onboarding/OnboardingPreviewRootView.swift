import AppKit
import SwiftUI
import ReadingCore

/// Phase 4-1 獨立導覽展示 App 根視圖：
/// 整合 6 拍電影運鏡開場、左側動畫滑出設定欄、收尾帶過作者短文與結語句翻譯，以及無縫鼠標接棒與略過淡入淡出。
public struct OnboardingPreviewRootView: View {
    @Bindable var controller: OnboardingController
    @State private var introHasAppeared: Bool = false
    @State private var morphExpanded: Bool = false
    @State private var isAwaitingSidebarCursorHandoff: Bool = false
    @State private var cursorTracker = SimulatedCursorPositionTracker()

    public init(controller: OnboardingController) {
        self.controller = controller
    }

    private var palette: ThemePalette { controller.palette }

    public var body: some View {
        ZStack {
            palette.bgCanvas
                .ignoresSafeArea()

            // 主閱讀舞台＋左側滑出設定欄（第 4 拍過渡進場後一路延續到結語句完成）
            if controller.phase != .iconReveal {
                workspaceStage
                    .opacity(controller.phase == .morphToReader ? (morphExpanded ? 1.0 : 0.0) : 1.0)
                    .scaleEffect(controller.phase == .morphToReader ? (morphExpanded ? 1.0 : 0.92) : 1.0)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.78), value: morphExpanded)
                    .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.40), value: controller.phase)
            }

            // 拍 1~4：平面分層向量圖標登場、字標滑出／收回、放大優雅過渡進真實閱讀頁
            if controller.phase == .iconReveal || controller.phase == .morphToReader {
                introIconAndMorphStage
            }

            // 完成收尾句翻譯後，於畫面底部呈現低調精簡的設定摘要與重播控制列（不遮擋結語句）
            if controller.phase == .completed {
                VStack {
                    Spacer()
                    completedBottomBar
                        .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // 右上角「略過」按鈕：直到收尾結語句翻譯顯示完畢、真實鼠標恢復時才淡入；凡鼠標隱藏時一律淡出隱藏
            VStack {
                HStack {
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.25)) {
                            controller.skip()
                        }
                    } label: {
                        Text("略過")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.inkMuted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.bgCanvas.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(controller.isSkipAvailable ? 1.0 : 0.0)
                    .allowsHitTesting(controller.isSkipAvailable)
                    .animation(.easeOut(duration: 0.32), value: controller.isSkipAvailable)
                }
                .padding(.top, 12)
                .padding(.trailing, 18)
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if controller.phase.isAutomatedCinema {
                controller.handleIntroTapOrConfirmKey()
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.space, .return]) { _ in
            if controller.phase.isAutomatedCinema {
                controller.handleIntroTapOrConfirmKey()
                return .handled
            }
            return .ignored
        }
        .animation(.easeOut(duration: 0.26), value: controller.selectedTheme)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.36), value: controller.phase)
        .background(WindowThemeAccessor(palette: palette))
        .background(WindowCloseObserver {
            controller.handleWindowCloseOrDisappear()
        })
        .background(IntroCursorHider(shouldHide: controller.isCursorHidden || isAwaitingSidebarCursorHandoff))
        .toolbarBackground(palette.windowTitlebarColor, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbarColorScheme(palette.colorScheme, for: .windowToolbar)
        .preferredColorScheme(palette.colorScheme)
        .task(id: controller.replayGeneration) {
            await runIntroChoreographyIfNeeded()
        }
        .task(id: controller.phase == .closingNoteDemo) {
            if controller.phase == .closingNoteDemo {
                await runClosingChoreography()
            }
        }
        .onDisappear {
            isAwaitingSidebarCursorHandoff = false
            controller.handleWindowCloseOrDisappear()
        }
    }

    // MARK: - Beats 1~4: Flat Layered Vector Icon Reveal & Morph

    private var isWordmarkOpen: Bool {
        controller.phase == .iconReveal && controller.introBeat == .wordmarkRevealed
    }

    private var isWordmarkRetracted: Bool {
        controller.phase == .iconReveal && controller.introBeat == .wordmarkRetracted
    }

    private var isMorphing: Bool {
        controller.phase == .morphToReader
    }

    private var introIconAndMorphStage: some View {
        ZStack {
            if isMorphing {
                OnboardingFlatIconView(
                    theme: controller.selectedTheme,
                    size: 168,
                    showSquircleTile: false
                )
                .scaleEffect(morphExpanded ? 5.2 : 1.04)
                .opacity(morphExpanded ? 0.0 : 0.24)
                .blur(radius: morphExpanded ? 3.0 : 0.0)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.85), value: morphExpanded)
                .allowsHitTesting(false)
            }

            HStack(spacing: 0) {
                OnboardingFlatIconView(
                    theme: controller.selectedTheme,
                    size: 124,
                    showSquircleTile: true
                )
                .shadow(color: palette.cardShadow.opacity(1.6), radius: 22, x: 0, y: 12)
                .scaleEffect(
                    isMorphing ? (morphExpanded ? 3.2 : 1.04)
                    : (isWordmarkRetracted ? 1.04 : (introHasAppeared ? 1.0 : 0.90))
                )
                .opacity(isMorphing ? (morphExpanded ? 0.0 : 0.92) : (introHasAppeared ? 1.0 : 0.0))
                .zIndex(2)

                ZStack(alignment: .leading) {
                    Text("Glossa")
                        .font(.custom("Georgia-Bold", size: 46))
                        .tracking(-0.9)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize()
                        .offset(x: isWordmarkOpen ? 30 : -170)
                        .opacity(isWordmarkOpen ? 1.0 : 0.0)
                }
                .frame(width: isWordmarkOpen ? 186 : 0, height: 76, alignment: .leading)
                .clipped()
                .padding(.leading, isWordmarkOpen ? -14 : 0)
                .zIndex(1)
            }
            .animation(
                isWordmarkRetracted
                    ? .timingCurve(0.4, 0, 0.2, 1, duration: 0.34)
                    : .timingCurve(0.22, 1, 0.36, 1, duration: 0.80),
                value: isWordmarkOpen
            )
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.55), value: introHasAppeared)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.78), value: morphExpanded)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Workspace Stage (Reader + Animated 280pt Left Sidebar)

    private var workspaceStage: some View {
        HStack(spacing: 0) {
            if controller.isLeftSidebarVisible {
                OnboardingSidebarView(controller: controller)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            OnboardingReaderStageView(
                controller: controller,
                cursorTracker: cursorTracker,
                keepTitleCursorForSidebarHandoff: isAwaitingSidebarCursorHandoff
            )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isLeftSidebarVisible)
    }

    // MARK: - Completed Bottom Summary Pill

    private var completedBottomBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 7, height: 7)

                Text(controller.didSkip ? "已略過後續導覽" : "外觀與語速已設定")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                Text("·")
                    .foregroundStyle(palette.inkMuted)

                Text("\(controller.selectedTheme.labelZh) / \(controller.selectedFontSize.labelZh) \(Int(controller.selectedFontSize.bodyFontSize))pt / \(controller.selectedSpeechRate.displayTitle) \(controller.selectedSpeechRate.onboardingMultiplierLabel)")
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1, height: 18)

            Button {
                withAnimation(.easeOut(duration: 0.28)) {
                    controller.returnToSettings()
                }
            } label: {
                Text("微調設定")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                introHasAppeared = false
                morphExpanded = false
                isAwaitingSidebarCursorHandoff = false
                controller.replayFromBeginning()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("重播導覽")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(palette.bgSurface, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow.opacity(1.8), radius: 18, x: 0, y: 8)
    }

    // MARK: - Intro & Closing Choreographies

    @MainActor
    private func sleepWhile(phase expected: OnboardingPhase, milliseconds: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(milliseconds))
        return !Task.isCancelled && controller.phase == expected
    }

    @MainActor
    private func runIntroChoreographyIfNeeded() async {
        guard controller.phase == .iconReveal else { return }

        introHasAppeared = false
        morphExpanded = false

        // 拍 1：平面分層向量圖標於視窗正中央柔和登場
        guard await sleepWhile(phase: .iconReveal, milliseconds: 120) else { return }
        introHasAppeared = true

        // 拍 2：圖標微向左移，Glossa 字標從圖標右側底下緩緩滑出
        guard await sleepWhile(phase: .iconReveal, milliseconds: 720) else { return }
        controller.applyIntroBeat(.wordmarkRevealed)

        // 拍 3：短暫停留後，Glossa 字標快速向左收回消失於圖標底下，圖標回正
        guard await sleepWhile(phase: .iconReveal, milliseconds: 1450) else { return }
        controller.applyIntroBeat(.wordmarkRetracted)

        // 拍 4：圖標優雅放大並過渡進真實閱讀頁面
        guard await sleepWhile(phase: .iconReveal, milliseconds: 480) else { return }
        controller.advanceIntroPhase() // -> .morphToReader
        guard await sleepWhile(phase: .morphToReader, milliseconds: 40) else { return }
        morphExpanded = true

        // 拍 5a：鏡頭平滑推近英文歡迎標題
        guard await sleepWhile(phase: .morphToReader, milliseconds: 860) else { return }
        controller.advanceIntroPhase() // -> .focusTranslateDemo (.zoomToTitle)

        // 拍 5b：模擬鼠標從右下平滑滑向標題右側「翻譯」鈕並停穩
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 620) else { return }
        controller.applyIntroBeat(.cursorApproaching)

        // 拍 5c：模擬鼠標抵達後特寫點擊「翻譯」鈕
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 580) else { return }
        controller.applyIntroBeat(.cursorClickingTranslate)

        // 拍 5d：略微拉開鏡頭，標題下方平滑展開中文歡迎詞（假鼠標持續停留在按鈕上）
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 360) else { return }
        controller.applyIntroBeat(.titleTranslationExpanded)

        // 拍 6a：鏡頭俐落拉回整頁視角
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 1200) else { return }
        controller.applyIntroBeat(.pullBackToFullPage)

        // 拍 6b：左側 280pt 設定欄滑出期間，假鼠標持續貼在「翻譯」鈕上跟著右移；等側邊欄到位後再無縫交棒給真實鼠標
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 520) else { return }
        isAwaitingSidebarCursorHandoff = true
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
            controller.advanceIntroPhase() // -> .themeSelection
        }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else {
            isAwaitingSidebarCursorHandoff = false
            return
        }
        cursorTracker.warpRealCursorToSimulatedTip(for: .titleTranslateButton)
        isAwaitingSidebarCursorHandoff = false
    }

    @MainActor
    private func runClosingChoreography() async {
        // 1. 等左側設定欄收合並藏起真實鼠標
        guard await sleepWhile(phase: .closingNoteDemo, milliseconds: 360) else { return }

        // 2. 白底聚焦卡片依序輕快滑過作者的 4 句小文章
        let glideBeats: [OnboardingClosingBeat] = [
            .glidingUnit2,
            .glidingUnit3,
            .glidingUnit4,
            .glidingUnit5
        ]
        for beat in glideBeats {
            controller.applyClosingBeat(beat)
            guard await sleepWhile(phase: .closingNoteDemo, milliseconds: 380) else { return }
        }

        // 3. 停在結語句（Second thoughts? You can always change these in Settings later!）
        controller.applyClosingBeat(.focusedClosingUnit)
        guard await sleepWhile(phase: .closingNoteDemo, milliseconds: 560) else { return }

        // 4. 模擬鼠標滑向結語句右側「翻譯」按鈕
        controller.applyClosingBeat(.cursorApproaching)
        guard await sleepWhile(phase: .closingNoteDemo, milliseconds: 560) else { return }

        // 5. 模擬鼠標按下「翻譯」鈕
        controller.applyClosingBeat(.cursorClickingTranslate)
        guard await sleepWhile(phase: .closingNoteDemo, milliseconds: 340) else { return }

        // 6. 展開中文「後悔了嗎？之後還可以到設定裡改喔！」（假鼠標持續停留在按鈕上）
        controller.applyClosingBeat(.translationExpanded)
        guard await sleepWhile(phase: .closingNoteDemo, milliseconds: 900) else { return }

        // 7. 將真實鼠標精準定位於假鼠標尖端並同步恢復鼠標＋淡入右上角「略過」按鈕
        cursorTracker.warpRealCursorToSimulatedTip(for: .closingTranslateButton)
        withAnimation(.easeOut(duration: 0.32)) {
            controller.completeClosingDemo()
        }
    }
}

/// 監聽視窗關閉事件，確保使用者直接關閉預覽視窗時立即停止離線朗讀。
private struct WindowCloseObserver: NSViewRepresentable {
    let onWillClose: @MainActor () -> Void

    final class ObserverView: NSView {
        var onWillClose: (@MainActor () -> Void)?
        private var token: NSObjectProtocol?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                removeObserver()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObserver()
            guard let window else { return }
            token = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.onWillClose?()
                }
            }
        }

        func removeObserver() {
            if let token {
                NotificationCenter.default.removeObserver(token)
                self.token = nil
            }
        }
    }

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView(frame: .zero)
        view.onWillClose = onWillClose
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onWillClose = onWillClose
    }

    static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
        nsView.removeObserver()
    }
}

/// 自動運鏡期間僅在「導覽視窗範圍內」暫時隱藏系統鼠標；鼠標移出視窗、切換 App 或關閉視窗時立即恢復可見。
/// 嚴格成對呼叫 `NSCursor.hide()`／`unhide()`，絕不造成鼠標卡死隱藏。
private struct IntroCursorHider: NSViewRepresentable {
    let shouldHide: Bool

    final class CursorHostView: NSView {
        var shouldHide: Bool = false {
            didSet { syncCursorVisibility() }
        }
        private var isHiddenBySelf: Bool = false
        private var isMouseInsideWindow: Bool = false
        private var trackingArea: NSTrackingArea?
        private var tokens: [NSObjectProtocol] = []

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea {
                removeTrackingArea(trackingArea)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
            refreshMouseInsideState()
            syncCursorVisibility()
        }

        override func mouseEntered(with event: NSEvent) {
            isMouseInsideWindow = true
            syncCursorVisibility()
        }

        override func mouseExited(with event: NSEvent) {
            isMouseInsideWindow = false
            unhideIfNeeded()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                isMouseInsideWindow = false
                unhideIfNeeded()
                removeObservers()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObservers()
            guard let window else {
                isMouseInsideWindow = false
                unhideIfNeeded()
                return
            }

            let center = NotificationCenter.default
            tokens = [
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.refreshMouseInsideState()
                        self?.syncCursorVisibility()
                    }
                },
                center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.isMouseInsideWindow = false
                        self?.unhideIfNeeded()
                    }
                },
                center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.isMouseInsideWindow = false
                        self?.unhideIfNeeded()
                    }
                },
                center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.refreshMouseInsideState()
                        self?.syncCursorVisibility()
                    }
                },
                center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.isMouseInsideWindow = false
                        self?.unhideIfNeeded()
                    }
                }
            ]
            refreshMouseInsideState()
            syncCursorVisibility()
        }

        @MainActor
        private func refreshMouseInsideState() {
            guard let window else {
                isMouseInsideWindow = false
                return
            }
            let mouseInWindow = window.mouseLocationOutsideOfEventStream
            let mouseInView = convert(mouseInWindow, from: nil)
            isMouseInsideWindow = bounds.contains(mouseInView)
        }

        @MainActor
        func syncCursorVisibility() {
            refreshMouseInsideState()
            let canHide = shouldHide && isMouseInsideWindow && (window?.isKeyWindow == true) && NSApp.isActive
            if canHide {
                if !isHiddenBySelf {
                    NSCursor.hide()
                    isHiddenBySelf = true
                }
            } else {
                unhideIfNeeded()
            }
        }

        @MainActor
        func unhideIfNeeded() {
            guard isHiddenBySelf else { return }
            NSCursor.unhide()
            isHiddenBySelf = false
        }

        @MainActor
        func removeObservers() {
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens.removeAll()
        }
    }

    func makeNSView(context: Context) -> CursorHostView {
        let view = CursorHostView(frame: .zero)
        view.shouldHide = shouldHide
        return view
    }

    func updateNSView(_ nsView: CursorHostView, context: Context) {
        nsView.shouldHide = shouldHide
    }

    static func dismantleNSView(_ nsView: CursorHostView, coordinator: ()) {
        nsView.unhideIfNeeded()
        nsView.removeObservers()
    }
}
