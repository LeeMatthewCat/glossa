import SwiftUI
import ReadingCore

struct AddArticleSheet: View {
    static let bodyPlaceholder = "貼上文章"

    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var titleText: String = ""
    @State private var bodyText: String = ""
    @State private var errorMessage: String? = nil

    private var palette: ThemePalette { appState.palette }

    private var detectedSentenceCount: Int {
        let trimmed = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        return appState.service.countSentences(rawBody: trimmed)
    }

    private var canSubmit: Bool {
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("新增文章")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("文章標題（選填）")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                TextField("留空將自動擷取第一句作為標題", text: $titleText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("英文內容")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Text("偵測到 \(detectedSentenceCount) 句")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(detectedSentenceCount > 0 ? palette.accent : palette.inkMuted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(
                            (detectedSentenceCount > 0 ? palette.accentSoft : palette.bgSurfaceSoft),
                            in: Capsule()
                        )
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $bodyText)
                        .font(.system(size: 14.5))
                        .foregroundStyle(palette.inkPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .frame(minHeight: 210, maxHeight: 280)

                    if bodyText.isEmpty {
                        Text(Self.bodyPlaceholder)
                            .font(.system(size: 14.5))
                            .foregroundStyle(palette.inkMuted)
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: BodyPlaceholderFrameKey.self,
                                        value: geo.frame(in: .global)
                                    )
                                }
                            )
                            .padding(.leading, 13)
                            .padding(.top, 10)
                            .allowsHitTesting(false)
                    }
                }
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.hlUnknownDot)
            }

            HStack(spacing: 10) {
                Button("填入範例文章") {
                    titleText = Self.sampleArticleTitle
                    bodyText = Self.sampleArticleBody
                    errorMessage = nil
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )

                Spacer()

                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                Button {
                    submitArticle()
                } label: {
                    Text("開始閱讀")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            canSubmit ? palette.accent : palette.accent.opacity(0.4),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(24)
        .frame(width: 580)
        .background(palette.bgCanvas)
        .preferredColorScheme(palette.colorScheme)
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
