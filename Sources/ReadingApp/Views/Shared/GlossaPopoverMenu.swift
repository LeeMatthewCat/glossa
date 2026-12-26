import AppKit
import ReadingCore
import SwiftUI

// MARK: - Glossa Unified Popover Menu (Phase 7-5, #180 / Item 8 & Item 12)

// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item08MenuScenario1Default
// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item08MenuScenario1AllIcons
// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item08MenuTagAndSort
// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item12ReaderCopyMenu

public enum GlossaMenuIconColor: Equatable, Sendable {
    case secondary
    case primary
    case properBlue
    case accent
    case destructive
    case custom(Color)

    public func color(in palette: ThemePalette) -> Color {
        switch self {
        case .secondary: return palette.inkSecondary
        case .primary: return palette.inkPrimary
        case .properBlue: return palette.hlProperDot
        case .accent: return palette.accent
        case .destructive: return palette.hlUnknownInk
        case .custom(let color): return color
        }
    }
}

public struct GlossaMenuItem: Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String?
    public let iconColor: GlossaMenuIconColor
    public let shortcutHint: String?
    public let isSelected: Bool
    public let isDestructive: Bool
    public let action: () -> Void

    public init(
        id: String? = nil,
        title: String,
        systemImage: String? = nil,
        iconColor: GlossaMenuIconColor = .secondary,
        shortcutHint: String? = nil,
        isSelected: Bool = false,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.id = id ?? title
        self.title = title
        self.systemImage = systemImage
        self.iconColor = isDestructive ? .destructive : iconColor
        self.shortcutHint = shortcutHint
        self.isSelected = isSelected
        self.isDestructive = isDestructive
        self.action = action
    }
}

public enum GlossaMenuEntry: Identifiable {
    case item(GlossaMenuItem)
    case divider(id: String = UUID().uuidString)

    public var id: String {
        switch self {
        case .item(let item): return "item:\(item.id)"
        case .divider(let id): return "div:\(id)"
        }
    }
}

public enum GlossaPopoverAlignment: Equatable, Sendable {
    case leading
    case trailing
}

/// Pure geometry helper for positioning a floating Glossa menu inside screen bounds.
public enum GlossaPopoverMenuPlacement {
    public static func computeOrigin(
        anchorRectInScreen: CGRect,
        menuSize: CGSize,
        screenFrame: CGRect,
        alignment: GlossaPopoverAlignment = .trailing,
        gap: CGFloat = 5,
        screenPadding: CGFloat = 10
    ) -> CGPoint {
        var x: CGFloat = switch alignment {
        case .leading: anchorRectInScreen.minX
        case .trailing: anchorRectInScreen.maxX - menuSize.width
        }

        // AppKit screen coordinates have origin at bottom-left, so below anchor is minY - gap - height.
        var y = anchorRectInScreen.minY - gap - menuSize.height
        if y < screenFrame.minY + screenPadding {
            let aboveY = anchorRectInScreen.maxY + gap
            if aboveY + menuSize.height <= screenFrame.maxY - screenPadding {
                y = aboveY
            } else {
                y = max(screenFrame.minY + screenPadding, screenFrame.maxY - screenPadding - menuSize.height)
            }
        }

        let minX = screenFrame.minX + screenPadding
        let maxX = max(minX, screenFrame.maxX - screenPadding - menuSize.width)
        x = min(max(x, minX), maxX)

        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    public static func computePointOrigin(
        screenPoint: CGPoint,
        menuSize: CGSize,
        screenFrame: CGRect,
        screenPadding: CGFloat = 10
    ) -> CGPoint {
        let anchor = CGRect(x: screenPoint.x, y: screenPoint.y, width: 0, height: 0)
        return computeOrigin(
            anchorRectInScreen: anchor,
            menuSize: menuSize,
            screenFrame: screenFrame,
            alignment: .leading,
            gap: 2,
            screenPadding: screenPadding
        )
    }
}

// MARK: - Shared Vocab Entry "⋯" Overflow Menu Builder (Phase 7-5 #193)

/// Normalized vocab-entry state shared between Vocab Library detail pane and Reader lookup tray
/// so both "⋯" overflow menus render identical actions, icons, semantic colors, and visibility rules.
public struct VocabEntryMoreMenuState: Equatable, Sendable {
    public let hasProperNoun: Bool
    public let isViewingProperNoun: Bool
    public let hasGeneralEntry: Bool
    public let isIgnored: Bool

