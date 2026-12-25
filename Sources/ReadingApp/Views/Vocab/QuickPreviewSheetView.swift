import SwiftUI
import ReadingCore

/// Card-by-card Quick Preview modal shown optionally after batch import (#51).
struct QuickPreviewSheetView: View {
    let appState: AppState
    let onFinish: (String?) -> Void
    let onStartTagCram: (String) -> Void

    private var palette: ThemePalette { appState.palette }

    var body: some View {
        VStack(spacing: 0) {
            if let session = appState.quickPreviewSession,
               let card = session.currentItem {
                topBar(session: session)

                ScrollView {
                    cardBody(card: card)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 20)
                }

                bottomControls(session: session, card: card)
            }
        }
        .frame(width: 560, height: 500)
        .background(palette.bgCanvas)
        .interfaceZoomedSheet(appState.preferences.interfaceZoom)
        .preferredColorScheme(palette.colorScheme)
    }

    private func topBar(session: QuickPreviewSession) -> some View {
        HStack(spacing: 10) {
            Text("快速預覽")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(palette.inkPrimary)

            if let tag = session.tagName, !tag.isEmpty {
                Text("#\(tag)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.bgSurfaceSoft, in: Capsule())
                    .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
            }

            Spacer()

            if !session.isSingleWordPreview {
                Text("\(session.currentIndex + 1) / \(session.items.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSecondary)
            }

            CloseIconButton(palette: palette) {
                let tag = session.tagName
                appState.finishQuickPreview()
                onFinish(tag)
            }
            .help("關閉快速預覽")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(palette.bgSurfaceSoft)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderHairline).frame(height: 1)
        }
    }

    private func cardBody(card: QuickPreviewCardItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Word + Speaker + IPA
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    Text(card.displayForm)
                        .font(.system(size: 28, weight: .bold, design: .serif))
                        .foregroundStyle(palette.inkPrimary)
                        .textSelection(.enabled)

                    SpeakerToggleButton(
                        isActive: appState.isSpeaking && appState.speakingText == card.displayForm,
                        palette: palette,
                        iconSize: 14,
                        buttonSize: 30,
                        helpText: "朗讀單字發音"
                    ) {
                        appState.toggleSpeak(card.displayForm)
                    }
                }

                if !card.ipa.isEmpty {
                    Text(card.ipa)
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundStyle(palette.inkMuted)
                }
            }

            // Definitions
            if !card.definitions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(card.definitions.prefix(4).enumerated()), id: \.offset) { _, def in
                        HStack(alignment: .top, spacing: 8) {
                            if !def.pos.isEmpty {
                                Text(def.pos)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                if !def.zh.isEmpty {
                                    Text(def.zh)
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)
                                }
                                if !def.en.isEmpty && (def.zh.isEmpty || appState.preferences.showEnglishDefinitions) {
                                    Text(def.en)
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.inkSecondary)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else if !card.zhBrief.isEmpty {
                Text(card.zhBrief)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
            } else {
                Text("離線詞典尚未收錄此詞條釋義，可在單字庫或閱讀時補查系統詞典。")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
            }

            // First example sentence
            if let example = card.examples.first, !example.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("例句")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)

                    Text(
                        ExampleHighlightRenderer.englishAttributedString(
                            example.en,
                            lemma: card.lemma,
                            surfaceForms: [card.displayForm],
                            inflections: card.inflections.map(\.form),
                            resolveLemma: { word in appState.service.resolveLemma(for: word).lemma },
                            font: .system(size: 14),
                            highlightFont: .system(size: 14, weight: .semibold),
                            baseColor: palette.inkPrimary,
                            palette: palette
                        )
                    )

                    if !example.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(
                            ExampleHighlightRenderer.chineseAttributedString(
                                example.zh,
                                definitions: card.definitions,
                                zhBrief: card.zhBrief,
                                mode: .highlighted,
                                font: .system(size: 13),
                                highlightFont: .system(size: 13, weight: .semibold),
                                baseColor: palette.inkSecondary,
                                palette: palette
                            )
                        )
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
    }

    private func bottomControls(session: QuickPreviewSession, card: QuickPreviewCardItem) -> some View {
        VStack(spacing: 12) {
            if session.isSingleWordPreview && !card.isCollectedInVocab {
                HStack(spacing: 10) {
                    Text("尚未收錄於單字庫")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.inkMuted)

                    Spacer()

                    Button("關閉") {
                        let tag = session.tagName
                        appState.finishQuickPreview()
                        onFinish(tag)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )

                    Button {
                        _ = appState.collectQuickPreviewSingleWord()
                    } label: {
                        Label("加入單字庫", systemImage: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                VStack(spacing: 6) {
                    FourWayVocabStatusControl(
                        selection: card.stage,
                        palette: palette,
                        height: 36
                    ) { newStage in
                        appState.setQuickPreviewStage(newStage)
                    }

                    Text(stageFootnote(for: card.stage))
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkMuted)
                }

                HStack(spacing: 10) {
                    if !session.isSingleWordPreview {
                        Button {
                            appState.quickPreviewPrevious()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("上一詞")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(session.canGoPrevious ? palette.inkPrimary : palette.inkMuted.opacity(0.5))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!session.canGoPrevious)
                    }

                    Spacer()

                    if session.canGoNext {
                        Button {
                            appState.quickPreviewNext()
                        } label: {
                            HStack(spacing: 4) {
                                Text("下一詞")
                                    .font(.system(size: 13, weight: .semibold))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button("完成") {
                            let tag = session.tagName
                            appState.finishQuickPreview()
                            onFinish(tag)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )

                        if let tag = session.tagName, !tag.isEmpty {
                            Button("開始刷題") {
                                appState.finishQuickPreview()
                                onStartTagCram(tag)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(palette.bgSurfaceSoft)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.borderHairline).frame(height: 1)
        }
    }

    private func stageFootnote(for stage: VocabStatusStage) -> String {
        switch stage {
        case .cramStaged:
            return "維持考前暫存（中性灰），不寫入 FSRS，考前可用標籤刷題練習"
        case .unknown:
            return "已轉正為主動單字「不會」，排於明天（+1 天）複習，不影響今日紅點"
        case .learning:
            return "已轉正為主動單字「不熟」，依 FSRS 排入 1～3 天後複習"
        case .mastered:
            return "已轉正為主動單字「已掌握」，依 FSRS 排入約 30 天後複習"
        }
    }
}
