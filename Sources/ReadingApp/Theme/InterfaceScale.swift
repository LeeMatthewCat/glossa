import AppKit
import ReadingCore
import SwiftUI

private struct InterfaceScaleEnvironmentKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

extension EnvironmentValues {
    /// Overall interface zoom multiplier (`0.8`–`1.3`, default `1.0`), driven by `InterfaceZoom.scaleFactor` (#173).
    public var interfaceScale: CGFloat {
        get { self[InterfaceScaleEnvironmentKey.self] }
        set { self[InterfaceScaleEnvironmentKey.self] = newValue }
    }
}

/// Value helper for scaling typography, SF Symbol icons, spacing, padding, corner radii,
/// and component frames from `@Environment(\.interfaceScale)` with native Retina vector rendering.
/// Keep 1pt hairlines (`lineWidth: 1` and 1pt divider rectangles) unscaled for crisp edges.
public struct InterfaceScaler: Sendable, Equatable {
    public let scale: CGFloat

    public init(_ scale: CGFloat) {
        self.scale = max(0.5, scale)
    }

    /// Scales a layout metric (padding, spacing, width, height, cornerRadius) snapped to 0.5pt Retina pixels.
    public func pt(_ value: CGFloat) -> CGFloat {
        (value * scale * 2.0).rounded() / 2.0
    }

    /// Scales a point size proportionally for CoreText font rendering.
    public func fontSize(_ size: CGFloat) -> CGFloat {
        size * scale
    }

    /// Native vector system font scaled by `interfaceScale`.
    public func font(
        _ size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        .system(size: size * scale, weight: weight, design: design)
    }

    /// Native vector custom font (e.g. Georgia) scaled by `interfaceScale`.
    public func customFont(_ name: String, size: CGFloat) -> Font {
        .custom(name, size: size * scale)
    }

    /// Native vector SF Symbol icon font scaled by `interfaceScale`.
    public func icon(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size * scale, weight: weight)
    }
}

public struct InterfaceSheetBounds: Equatable, Sendable {
    public let width: CGFloat
    public let minHeight: CGFloat?
    public let idealHeight: CGFloat?
    public let maxHeight: CGFloat
}

public enum InterfaceScaleLayout {
    /// Conservative 13-inch MacBook visible screen fallback when no window/screen is attached (e.g. headless tests).
    public static let defaultFallbackAvailableSize = CGSize(width: 1280, height: 740)

    /// Computes native scaled sheet bounds while capping width and height to the available window/screen area
    /// so bottom action buttons remain visible even at 130% on 13-inch laptops (#173).
    public static func sheetBounds(
        baseWidth: CGFloat,
        baseMinHeight: CGFloat? = nil,
        baseIdealHeight: CGFloat? = nil,
        baseMaxHeight: CGFloat? = nil,
        scale: CGFloat,
        availableSize: CGSize
    ) -> InterfaceSheetBounds {
        let clampedScale = max(0.5, scale)
        let maxAllowedWidth = max(360, floor(availableSize.width - 64))
        let maxAllowedHeight = max(360, floor(availableSize.height - 84))

        let width = min((baseWidth * clampedScale).rounded(), maxAllowedWidth)
        let rawMaxHeight = baseMaxHeight.map { ($0 * clampedScale).rounded() } ?? maxAllowedHeight
        let maxHeight = min(rawMaxHeight, maxAllowedHeight)
        let minHeight = baseMinHeight.map { min(($0 * clampedScale).rounded(), maxHeight) }
        let idealHeight = baseIdealHeight.map { min(($0 * clampedScale).rounded(), maxHeight) }

        return InterfaceSheetBounds(
            width: width,
            minHeight: minHeight,
            idealHeight: idealHeight,
            maxHeight: maxHeight
        )
    }

    /// Resolves available sheet area from the host window and screen visible frame without inflating short windows.
    public static func availableSheetArea(
        hostWindowSize: CGSize?,
        screenVisibleSize: CGSize?
    ) -> CGSize {
        let visible = screenVisibleSize ?? defaultFallbackAvailableSize
        if let windowSize = hostWindowSize, windowSize.width >= 360, windowSize.height >= 360 {
            return CGSize(
                width: min(visible.width, windowSize.width),
                height: min(visible.height, windowSize.height)
            )
        }
        return visible
    }

    @MainActor
    public static func resolvedHostWindow(for sheetWindow: NSWindow? = nil) -> NSWindow? {
        if let parent = sheetWindow?.sheetParent {
            return parent
        }
        if let parent = NSApp?.keyWindow?.sheetParent {
            return parent
        }
        return NSApp?.mainWindow ?? sheetWindow ?? NSApp?.keyWindow
    }

    @MainActor
    public static func currentAvailableSheetArea(for sheetWindow: NSWindow? = nil) -> CGSize {
        let hostWindow = resolvedHostWindow(for: sheetWindow)
        let hostSize: CGSize? = hostWindow.map { win in
            let contentSize = win.contentLayoutRect.size
            return (contentSize.width >= 360 && contentSize.height >= 360) ? contentSize : win.frame.size
        }
        let visible = (hostWindow?.screen ?? NSScreen.main)?.visibleFrame.size
        return availableSheetArea(hostWindowSize: hostSize, screenVisibleSize: visible)
    }
}

