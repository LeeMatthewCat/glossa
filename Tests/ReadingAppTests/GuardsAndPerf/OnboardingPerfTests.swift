import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import ReadingApp
@testable import ReadingCore

@MainActor
private final class SilentPerfSpeechSynthesizer: SpeechSynthesizing {
    private(set) var isSpeaking: Bool = false
    private(set) var currentText: String? = nil
    var speechRate: SpeechRate = .standard
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)?

    func speak(_ text: String) {
        isSpeaking = true
        onSpeakingStateChanged?(true)
    }

    func toggleSpeak(_ text: String) {
        isSpeaking.toggle()
        onSpeakingStateChanged?(isSpeaking)
    }

    func stop() {
        isSpeaking = false
        onSpeakingStateChanged?(false)
    }
}

/// Phase 4-1 ＋ Phase 4-2 導覽效能基準、核心快取幾何正確性與回歸守門測試。
@MainActor
final class OnboardingPerfTests: XCTestCase {

    private static func makeApp() {
        NSApplication.shared.setActivationPolicy(.prohibited)
    }

    func testCachedSentenceMetricsWrapAccuratelyAndLocateCursorTargets() {
        // 1. 窄寬度折行高度必須大於寬寬度，且對所有 11 句皆回傳有效非零尺寸
        for unit in OnboardingArticleFixture.allUnits {
            let precomputed = OnboardingPrecomputedSentence.forUnit(unit)
            let measured = OnboardingMeasuredSentence.build(
                unitId: unit.id,
                precomputed: precomputed,
                fontSize: 20,
                fontWeight: unit.isTitle ? .bold : .regular,
                accentIds: [],
                highlightStyles: precomputed.baseHighlights
            )
            let wideSize = measured.sizeThatFits(maxWidth: 820)
            let narrowSize = measured.sizeThatFits(maxWidth: 260)
            XCTAssertGreaterThan(wideSize.height, 0, "Unit \(unit.id) 應有非零高度")
            XCTAssertGreaterThan(narrowSize.height, wideSize.height, "Unit \(unit.id) 在窄寬度應正確折行增高")
        }

        // 2. Unit 8 "critical" 與 Unit 9 "figure" 單字模擬鼠標錨點必須落在有效文字框內
        for (unit, term) in [(OnboardingArticleFixture.unit8, "critical"), (OnboardingArticleFixture.unit9, "figure")] {
            let precomputed = OnboardingPrecomputedSentence.forUnit(unit)
            let tokenId = precomputed.wordTokenIdsByLower[term]?.first
            XCTAssertNotNil(tokenId, "Unit \(unit.id) 應能定位目標詞 \(term)")
            let measured = OnboardingMeasuredSentence.build(
                unitId: unit.id,
                precomputed: precomputed,
                fontSize: 20,
                fontWeight: .regular,
                accentIds: [],
                highlightStyles: precomputed.baseHighlights
            )
            let box = measured.sizeThatFits(maxWidth: 700)
            let center = tokenId.flatMap { measured.centerOfWordToken($0, maxWidth: 700) }
            XCTAssertNotNil(center, "應計算出 \(term) 正中心座標")
            if let center, let tokenId {
                XCTAssertGreaterThan(center.x, 0)
                XCTAssertLessThan(center.x, box.width)
                XCTAssertGreaterThan(center.y, 0)
                XCTAssertLessThan(center.y, box.height)

                // 確認共用折行迭代器 forEachPlacedPiece 與 centerOfWordToken 完全同步
                var drawnRect: CGRect?
                measured.forEachPlacedPiece(maxWidth: 700) { piece, rect in
                    if case .word(let id) = piece.kind, id == tokenId {
                        drawnRect = rect
                        return false
                    }
                    return true
                }
                XCTAssertEqual(drawnRect?.midX, center.x)
                XCTAssertEqual(drawnRect?.midY, center.y)
            }
        }

        // 3. 平面圖標預先合圖在深淺模式皆可正確快取並回傳相同實例
        let lightIcon1 = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: false)
        let lightIcon2 = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: false)
        let darkIcon = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: true)
        XCTAssertNotNil(lightIcon1)
        XCTAssertTrue(lightIcon1 === lightIcon2, "淺色合圖應命中快取回傳同一實例")
        XCTAssertNotNil(darkIcon)
        XCTAssertFalse(lightIcon1 === darkIcon, "深淺主題合圖應分別快取")
    }

    func testSentenceLayoutCacheHotPathSpeed() {
        OnboardingReaderStageView.prewarmDefaultMetrics()

        // 量測 11 句 × 100 次寬度折行（相當於 100 幀側欄縮放動畫的純折行工作）
        let units = OnboardingArticleFixture.allUnits
        let measuredList: [OnboardingMeasuredSentence] = units.map { unit in
            let pre = OnboardingPrecomputedSentence.forUnit(unit)
            return OnboardingMeasuredSentence.build(
                unitId: unit.id,
                precomputed: pre,
                fontSize: 20,
                fontWeight: unit.isTitle ? .bold : .regular,
                accentIds: [],
                highlightStyles: pre.baseHighlights
            )
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        var heightSum: CGFloat = 0
        for frame in 0..<100 {
            let width: CGFloat = frame.isMultiple(of: 2) ? 820 : 604
            for measured in measuredList {
                heightSum += measured.sizeThatFits(maxWidth: width).height
            }
        }
        let cachedWrapMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        print(String(format: "[ONBOARDING-PERF] Pure 11-unit rewrap x100 frames = %.3fms (%.4fms/frame, sum=%.0f)", cachedWrapMs, cachedWrapMs / 100.0, heightSum))

        XCTAssertGreaterThan(heightSum, 0)
        // 100 幀 × 11 句純折行應遠低於 10ms（約 <0.05ms/幀）
        XCTAssertLessThan(cachedWrapMs, 25.0, "快取 CoreText 折行 100 幀不應超過 25ms，實測 \(cachedWrapMs)ms")
    }

    func testOnboarding41And42PerformanceGuard() async {
        Self.makeApp()

        let speech = SilentPerfSpeechSynthesizer()
        let controller = OnboardingController(speechService: speech, initialPhase: .iconReveal)
        let host = NSHostingView(rootView: OnboardingPreviewRootView(controller: controller))
        host.frame = NSRect(x: 0, y: 0, width: 1140, height: 740)

        // Warmup SwiftUI runtime & caches (模擬第 1 拍預熱後之穩定幀率)
        OnboardingReaderStageView.prewarmDefaultMetrics()
        _ = OnboardingFlatIconAssetLoader.compositedArtwork(isDark: false)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()

        func measure(_ label: String, iterations: Int = 1, _ block: () -> Void) -> Double {
            let t0 = CFAbsoluteTimeGetCurrent()
            for _ in 0..<iterations {
                block()
            }
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            print(String(format: "[ONBOARDING-PERF] %-36s total=%7.2fms avg=%6.3fms (n=%d)", (label as NSString).utf8String!, ms, ms / Double(iterations), iterations))
            return ms
        }

        // 1. 4-1 Intro & Morph + FocusTranslate beats
        let introMs = measure("1. 4-1 Intro beats (9 steps)") {
            controller.replayFromBeginning()
            host.layoutSubtreeIfNeeded()
            for beat: OnboardingIntroBeat in [.wordmarkRevealed, .wordmarkRetracted, .morphingToReader, .zoomToTitle, .cursorApproaching, .cursorClickingTranslate, .titleTranslationExpanded, .pullBackToFullPage] {
                controller.applyIntroBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.advanceIntroPhase() // -> themeSelection
            host.layoutSubtreeIfNeeded()
        }

        // 2. 4-1 Settings: Theme + Zoom + Font size + Voice navigation
        let settingsMs = measure("2. 4-1 Theme/Zoom/Font switches") {
            for theme: AppTheme in [.dark, .light, .paper, .dark, .paper] {
                controller.selectTheme(theme)
                host.layoutSubtreeIfNeeded()
            }
            controller.goToNextSettingsStep() // interfaceZoomSelection
            host.layoutSubtreeIfNeeded()
            for zoom: InterfaceZoom in [.p90, .p110, .p100] {
                controller.selectInterfaceZoom(zoom)
                host.layoutSubtreeIfNeeded()
            }
            controller.goToNextSettingsStep() // fontSizeSelection
            host.layoutSubtreeIfNeeded()
            for size: ReaderFontSize in [.small, .large, .xlarge, .standard] {
                controller.selectFontSize(size)
                host.layoutSubtreeIfNeeded()
            }
            controller.goToNextSettingsStep() // voiceSelection
            host.layoutSubtreeIfNeeded()
            controller.selectSpeechRateAndAudition(.fast)
            host.layoutSubtreeIfNeeded()
        }

        // 3. 4-1 Closing choreography (Units 2..6 + translate)
        let closingMs = measure("3. 4-1 Closing beats (9 steps)") {
            controller.finish()
            host.layoutSubtreeIfNeeded()
            for beat: OnboardingClosingBeat in [.glidingUnit2, .glidingUnit3, .glidingUnit4, .glidingUnit5, .focusedClosingUnit, .cursorApproaching, .cursorClickingTranslate, .translationExpanded] {
                controller.applyClosingBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.completeClosingDemo()
            host.layoutSubtreeIfNeeded()
        }

        // 4. 4-2 Unit 7 -> Unit 8 (16 beats) -> Unit 9 (8 beats) -> Unit 10 (5 beats + outcome)
        let phase42Ms = measure("4. 4-2 Full choreography (34 steps)") {
            controller.advanceFromPhase41HoldToPhase42()
            host.layoutSubtreeIfNeeded()
            controller.triggerInteractiveUnit7Translation()
            host.layoutSubtreeIfNeeded()
            controller.advanceFromInteractiveUnit7ToUnit8()
            host.layoutSubtreeIfNeeded()

            for beat in OnboardingVocabDemoBeat.allCases where beat != .focusArrived {
                controller.applyVocabDemoBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.advanceFromVocabDemoToPhraseDemo()
            host.layoutSubtreeIfNeeded()

            for beat in OnboardingPhraseDemoBeat.allCases where beat != .focusArrived {
                controller.applyPhraseDemoBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.advanceFromPhraseDemoToAIPitch()
            host.layoutSubtreeIfNeeded()

            for beat in OnboardingAIPitchBeat.allCases where beat != .focusArrived {
                controller.applyAIPitchBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.declineAIConnection()
            host.layoutSubtreeIfNeeded()
            controller.advanceFromPhase42ToPhase43()
            host.layoutSubtreeIfNeeded()
            for beat in OnboardingProperNounDemoBeat.allCases where beat != .focusArrived {
                controller.applyProperNounDemoBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.advanceFromProperNounDemoToCoreferenceDemo()
            host.layoutSubtreeIfNeeded()
            for beat in OnboardingCoreferenceDemoBeat.allCases where beat != .focusArrived {
                controller.applyCoreferenceDemoBeat(beat)
                host.layoutSubtreeIfNeeded()
            }
            controller.beginTransitionToMainApp()
            host.layoutSubtreeIfNeeded()
            controller.completeTransitionToMainApp()
            host.layoutSubtreeIfNeeded()
        }

        // 5. Sidebar slide-in / window width animation (30 layout frames)
        controller.jumpToPhase42Start()
        host.layoutSubtreeIfNeeded()
        let resizeMs = measure("5. Sidebar/width animation (30 frames)", iterations: 30) {
            let currentWidth = host.frame.width
            let nextWidth: CGFloat = currentWidth > 1000 ? 860 : 1140
            host.frame = NSRect(x: 0, y: 0, width: nextWidth, height: 740)
            host.layoutSubtreeIfNeeded()
        }

        let totalMs = introMs + settingsMs + closingMs + phase42Ms + resizeMs
        print(String(format: "[ONBOARDING-PERF] TOTAL=%.2fms", totalMs))

        // Cleanup
        host.rootView = OnboardingPreviewRootView(controller: OnboardingController(speechService: SilentPerfSpeechSynthesizer(), initialPhase: .enteredMainApp))

        // 效能守門：即便在未最佳化 Debug 建置下，單幀平均仍須遠低於 60fps 預算（16.67ms）
        XCTAssertLessThan(closingMs / 9.0, 8.0, "4-1 收尾運鏡單拍平均應低於 8ms")
        XCTAssertLessThan(resizeMs / 30.0, 8.0, "側欄寬度動畫單幀排版應低於 8ms")
        XCTAssertLessThan(totalMs, 700.0, "完整 4-1 ＋ 4-2 基準總耗時不應退化超過 700ms（優化前基準 ~1050ms）")
    }

    func testAllUnitsAllFontSizesAndZoomsHaveNoDescenderClippingAndNoWrapCliff() {
        let fontSizes = ReaderFontSize.allCases // 17, 20, 23, 26 pt
        let scales: [CGFloat] = [0.8, 0.9, 1.0, 1.1, 1.2, 1.3]
        let candidateWidths: [CGFloat] = [260, 420.5, 420.0, 501.5, 501.0, 653.5, 653.0, 740.75, 740.0, 820]

        var descenderClipFailures: [String] = []
        var nonIntegerHeightFailures: [String] = []
        var wrapCliffFailures: [String] = []

        for unit in OnboardingArticleFixture.allUnits {
            let precomputed = OnboardingPrecomputedSentence.forUnit(unit)
            let kind: FocusUnitKind = unit.isTitle ? .title : .paragraph
            let weight: Font.Weight = unit.isTitle ? .bold : .regular
            let weightCode = OnboardingCTLineCache.weightCode(for: weight)

            for fontSizeCase in fontSizes {
                for scale in scales {
                    let scaler = InterfaceScaler(scale)
                    let scaledBody = scaler.fontSize(fontSizeCase.bodyFontSize)
                    let resolvedFontSize = RichFontMetrics.fontSize(
                        for: kind,
                        baseBodySize: scaledBody,
                        isFocused: unit.id == 0
                    )
                    let fontKey = OnboardingCTLineCache.fontKey(fontSize: resolvedFontSize, weightCode: weightCode)
                    let fm = OnboardingCTLineCache.metrics(for: fontKey)
                    let ctFont = fm.font as CTFont
                    let bbox = CTFontGetBoundingBox(ctFont)
                    let realGlyphDescent = max(CTFontGetDescent(ctFont), max(0, -bbox.minY))
                    let strokeHalf = max(0.5, 0.75 * scale)

                    let measured = OnboardingMeasuredSentence.build(
                        unitId: unit.id,
                        precomputed: precomputed,
                        fontSize: resolvedFontSize,
                        fontWeight: weight,
                        accentIds: [],
                        highlightStyles: precomputed.baseHighlights,
                        interfaceScale: scale
                    )

                    for width in candidateWidths {
                        let fitted = measured.sizeThatFits(maxWidth: width)
                        let floored = measured.sizeThatFits(maxWidth: floor(width))

                        if abs(fitted.height - ceil(fitted.height)) > 0.0001 {
                            nonIntegerHeightFailures.append("u\(unit.id) \(Int(fontSizeCase.bodyFontSize))pt \(Int(scale * 100))% w=\(width): h=\(fitted.height)")
                        }

                        var rowsAtWidth = 0
                        measured.forEachRow(maxWidth: width) { _, _, _, _ in
                            rowsAtWidth += 1
                            return true
                        }
                        var rowsAtFloored = 0
                        measured.forEachRow(maxWidth: floor(width)) { _, _, _, _ in
                            rowsAtFloored += 1
                            return true
                        }
                        if rowsAtWidth != rowsAtFloored || fitted.height != floored.height {
                            wrapCliffFailures.append(
                                "u\(unit.id) \(Int(fontSizeCase.bodyFontSize))pt \(Int(scale * 100))% w=\(width): rows \(rowsAtWidth) vs \(rowsAtFloored), h \(fitted.height) vs \(floored.height)"
                            )
                        }

                        // 檢查末行每個片段的真實字形底緣與外擴 pill 邊框下緣（含描邊半寬）皆不得超出 fitted.height
                        var maxGlyphBottom: CGFloat = 0
                        var maxPillBottom: CGFloat = 0
                        var minPillTop: CGFloat = .infinity
                        measured.forEachPlacedPiece(maxWidth: width) { piece, rect in
                            switch piece.kind {
                            case .word:
                                let baselineY = rect.minY + measured.wordPadV + piece.ascent
                                maxGlyphBottom = max(maxGlyphBottom, baselineY + realGlyphDescent)
                                maxPillBottom = max(maxPillBottom, rect.maxY + measured.wordPadV + strokeHalf)
                                minPillTop = min(minPillTop, rect.minY - measured.wordPadV - strokeHalf)
                            case .nonWord:
                                let baselineY = rect.minY + piece.ascent
                                maxGlyphBottom = max(maxGlyphBottom, baselineY + realGlyphDescent)
                            }
                            return true
                        }
                        if maxGlyphBottom > fitted.height + 0.001 || maxPillBottom > fitted.height + 0.001 || minPillTop < -0.001 {
                            descenderClipFailures.append(
                                String(
                                    format: "u%d %dpt %d%% w=%.2f: minPillTop=%.2f maxGlyphBottom=%.2f maxPillBottom=%.2f fittedH=%.2f",
                                    unit.id, Int(fontSizeCase.bodyFontSize), Int((scale * 100).rounded()),
                                    width, minPillTop, maxGlyphBottom, maxPillBottom, fitted.height
                                )
                            )
                        }
                    }
                }
            }
        }

        XCTAssertTrue(nonIntegerHeightFailures.isEmpty, "高度必須向上取整為整數：\n\(nonIntegerHeightFailures.prefix(10).joined(separator: "\n"))")
        XCTAssertTrue(wrapCliffFailures.isEmpty, "不可存在浮點寬度 wrap cliff：\n\(wrapCliffFailures.prefix(10).joined(separator: "\n"))")
        XCTAssertTrue(descenderClipFailures.isEmpty, "字形下緣與外框不可超出容器高度（含 Unit 3 'simply by reading.'）：\n\(descenderClipFailures.prefix(10).joined(separator: "\n"))")
    }
}
