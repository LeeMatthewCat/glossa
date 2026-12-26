import SwiftUI
import ReadingCore

/// Bundled presentation state for Cmd+T example-sentence Chinese translations (#29),
/// shared across LookupTrayView and VocabLibraryView.
struct ExampleTranslationPresentation: Equatable {
    var isExpanded: Bool = false
    var translations: [String: String] = [:]
    var isLoading: Bool = false
    var errorMessage: String? = nil

    static let hidden = ExampleTranslationPresentation()

    static let unsupportedSystemNotice = "目前系統版本不支援蘋果內建離線翻譯，無法翻譯例句。"
    static let missingLanguagePackNotice = "無法完成例句離線翻譯，請確認 macOS「系統設定 → 一般 → 語言與地區 → 翻譯語言」已下載英文與繁體中文離線語言包。"

    mutating func reset() {
        isExpanded = false
        translations = [:]
        isLoading = false
        errorMessage = nil
    }

    /// Toggles expansion for the given examples and returns an offline batch translation request if any examples lack Chinese.
    mutating func toggle(
        lemma: String,
        displayForm: String,
        examples: [DictionaryExample],
        service: ReadingService
    ) -> OfflineBatchTranslationRequest? {
        guard !examples.isEmpty else { return nil }

        if isExpanded {
            isExpanded = false
            isLoading = false
            errorMessage = nil
            return nil
        }

        isExpanded = true
        errorMessage = nil

        let sentences = examples.map { $0.en.trimmingCharacters(in: .whitespacesAndNewlines) }
        translations = (try? service.cachedExampleTranslations(for: sentences)) ?? [:]

        let pending = (try? service.pendingExampleTranslationTargets(for: examples)) ?? []
        guard !pending.isEmpty else { return nil }

        if AppleTranslationSupport.isAvailable {
            isLoading = true
            return OfflineBatchTranslationRequest(
                lemma: lemma,
                displayForm: displayForm,
                items: pending.map { OfflineTranslationBatchItem(key: $0, sourceText: $0) }
            )
        } else {
            errorMessage = Self.unsupportedSystemNotice
            return nil
        }
    }

    mutating func applyCompletion(
        request: OfflineBatchTranslationRequest,
        isCurrentRequest: Bool,
        currentLemma: String?,
        currentExamples: [DictionaryExample],
        result: Result<[(String, String)], Error>,
        service: ReadingService
    ) {
        if isCurrentRequest {
            isLoading = false
        }
        switch result {
        case .success(let pairs):
            try? service.saveExampleTranslations(
                pairs.map { (sourceText: $0.0, translatedZh: $0.1) }
            )
            if currentLemma?.lowercased() == request.lemma.lowercased() {
                let sentences = currentExamples.map { $0.en.trimmingCharacters(in: .whitespacesAndNewlines) }
                translations = (try? service.cachedExampleTranslations(for: sentences)) ?? translations
                errorMessage = nil
            }
        case .failure(let error):
            if error is CancellationError { return }
            if isCurrentRequest {
                errorMessage = Self.missingLanguagePackNotice
            }
        }
    }
}

struct ExampleTranslationSubtextView: View {
    let example: DictionaryExample
    let presentation: ExampleTranslationPresentation
    var definitions: [DictionaryDefinition] = []
    var zhBrief: String = ""
    let palette: ThemePalette

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        if presentation.isExpanded {
            let trimmedEn = example.en.trimmingCharacters(in: .whitespacesAndNewlines)
            let builtInZh = example.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedZh = !builtInZh.isEmpty ? builtInZh : presentation.translations[trimmedEn]
            if let resolvedZh, !resolvedZh.isEmpty {
                Text(
                    ExampleHighlightRenderer.chineseAttributedString(
                        resolvedZh,
                        definitions: definitions,
                        zhBrief: zhBrief,
                        mode: .highlighted,
                        font: s.font(13),
                        highlightFont: s.font(13, weight: .semibold),
                        baseColor: palette.inkMuted,
                        palette: palette
                    )
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glossaTextSelection()
            } else if presentation.isLoading {
                HStack(spacing: s.pt(6)) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("正在翻譯例句…")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }
            }
        }
    }
}

struct ExampleTranslationErrorBanner: View {
    let presentation: ExampleTranslationPresentation
    let palette: ThemePalette

    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        if presentation.isExpanded,
           let errorMsg = presentation.errorMessage,
           !errorMsg.isEmpty {
            HStack(spacing: s.pt(6)) {
                Image(systemName: "info.circle")
                    .font(s.icon(11.5, weight: .regular))
                    .foregroundStyle(palette.inkMuted)
                Text(errorMsg)
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, s.pt(2))
        }
    }
}
