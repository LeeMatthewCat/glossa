import AppKit
import SwiftUI

// MARK: - Expanded Hit-Area Text Selection for macOS SwiftUI

/// Expands the pointer hit area around `.textSelection(.enabled)` SwiftUI `Text` views without shifting layout.
/// Direct clicks/drags on the text still hit SwiftUI's native `SelectionTextField`; drags starting in the
/// surrounding margin smoothly attach to the nearest selectable `NSTextField` field editor (`NSTextView`).
struct ExpandedTextSelectionModifier: ViewModifier {
    let hitSlop: EdgeInsets
    let preserveLayout: Bool
    let onShortTap: (() -> Void)?

    func body(content: Content) -> some View {
        let padded = content
            .textSelection(.enabled)
            .padding(hitSlop)
        let interactive = Group {
            if let onShortTap {
                padded.overlay {
                    ExpandedTextSelectionHitAreaRepresentable(onShortTap: onShortTap)
                }
            } else {
                padded.background {
                    ExpandedTextSelectionHitAreaRepresentable(onShortTap: nil)
                }
            }
        }
        if preserveLayout {
            interactive.padding(
                EdgeInsets(
                    top: -hitSlop.top,
                    leading: -hitSlop.leading,
                    bottom: -hitSlop.bottom,
                    trailing: -hitSlop.trailing
                )
            )
        } else {
            interactive
        }
    }
}

extension View {
    /// Enables native macOS text selection with an expanded pointer hit area.
    /// Set `preserveLayout: false` when the caller delegates its own container padding to `hitSlop`
    /// so macOS `ScrollView`/`LazyVStack` hit-testing never clips the expanded leading/top/bottom edges.
    func glossaTextSelection(
        hitSlop: EdgeInsets = EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8),
        preserveLayout: Bool = true,
        onShortTap: (() -> Void)? = nil
    ) -> some View {
        modifier(ExpandedTextSelectionModifier(hitSlop: hitSlop, preserveLayout: preserveLayout, onShortTap: onShortTap))
    }
}

private struct ExpandedTextSelectionHitAreaRepresentable: NSViewRepresentable {
    let onShortTap: (() -> Void)?

    func makeNSView(context: Context) -> ExpandedTextSelectionHitAreaNSView {
        let view = ExpandedTextSelectionHitAreaNSView()
        view.onShortTap = onShortTap
        return view
    }

    func updateNSView(_ nsView: ExpandedTextSelectionHitAreaNSView, context: Context) {
        nsView.onShortTap = onShortTap
    }
}