private struct MaxHeightClampingLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let cappedHeight = proposal.height.map { min($0, maxHeight) } ?? maxHeight
        let childSize = subview.sizeThatFits(
            ProposedViewSize(width: proposal.width, height: cappedHeight)
        )
        return CGSize(
            width: childSize.width,
            height: min(childSize.height, cappedHeight)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

private struct InterfaceScaledSheetModifier: ViewModifier {
    @Environment(\.interfaceScale) private var uiScale

    let baseWidth: CGFloat
    let baseMinHeight: CGFloat?
    let baseIdealHeight: CGFloat?
    let baseMaxHeight: CGFloat?
    let availableSize: CGSize?
    let alignment: Alignment
    let fitContentHeight: Bool

    @State private var liveAvailableSize: CGSize? = nil

    private var effectiveAvailableSize: CGSize {
        availableSize ?? liveAvailableSize ?? InterfaceScaleLayout.currentAvailableSheetArea()
    }

    func body(content: Content) -> some View {
        let bounds = InterfaceScaleLayout.sheetBounds(
            baseWidth: baseWidth,
            baseMinHeight: baseMinHeight,
            baseIdealHeight: baseIdealHeight,
            baseMaxHeight: baseMaxHeight,
            scale: uiScale,
            availableSize: effectiveAvailableSize
        )
        Group {
            if fitContentHeight {
                MaxHeightClampingLayout(maxHeight: bounds.maxHeight) {
                    content.frame(width: bounds.width, alignment: alignment)
                }
            } else {
                content
                    .frame(width: bounds.width, alignment: alignment)
                    .frame(
                        minHeight: bounds.minHeight,
                        idealHeight: bounds.idealHeight,
                        maxHeight: bounds.maxHeight
                    )
            }
        }
        .background {
            if availableSize == nil {
                InterfaceSheetHostWindowObserver { newSize in
                    if liveAvailableSize != newSize {
                        liveAvailableSize = newSize
                    }
                }
            }
        }
    }
}

private struct InterfaceSheetHostWindowObserver: NSViewRepresentable {
    let onAvailableSizeChange: @MainActor (CGSize) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onAvailableSizeChange = onAvailableSizeChange
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onAvailableSizeChange = onAvailableSizeChange
    }

    @MainActor
    final class ObserverView: NSView {
        var onAvailableSizeChange: (@MainActor (CGSize) -> Void)?
        private weak var observedSheetWindow: NSWindow?
        private weak var observedHostWindow: NSWindow?
        nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                clearObservers()
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            refreshObservation(notifyAsync: true)
            // `beginSheet` can attach `sheetParent` right after `viewDidMoveToWindow`.
            DispatchQueue.main.async { [weak self] in
                self?.refreshObservation(notifyAsync: false)
            }
        }

        deinit {
            let center = NotificationCenter.default
            for token in tokens {
                center.removeObserver(token)
            }
        }

        private func refreshObservation(notifyAsync: Bool) {
            guard let sheetWindow = window else {
                clearObservers()
                return
            }
            let hostWindow = InterfaceScaleLayout.resolvedHostWindow(for: sheetWindow)
            if observedSheetWindow !== sheetWindow || observedHostWindow !== hostWindow {
                clearObservers()
                observedSheetWindow = sheetWindow
                observedHostWindow = hostWindow

                let center = NotificationCenter.default
                if let hostWindow {
                    for name in [NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
                        tokens.append(
                            center.addObserver(forName: name, object: hostWindow, queue: .main) { [weak self] _ in
                                MainActor.assumeIsolated {
                                    self?.reportCurrentArea()
                                }
                            }
                        )
                    }
                }
                if sheetWindow.sheetParent == nil {
                    tokens.append(
                        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: sheetWindow, queue: .main) { [weak self] _ in
                            MainActor.assumeIsolated {
                                self?.refreshObservation(notifyAsync: false)
                            }
                        }
                    )
                }
            }
            if notifyAsync {
                DispatchQueue.main.async { [weak self] in
                    self?.reportCurrentArea()
                }
            } else {
                reportCurrentArea()
            }
        }

        private func reportCurrentArea() {
            guard let sheetWindow = window else { return }
            onAvailableSizeChange?(InterfaceScaleLayout.currentAvailableSheetArea(for: sheetWindow))
        }

        private func clearObservers() {
            let center = NotificationCenter.default
            for token in tokens {
                center.removeObserver(token)
            }
            tokens.removeAll()
            observedSheetWindow = nil
            observedHostWindow = nil
        }
    }
}

extension View {
    /// Injects `interfaceScale` from an `InterfaceZoom` preference value into SwiftUI `EnvironmentValues`.
    func interfaceZoomEnvironment(_ zoom: InterfaceZoom) -> some View {
        environment(\.interfaceScale, CGFloat(zoom.scaleFactor))
    }

    /// Sizes standalone macOS sheets using `@Environment(\.interfaceScale)` and safe window/screen height caps (#173),
    /// dynamically adapting to live zoom changes and parent window size.
    func interfaceScaledSheet(
        baseWidth: CGFloat,
        baseMinHeight: CGFloat? = nil,
        baseIdealHeight: CGFloat? = nil,
        baseMaxHeight: CGFloat? = nil,
        availableSize: CGSize? = nil,
        alignment: Alignment = .center,
        fitContentHeight: Bool = false
    ) -> some View {
        modifier(
            InterfaceScaledSheetModifier(
                baseWidth: baseWidth,
                baseMinHeight: baseMinHeight,
                baseIdealHeight: baseIdealHeight,
                baseMaxHeight: baseMaxHeight,
                availableSize: availableSize,
                alignment: alignment,
                fitContentHeight: fitContentHeight
            )
        )
    }
}
