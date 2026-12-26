import SwiftUI
import ReadingCore

/// Modal sheet for batch-importing exam vocabulary lists into cram staging (#50, #51).
struct BatchImportSheetView: View {
    let appState: AppState
    let onOpenVocabWithTag: (String?) -> Void
    let onStartQuickPreview: (BatchImportResult) -> Void
    let onDismiss: () -> Void

    @Environment(\.interfaceScale) private var uiScale
    @State private var tagInput: String = ""
    @State private var rawWordList: String = ""
    @State private var preview: BatchImportPreview = .init()
    @State private var completedResult: BatchImportResult? = nil

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var normalizedTagInput: String {
        ReadingService.normalizeTagName(tagInput)
    }

    private var suggestedTags: [VocabTagSummary] {
        let query = normalizedTagInput.lowercased()
        return appState.vocabTags.filter { summary in
            if query.isEmpty { return true }
            return summary.name.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let result = completedResult {
                completionSummaryView(result)
            } else {
                inputFormView
            }
        }
        .background(palette.bgCanvas)
        .interfaceScaledSheet(
            baseWidth: 540,
            baseMinHeight: 400,
            baseIdealHeight: 530,
            baseMaxHeight: 620
        )
        .preferredColorScheme(palette.colorScheme)
        .onChange(of: rawWordList) { _, newValue in
            preview = (try? appState.service.previewBatchImport(rawText: newValue)) ?? .init()
        }
    }

