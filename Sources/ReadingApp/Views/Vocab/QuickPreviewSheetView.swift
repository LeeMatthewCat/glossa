import SwiftUI
import ReadingCore

/// Card-by-card Quick Preview modal shown optionally after batch import (#51).
struct QuickPreviewSheetView: View {
    let appState: AppState
    let onFinish: (String?) -> Void
    let onStartTagCram: (String) -> Void

    @Environment(\.interfaceScale) private var uiScale

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(spacing: 0) {
            if let session = appState.quickPreviewSession,
               let card = session.currentItem {
                topBar(session: session)
                    .fixedSize(horizontal: false, vertical: true)

                ScrollView {
                    cardBody(card: card)
                        .padding(.horizontal, s.pt(24))
                        .padding(.vertical, s.pt(20))
                }

                bottomControls(session: session, card: card)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(palette.bgCanvas)
        .interfaceScaledSheet(
            baseWidth: 560,
            baseMinHeight: 500,
            baseIdealHeight: 500,
            baseMaxHeight: 500
        )
        .preferredColorScheme(palette.colorScheme)
    }

    private func topBar(session: QuickPreviewSession) -> some View {
        HStack(spacing: s.pt(10)) {
            Text("快速預覽")
                .font(s.font(16, weight: .bold))
                .foregroundStyle(palette.inkPrimary)

            if let tag = session.tagName, !tag.isEmpty {
                Text("#\(tag)")
                    .font(s.font(12, weight: .medium))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, s.pt(8))
                    .padding(.vertical, s.pt(3))
                    .background(palette.bgSurfaceSoft, in: Capsule())
                    .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
                    .glossaTextSelection(hitSlop: EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
            }

            Spacer()

            if !session.isSingleWordPreview {
                Text("\(session.currentIndex + 1) / \(session.items.count)")
                    .font(s.font(13, weight: .semibold))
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
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(14))
        .background(palette.bgSurfaceSoft)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderHairline).frame(height: 1)
        }
    }

