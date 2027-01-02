import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#prefixAtlasPage
// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#suffixAtlasPage

struct MorphemeAffixAtlasView: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale
    let kind: WordAffixKind

    private var palette: ThemePalette { appState.palette }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }
    private var snapshot: MorphemeAffixAtlasSnapshot {
        kind == .prefix ? appState.prefixAtlasSnapshot : appState.suffixAtlasSnapshot
    }
    private var accentColor: Color {
        kind == .prefix ? palette.affixInk : palette.variantInk
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: s.pt(22)) {
                MorphemeAtlasTopBar(
                    appState: appState,
                    activeTab: MorphemeKind(affixKind: kind),
                    searchPlaceholder: kind == .prefix ? "篩選前綴或語意..." : "篩選後綴、詞性或功能...",
                    searchText: Binding(
                        get: {
                            kind == .prefix ? appState.prefixAtlasSearch : appState.suffixAtlasSearch
                        },
                        set: { newValue in
                            appState.setAffixAtlasSearch(newValue, kind: kind)
                        }
                    ),
                    quizButtonTitle: quizButtonTitle,
                    onLaunchQuiz: {
                        let hasDue = snapshot.dueCount > 0
                        appState.requestMorphemeQuiz(isDueReview: hasDue, scopeKind: MorphemeKind(affixKind: kind))
                    }
                )

                if snapshot.groups.isEmpty {
                    VStack(spacing: s.pt(8)) {
                        Image(systemName: "character.book.closed")
                            .font(s.icon(26, weight: .ultraLight))
                            .foregroundStyle(palette.inkMuted.opacity(0.7))
                        Text(snapshot.totalActiveCount == 0
                             ? "離線詞典尚未載入\(kind.labelZh)資料"
                             : "沒有符合篩選條件的\(kind.labelZh)")
                            .font(s.font(13))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, s.pt(56))
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                } else {
                    ForEach(snapshot.groups) { group in
                        categoryGroupSection(group)
                    }
                }
            }
            .frame(maxWidth: s.pt(1136), alignment: .leading)
            .padding(.horizontal, s.pt(44))
            .padding(.vertical, s.pt(28))
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(palette.bgCanvas)
    }

    private var quizButtonTitle: String {
        let label = kind == .prefix ? "測驗前綴" : "測驗後綴"
        return snapshot.dueCount > 0 ? "\(label)（\(snapshot.dueCount)）" : label
    }

    private func categoryGroupSection(_ group: MorphemeAffixCategoryGroup) -> some View {
        let unitLabel = kind == .prefix ? "個前綴" : "個活躍後綴"
        return VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
                Text(group.displayTitle)
                    .font(s.font(16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Text("\(group.items.count) \(unitLabel) · 已掌握 \(group.masteredCount)")
                    .font(s.font(12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: s.pt(180)), spacing: s.pt(12))],
                spacing: s.pt(12)
            ) {
                ForEach(group.items) { item in
                    affixTile(item)
                }
            }
        }
    }

    private func affixTile(_ item: MorphemeAffixLibraryItem) -> some View {
        let dotColor: Color = {
            switch item.familiarity {
            case .mastered: return palette.hlMasteredDot
            case .learning: return palette.hlLearningDot
            case .unknown: return palette.hlUnknownDot
            case nil: return palette.borderStrong
            }
        }()

        let variantsText = item.surfaceForms.isEmpty ? item.compactTileTitle : item.surfaceForms.joined(separator: " / ")
        let helpText = "\(variantsText)\n\(item.coreMeaningZh)\(MorphemeMeaningWithCountView.formattedCountText(item.totalWordCount))"

        return Button {
            appState.openAffixDetail(
                affixId: item.affixId,
                returnOrigin: kind == .prefix ? .prefixAtlas : .suffixAtlas
            )
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: s.pt(6)) {
                    Text(item.compactTileTitle)
                        .font(s.font(15, weight: .bold))
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: s.pt(4))
                    Circle()
                        .fill(dotColor)
                        .frame(width: s.pt(7), height: s.pt(7))
                        .fixedSize()
                        .layoutPriority(1)
                }

                Spacer(minLength: s.pt(6))

                MorphemeMeaningWithCountView(
                    meaningZh: item.coreMeaningZh,
                    totalWordCount: item.totalWordCount,
                    palette: palette
                )
            }
            .padding(.horizontal, s.pt(14))
            .padding(.vertical, s.pt(12))
            .frame(maxWidth: .infinity, minHeight: s.pt(96), maxHeight: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(10), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(10), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
        .help(helpText)
    }
}