    private var inputFormView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: s.pt(3)) {
                    Text("批次加入單字")
                        .font(s.font(18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(
                        normalizedTagInput.isEmpty
                            ? "建議輸入共用標籤以啟用考前暫存與標籤刷題；未貼標籤的暫存詞將直接納入長期複習候選（每日至多 2 題）。"
                            : "新單字將先進入中性灰「考前暫存」，不會灌爆今日複習清單；單字庫既有的字只補貼標籤。"
                    )
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(s.icon(12, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: s.pt(28), height: s.pt(28))
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: s.pt(7)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, s.pt(22))
            .padding(.top, s.pt(22))
            .padding(.bottom, s.pt(14))
            .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: s.pt(16)) {
                    // Shared Tag input + suggestions
                    VStack(alignment: .leading, spacing: s.pt(7)) {
                        Text("共用詞條標籤（選填）")
                            .font(s.font(12.5, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)

                        HStack(spacing: s.pt(6)) {
                            Text("#")
                                .font(s.font(13, weight: .semibold))
                                .foregroundStyle(palette.inkMuted)
                            TextField("例如：第一課、期中考", text: $tagInput)
                                .textFieldStyle(.plain)
                                .font(s.font(13.5))
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.horizontal, s.pt(11))
                        .frame(height: s.pt(36))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )

                        if !suggestedTags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: s.pt(6)) {
                                    ForEach(suggestedTags.prefix(8)) { tag in
                                        Button {
                                            tagInput = tag.name
                                        } label: {
                                            HStack(spacing: s.pt(4)) {
                                                Text("#\(tag.name)")
                                                    .font(s.font(11.5, weight: .medium))
                                                Text("\(tag.entryCount)")
                                                    .font(s.font(10.5))
                                                    .monospacedDigit()
                                                    .foregroundStyle(palette.inkMuted)
                                            }
                                            .foregroundStyle(palette.inkSecondary)
                                            .padding(.horizontal, s.pt(9))
                                            .padding(.vertical, s.pt(4))
                                            .background(palette.bgSurfaceSoft, in: Capsule())
                                            .overlay(
                                                Capsule()
                                                    .stroke(palette.borderHairline, lineWidth: 1)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // Multiline word list paste area
                    VStack(alignment: .leading, spacing: s.pt(7)) {
                        HStack {
                            Text("單字清單")
                                .font(s.font(12.5, weight: .semibold))
                                .foregroundStyle(palette.inkSecondary)
                            Spacer()
                            Text("支援換行、逗號、分號，自動清理編號與重複項")
                                .font(s.font(11.5))
                                .foregroundStyle(palette.inkMuted)
                        }

                        ZStack(alignment: .topLeading) {
                            if rawWordList.isEmpty {
                                Text("1. resilience\n2. pragmatic\n3. give up, ubiquitous")
                                    .font(s.font(13.5, design: .monospaced))
                                    .foregroundStyle(palette.inkMuted.opacity(0.6))
                                    .padding(.horizontal, s.pt(12))
                                    .padding(.vertical, s.pt(10))
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $rawWordList)
                                .font(s.font(13.5, design: .monospaced))
                                .foregroundStyle(palette.inkPrimary)
                                .scrollContentBackground(.hidden)
                                .padding(.horizontal, s.pt(8))
                                .padding(.vertical, s.pt(6))
                        }
                        .frame(height: s.pt(184))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )

                        // Live preview strip
                        HStack(spacing: s.pt(10)) {
                            if preview.totalCount > 0 {
                                HStack(spacing: s.pt(6)) {
                                    Circle()
                                        .fill(palette.hlCramDot)
                                        .frame(width: s.pt(7), height: s.pt(7))
                                    Text("共 \(preview.totalCount) 詞（新增 \(preview.newCount) 詞，已存在 \(preview.existingCount) 詞）")
                                        .font(s.font(12.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.inkSecondary)
                                }
                            } else {
                                Text("貼上單字清單後將即時顯示解析結果")
                                    .font(s.font(12))
                                    .foregroundStyle(palette.inkMuted)
                            }
                            Spacer()
                        }
                    }
                }
                .padding(.horizontal, s.pt(22))
                .padding(.bottom, s.pt(14))
            }

            // Footer buttons (pinned outside ScrollView)
            HStack(spacing: s.pt(10)) {
                Spacer()
                Button("取消") {
                    onDismiss()
                }
                .buttonStyle(.plain)
                .font(s.font(13, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(8))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )

                Button {
                    if let result = appState.batchImportCramWords(rawText: rawWordList, tagName: tagInput) {
                        completedResult = result
                    }
                } label: {
                    Text(preview.totalCount > 0 ? "加入 \(preview.totalCount) 個詞條" : "確認加入")
                        .font(s.font(13, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, s.pt(16))
                        .padding(.vertical, s.pt(8))
                        .background(
                            preview.totalCount > 0 ? palette.accent : palette.accent.opacity(0.45),
                            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(preview.totalCount == 0)
            }
            .padding(.horizontal, s.pt(22))
            .padding(.top, s.pt(12))
            .padding(.bottom, s.pt(22))
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func completionSummaryView(_ result: BatchImportResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: s.pt(10)) {
                Image(systemName: "checkmark.circle.fill")
                    .font(s.icon(24, weight: .regular))
                    .foregroundStyle(palette.hlMasteredDot)
                VStack(alignment: .leading, spacing: s.pt(2)) {
                    Text("批次加入完成")
                        .font(s.font(18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    if let tag = result.tagName {
                        Text("已貼上詞條標籤 #\(tag)")
                            .font(s.font(13))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, s.pt(22))
            .padding(.top, s.pt(22))
            .padding(.bottom, s.pt(14))
            .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: s.pt(16)) {
                    HStack(spacing: s.pt(12)) {
                        summaryMetricCard(
                            title: "新增（考前暫存）",
                            value: "\(result.newEntries.count)",
                            dotColor: palette.hlCramDot
                        )
                        summaryMetricCard(
                            title: "既有詞條（補貼標籤）",
                            value: "\(result.existingTaggedEntries.count)",
                            dotColor: palette.accent
                        )
                    }

                    Text(
                        result.newEntries.isEmpty
                            ? "所有詞條皆已存在於單字庫中，僅補上標籤並保留原有熟悉度與排程。"
                            : (
                                result.tagName != nil
                                    ? "新加入的詞條預設為中性灰「考前暫存」，不會影響今日待複習數。你可以直接「快速預覽」逐詞查看釋義，或前往單字庫檢視。"
                                    : "新加入的無標籤考前暫存詞條已納入長期複習候選（每日至多帶入 2 題）。你可以直接「快速預覽」逐詞查看釋義，或前往單字庫檢視。"
                            )
                    )
                    .font(s.font(13))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, s.pt(22))
                .padding(.bottom, s.pt(14))
            }

            HStack(spacing: s.pt(10)) {
                Spacer()
                Button("前往單字庫") {
                    onOpenVocabWithTag(result.tagName)
                }
                .buttonStyle(.plain)
                .font(s.font(13, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, s.pt(14))
                .padding(.vertical, s.pt(8))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                if !result.newEntries.isEmpty {
                    Button("快速預覽（\(result.newEntries.count) 詞）") {
                        onStartQuickPreview(result)
                    }
                    .buttonStyle(.plain)
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(16))
                    .padding(.vertical, s.pt(8))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                }
            }
            .padding(.horizontal, s.pt(22))
            .padding(.top, s.pt(12))
            .padding(.bottom, s.pt(22))
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func summaryMetricCard(title: String, value: String, dotColor: Color) -> some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            HStack(spacing: s.pt(6)) {
                Circle()
                    .fill(dotColor)
                    .frame(width: s.pt(7.5), height: s.pt(7.5))
                Text(title)
                    .font(s.font(12, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
            }
            Text(value)
                .font(s.font(24, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(s.pt(14))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}
