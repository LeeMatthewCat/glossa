import AppKit
import SwiftUI

// MARK: - Glossa Unified Backdrop & Confirm Modal (Phase 7-5, #180 / Item 3 & Item 10)

// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item10DeleteModal
// @elyx .scratch/phase7-5-ui-polish/phase7-5-ui-polish.elyx#item03ModalLoading

public enum GlossaConfirmModalRole: Equatable, Sendable {
    case primary
    case destructive
}

public struct GlossaConfirmModalSpec: Equatable, Sendable {
    public let title: String
    public let message: String
    public let confirmTitle: String
    public let cancelTitle: String
    public let role: GlossaConfirmModalRole
    public let textFieldPlaceholder: String?

    public init(
        title: String,
        message: String,
        confirmTitle: String,
        cancelTitle: String = "取消",
        role: GlossaConfirmModalRole = .primary,
        textFieldPlaceholder: String? = nil
    ) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.role = role
        self.textFieldPlaceholder = textFieldPlaceholder
    }

    public var isTextInputMode: Bool {
        textFieldPlaceholder != nil
    }

    public func canSubmit(text: String) -> Bool {
        guard isTextInputMode else { return true }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Window-wide modal overlay coordinator injected by `RootShellView` so in-window modals dim the
/// entire app (sidebar + workspace) and dismiss cleanly when clicking anywhere outside the card.
@MainActor
@Observable
public final class GlossaWindowModalPresenter {
    struct Entry: Identifiable {
        let id: UUID
        let presentationToken: UUID
        let palette: ThemePalette
        let onDismiss: () -> Void
        let content: () -> AnyView
    }

    private(set) var activeEntry: Entry? {
        didSet {
            if let newToken = activeEntry?.presentationToken {
                Self.registerPresentingModal(id: newToken)
            }
            if let oldToken = oldValue?.presentationToken,
               oldToken != activeEntry?.presentationToken {
                Self.unregisterPresentingModal(id: oldToken)
            }
        }
    }

    /// Tracks all currently alive modal presentation tokens (presenter entries or standalone containers)
    /// so overlapping dismiss/present transitions never clear the flag while another modal stays open.
    private static var presentingModalIDs: Set<UUID> = []

    public static var isAnyModalPresenting: Bool {
        !presentingModalIDs.isEmpty
    }

    public static var presentingModalCount: Int {
        presentingModalIDs.count
    }

    public static func registerPresentingModal(id: UUID) {
        presentingModalIDs.insert(id)
    }

    public static func unregisterPresentingModal(id: UUID) {
        presentingModalIDs.remove(id)
    }

    static func resetPresentingModalsForTesting() {
        presentingModalIDs.removeAll()
    }

    /// Optional hook allowing inner popovers (e.g., AI provider dropdown) to consume `Esc` before dismissing the modal.
    public static var escapeInterceptor: (() -> Bool)? = nil

    public var isPresenting: Bool { activeEntry != nil }

    public init() {}

    func present(
        id: UUID,
        palette: ThemePalette,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> some View
    ) {
        activeEntry = Entry(
            id: id,
            presentationToken: UUID(),
            palette: palette,
            onDismiss: onDismiss,
            content: { AnyView(content()) }
        )
    }

    func dismiss(id: UUID) {
        guard activeEntry?.id == id else { return }
        activeEntry = nil
    }

    func dismissActive() {
        guard let entry = activeEntry else { return }
        activeEntry = nil
        entry.onDismiss()
    }
}

private struct GlossaWindowModalPresenterKey: EnvironmentKey {
    static let defaultValue: GlossaWindowModalPresenter? = nil
}

extension EnvironmentValues {
    var glossaModalPresenter: GlossaWindowModalPresenter? {
        get { self[GlossaWindowModalPresenterKey.self] }
        set { self[GlossaWindowModalPresenterKey.self] = newValue }
    }
}

// MARK: - Backdrop Container

/// Reusable dimmed-backdrop modal overlay that dismisses on backdrop click or `Esc`.
struct GlossaBackdropModalContainer<Content: View>: View {
    let palette: ThemePalette
    var tracksPresentationLifecycle: Bool = true
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var containerToken = UUID()
    @State private var escapeMonitor: Any? = nil

    var body: some View {
        ZStack {
            palette.modalBackdropOverlay
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }
                .accessibilityIdentifier("glossaModalBackdrop")

            content()
                .transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if tracksPresentationLifecycle {
                GlossaWindowModalPresenter.registerPresentingModal(id: containerToken)
            }
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 { // Escape
                    if GlossaWindowModalPresenter.escapeInterceptor?() == true {
                        return nil
                    }
                    onDismiss()
                    return nil
                }
                return event
            }
        }
        .onDisappear {
            if let escapeMonitor {
                NSEvent.removeMonitor(escapeMonitor)
                self.escapeMonitor = nil
            }
            if tracksPresentationLifecycle {
                GlossaWindowModalPresenter.unregisterPresentingModal(id: containerToken)
            }
        }
    }
}

/// Root-level host view placed at the top of `RootShellView`'s ZStack.
struct GlossaWindowModalHostView: View {
    let presenter: GlossaWindowModalPresenter