    public init(
        hasProperNoun: Bool,
        isViewingProperNoun: Bool,
        hasGeneralEntry: Bool,
        isIgnored: Bool
    ) {
        self.hasProperNoun = hasProperNoun
        self.isViewingProperNoun = isViewingProperNoun
        self.hasGeneralEntry = hasGeneralEntry
        self.isIgnored = isIgnored
    }

    public init(detail: VocabDetail) {
        self.hasProperNoun = detail.isProperNoun || detail.linkedProperNoun != nil
        self.isViewingProperNoun = detail.isProperNoun
        self.hasGeneralEntry = !detail.isProperNoun && detail.entry != nil
        self.isIgnored = !detail.isProperNoun && detail.entry?.entryKind == .ignored
    }

    public init(lookupResult: WordLookupResult) {
        self.hasProperNoun = lookupResult.properNounEntry != nil
        self.isViewingProperNoun = lookupResult.showingProperNoun
        self.hasGeneralEntry = lookupResult.generalEntry != nil
        self.isIgnored = !lookupResult.showingProperNoun && lookupResult.isIgnored
    }

    /// Any existing general entry (including `.ignored`) can be removed back to uncollected state
    /// while not viewing the proper noun representation.
    public var showsRemoveFromVocab: Bool {
        hasGeneralEntry && !isViewingProperNoun
    }
}

enum GlossaVocabEntryMoreMenu {
    static func entries(
        state: VocabEntryMoreMenuState,
        onToggleProperNoun: @escaping () -> Void,
        onToggleIgnored: @escaping () -> Void,
        onRemoveFromVocab: @escaping () -> Void
    ) -> [GlossaMenuEntry] {
        var entries: [GlossaMenuEntry] = [
            .item(
                GlossaMenuItem(
                    id: "toggle-proper",
                    title: state.hasProperNoun ? "取消專有名詞" : "標為專有名詞",
                    systemImage: state.hasProperNoun ? "tag.slash" : "tag",
                    iconColor: .properBlue,
                    action: onToggleProperNoun
                )
            ),
            .item(
                GlossaMenuItem(
                    id: "toggle-ignored",
                    title: state.isIgnored ? "取消已忽略" : "標為已忽略",
                    systemImage: state.isIgnored ? "eye" : "eye.slash",
                    iconColor: .secondary,
                    action: onToggleIgnored
                )
            )
        ]

        if state.showsRemoveFromVocab {
            entries.append(.divider(id: "remove-sep"))
            entries.append(
                .item(
                    GlossaMenuItem(
                        id: "remove-vocab",
                        title: "移出單字庫",
                        systemImage: "trash",
                        isDestructive: true,
                        action: onRemoveFromVocab
                    )
                )
            )
        }

        return entries
    }
}

// MARK: - Themed Floating Menu Card

struct GlossaPopoverMenuCard: View {
    /// ADR-0018 & Elyx spec: borderless 15pt SF Symbols vector icon in custom popover menus.
    static let symbolIconPointSize: CGFloat = 15

    let entries: [GlossaMenuEntry]
    let palette: ThemePalette
    var minWidth: CGFloat = 186
    let onDismiss: () -> Void

