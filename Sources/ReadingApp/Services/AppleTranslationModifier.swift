import SwiftUI
import Translation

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

extension View {
    func offlineTranslationTask(
        request: Binding<OfflineTranslationRequest?>,
        onCompletion: @escaping @MainActor @Sendable (OfflineTranslationRequest, Result<String, Error>) -> Void
    ) -> some View {
        modifier(AppleTranslationModifier(request: request, onCompletion: onCompletion))
    }
}
