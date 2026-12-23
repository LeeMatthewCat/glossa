import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#morphemeHubHome

struct MorphemeHubHomeView: View {
    @Bindable var appState: AppState

    private var palette: ThemePalette { appState.palette }
    private var hub: MorphemeHubSnapshot { appState.morphemeHubSnapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                topHeader

                if !appState.morphemeGlobalSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    globalSearchResultsSection
                } else {
                    pillarCardsRow
                    morphemeQuizStrip
                    continueLearningSection
                }
            }
            .frame(maxWidth: 1128, alignment: .leading)
            .padding(.horizontal, 48)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(palette.bgCanvas)
    }

    // MARK: - Top Header & Global Search

    private var topHeader: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("詞素庫")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.leading, appState.sidebarCollapsed ? 32 : 0)

                Text("依字根、前綴與後綴建立構詞直覺，點選任一分類進入瀏覽。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.leading, appState.sidebarCollapsed ? 32 : 0)
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)

                TextField(
                    "搜尋任意字根、詞綴、語意或單字...",
                    text: Binding(
                        get: { appState.morphemeGlobalSearch },
                        set: { appState.setMorphemeGlobalSearch($0) }
                    )
                )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(palette.inkPrimary)

                if !appState.morphemeGlobalSearch.isEmpty {
                    Button {
                        appState.setMorphemeGlobalSearch("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(width: 340, height: 38)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    // MARK: - 3 Pillar Cards

    private var pillarCardsRow: some View {
        HStack(alignment: .top, spacing: 18) {
            pillarCard(
                title: "字根",
                titleColor: palette.rootInk,
                countText: "\(hub.rootPillar.totalCount.formatted()) 個變體 →",
                description: "掌握核心詞義家族與同源變體，搭配滿版大字卡與單字測驗深度記憶。",
                progress: hub.rootPillar.progressFraction,
                barColor: palette.rootInk,
                statsText: "詞素已掌握 \(hub.rootPillar.masteredCount) · 字根測驗已解鎖 \(hub.rootPillar.rootUnlockedCount) · 常用字瀏覽中 \(hub.rootPillar.rootInProgressCount)"
            ) {
                appState.openRootAtlas()
            }

            pillarCard(
                title: "前綴",
                titleColor: palette.affixInk,
                countText: "\(hub.prefixPillar.totalCount.formatted()) 個活躍前綴 →",
                description: "聚焦方向、否定、程度與時間語意，一次看懂同化變體（in-/im-/il-/ir-）。",
                progress: hub.prefixPillar.progressFraction,
                barColor: palette.affixInk,
                statsText: "已掌握 \(hub.prefixPillar.masteredCount) / \(hub.prefixPillar.totalCount) · 不熟 \(hub.prefixPillar.learningCount) · 不會 \(hub.prefixPillar.unknownCount)"
            ) {
                appState.openAffixAtlas(.prefix)
            }

            pillarCard(
                title: "後綴",
                titleColor: palette.variantInk,
                countText: "\(hub.suffixPillar.totalCount.formatted()) 個活躍後綴 →",
                description: "依名詞、形容詞、動詞與副詞分門別類，快速建立看後綴判詞性的能力。",
                progress: hub.suffixPillar.progressFraction,
                barColor: palette.variantInk,
                statsText: "已掌握 \(hub.suffixPillar.masteredCount) / \(hub.suffixPillar.totalCount) · 不熟 \(hub.suffixPillar.learningCount) · 不會 \(hub.suffixPillar.unknownCount)"
            ) {
                appState.openAffixAtlas(.suffix)
            }
        }
    }

    private func pillarCard(
        title: String,
        titleColor: Color,
        countText: String,
        description: String,
        progress: Double,
        barColor: Color,
        statsText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(titleColor)
                    Spacer(minLength: 8)
                    Text(countText)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }

                Text(description)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 12)

                Spacer(minLength: 16)

                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.bgSurfaceSoft)
                                .frame(height: 5)
                            Capsule()
                                .fill(barColor)
                                .frame(width: max(progress > 0 ? 8 : 0, geo.size.width * progress), height: 5)
                        }
                    }
                    .frame(height: 5)

                    Text(statsText)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: 204, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Morpheme Quiz Strip

    private var morphemeQuizStrip: some View {
        let dueCount = hub.totalDueMorphemeCount
        let activeSession = appState.morphemeQuizHomeSummary.activeSession
        let heading: String = {
            if let session = activeSession {
                return "詞素測驗 · 有未完成進度（剩餘 \(session.remainingCount) / \(session.totalCount) 題）"
            }
            return dueCount > 0
                ? "詞素測驗 · 今日有 \(dueCount) 個詞素待複習"
                : "詞素測驗 · 隨時抽考高頻詞素"
        }()

        return HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(heading)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                if let session = activeSession {
                    Text("已作答 \(session.answeredCount) 題皆已寫入詞素 FSRS · 保留至 \(session.expiryClockHHmm())\(session.isMidnightGrace() ? "（跨午夜 +1 小時保護）" : "")")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.hlLearningInk)
                } else {
                    Text("四選一選擇題，採獨立詞素 FSRS 排程（不影響每日單字測驗）。")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkSecondary)
                }
            }

            Spacer(minLength: 12)

            HStack(spacing: 10) {
                if activeSession != nil {
                    Button {
                        _ = appState.resumeMorphemeQuiz(launchedFromMorphemeLibrary: true)
                    } label: {
                        Text("繼續未完成測驗 →")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .pointingHandHover()
                }

                Button {
                    appState.requestMorphemeQuiz(isDueReview: false, scopeKind: nil)
                } label: {
                    Text("抽考高頻新詞素（10 題）")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 9)
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandHover()

                Button {
                    appState.requestMorphemeQuiz(isDueReview: true, scopeKind: nil)
                } label: {
                    Text(dueCount > 0 ? "開始到期複習（\(dueCount)）" : "目前無到期詞素")
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(dueCount > 0 ? palette.accentInk : palette.inkMuted)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(
                            dueCount > 0 ? palette.accent : palette.bgSurface,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay {
                            if dueCount == 0 {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(palette.borderHairline, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .disabled(dueCount == 0)
                .pointingHandHover()
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Continue Learning Section

    private var continueLearningSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("繼續學習")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("最近瀏覽與進行中的詞素")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if hub.continueItems.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.inkMuted)
                    Text("點選上方「字根」「前綴」或「後綴」開始探索，最近學習的詞素會自動出現在這裡。")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.inkMuted)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4),
                    spacing: 14
                ) {
                    ForEach(hub.continueItems) { item in
                        continueCard(item)
                    }
                }
            }
        }
    }

    private func continueCard(_ item: MorphemeContinueItem) -> some View {
        let titleColor: Color = {
            switch item.kind {
            case .root: return palette.rootInk
            case .prefix: return palette.affixInk
            case .suffix: return palette.variantInk
            }
        }()
        let statusColor: Color = {
            switch item.statusTone {
            case .mastered: return palette.hlMasteredInk
            case .learning: return palette.hlLearningInk
            case .unknown: return palette.hlUnknownInk
            case .neutral: return palette.inkMuted
            }
        }()

        return Button {
            appState.openMorphemeDetail(kind: item.kind, morphemeId: item.morphemeId, returnOrigin: .hub)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.displayTitle)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(item.kind.labelZh)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                }

                Text(item.coreMeaningZh)
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 10)

                Spacer(minLength: 10)

                Text(item.statusSubtitle)
                    .font(.system(size: 12, weight: item.kind == .root ? .bold : .regular))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Global Search Results

    private var globalSearchResultsSection: some View {
        let results = appState.morphemeGlobalSearchSnapshot
        return VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("搜尋結果：「\(results.query)」")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("共 \(results.totalCount) 個符合的詞素")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if results.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(palette.inkMuted)
                    Text("找不到符合「\(results.query)」的字根、前綴或後綴")
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                if !results.roots.isEmpty {
                    searchGroupSection(title: "字根", hits: results.roots, accentColor: palette.rootInk)
                }
                if !results.prefixes.isEmpty {
                    searchGroupSection(title: "前綴", hits: results.prefixes, accentColor: palette.affixInk)
                }
                if !results.suffixes.isEmpty {
                    searchGroupSection(title: "後綴", hits: results.suffixes, accentColor: palette.variantInk)
                }
            }
        }
    }

    private func searchGroupSection(title: String, hits: [MorphemeSearchHit], accentColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Text("\(hits.count) 筆")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5),
                spacing: 12
            ) {
                ForEach(hits) { hit in
                    Button {
                        appState.openMorphemeDetail(kind: hit.kind, morphemeId: hit.morphemeId, returnOrigin: .hub)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .center, spacing: 6) {
                                Text(hit.displayTitle)
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(accentColor)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Circle()
                                    .fill(morphemeFamiliarityDotColor(hit.familiarity))
                                    .frame(width: 7, height: 7)
                            }

                            Spacer(minLength: 6)

                            Text("\(hit.coreMeaningZh)（\(hit.totalWordCount) 字）")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            if let example = hit.matchedExampleLemma {
                                Text("例字：\(example)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.inkMuted)
                                    .lineLimit(1)
                                    .padding(.top, 3)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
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
        }
    }

    private func morphemeFamiliarityDotColor(_ familiarity: Familiarity?) -> Color {
        switch familiarity {
        case .mastered: return palette.hlMasteredDot
        case .learning: return palette.hlLearningDot
        case .unknown: return palette.hlUnknownDot
        case nil: return palette.borderStrong
        }
    }
}
