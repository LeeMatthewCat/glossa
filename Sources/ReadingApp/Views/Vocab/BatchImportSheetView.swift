import SwiftUI
import ReadingCore

/// Modal sheet for batch-importing exam vocabulary lists into cram staging (#50, #51).
struct BatchImportSheetView: View {
    let appState: AppState
    let onOpenVocabWithTag: (String?) -> Void
    let onStartQuickPreview: (BatchImportResult) -> Void
    let onDismiss: () -> Void

    @State private var tagInput: String = ""
    @State private var rawWordList: String = ""
    @State private var preview: BatchImportPreview = .init()
    @State private var completedResult: BatchImportResult? = nil

    private var palette: ThemePalette { appState.palette }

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
        .frame(width: 540)
        .background(palette.bgCanvas)
        .interfaceZoomedSheet(appState.preferences.interfaceZoom)
        .preferredColorScheme(palette.colorScheme)
        .onChange(of: rawWordList) { _, newValue in
            preview = (try? appState.service.previewBatchImport(rawText: newValue)) ?? .init()
        }
    }

    private var inputFormView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("批次加入單字")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    Text(
                        normalizedTagInput.isEmpty
                            ? "建議輸入共用標籤以啟用考前暫存與標籤刷題；未貼標籤的暫存詞將直接納入長期複習候選（每日至多 2 題）。"
                            : "新單字將先進入中性灰「考前暫存」，不會灌爆今日複習清單；單字庫既有的字只補貼標籤。"
                    )
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)
                }
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                        .frame(width: 28, height: 28)
                        .background(palette.bgHover, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }

            // Shared Tag input + suggestions
            VStack(alignment: .leading, spacing: 7) {
                Text("共用詞條標籤（選填）")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)

                HStack(spacing: 6) {
                    Text("#")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)
                    TextField("例如：第一課、期中考", text: $tagInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                if !suggestedTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(suggestedTags.prefix(8)) { tag in
                                Button {
                                    tagInput = tag.name
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("#\(tag.name)")
                                            .font(.system(size: 11.5, weight: .medium))
                                        Text("\(tag.entryCount)")
                                            .font(.system(size: 10.5))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.inkMuted)
                                    }
                                    .foregroundStyle(palette.inkSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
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
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("單字清單")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Text("支援換行、逗號、分號，自動清理編號與重複項")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                }

                ZStack(alignment: .topLeading) {
                    if rawWordList.isEmpty {
                        Text("1. resilience\n2. pragmatic\n3. give up, ubiquitous")
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(palette.inkMuted.opacity(0.6))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $rawWordList)
                        .font(.system(size: 13.5, design: .monospaced))
                        .foregroundStyle(palette.inkPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
                .frame(height: 184)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                // Live preview strip
                HStack(spacing: 10) {
                    if preview.totalCount > 0 {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(palette.hlCramDot)
                                .frame(width: 7, height: 7)
                            Text("共 \(preview.totalCount) 詞（新增 \(preview.newCount) 詞，已存在 \(preview.existingCount) 詞）")
                                .font(.system(size: 12.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.inkSecondary)
                        }
                    } else {
                        Text("貼上單字清單後將即時顯示解析結果")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.inkMuted)
                    }
                    Spacer()
                }
            }

            // Footer buttons
            HStack(spacing: 10) {
                Spacer()
                Button("取消") {
                    onDismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )

                Button {
                    if let result = appState.batchImportCramWords(rawText: rawWordList, tagName: tagInput) {
                        completedResult = result
                    }
                } label: {
                    Text(preview.totalCount > 0 ? "加入 \(preview.totalCount) 個詞條" : "確認加入")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            preview.totalCount > 0 ? palette.accent : palette.accent.opacity(0.45),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(preview.totalCount == 0)
            }
            .padding(.top, 4)
        }
        .padding(22)
    }

    private func completionSummaryView(_ result: BatchImportResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(palette.hlMasteredDot)
                VStack(alignment: .leading, spacing: 2) {
                    Text("批次加入完成")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                    if let tag = result.tagName {
                        Text("已貼上詞條標籤 #\(tag)")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }
                Spacer()
            }

            HStack(spacing: 12) {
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
            .font(.system(size: 13))
            .foregroundStyle(palette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Spacer()
                Button("前往單字庫") {
                    onOpenVocabWithTag(result.tagName)
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )

                if !result.newEntries.isEmpty {
                    Button("快速預覽（\(result.newEntries.count) 詞）") {
                        onStartQuickPreview(result)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
    }

    private func summaryMetricCard(title: String, value: String, dotColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7.5, height: 7.5)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.inkMuted)
            }
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }
}
