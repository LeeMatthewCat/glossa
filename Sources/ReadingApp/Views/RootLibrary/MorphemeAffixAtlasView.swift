import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#prefixAtlasPage
// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#suffixAtlasPage

struct MorphemeAffixAtlasView: View {
    @Bindable var appState: AppState
    let kind: WordAffixKind

    private var palette: ThemePalette { appState.palette }
    private var snapshot: MorphemeAffixAtlasSnapshot {
        kind == .prefix ? appState.prefixAtlasSnapshot : appState.suffixAtlasSnapshot
    }
    private var accentColor: Color {
        kind == .prefix ? palette.affixInk : palette.variantInk
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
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
                    VStack(spacing: 8) {
                        Image(systemName: "character.book.closed")
                            .font(.system(size: 26, weight: .ultraLight))
                            .foregroundStyle(palette.inkMuted.opacity(0.7))
                        Text(snapshot.totalActiveCount == 0
                             ? "離線詞典尚未載入\(kind.labelZh)資料"
                             : "沒有符合篩選條件的\(kind.labelZh)")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
                    .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    )
                } else {
                    ForEach(snapshot.groups) { group in
                        categoryGroupSection(group)
                    }
                }
            }
            .frame(maxWidth: 1136, alignment: .leading)
            .padding(.horizontal, 44)
            .padding(.vertical, 28)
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
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(group.displayTitle)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Text("\(group.items.count) \(unitLabel) · 已掌握 \(group.masteredCount)")
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5),
                spacing: 12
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

        return Button {
            appState.openAffixDetail(
                affixId: item.affixId,
                returnOrigin: kind == .prefix ? .prefixAtlas : .suffixAtlas
            )
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text(item.compactTileTitle)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                }

                Spacer(minLength: 6)

                Text("\(item.coreMeaningZh)（\(item.totalWordCount) 字）")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96, alignment: .leading)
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
}