final class ExpandedTextSelectionHitAreaNSView: NSView {
    static let dragStartThreshold: CGFloat = 3.0
    var onShortTap: (() -> Void)? = nil

    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        if onShortTap == nil {
            addCursorRect(bounds, cursor: .iBeam)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor, let superview else { return nil }
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    static func clampPoint(_ point: NSPoint, into rect: NSRect) -> NSPoint {
        let minX = rect.minX
        let maxX = max(minX, rect.maxX - 0.5)
        let minY = rect.minY + 1
        let maxY = max(minY, rect.maxY - 1)
        return NSPoint(
            x: min(max(point.x, minX), maxX),
            y: min(max(point.y, minY), maxY)
        )
    }

    static func distanceSquared(from point: NSPoint, to rect: NSRect) -> CGFloat {
        let dx: CGFloat
        if point.x < rect.minX {
            dx = rect.minX - point.x
        } else if point.x > rect.maxX {
            dx = point.x - rect.maxX
        } else {
            dx = 0
        }
        let dy: CGFloat
        if point.y < rect.minY {
            dy = rect.minY - point.y
        } else if point.y > rect.maxY {
            dy = point.y - rect.maxY
        } else {
            dy = 0
        }
        return dx * dx + dy * dy
    }

    override func mouseDown(with downEvent: NSEvent) {
        guard let window,
              let targetField = findTargetTextField(near: downEvent.locationInWindow) else {
            super.mouseDown(with: downEvent)
            return
        }

        let downPoint = downEvent.locationInWindow
        if downEvent.clickCount >= 2 {
            if let editor = attachFieldEditor(for: targetField) {
                let charIdx = characterIndex(in: editor, field: targetField, windowPoint: downPoint)
                let granularity: NSSelectionGranularity = downEvent.clickCount >= 3 ? .selectByParagraph : .selectByWord
                let range = editor.selectionRange(
                    forProposedRange: NSRange(location: charIdx, length: 0),
                    granularity: granularity
                )
                editor.setSelectedRange(range)
            }
            return
        }

        var didStartDrag = false
        var activeEditor: NSTextView? = nil
        var anchorCharIndex = 0
        var lastUpEvent: NSEvent? = nil

        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: .greatestFiniteMagnitude,
            mode: .eventTracking
        ) { event, stop in
            guard let event else {
                stop.pointee = true
                return
            }
            switch event.type {
            case .leftMouseDragged:
                let currentPoint = event.locationInWindow
                if !didStartDrag {
                    let dist = hypot(currentPoint.x - downPoint.x, currentPoint.y - downPoint.y)
                    guard dist >= Self.dragStartThreshold else { return }
                    didStartDrag = true
                    if let editor = self.attachFieldEditor(for: targetField) {
                        activeEditor = editor
                        anchorCharIndex = self.characterIndex(in: editor, field: targetField, windowPoint: downPoint)
                    }
                }
                if let editor = activeEditor {
                    let currentIdx = self.characterIndex(in: editor, field: targetField, windowPoint: currentPoint)
                    let lower = min(anchorCharIndex, currentIdx)
                    let length = abs(currentIdx - anchorCharIndex)
                    editor.setSelectedRange(NSRange(location: lower, length: length))
                }
            case .leftMouseUp:
                lastUpEvent = event
                stop.pointee = true
            default:
                break
            }
        }

        if !didStartDrag {
            if let textView = window.firstResponder as? NSTextView, textView.selectedRange().length > 0 {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
            if let onShortTap {
                onShortTap()
            } else {
                super.mouseDown(with: downEvent)
                if let lastUpEvent {
                    super.mouseUp(with: lastUpEvent)
                }
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if onShortTap != nil,
           let targetField = findTargetTextField(near: event.locationInWindow),
           let editor = targetField.currentEditor() as? NSTextView,
           editor.selectedRange().length > 0 {
            editor.rightMouseDown(with: event)
            return
        }
        super.rightMouseDown(with: event)
    }

    private func attachFieldEditor(for textField: NSTextField) -> NSTextView? {
        if let existing = textField.currentEditor() as? NSTextView {
            return existing
        }
        textField.selectText(nil)
        return textField.currentEditor() as? NSTextView
    }

    private func characterIndex(
        in editor: NSTextView,
        field: NSTextField,
        windowPoint: NSPoint
    ) -> Int {
        let fieldWinRect = field.convert(field.bounds, to: nil)
        let clampedWin = Self.clampPoint(windowPoint, into: fieldWinRect)
        let localInEditor = editor.convert(clampedWin, from: nil)
        return editor.characterIndexForInsertion(at: localInEditor)
    }

    func findTargetTextField(near windowPoint: NSPoint) -> NSTextField? {
        let selfWinRect = convert(bounds, to: nil)
        if let searchRoot = nearestSearchRoot() {
            var candidates: [(field: NSTextField, distSq: CGFloat)] = []
            collectSelectableTextFields(in: searchRoot, within: selfWinRect, near: windowPoint, into: &candidates)
            if let best = candidates.min(by: { $0.distSq < $1.distSq })?.field {
                return best
            }
        }
        guard let contentView = window?.contentView else { return nil }
        var fallback: [(field: NSTextField, distSq: CGFloat)] = []
        collectSelectableTextFields(in: contentView, within: selfWinRect, near: windowPoint, into: &fallback)
        return fallback.min(by: { $0.distSq < $1.distSq })?.field
    }

    private func nearestSearchRoot() -> NSView? {
        // Walk up past the PlatformViewRepresentableAdaptor host into the enclosing SwiftUI container.
        var cursor: NSView? = superview
        for _ in 0..<3 {
            guard let parent = cursor?.superview else { break }
            cursor = parent
        }
        return cursor ?? window?.contentView
    }

    private func collectSelectableTextFields(
        in view: NSView,
        within hitRect: NSRect,
        near windowPoint: NSPoint,
        into results: inout [(field: NSTextField, distSq: CGFloat)]
    ) {
        if view.isHidden { return }
        if let field = view as? NSTextField,
           field.isSelectable,
           !field.isEditable {
            let fieldWinRect = field.convert(field.bounds, to: nil)
            if !fieldWinRect.isEmpty && fieldWinRect.intersects(hitRect) {
                results.append((field, Self.distanceSquared(from: windowPoint, to: fieldWinRect)))
            }
            return
        }
        for sub in view.subviews {
            collectSelectableTextFields(in: sub, within: hitRect, near: windowPoint, into: &results)
        }
    }
}
