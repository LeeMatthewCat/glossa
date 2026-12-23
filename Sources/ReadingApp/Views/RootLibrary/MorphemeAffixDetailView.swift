import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#rootDetailPage
// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#affixDetailPage

/// Reusable 3-segment Morpheme Familiarity control (`不會 / 不熟 / 已掌握`)
/// writing directly to independent `morpheme_fsrs_states`.
struct MorphemeFamiliaritySegmentedControl: View {
    let selected: Familiarity?
    let palette: ThemePalette
    let onSelect: (Familiarity) -> Void

    private static let tiers: [(Familiarity, String)] = [
        (.unknown, "不會"),
        (.learning, "不熟"),
        (.mastered, "已掌握")
    ]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.tiers, id: \.0) { tier, title in
                let isSelected = (selected == tier)
                Button {
                    onSelect(tier)
                } label: {
                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .bold : .regular))
                        .foregroundStyle(isSelected ? activeInk(for: tier) : palette.inkSecondary)
                        .frame(width: 68, height: 26)
                        .background(
                            isSelected ? activeBackground(for: tier) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
        .padding(3)
        .frame(width: 214, height: 32)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func activeBackground(for tier: Familiarity) -> Color {
        switch tier {
        case .unknown: return palette.hlUnknownBg
        case .learning: return palette.hlLearningBg
        case .mastered: return palette.hlMasteredBg
        }
    }

    private func activeInk(for tier: Familiarity) -> Color {
        switch tier {
        case .unknown: return palette.hlUnknownInk
        case .learning: return palette.hlLearningInk
        case .mastered: return palette.hlMasteredInk
        }
    }
}

/// Full-width Affix Study Page (`#affixDetailPage`, Phase 6-3.3, #146):
/// top return bar + FSRS summary, hero with assimilated variants & 3-tier morpheme familiarity,
/// multi-meaning cards, user's saved words, and high-frequency representative words with one-click `+` collect.
struct MorphemeAffixDetailView: View {
    @Bindable var appState: AppState
    let detail: MorphemeAffixDetailSnapshot

    private var palette: ThemePalette { appState.palette }
    private var accentColor: Color {
        detail.affix.kind == .prefix ? palette.affixInk : palette.variantInk
    }

    var body: some View {
        VStack(spacing: 0) {
            returnBar

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    heroHeader

                    if !detail.meaningCards.isEmpty {
                        meaningCardsBlock
                    }

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(height: 1)

                    savedWordsSection

                    highFrequencyWordsSection
                }
                .frame(maxWidth: 880, alignment: .leading)
                .padding(.horizontal, 40)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
        .background(palette.bgCanvas)
    }

    // MARK: - Top Return Bar

