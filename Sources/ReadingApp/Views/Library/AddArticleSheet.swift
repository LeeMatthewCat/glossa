import SwiftUI
import ReadingCore

struct AddArticleSheet: View {
    enum ImportTab: Hashable {
        case paste
        case url
    }

    static let bodyPlaceholder = "貼上文章"

    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.interfaceScale) private var uiScale

    @State private var selectedTab: ImportTab = .paste
    @State private var titleText: String = ""
    @State private var bodyText: String = ""
    @State private var urlText: String = ""
    @State private var previewTitleText: String = ""
    @State private var errorMessage: String? = nil
    @State private var detectedSentenceCount: Int = 0

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private func recomputeSentenceCount() {
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        detectedSentenceCount = trimmed.isEmpty ? 0 : appState.service.countSentences(rawBody: trimmed)
    }

    private var canSubmitPaste: Bool {
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canFetchURL: Bool {
        !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !appState.isFetchingWebPreview
            && !appState.isImportingWebArticle
    }

    private var canSubmitURL: Bool {
        appState.webImportPreview != nil
            && !appState.isFetchingWebPreview
            && !appState.isImportingWebArticle
    }

    private var canSubmit: Bool {
        selectedTab == .paste ? canSubmitPaste : canSubmitURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("新增文章")
                    .font(s.font(19, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                CloseIconButton(palette: palette) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, s.pt(24))
            .padding(.top, s.pt(24))
            .padding(.bottom, s.pt(14))
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: bodyText) { _, _ in recomputeSentenceCount() }

            ScrollView {
                VStack(alignment: .leading, spacing: s.pt(16)) {
                    importTabPicker

                    if selectedTab == .paste {
                        pasteTabContent
                    } else {
                        urlTabContent
                    }

                    if let displayedError = selectedTab == .paste ? errorMessage : appState.webImportError {
                        Text(displayedError)
                            .font(s.font(13))
                            .foregroundStyle(palette.hlUnknownDot)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, s.pt(24))
                .padding(.bottom, s.pt(16))
            }

            HStack(spacing: s.pt(10)) {
                if selectedTab == .paste {
                    Button("填入範例文章") {
                        titleText = Self.sampleArticleTitle
                        bodyText = Self.sampleArticleBody
                        errorMessage = nil
                    }
                    .buttonStyle(.plain)
                    .font(s.font(13, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(11))
                    .padding(.vertical, s.pt(7))
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(7)))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(7))
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                }

                Spacer()

                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(s.font(14, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(8))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8))
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                Button {
                    if selectedTab == .paste {
                        submitArticle()
                    } else {
                        submitWebArticle()
                    }
                } label: {
                    HStack(spacing: s.pt(6)) {
                        if selectedTab == .url && appState.isImportingWebArticle {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(selectedTab == .url && appState.isImportingWebArticle ? "匯入中…" : "開始閱讀")
                    }
                    .font(s.font(14, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(16))
                    .padding(.vertical, s.pt(8))
                    .background(
                        canSubmit ? palette.accent : palette.accent.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: s.pt(8))
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, s.pt(24))
            .padding(.top, s.pt(12))
            .padding(.bottom, s.pt(22))
            .fixedSize(horizontal: false, vertical: true)
        }
        .background(palette.bgCanvas)
        .interfaceScaledSheet(
            baseWidth: 580,
            baseMinHeight: 430,
            baseIdealHeight: 540,
            baseMaxHeight: 620
        )
        .preferredColorScheme(palette.colorScheme)
        .onDisappear {
            appState.resetWebImportState()
        }
    }

    private var importTabPicker: some View {
        HStack(spacing: s.pt(4)) {
            tabButton(title: "貼文字", icon: "doc.text", tab: .paste)
            tabButton(title: "貼網址", icon: "globe", tab: .url)
        }
        .padding(s.pt(3))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9)))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9))
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func tabButton(title: String, icon: String, tab: ImportTab) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: s.pt(6)) {
                Image(systemName: icon)
                    .font(s.icon(12.5, weight: .medium))
                Text(title)
                    .font(s.font(13.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, s.pt(7))
            .background(
                isSelected ? palette.bgSurface : Color.clear,
                in: RoundedRectangle(cornerRadius: s.pt(7))
            )
            .shadow(
                color: isSelected ? palette.cardShadow.opacity(0.5) : Color.clear,
                radius: isSelected ? s.pt(4) : 0,
                x: 0,
                y: isSelected ? 1 : 0
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var pasteTabContent: some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text("文章標題（選填）")
                .font(s.font(13, weight: .semibold))
                .foregroundStyle(palette.inkSecondary)

            TextField("留空將自動擷取第一句作為標題", text: $titleText)
                .textFieldStyle(.plain)
                .font(s.font(14))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(9))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8))
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
        }

        VStack(alignment: .leading, spacing: s.pt(6)) {
            HStack {
                Text("英文內容")
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Text("偵測到 \(detectedSentenceCount) 句")
                    .font(s.font(12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(detectedSentenceCount > 0 ? palette.accent : palette.inkMuted)
                    .padding(.horizontal, s.pt(9))
                    .padding(.vertical, s.pt(3))
                    .background(
                        (detectedSentenceCount > 0 ? palette.accentSoft : palette.bgSurfaceSoft),
                        in: Capsule()
                    )
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $bodyText)
                    .font(s.font(14.5))
                    .foregroundStyle(palette.inkPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, s.pt(8))
                    .padding(.vertical, s.pt(10))
                    .frame(minHeight: s.pt(190), maxHeight: s.pt(260))

                if bodyText.isEmpty {
                    Text(Self.bodyPlaceholder)
                        .font(s.font(14.5))
                        .foregroundStyle(palette.inkMuted)
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: BodyPlaceholderFrameKey.self,
                                    value: geo.frame(in: .global)
                                )
                            }
                        )
                        .padding(.leading, s.pt(13))
                        .padding(.top, s.pt(10))
                        .allowsHitTesting(false)
                }
            }
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8)))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8))
                    .stroke(palette.borderStrong, lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private var urlTabContent: some View {
        VStack(alignment: .leading, spacing: s.pt(14)) {
            VStack(alignment: .leading, spacing: s.pt(6)) {
                Text("公開網頁網址")
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                HStack(spacing: s.pt(8)) {
                    TextField("https://example.com/article", text: $urlText)
                        .textFieldStyle(.plain)
                        .font(s.font(14))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(12))
                        .padding(.vertical, s.pt(9))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8)))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8))
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                        .onSubmit {
                            if canFetchURL { fetchWebPreview() }
                        }

                    Button {
                        fetchWebPreview()
                    } label: {
                        HStack(spacing: s.pt(6)) {
                            if appState.isFetchingWebPreview {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(appState.isFetchingWebPreview ? "抓取中…" : "抓取內容")
                        }
                        .font(s.font(13.5, weight: .semibold))
                        .foregroundStyle(canFetchURL ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, s.pt(14))
                        .padding(.vertical, s.pt(9))
                        .background(
                            canFetchURL ? palette.accentSoft : palette.bgSurfaceSoft,
                            in: RoundedRectangle(cornerRadius: s.pt(8))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8))
                                .stroke(canFetchURL ? palette.accent.opacity(0.35) : palette.borderHairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canFetchURL)
                }

                Text("支援公開網頁與 X / Twitter 公開貼文、藍勾勾長文章。確認預覽後才下載圖片並存庫。")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
            }

            if appState.isFetchingWebPreview {
                HStack(spacing: s.pt(10)) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在抓取並解析公開網頁內容…")
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(s.pt(14))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(10))
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else if let preview = appState.webImportPreview {
                VStack(alignment: .leading, spacing: s.pt(12)) {
                    HStack(spacing: s.pt(8)) {
                        Text("匯入前預覽")
                            .font(s.font(13, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)
                        Spacer()
                        Text("偵測到 \(preview.sentenceCount) 句")
                            .font(s.font(12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, s.pt(9))
                            .padding(.vertical, s.pt(3))
                            .background(palette.accentSoft, in: Capsule())

                        Text("\(preview.imageCount) 張圖片")
                            .font(s.font(12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, s.pt(9))
                            .padding(.vertical, s.pt(3))
                            .background(palette.bgSurface, in: Capsule())
                            .overlay(
                                Capsule().stroke(palette.borderHairline, lineWidth: 1)
                            )
                    }

                    VStack(alignment: .leading, spacing: s.pt(5)) {
                        Text("文章標題（可編輯）")
                            .font(s.font(12.5, weight: .medium))
                            .foregroundStyle(palette.inkMuted)

                        TextField("文章標題", text: $previewTitleText)
                            .textFieldStyle(.plain)
                            .font(s.font(14, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, s.pt(10))
                            .padding(.vertical, s.pt(8))
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(7)))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(7))
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }

                    HStack(spacing: s.pt(6)) {
                        Image(systemName: "link")
                            .font(s.icon(11.5, weight: .regular))
                        Text(preview.sourceURL)
                            .font(s.font(12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .foregroundStyle(palette.inkMuted)

                    if preview.imageCount > 0 {
                        Text("點擊「開始閱讀」後，會自動將 \(preview.imageCount) 張圖片下載至本機快取以支援離線閱讀。")
                            .font(s.font(12))
                            .foregroundStyle(palette.inkMuted)
                    }
                }
                .padding(s.pt(14))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(10))
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("輸入英文新聞、技術部落格或文件文章的公開網址，點擊「抓取內容」預覽標題、句數與圖片數。")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: s.pt(110), alignment: .topLeading)
                .padding(s.pt(14))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10)))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(10))
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
    }

    private func fetchWebPreview() {
        let input = urlText
        Task { @MainActor in
            if let preview = await appState.fetchWebPreview(urlString: input) {
                previewTitleText = preview.title
            }
        }
    }

    private func submitWebArticle() {
        let editedTitle = previewTitleText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            if await appState.confirmWebImport(titleOverride: editedTitle.isEmpty ? nil : editedTitle) != nil {
                dismiss()
            }
        }
    }

    private func submitArticle() {
        let trimmedBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else {
            errorMessage = "請輸入英文文章內容。"
            return
        }
        do {
            let article = try appState.service.importArticle(
                title: titleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : titleText,
                rawBody: trimmedBody
            )
            appState.reloadAll()
            dismiss()
            appState.openArticle(id: article.id, focusIndex: 0)
        } catch {
            errorMessage = "無法匯入文章：\(error.localizedDescription)"
        }
    }

    static let sampleArticleTitle = "How Transformer Models Reshaped Language Learning"
    static let sampleArticleBody = """
Modern Transformer models have reshaped how researchers perceive language comprehension and memory retention. Unlike earlier architectures that processed text sequentially, attention mechanisms allow a neural model to focus on subtle context across an entire paragraph.

When learners immerse themselves in authentic articles, they gradually acquire nuanced vocabulary rather than memorizing isolated lists. To adapt effectively, readers should distinguish between similar words such as adapt, adopt, and adept while reinforcing meaning through coherent sentences.
"""
}

struct BodyPlaceholderFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}