    @State private var hoveredItemID: String? = nil
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var hasCheckmarkColumn: Bool {
        entries.contains { entry in
            if case .item(let item) = entry { return item.isSelected }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(2)) {
            ForEach(entries) { entry in
                switch entry {
                case .divider:
                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 1)
                        .padding(.vertical, s.pt(2))
                case .item(let item):
                    menuRow(item)
                }
            }
        }
        .padding(s.pt(5))
        .frame(minWidth: s.pt(minWidth), alignment: .leading)
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderStrong, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.42 : 0.14),
            radius: s.pt(10),
            y: s.pt(4)
        )
        .padding(s.pt(12)) // Room for shadow inside transparent popup panel
        .preferredColorScheme(palette.colorScheme)
    }

    private func menuRow(_ item: GlossaMenuItem) -> some View {
        let isHovered = hoveredItemID == item.id
        let rowFill: Color = {
            if item.isSelected {
                return palette.accentSoft
            }
            return isHovered ? palette.bgHover : .clear
        }()
        let textColor: Color = {
            if item.isDestructive { return palette.hlUnknownInk }
            if item.isSelected { return palette.accent }
            return isHovered ? palette.inkPrimary : palette.inkSecondary
        }()
        let textWeight: Font.Weight = (item.isDestructive || item.isSelected) ? .bold : .regular

        return Button {
            onDismiss()
            item.action()
        } label: {
            HStack(spacing: s.pt(9)) {
                if let systemImage = item.systemImage {
                    Image(systemName: systemImage)
                        .font(s.icon(Self.symbolIconPointSize, weight: .medium))
                        .foregroundStyle(item.iconColor.color(in: palette))
                        .frame(width: s.pt(Self.symbolIconPointSize), height: s.pt(Self.symbolIconPointSize))
                } else if hasCheckmarkColumn {
                    Image(systemName: "checkmark")
                        .font(s.icon(11.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .opacity(item.isSelected ? 1 : 0)
                        .frame(width: s.pt(13), height: s.pt(13))
                }

                Text(item.title)
                    .font(s.font(13, weight: textWeight))
                    .foregroundStyle(textColor)
                    .lineLimit(1)

                Spacer(minLength: s.pt(8))

                if let shortcutHint = item.shortcutHint {
                    Text(shortcutHint)
                        .font(s.font(11.5, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, s.pt(10))
            .padding(.vertical, s.pt(7))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: s.pt(6), style: .continuous)
                    .fill(rowFill)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandHover { hovering in
            hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
        }
    }
}

// MARK: - Borderless Floating Menu Panel Controller

private final class GlossaFloatingMenuPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
public final class GlossaFloatingMenuController {
    public static let shared = GlossaFloatingMenuController()

    private var activePanel: NSPanel?
    private weak var parentWindow: NSWindow?
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var appResignObserver: NSObjectProtocol?
    private var onDismissCallback: (() -> Void)?
    private var activeToken: UUID?

    public var isOpen: Bool { activePanel != nil }

    private init() {}

    public func dismiss() {
        guard activePanel != nil || onDismissCallback != nil else { return }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let appResignObserver {
            NotificationCenter.default.removeObserver(appResignObserver)
            self.appResignObserver = nil
        }
        if let panel = activePanel {
            parentWindow?.removeChildWindow(panel)
            panel.orderOut(nil)
            activePanel = nil
        }
        parentWindow = nil
        activeToken = nil
        let cb = onDismissCallback
        onDismissCallback = nil
        cb?()
    }

    public func toggle(
        token: UUID,
        anchorView: NSView,
        entries: [GlossaMenuEntry],
        palette: ThemePalette,
        uiScale: CGFloat,
        alignment: GlossaPopoverAlignment = .trailing,
        minWidth: CGFloat = 186,
        onDismiss: (() -> Void)? = nil
    ) {
        if activeToken == token, activePanel != nil {
            dismiss()
            return
        }
        guard let window = anchorView.window else { return }
        let rectInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let rectInScreen = window.convertToScreen(rectInWindow)
        show(
            token: token,
            parentWindow: window,
            anchorRectInScreen: rectInScreen,
            entries: entries,
            palette: palette,
            uiScale: uiScale,
            alignment: alignment,
            minWidth: minWidth,
            isPointAnchor: false,
            onDismiss: onDismiss
        )
    }

    public func showAtScreenPoint(
        _ screenPoint: CGPoint,
        in parentWindow: NSWindow,
        entries: [GlossaMenuEntry],
        palette: ThemePalette,
        uiScale: CGFloat,
        minWidth: CGFloat = 196,
        onDismiss: (() -> Void)? = nil
    ) {
        show(
            token: UUID(),
            parentWindow: parentWindow,
            anchorRectInScreen: CGRect(origin: screenPoint, size: .zero),
            entries: entries,
            palette: palette,
            uiScale: uiScale,
            alignment: .leading,
            minWidth: minWidth,
            isPointAnchor: true,
            onDismiss: onDismiss
        )
    }

    private func show(
        token: UUID,
        parentWindow: NSWindow,
        anchorRectInScreen: CGRect,
        entries: [GlossaMenuEntry],
        palette: ThemePalette,
        uiScale: CGFloat,
        alignment: GlossaPopoverAlignment,
        minWidth: CGFloat,
        isPointAnchor: Bool,
        onDismiss: (() -> Void)?
    ) {
        dismiss()

        self.activeToken = token
        self.onDismissCallback = onDismiss
        self.parentWindow = parentWindow

        let rootView = GlossaPopoverMenuCard(
            entries: entries,
            palette: palette,
            minWidth: minWidth,
            onDismiss: { [weak self] in self?.dismiss() }
        )
        .environment(\.interfaceScale, uiScale)

        let hostingView = NSHostingView(rootView: rootView)
        let fittingSize = hostingView.fittingSize
        let shadowInset = (12 * uiScale).rounded()

        let screenFrame = (parentWindow.screen ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let visibleMenuSize = CGSize(
            width: max(40, fittingSize.width - shadowInset * 2),
            height: max(30, fittingSize.height - shadowInset * 2)
        )

        let visibleOrigin: CGPoint = isPointAnchor
            ? GlossaPopoverMenuPlacement.computePointOrigin(
                screenPoint: anchorRectInScreen.origin,
                menuSize: visibleMenuSize,
                screenFrame: screenFrame
            )
            : GlossaPopoverMenuPlacement.computeOrigin(
                anchorRectInScreen: anchorRectInScreen,
                menuSize: visibleMenuSize,
                screenFrame: screenFrame,
                alignment: alignment
            )

        let panelFrame = CGRect(
            x: visibleOrigin.x - shadowInset,
            y: visibleOrigin.y - shadowInset,
            width: fittingSize.width,
            height: fittingSize.height
        )

        let panel = GlossaFloatingMenuPanel(
            contentRect: panelFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.appearance = NSAppearance(named: palette.windowAppearanceName)
        panel.contentView = hostingView
        panel.ignoresMouseEvents = false

        parentWindow.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        self.activePanel = panel

        installDismissMonitors(panel: panel, anchorRectInScreen: isPointAnchor ? nil : anchorRectInScreen)
    }

    private func installDismissMonitors(panel: NSPanel, anchorRectInScreen: CGRect?) {
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self, weak panel] event in
            guard let self, let panel else { return event }
            if event.window === panel {
                return event
            }
            let clickScreenPoint: CGPoint
            if let eventWindow = event.window {
                clickScreenPoint = eventWindow.convertPoint(toScreen: event.locationInWindow)
            } else {
                clickScreenPoint = NSEvent.mouseLocation
            }
            // If user clicked the trigger button itself, let the trigger's toggle handle dismissal cleanly.
            if let anchorRectInScreen, anchorRectInScreen.contains(clickScreenPoint) {
                return event
            }
            self.dismiss()
            return event
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.activePanel != nil else { return event }
            if event.keyCode == 53 { // Escape
                self.dismiss()
                return nil
            }
            return event
        }

        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }
    }
}

// MARK: - Trigger Button with Screen Anchor

private final class AnchorBox: @unchecked Sendable {
    weak var view: NSView?
}

private struct GlossaMenuAnchorAccessor: NSViewRepresentable {
    let box: AnchorBox

    func makeNSView(context: Context) -> NSView {
        let v = NSView(frame: .zero)
        v.isHidden = true
        box.view = v
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        box.view = nsView
    }
}

/// Drop-in replacement for native SwiftUI `Menu` using Glossa's custom floating popover menu.
struct GlossaPopoverMenuButton<Label: View>: View {
    let palette: ThemePalette
    var alignment: GlossaPopoverAlignment = .trailing
    var minWidth: CGFloat = 186
    var helpText: String? = nil
    let entries: () -> [GlossaMenuEntry]
    @ViewBuilder let label: (_ isOpen: Bool) -> Label

    @State private var isOpen = false
    @State private var menuToken = UUID()
    @State private var anchorBox = AnchorBox()
    @Environment(\.interfaceScale) private var uiScale

    var body: some View {
        Button {
            guard let anchorView = anchorBox.view else { return }
            let willOpen = !isOpen
            GlossaFloatingMenuController.shared.toggle(
                token: menuToken,
                anchorView: anchorView,
                entries: entries(),
                palette: palette,
                uiScale: uiScale,
                alignment: alignment,
                minWidth: minWidth,
                onDismiss: { isOpen = false }
            )
            isOpen = willOpen && GlossaFloatingMenuController.shared.isOpen
        } label: {
            label(isOpen)
                .background(GlossaMenuAnchorAccessor(box: anchorBox))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .modifier(OptionalHelpModifier(text: helpText))
        .onDisappear {
            if isOpen {
                GlossaFloatingMenuController.shared.dismiss()
                isOpen = false
            }
        }
    }
}

private struct OptionalHelpModifier: ViewModifier {
    let text: String?
    func body(content: Content) -> some View {
        if let text {
            content.help(text)
        } else {
            content
        }
    }
}