    private var returnBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                appState.returnFromMorphemeDetail()
            } label: {
                Text(appState.morphemeDetailBackButtonLabel(for: MorphemeKind(affixKind: detail.affix.kind)))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .padding(.leading, appState.sidebarCollapsed ? 28 : 0)
            }
            .buttonStyle(.plain)
            .pointingHandHover()

            Spacer()

            Text(fsrsStatusLabel)
                .font(.system(size: 12))
                .foregroundStyle(palette.inkMuted)
        }
        .padding(.horizontal, 32)
        .frame(height: 44)
        .background(palette.bgSurfaceSoft)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    private var fsrsStatusLabel: String {
        if let state = detail.fsrsState {
            return "詞素 FSRS：已排程 · \(state.scheduleSummaryZh())"
        }
        return "詞素 FSRS：尚未標記"
    }

    // MARK: - Hero Header

    private var heroHeader: some View {
        let metaParts: [String] = {
            var parts = [detail.affix.kind.labelZh]
            let origin = detail.affix.originDisplayZh
            if !origin.isEmpty { parts.append(origin) }
            if !detail.affix.categoriesZh.isEmpty {
                parts.append(detail.affix.categoriesZh.joined(separator: "、"))
            }
            return parts
        }()

        return HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(detail.displayForm)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(accentColor)

                    Text(metaParts.joined(separator: " · "))
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                }

                if detail.affix.hasMultipleSurfaceForms {
                    Text("拼法同化變體：\(detail.affix.surfaceFormsDisplayText)")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if detail.meaningCards.count > 1,
                   !detail.affix.explanationZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(detail.affix.explanationZh)
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 16)

            VStack(alignment: .trailing, spacing: 6) {
                Text("詞素熟悉度")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)

                MorphemeFamiliaritySegmentedControl(
                    selected: detail.familiarity,
                    palette: palette
                ) { tier in
                    appState.setMorphemeFamiliarity(
                        kind: MorphemeKind(affixKind: detail.affix.kind),
                        morphemeId: detail.affix.affixId,
                        familiarity: tier
                    )
                }
            }
            .fixedSize()
        }
    }

    // MARK: - Multi-Meaning Cards

    private var meaningCardsBlock: some View {
        let columnsCount = detail.meaningCards.count >= 2 ? 2 : 1
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columnsCount),
            spacing: 16
        ) {
            ForEach(detail.meaningCards) { card in
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.title)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !card.detail.isEmpty {
                        Text(card.detail)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkSecondary)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Saved Words Section

    private var savedWordsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("你的單字庫（\(detail.savedWords.count)）")
                .font(.system(size: 15, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(palette.inkPrimary)

            if detail.savedWords.isEmpty {
                Text("單字庫中尚未收錄含「\(detail.displayForm)」的詞條，可從下方高頻代表字點選 + 直接加入。")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                    spacing: 12
                ) {
                    ForEach(detail.savedWords) { word in
                        savedWordCard(word)
                    }
                }
            }
        }
    }

    private func savedWordCard(_ word: MorphemeAffixDetailWordItem) -> some View {
        let dotColor: Color = {
            guard let entry = word.vocabEntry else { return palette.borderStrong }
            return palette.vocabStatusDotColor(entryKind: entry.entryKind, familiarity: entry.familiarity)
        }()
        let breakdownHint = Self.compactBreakdownLabel(word.breakdown)
        let posAndZh = [word.primaryPos, word.zhBrief].filter { !$0.isEmpty }.joined(separator: " ")
        let subtitle = breakdownHint.isEmpty ? posAndZh : "\(posAndZh)（\(breakdownHint)）"

        return Button {
            appState.jumpFromAffixDetailToVocabDetail(lemma: word.lemma)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Text(word.displayForm)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                }

                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - High-Frequency Representative Words

    private var highFrequencyWordsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("高頻代表字")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                Text("點擊 + 直接加入單字庫（出處記為「詞素庫 · \(detail.displayForm)」）")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
            }

            if detail.highFrequencyWords.isEmpty {
                Text("此詞綴的高頻代表字皆已收錄於你的單字庫。")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
            } else {
                VStack(spacing: 8) {
                    ForEach(detail.highFrequencyWords) { word in
                        highFrequencyWordRow(word)
                    }
                }
            }
        }
    }

    private func highFrequencyWordRow(_ word: MorphemeAffixDetailWordItem) -> some View {
        let formula = Self.detailedBreakdownLabel(word.breakdown)
        let posAndZh = [word.primaryPos, word.zhBrief].filter { !$0.isEmpty }.joined(separator: " ")

        return HStack(alignment: .center, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(word.lemma)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .fixedSize()

                if !formula.isEmpty {
                    Text(formula)
                        .font(.system(size: 12.5))
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                }

                if !posAndZh.isEmpty {
                    Text(posAndZh)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                _ = appState.collectWordFromAffixDetail(
                    lemma: word.lemma,
                    affixId: detail.affix.affixId
                )
            } label: {
                Text("+")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: 28, height: 28)
                    .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .pointingHandHover()
            .help("收錄「\(word.lemma)」進單字庫（出處：詞素庫 · \(detail.displayForm)）")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    static func compactBreakdownLabel(_ breakdown: WordRootBreakdown?) -> String {
        guard let breakdown, !breakdown.segments.isEmpty else { return "" }
        return breakdown.segments.map { seg in
            let gloss = seg.meaningZh.split(separator: "、").first.map(String.init) ?? seg.meaningZh
            return gloss.isEmpty ? seg.surface : "\(seg.surface) \(gloss)"
        }.joined(separator: " + ")
    }

    static func detailedBreakdownLabel(_ breakdown: WordRootBreakdown?) -> String {
        guard let breakdown, !breakdown.segments.isEmpty else { return "" }
        return breakdown.segments.map { seg in
            let gloss = seg.meaningZh.split(separator: "、").first.map(String.init) ?? seg.meaningZh
            return gloss.isEmpty ? seg.surface : "\(seg.surface) (\(gloss))"
        }.joined(separator: " + ")
    }
}
