import AppKit
import SwiftUI
import ReadingCore

/// Phase 4-1 獨立導覽展示 App 根視圖：
/// 整合 6 拍電影運鏡開場、左側動畫滑出設定欄、右側真實閱讀畫布與完成摘要畫面。
public struct OnboardingPreviewRootView: View {
    @Bindable var controller: OnboardingController
    @State private var introHasAppeared: Bool = false
    @State private var morphExpanded: Bool = false
    @State private var isHoveringSkipArea: Bool = false

    public init(controller: OnboardingController) {
        self.controller = controller
    }

    private var palette: ThemePalette { controller.palette }

    public var body: some View {
        ZStack {
            palette.bgCanvas
                .ignoresSafeArea()

            // 主閱讀舞台＋左側滑出設定欄（第 4 拍過渡進場後一路延續到步驟 ③）
            if controller.phase != .iconReveal && controller.phase != .completed {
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

            // 階段 7：完成設定或略過後的設定摘要畫面
            if controller.phase == .completed {
                completedSummaryStage
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            // 頂部低調操作列：右上角常駐「略過」按鈕（完成後自動隱藏）
            if controller.isSkipAvailable {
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                        .onHover { isHoveringSkipArea = $0 }
                    }
                    .padding(.top, 4)
                    .padding(.trailing, 6)
                    Spacer()
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if controller.phase.isIntroSequence {
                controller.handleIntroTapOrConfirmKey()
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.space, .return]) { _ in
            if controller.phase.isIntroSequence {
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
        .background(IntroCursorHider(shouldHide: controller.phase.isIntroSequence && !isHoveringSkipArea))
        .toolbarBackground(palette.windowTitlebarColor, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbarColorScheme(palette.colorScheme, for: .windowToolbar)
        .preferredColorScheme(palette.colorScheme)
        .task(id: controller.replayGeneration) {
            await runIntroChoreographyIfNeeded()
        }
        .onDisappear {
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
            // 拍 4 過渡期放大淡出的柔和向量圖標背影（取代厚重假書框）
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

            // 拍 1~3：平面分層圖標 ＋ 從右側底下緩緩滑出再快速收回的 Glossa 字標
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

                // 字標裁切遮罩：緊貼圖標右緣並位於圖標下方，實現真正「從圖標底下向右滑出、再向左收回消失」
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

    // MARK: - Workspace Stage (Beats 4~6 Reader + Steps ①~③ Animated Sidebar)

    private var workspaceStage: some View {
        HStack(spacing: 0) {
            if controller.isLeftSidebarVisible {
                OnboardingSidebarView(controller: controller)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            OnboardingReaderStageView(controller: controller)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: controller.isLeftSidebarVisible)
    }

    // MARK: - Completed / Skipped Summary Stage

    private var completedSummaryStage: some View {
        VStack(spacing: 24) {
            OnboardingFlatIconView(
                theme: controller.selectedTheme,
                size: 64,
                showSquircleTile: true
            )
            .shadow(color: palette.cardShadow.opacity(1.4), radius: 14, x: 0, y: 6)

            VStack(spacing: 8) {
                Text(controller.didSkip ? "已略過導覽" : "閱讀偏好設定完成")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Text(controller.didSkip
                     ? "已保留目前的外觀與朗讀設定，你隨時可以重新播放或回去微調。"
                     : "以下是本次導覽選定的閱讀氛圍，可隨時重播開場運鏡或回去調整。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            HStack(spacing: 12) {
                summaryTile(
                    label: "外觀主題",
                    value: controller.selectedTheme.labelZh,
                    detail: controller.selectedTheme.onboardingSubtitle,
                    swatchColor: palette.bgCanvas
                )
                summaryTile(
                    label: "閱讀字級",
                    value: controller.selectedFontSize.labelZh,
                    detail: "\(Int(controller.selectedFontSize.bodyFontSize)) pt",
                    swatchColor: nil
                )
                summaryTile(
                    label: "朗讀語速",
                    value: controller.selectedSpeechRate.displayTitle,
                    detail: controller.selectedSpeechRate.onboardingMultiplierLabel,
                    swatchColor: nil
                )
            }

            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeOut(duration: 0.28)) {
                        controller.returnToSettings()
                    }
                } label: {
                    Text("返回微調設定")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    introHasAppeared = false
                    morphExpanded = false
                    controller.replayFromBeginning()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("重新播放導覽")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9.5)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 34)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow.opacity(1.8), radius: 28, x: 0, y: 12)
        .padding(32)
    }

    private func summaryTile(label: String, value: String, detail: String, swatchColor: Color?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.inkMuted)

            HStack(spacing: 6) {
                if let swatchColor {
                    Circle()
                        .fill(swatchColor)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(palette.borderStrong, lineWidth: 1))
                }
                Text(value)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
            }

            Text(detail)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(palette.inkSecondary)
        }
        .frame(width: 132, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - 6-Beat Cinematic Intro Timeline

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

        // 拍 5c：模擬鼠標抵達後特寫點擊「翻譯」鈕（按鈕微壓＋波紋）
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 580) else { return }
        controller.applyIntroBeat(.cursorClickingTranslate)

        // 拍 5d：略微拉開鏡頭，標題下方平滑展開中文歡迎詞
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 360) else { return }
        controller.applyIntroBeat(.titleTranslationExpanded)

        // 拍 6a：鏡頭俐落拉回整頁視角
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 1200) else { return }
        controller.applyIntroBeat(.pullBackToFullPage)

        // 拍 6b：推進至步驟 ① 外觀主題，左側 280pt 設定欄平滑滑出
        guard await sleepWhile(phase: .focusTranslateDemo, milliseconds: 520) else { return }
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42)) {
            controller.advanceIntroPhase() // -> .themeSelection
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

/// 開場動畫期間（進入主題設定之前）暫時隱藏系統鼠標，避免與模擬鼠標或開場運鏡重疊干擾。
/// 嚴格成對呼叫 `NSCursor.hide()`／`unhide()`，於進入設定步驟、移至略過鈕、切換 App 或關閉視窗時立即恢復。
private struct IntroCursorHider: NSViewRepresentable {
    let shouldHide: Bool

    final class CursorHostView: NSView {
        var shouldHide: Bool = false {
            didSet { syncCursorVisibility() }
        }
        private var isHiddenBySelf: Bool = false
        private var tokens: [NSObjectProtocol] = []

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                unhideIfNeeded()
                removeObservers()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObservers()
            guard let window else {
                unhideIfNeeded()
                return
            }

            let center = NotificationCenter.default
            tokens = [
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.syncCursorVisibility() }
                },
                center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.unhideIfNeeded() }
                },
                center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.unhideIfNeeded() }
                },
                center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.syncCursorVisibility() }
                },
                center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.unhideIfNeeded() }
                }
            ]
            syncCursorVisibility()
        }

        @MainActor
        func syncCursorVisibility() {
            let canHide = shouldHide && (window?.isKeyWindow == true) && NSApp.isActive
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
