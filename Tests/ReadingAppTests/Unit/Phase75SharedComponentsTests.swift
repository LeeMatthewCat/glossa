import AppKit
import SwiftUI
import XCTest
import ReadingCore
@testable import ReadingApp

@MainActor
final class Phase75SharedComponentsTests: XCTestCase {

    // MARK: - GlossaPopoverMenuPlacement

    func testPopoverMenuTrailingAndLeadingPlacementInsideScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = CGRect(x: 600, y: 500, width: 30, height: 30)
        let menuSize = CGSize(width: 200, height: 120)

        let trailing = GlossaPopoverMenuPlacement.computeOrigin(
            anchorRectInScreen: anchor,
            menuSize: menuSize,
            screenFrame: screen,
            alignment: .trailing,
            gap: 5
        )
        XCTAssertEqual(trailing.x, 430) // 630 - 200
        XCTAssertEqual(trailing.y, 375) // 500 - 5 - 120

        let leading = GlossaPopoverMenuPlacement.computeOrigin(
            anchorRectInScreen: anchor,
            menuSize: menuSize,
            screenFrame: screen,
            alignment: .leading,
            gap: 5
        )
        XCTAssertEqual(leading.x, 600)
        XCTAssertEqual(leading.y, 375)
    }

    func testPopoverMenuFlipsAboveAnchorAndClampsHorizontally() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        // Near bottom-right corner
        let anchor = CGRect(x: 960, y: 40, width: 28, height: 28)
        let menuSize = CGSize(width: 200, height: 120)

        let origin = GlossaPopoverMenuPlacement.computeOrigin(
            anchorRectInScreen: anchor,
            menuSize: menuSize,
            screenFrame: screen,
            alignment: .leading,
            gap: 6,
            screenPadding: 10
        )
        // Clamped within right margin: 1000 - 10 - 200 = 790
        XCTAssertEqual(origin.x, 790)
        // Flipped above anchor: maxY(68) + gap(6) = 74
        XCTAssertEqual(origin.y, 74)
    }

    func testPointOriginClampsRightClickCopyMenuInsideScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = GlossaPopoverMenuPlacement.computePointOrigin(
            screenPoint: CGPoint(x: 1150, y: 30),
            menuSize: CGSize(width: 214, height: 78),
            screenFrame: screen,
            screenPadding: 10
        )
        XCTAssertLessThanOrEqual(origin.x + 214, screen.maxX - 10)
        XCTAssertGreaterThanOrEqual(origin.y, screen.minY + 10)
    }

    // MARK: - GlossaConfirmModalSpec & Presenter

    func testConfirmModalSpecValidationAndModes() {
        let standard = GlossaConfirmModalSpec(
            title: "確定要刪除這篇文章嗎？",
            message: "將被永久移除。",
            confirmTitle: "刪除文章",
            role: .destructive
        )
        XCTAssertFalse(standard.isTextInputMode)
        XCTAssertTrue(standard.canSubmit(text: ""))

        let input = GlossaConfirmModalSpec(
            title: "重新命名標籤",
            message: "輸入新標籤名稱",
            confirmTitle: "儲存",
            role: .primary,
            textFieldPlaceholder: "新標籤名稱"
        )
        XCTAssertTrue(input.isTextInputMode)
        XCTAssertFalse(input.canSubmit(text: ""))
        XCTAssertFalse(input.canSubmit(text: "   \n\t  "))
        XCTAssertTrue(input.canSubmit(text: "期中考"))
    }

    func testWindowModalPresenterLifecycleAndBackdropDismissCallback() {
        GlossaWindowModalPresenter.resetPresentingModalsForTesting()
        defer { GlossaWindowModalPresenter.resetPresentingModalsForTesting() }

        let presenter = GlossaWindowModalPresenter()
        XCTAssertFalse(presenter.isPresenting)
        XCTAssertFalse(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 0)

        let id = UUID()
        var dismissedCount = 0
        presenter.present(
            id: id,
            palette: ThemePalette.forTheme(.paper),
            onDismiss: { dismissedCount += 1 },
            content: { Text("Modal") }
        )
        XCTAssertTrue(presenter.isPresenting)
        XCTAssertTrue(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        presenter.dismissActive()
        XCTAssertFalse(presenter.isPresenting)
        XCTAssertFalse(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 0)
        XCTAssertEqual(dismissedCount, 1)

        // Dismissing when idle is a no-op
        presenter.dismissActive()
        XCTAssertEqual(dismissedCount, 1)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 0)
    }

    func testWindowModalHostViewTracksSinglePresentationTokenWithoutDoubleCounting() {
        GlossaWindowModalPresenter.resetPresentingModalsForTesting()
        defer { GlossaWindowModalPresenter.resetPresentingModalsForTesting() }

        let presenter = GlossaWindowModalPresenter()
        var modalContentDidAppear = false
        let modalID = UUID()
        presenter.present(
            id: modalID,
            palette: ThemePalette.forTheme(.paper),
            onDismiss: {},
            content: {
                Text("Hosted Modal")
                    .onAppear { modalContentDidAppear = true }
            }
        )
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(
            rootView: GlossaWindowModalHostView(presenter: presenter)
                .frame(width: 480, height: 320)
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(modalContentDidAppear, "Expected GlossaWindowModalHostView to render modal content")
        XCTAssertTrue(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(
            GlossaWindowModalPresenter.presentingModalCount,
            1,
            "Host-rendered GlossaBackdropModalContainer must not double-register with presenter"
        )

        presenter.dismiss(id: modalID)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.22))
        window.contentView = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertFalse(presenter.isPresenting)
        XCTAssertFalse(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 0)
    }

    func testStandaloneBackdropModalFallbackTracksPresentationLifecycle() {
        GlossaWindowModalPresenter.resetPresentingModalsForTesting()
        defer { GlossaWindowModalPresenter.resetPresentingModalsForTesting() }

        struct StandaloneModalProbe: View {
            let isPresented: Bool
            let onAppear: @MainActor () -> Void
            let onDisappear: @MainActor () -> Void

            var body: some View {
                Color.clear
                    .frame(width: 480, height: 320)
                    .glossaBackdropModal(
                        isPresented: isPresented,
                        palette: ThemePalette.forTheme(.paper),
                        onDismiss: {}
                    ) {
                        Text("Standalone Fallback")
                            .onAppear { onAppear() }
                            .onDisappear { onDisappear() }
                    }
            }
        }

        var didAppear = false
        var didDisappear = false

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(
            rootView: StandaloneModalProbe(
                isPresented: true,
                onAppear: { didAppear = true },
                onDisappear: { didDisappear = true }
            )
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(didAppear)
        XCTAssertTrue(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        hostingView.rootView = StandaloneModalProbe(
            isPresented: false,
            onAppear: { didAppear = true },
            onDisappear: { didDisappear = true }
        )
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        window.contentView = nil

        XCTAssertTrue(didDisappear)
        XCTAssertFalse(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 0)
    }

    func testWindowModalTrackingSurvivesConsecutiveSwitchAndStaleDismiss() {
        GlossaWindowModalPresenter.resetPresentingModalsForTesting()
        defer { GlossaWindowModalPresenter.resetPresentingModalsForTesting() }

        let presenter = GlossaWindowModalPresenter()
        let modalA = UUID()
        let modalB = UUID()

        // Modal A appears
        presenter.present(id: modalA, palette: ThemePalette.forTheme(.paper), onDismiss: {}, content: { Text("A") })
        XCTAssertTrue(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(
            rootView: GlossaWindowModalHostView(presenter: presenter)
                .frame(width: 480, height: 320)
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        // Consecutive switch directly to Modal B while Modal A's view is tearing down
        presenter.present(id: modalB, palette: ThemePalette.forTheme(.light), onDismiss: {}, content: { Text("B") })
        XCTAssertTrue(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.22))
        XCTAssertTrue(
            GlossaWindowModalPresenter.isAnyModalPresenting,
            "Old modal teardown must not clear isAnyModalPresenting while Modal B is still open"
        )
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        // Dismissing Modal A by stale ID is ignored and does not disturb Modal B
        presenter.dismiss(id: modalA)
        XCTAssertTrue(presenter.isPresenting)
        XCTAssertTrue(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 1)

        // Dismissing Modal B clears tracking completely
        presenter.dismiss(id: modalB)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()
        window.contentView = nil
        XCTAssertFalse(presenter.isPresenting)
        XCTAssertFalse(GlossaWindowModalPresenter.isAnyModalPresenting)
        XCTAssertEqual(GlossaWindowModalPresenter.presentingModalCount, 0)
    }

    func testPopoverMenuCardUses15ptSymbolIconSize() {
        XCTAssertEqual(GlossaPopoverMenuCard.symbolIconPointSize, 15)
    }

    // MARK: - SlidingSegmentTone & Custom Override

    func testSlidingSegmentToneSemanticAndCustomColorsAcrossThemes() {
        for theme in AppTheme.allCases {
            let p = ThemePalette.forTheme(theme)
            XCTAssertEqual(
                NSColor(SlidingSegmentTone.unknown.thumbBorder(in: p)).usingColorSpace(.sRGB),
                NSColor(p.unknownBorder).usingColorSpace(.sRGB),
                "\(theme.rawValue): unknown tone border must use ThemePalette.unknownBorder"
            )
            XCTAssertEqual(
                NSColor(SlidingSegmentTone.neutralPrimary.activeInk(in: p)).usingColorSpace(.sRGB),
                NSColor(p.inkPrimary).usingColorSpace(.sRGB)
            )

            let customStyle = SlidingSegmentCustomStyle(
                fill: p.accentSoft,
                border: p.accent,
                ink: p.accent,
                usesShadow: false
            )
            let customTone = SlidingSegmentTone.custom(customStyle)
            XCTAssertFalse(customTone.usesShadow)
            XCTAssertEqual(
                NSColor(customTone.thumbFill(in: p)).usingColorSpace(.sRGB),
                NSColor(p.accentSoft).usingColorSpace(.sRGB)
            )
        }
    }

    // MARK: - Smoke Rendering Across All 3 Themes

    func testSharedComponentsRenderAcrossAllThreeThemes() {
        for theme in AppTheme.allCases {
            let palette = ThemePalette.forTheme(theme)

            let menuView = GlossaPopoverMenuCard(
                entries: [
                    .item(GlossaMenuItem(title: "標為專有名詞", systemImage: "tag", iconColor: .properBlue) {}),
                    .item(GlossaMenuItem(title: "標為已忽略", systemImage: "eye.slash", iconColor: .secondary) {}),
                    .divider(id: "sep1"),
                    .item(GlossaMenuItem(title: "移出單字庫", systemImage: "trash", isDestructive: true) {})
                ],
                palette: palette,
                onDismiss: {}
            )
            let menuHost = NSHostingView(rootView: menuView)
            XCTAssertGreaterThan(menuHost.fittingSize.width, 150)
            XCTAssertGreaterThan(menuHost.fittingSize.height, 80)

            let modalView = GlossaConfirmModalCard(
                spec: GlossaConfirmModalSpec(
                    title: "確定要刪除這篇文章嗎？",
                    message: "測試內容",
                    confirmTitle: "刪除文章",
                    role: .destructive
                ),
                palette: palette,
                inputText: .constant(""),
                onCancel: {},
                onConfirm: {}
            )
            let modalHost = NSHostingView(rootView: modalView)
            XCTAssertGreaterThan(modalHost.fittingSize.width, 400)
            XCTAssertGreaterThan(modalHost.fittingSize.height, 120)

            let segView = SlidingSegmentedControl(
                items: ["外觀與閱讀", "朗讀與測驗", "關於"],
                selection: "外觀與閱讀",
                palette: palette,
                equalWidth: false,
                tone: { _ in .neutralPrimary },
                onSelect: { _ in }
            ) { item, isSelected, ink in
                Text(item)
                    .font(.system(size: 12, weight: isSelected ? .bold : .regular))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }
            let segHost = NSHostingView(rootView: segView)
            XCTAssertGreaterThan(segHost.fittingSize.width, 120)
            XCTAssertGreaterThan(segHost.fittingSize.height, 24)
        }
    }
}