    private func cardBody(card: QuickPreviewCardItem) -> some View {
        VStack(alignment: .leading, spacing: s.pt(16)) {
            // Word + Speaker + IPA
            VStack(alignment: .leading, spacing: s.pt(6)) {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    Text(card.displayForm)
                        .font(s.font(28, weight: .bold, design: .serif))
                        .foregroundStyle(palette.inkPrimary)
                        .glossaTextSelection(hitSlop: EdgeInsets(top: 8, leading: 10, bottom: 4, trailing: 5))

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
                        .font(s.font(14, design: .monospaced))
                        .foregroundStyle(palette.inkMuted)
                        .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 8, bottom: 6, trailing: 5))
                }
            }

            // Definitions
            if !card.definitions.isEmpty {
                VStack(alignment: .leading, spacing: s.pt(8)) {
                    ForEach(Array(card.definitions.prefix(4).enumerated()), id: \.offset) { _, def in
                        HStack(alignment: .top, spacing: s.pt(8)) {
                            if !def.pos.isEmpty {
                                Text(def.pos)
                                    .font(s.font(11.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, s.pt(6))
                                    .padding(.vertical, s.pt(2))
                                    .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: s.pt(4), style: .continuous))
                                    .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                            }
                            VStack(alignment: .leading, spacing: s.pt(2)) {
                                if !def.zh.isEmpty {
                                    Text(def.zh)
                                        .font(s.font(14.5, weight: .medium))
                                        .foregroundStyle(palette.inkPrimary)
                                        .glossaTextSelection()
                                }
                                if !def.en.isEmpty && (def.zh.isEmpty || appState.preferences.showEnglishDefinitions) {
                                    Text(def.en)
                                        .font(s.font(13))
                                        .foregroundStyle(palette.inkSecondary)
                                        .glossaTextSelection()
                                }
                            }
                        }
                    }
                }
                .padding(s.pt(14))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else if !card.zhBrief.isEmpty {
                Text(card.zhBrief)
                    .font(s.font(15, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .glossaTextSelection()
            } else {
                Text("離線詞典尚未收錄此詞條釋義，可在單字庫或閱讀時補查系統詞典。")
                    .font(s.font(13))
                    .foregroundStyle(palette.inkMuted)
                    .glossaTextSelection()
            }

            // First example sentence
            if let example = card.examples.first, !example.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: s.pt(6)) {
                    Text("例句")
                        .font(s.font(11.5, weight: .semibold))
                        .foregroundStyle(palette.inkMuted)

                    Text(
                        ExampleHighlightRenderer.englishAttributedString(
                            example.en,
                            lemma: card.lemma,
                            surfaceForms: [card.displayForm],
                            inflections: card.inflections.map(\.form),
                            resolveLemma: { word in appState.service.resolveLemma(for: word).lemma },
                            font: s.font(14),
                            highlightFont: s.font(14, weight: .semibold),
                            baseColor: palette.inkPrimary,
                            palette: palette
                        )
                    )
                    .glossaTextSelection()

                    if !example.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(
                            ExampleHighlightRenderer.chineseAttributedString(
                                example.zh,
                                definitions: card.definitions,
                                zhBrief: card.zhBrief,
                                mode: .highlighted,
                                font: s.font(13),
                                highlightFont: s.font(13, weight: .semibold),
                                baseColor: palette.inkSecondary,
                                palette: palette
                            )
                        )
                        .glossaTextSelection()
                    }
                }
                .padding(s.pt(14))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
    }

    private func bottomControls(session: QuickPreviewSession, card: QuickPreviewCardItem) -> some View {
        VStack(spacing: s.pt(12)) {
            if session.isSingleWordPreview && !card.isCollectedInVocab {
                HStack(spacing: s.pt(10)) {
                    Text("尚未收錄於單字庫")
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)

                    Spacer()

                    Button("關閉") {
                        let tag = session.tagName
                        appState.finishQuickPreview()
                        onFinish(tag)
                    }
                    .buttonStyle(.plain)
                    .font(s.font(13, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(7))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            .stroke(palette.borderStrong, lineWidth: 1)
                    )

                    Button {
                        _ = appState.collectQuickPreviewSingleWord()
                    } label: {
                        Label("加入單字庫", systemImage: "plus")
                            .font(s.font(13, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(16))
                            .padding(.vertical, s.pt(7))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                VStack(spacing: s.pt(6)) {
                    FourWayVocabStatusControl(
                        selection: card.stage,
                        palette: palette,
                        height: 36
                    ) { newStage in
                        appState.setQuickPreviewStage(newStage)
                    }

                    Text(stageFootnote(for: card.stage))
                        .font(s.font(11.5))
                        .foregroundStyle(palette.inkMuted)
                }

                HStack(spacing: s.pt(10)) {
                    if !session.isSingleWordPreview {
                        Button {
                            appState.quickPreviewPrevious()
                        } label: {
                            HStack(spacing: s.pt(4)) {
                                Image(systemName: "chevron.left")
                                    .font(s.icon(11, weight: .semibold))
                                Text("上一詞")
                                    .font(s.font(13, weight: .medium))
                            }
                            .foregroundStyle(session.canGoPrevious ? palette.inkPrimary : palette.inkMuted.opacity(0.5))
                            .padding(.horizontal, s.pt(12))
                            .padding(.vertical, s.pt(7))
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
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
                            HStack(spacing: s.pt(4)) {
                                Text("下一詞")
                                    .font(s.font(13, weight: .semibold))
                                Image(systemName: "chevron.right")
                                    .font(s.icon(11, weight: .semibold))
                            }
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(16))
                            .padding(.vertical, s.pt(7))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button("完成") {
                            let tag = session.tagName
                            appState.finishQuickPreview()
                            onFinish(tag)
                        }
                        .buttonStyle(.plain)
                        .font(s.font(13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, s.pt(14))
                        .padding(.vertical, s.pt(7))
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )

                        if let tag = session.tagName, !tag.isEmpty {
                            Button("開始刷題") {
                                appState.finishQuickPreview()
                                onStartTagCram(tag)
                            }
                            .buttonStyle(.plain)
                            .font(s.font(13, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(16))
                            .padding(.vertical, s.pt(7))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, s.pt(22))
        .padding(.vertical, s.pt(14))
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
