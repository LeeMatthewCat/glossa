import SwiftUI
#if canImport(Translation)
import Translation
#endif

public enum AppleTranslationSupport {
    public static var isAvailable: Bool {
        #if canImport(Translation)
        if #available(macOS 15.0, iOS 18.0, *) {
            return true
        }
        #endif
        return false
    }
}

public struct OfflineTranslationRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let focusIndex: Int
    public let text: String

    public init(id: UUID = UUID(), focusIndex: Int, text: String) {
        self.id = id
        self.focusIndex = focusIndex
        self.text = text
    }
}

#if canImport(Translation)
@available(macOS 15.0, iOS 18.0, *)
struct AppleTranslationModifier: ViewModifier {
    @Binding var request: OfflineTranslationRequest?
    let onCompletion: @MainActor @Sendable (OfflineTranslationRequest, Result<String, Error>) -> Void

    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        let currentRequest = request
        let completion = onCompletion

        content
            .onChange(of: request?.id) { _, newId in
                guard newId != nil else { return }
                if configuration == nil {
                    configuration = TranslationSession.Configuration(
                        source: Locale.Language(identifier: "en"),
                        target: Locale.Language(identifier: "zh-Hant")
                    )
                } else {
                    configuration?.invalidate()
                }
            }
            .translationTask(
                configuration,
                action: Self.makeTranslationAction(
                    request: currentRequest,
                    onCompletion: completion
                )
            )
    }

    private nonisolated static func makeTranslationAction(
        request: OfflineTranslationRequest?,
        onCompletion: @escaping @MainActor @Sendable (OfflineTranslationRequest, Result<String, Error>) -> Void
    ) -> (TranslationSession) async -> Void {
        { session in
            guard let request else { return }
            do {
                let response = try await session.translate(request.text)
                await onCompletion(request, .success(response.targetText))
            } catch {
                await onCompletion(request, .failure(error))
            }
        }
    }
}
#endif

extension View {
    @ViewBuilder
    func offlineTranslationTask(
        request: Binding<OfflineTranslationRequest?>,
        onCompletion: @escaping @MainActor @Sendable (OfflineTranslationRequest, Result<String, Error>) -> Void
    ) -> some View {
        #if canImport(Translation)
        if #available(macOS 15.0, iOS 18.0, *) {
            modifier(AppleTranslationModifier(request: request, onCompletion: onCompletion))
        } else {
            self
        }
        #else
        self
        #endif
    }
}