    var body: some View {
        Group {
            if let entry = presenter.activeEntry {
                GlossaBackdropModalContainer(
                    palette: entry.palette,
                    tracksPresentationLifecycle: false,
                    onDismiss: { presenter.dismissActive() },
                    content: { entry.content() }
                )
                .id(entry.id)
                .zIndex(999)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: presenter.activeEntry?.id)
    }
}

// MARK: - Glossa Confirmation Modal Card

struct GlossaConfirmModalCard: View {
    let spec: GlossaConfirmModalSpec
    let palette: ThemePalette
    @Binding var inputText: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @FocusState private var isInputFocused: Bool
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var canConfirm: Bool {
        spec.canSubmit(text: inputText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: s.pt(14)) {
            Text(spec.title)
                .font(s.font(16.5, weight: .bold))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if !spec.message.isEmpty {
                Text(spec.message)
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(s.pt(3))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let placeholder = spec.textFieldPlaceholder {
                TextField(placeholder, text: $inputText)
                    .textFieldStyle(.plain)
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, s.pt(12))
                    .padding(.vertical, s.pt(8))
                    .background(
                        palette.bgSurfaceSoft,
                        in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )
                    .focused($isInputFocused)
                    .onSubmit {
                        if canConfirm { onConfirm() }
                    }
                    .onAppear {
                        DispatchQueue.main.async {
                            isInputFocused = true
                        }
                    }
            }

            HStack(spacing: s.pt(10)) {
                Spacer()

                Button(action: onCancel) {
                    Text(spec.cancelTitle)
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(16))
                        .padding(.vertical, s.pt(8))
                        .background(
                            palette.bgSurfaceSoft,
                            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                Button(action: onConfirm) {
                    Text(spec.confirmTitle)
                        .font(s.font(13, weight: .bold))
                        .foregroundStyle(confirmForeground)
                        .padding(.horizontal, s.pt(16))
                        .padding(.vertical, s.pt(8))
                        .background(
                            confirmBackground,
                            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canConfirm)
                .opacity(canConfirm ? 1.0 : 0.45)
                .pointingHandHover()
            }
            .padding(.top, s.pt(4))
        }
        .padding(.horizontal, s.pt(24))
        .padding(.vertical, s.pt(22))
        .frame(width: s.pt(448))
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(16), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(palette.colorScheme == .dark ? 0.48 : 0.18),
            radius: s.pt(24),
            y: s.pt(10)
        )
    }

    private var confirmBackground: Color {
        switch spec.role {
        case .primary: return palette.accent
        case .destructive: return palette.hlUnknownDot
        }
    }

    private var confirmForeground: Color {
        switch spec.role {
        case .primary: return palette.accentInk
        case .destructive: return .white
        }
    }
}

// MARK: - View Modifiers

private struct GlossaBackdropModalModifier<ModalContent: View>: ViewModifier {
    let isPresented: Bool
    let palette: ThemePalette
    let onDismiss: () -> Void
    @ViewBuilder let modalContent: () -> ModalContent

    @Environment(\.glossaModalPresenter) private var windowPresenter
    @State private var modalID = UUID()

    func body(content: Content) -> some View {
        content
            .overlay {
                if windowPresenter == nil && isPresented {
                    GlossaBackdropModalContainer(
                        palette: palette,
                        onDismiss: onDismiss,
                        content: modalContent
                    )
                    .transition(.opacity)
                }
            }
            .onAppear {
                syncPresenter(isPresented)
            }
            .onChange(of: isPresented) { _, newValue in
                syncPresenter(newValue)
            }
            .onDisappear {
                windowPresenter?.dismiss(id: modalID)
            }
    }

    private func syncPresenter(_ presented: Bool) {
        guard let windowPresenter else { return }
        if presented {
            windowPresenter.present(
                id: modalID,
                palette: palette,
                onDismiss: onDismiss,
                content: modalContent
            )
        } else {
            windowPresenter.dismiss(id: modalID)
        }
    }
}

extension View {
    /// Presents arbitrary themed modal content inside a clickable dark `backdropScrim` overlay.
    func glossaBackdropModal<ModalContent: View>(
        isPresented: Bool,
        palette: ThemePalette,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> ModalContent
    ) -> some View {
        modifier(
            GlossaBackdropModalModifier(
                isPresented: isPresented,
                palette: palette,
                onDismiss: onDismiss,
                modalContent: content
            )
        )
    }

    /// Presents Glossa's unified confirmation modal (standard or destructive), replacing native `.alert`.
    func glossaConfirmModal(
        isPresented: Bool,
        spec: GlossaConfirmModalSpec,
        palette: ThemePalette,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) -> some View {
        glossaBackdropModal(isPresented: isPresented, palette: palette, onDismiss: onCancel) {
            GlossaConfirmModalCard(
                spec: spec,
                palette: palette,
                inputText: .constant(""),
                onCancel: onCancel,
                onConfirm: onConfirm
            )
        }
    }

    /// Presents Glossa's unified text-input confirmation modal (e.g. Tag Rename), replacing native `.alert`.
    func glossaTextInputModal(
        isPresented: Bool,
        spec: GlossaConfirmModalSpec,
        text: Binding<String>,
        palette: ThemePalette,
        onCancel: @escaping () -> Void,
        onConfirm: @escaping () -> Void
    ) -> some View {
        glossaBackdropModal(isPresented: isPresented, palette: palette, onDismiss: onCancel) {
            GlossaConfirmModalCard(
                spec: spec,
                palette: palette,
                inputText: text,
                onCancel: onCancel,
                onConfirm: onConfirm
            )
        }
    }
}
