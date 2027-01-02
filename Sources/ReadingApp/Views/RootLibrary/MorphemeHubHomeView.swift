import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#morphemeHubHome

struct MorphemeHubHomeView: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale

    private var palette: ThemePalette { appState.palette }
    private var hub: MorphemeHubSnapshot { appState.morphemeHubSnapshot }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: s.pt(28)) {
                topHeader

                if !appState.morphemeGlobalSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    globalSearchResultsSection
                } else {
                    pillarCardsRow
                    morphemeQuizStrip
                    continueLearningSection
                }
            }
            .frame(maxWidth: s.pt(1128), alignment: .leading)
            .padding(.horizontal, s.pt(48))
            .padding(.vertical, s.pt(32))
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(palette.bgCanvas)
    }

    // MARK: - Top Header & Global Search

    private var topHeader: some View {
        HStack(alignment: .center, spacing: s.pt(20)) {
            VStack(alignment: .leading, spacing: s.pt(4)) {
                HStack(alignment: .center, spacing: s.pt(10)) {
                    SidebarToggleButton(appState: appState)

                    Text("詞素庫")
                        .font(s.font(28, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .glossaTextSelection()
                }

                Text("依字根、前綴與後綴建立構詞直覺，點選任一分類進入瀏覽。")
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .glossaTextSelection()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: s.pt(8)) {
                Image(systemName: "magnifyingglass")
                    .font(s.icon(13, weight: .regular))
                    .foregroundStyle(palette.inkMuted)

                TextField(
                    "搜尋任意字根、詞綴、語意或單字...",
                    text: Binding(
                        get: { appState.morphemeGlobalSearch },
                        set: { appState.setMorphemeGlobalSearch($0) }
                    )
                )
                .textFieldStyle(.plain)
                .font(s.font(13))
                .foregroundStyle(palette.inkPrimary)

                if !appState.morphemeGlobalSearch.isEmpty {
                    Button {
                        appState.setMorphemeGlobalSearch("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(s.icon(13, weight: .regular))
                            .foregroundStyle(palette.inkMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, s.pt(12))
            .frame(minWidth: s.pt(180), idealWidth: s.pt(340), maxWidth: s.pt(340))
            .frame(height: s.pt(38))
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
        }
    }

    // MARK: - 3 Pillar Cards

    private var pillarCardsRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: s.pt(270)), spacing: s.pt(18))],
            spacing: s.pt(18)
        ) {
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
                        .font(s.font(20, weight: .bold))
                        .foregroundStyle(titleColor)
                    Spacer(minLength: s.pt(8))
                    Text(countText)
                        .font(s.font(13))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                }

                Text(description)
                    .font(s.font(13))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(s.pt(3))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, s.pt(12))

                Spacer(minLength: s.pt(16))

                VStack(alignment: .leading, spacing: s.pt(8)) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.bgSurfaceSoft)
                                .frame(height: s.pt(5))
                            Capsule()
                                .fill(barColor)
                                .frame(width: max(progress > 0 ? s.pt(8) : 0, geo.size.width * progress), height: s.pt(5))
                        }
                    }
                    .frame(height: s.pt(5))

                    Text(statsText)
                        .font(s.font(12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, s.pt(22))
            .padding(.vertical, s.pt(20))
            .frame(maxWidth: .infinity, minHeight: s.pt(204), maxHeight: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(14), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(14), style: .continuous))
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

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: s.pt(18)) {
                VStack(alignment: .leading, spacing: s.pt(4)) {
                    Text(heading)
                        .font(s.font(16, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .fixedSize()
                        .glossaTextSelection()

                    quizStripSubtitle(activeSession: activeSession)
                        .lineLimit(1)
                        .fixedSize()
                        .glossaTextSelection()
                }

                Spacer(minLength: s.pt(12))

                HStack(spacing: s.pt(10)) {
                    quizStripButtons(dueCount: dueCount, activeSession: activeSession)
                }
                .fixedSize()
            }

            VStack(alignment: .leading, spacing: s.pt(12)) {
                VStack(alignment: .leading, spacing: s.pt(4)) {
                    Text(heading)
                        .font(s.font(16, weight: .bold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()

                    quizStripSubtitle(activeSession: activeSession)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }

                WrappingFlowLayout(horizontalSpacing: s.pt(10), verticalSpacing: s.pt(8)) {
                    quizStripButtons(dueCount: dueCount, activeSession: activeSession)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s.pt(24))
        .padding(.vertical, s.pt(18))
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(14), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(14), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func quizStripSubtitle(activeSession: MorphemeQuizSessionRecord?) -> some View {
        if let session = activeSession {
            Text("已作答 \(session.answeredCount) 題皆已寫入詞素 FSRS · 保留至 \(session.expiryClockHHmm())\(session.isMidnightGrace() ? "（跨午夜 +1 小時保護）" : "")")
                .font(s.font(13))
                .foregroundStyle(palette.hlLearningInk)
        } else {
            Text("四選一選擇題，採獨立詞素 FSRS 排程（不影響每日單字測驗）。")
                .font(s.font(13))
                .foregroundStyle(palette.inkSecondary)
        }
    }

    @ViewBuilder
    private func quizStripButtons(dueCount: Int, activeSession: MorphemeQuizSessionRecord?) -> some View {
        if activeSession != nil {
            Button {
                _ = appState.resumeMorphemeQuiz(launchedFromMorphemeLibrary: true)
            } label: {
                Text("繼續未完成測驗 →")
                    .font(s.font(13, weight: .bold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(18))
                    .padding(.vertical, s.pt(9))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            }
            .buttonStyle(.plain)
            .pointingHandHover()
        }

        Button {
            appState.requestMorphemeQuiz(isDueReview: false, scopeKind: nil)
        } label: {
            Text("抽考高頻新詞素（10 題）")
                .font(s.font(13, weight: .medium))
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, s.pt(15))
                .padding(.vertical, s.pt(9))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderStrong, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandHover()

        quizStripDueReviewButton(dueCount: dueCount)
    }

    @ViewBuilder
    private func quizStripDueReviewButton(dueCount: Int) -> some View {
        let isDisabled = dueCount == 0
        let button = Button {
            appState.requestMorphemeQuiz(isDueReview: true, scopeKind: nil)
        } label: {
            Text(isDisabled ? "目前無到期詞素" : "開始到期複習（\(dueCount)）")
                .font(s.font(13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(isDisabled ? palette.inkMuted.opacity(0.65) : palette.accentInk)
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(9))
                .background(
                    isDisabled ? palette.bgSurfaceSoft : palette.accent,
                    in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                )
                .overlay {
                    if isDisabled {
                        RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                            .stroke(palette.borderHairline, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)

        if isDisabled {
            button
        } else {
            button.pointingHandHover()
        }
    }

    // MARK: - Continue Learning Section

    private var continueLearningSection: some View {
        VStack(alignment: .leading, spacing: s.pt(14)) {
            HStack(alignment: .firstTextBaseline) {
                Text("繼續學習")
                    .font(s.font(16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("最近瀏覽與進行中的詞素")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if hub.continueItems.isEmpty {
                HStack(spacing: s.pt(10)) {
                    Image(systemName: "sparkles")
                        .font(s.icon(14, weight: .regular))
                        .foregroundStyle(palette.inkMuted)
                    Text("點選上方「字根」「前綴」或「後綴」開始探索，最近學習的詞素會自動出現在這裡。")
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, s.pt(18))
                .padding(.vertical, s.pt(16))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: s.pt(220)), spacing: s.pt(14))],
                    spacing: s.pt(14)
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
                        .font(s.font(18, weight: .bold))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                    Spacer(minLength: s.pt(6))
                    Text(item.kind.labelZh)
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }

                Text(item.coreMeaningZh)
                    .font(s.font(13.5))
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.top, s.pt(10))

                Spacer(minLength: s.pt(10))

                Text(item.statusSubtitle)
                    .font(s.font(12, weight: item.kind == .root ? .bold : .regular))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, s.pt(16))
            .padding(.vertical, s.pt(14))
            .frame(maxWidth: .infinity, minHeight: s.pt(132), maxHeight: .infinity, alignment: .leading)
            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                    .stroke(palette.borderHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        }
        .buttonStyle(.plain)
        .pointingHandHover()
    }

    // MARK: - Global Search Results

    private var globalSearchResultsSection: some View {
        let results = appState.morphemeGlobalSearchSnapshot
        return VStack(alignment: .leading, spacing: s.pt(20)) {
            HStack {
                Text("搜尋結果：「\(results.query)」")
                    .font(s.font(16, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("共 \(results.totalCount) 個符合的詞素")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            if results.isEmpty {
                VStack(spacing: s.pt(8)) {
                    Image(systemName: "magnifyingglass")
                        .font(s.icon(24, weight: .light))
                        .foregroundStyle(palette.inkMuted)
                    Text("找不到符合「\(results.query)」的字根、前綴或後綴")
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, s.pt(48))
                .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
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
        VStack(alignment: .leading, spacing: s.pt(10)) {
            HStack(spacing: s.pt(8)) {
                Text(title)
                    .font(s.font(15, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)
                Text("\(hits.count) 筆")
                    .font(s.font(12.5))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: s.pt(180)), spacing: s.pt(12))],
                spacing: s.pt(12)
            ) {
                ForEach(hits) { hit in
                    let titleText = hit.variantSummary.isEmpty ? hit.displayTitle : "\(hit.displayTitle)（\(hit.variantSummary)）"
                    let helpText = "\(titleText)\n\(hit.coreMeaningZh)\(MorphemeMeaningWithCountView.formattedCountText(hit.totalWordCount))"

                    Button {
                        appState.openMorphemeDetail(kind: hit.kind, morphemeId: hit.morphemeId, returnOrigin: .hub)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .center, spacing: s.pt(6)) {
                                Text(hit.displayTitle)
                                    .font(s.font(15, weight: .bold))
                                    .foregroundStyle(accentColor)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: s.pt(4))
                                Circle()
                                    .fill(morphemeFamiliarityDotColor(hit.familiarity))
                                    .frame(width: s.pt(7), height: s.pt(7))
                                    .fixedSize()
                                    .layoutPriority(1)
                            }

                            Spacer(minLength: s.pt(6))

                            MorphemeMeaningWithCountView(
                                meaningZh: hit.coreMeaningZh,
                                totalWordCount: hit.totalWordCount,
                                palette: palette
                            )

                            if let example = hit.matchedExampleLemma {
                                Text("例字：\(example)")
                                    .font(s.font(11))
                                    .foregroundStyle(palette.inkMuted)
                                    .lineLimit(1)
                                    .padding(.top, s.pt(3))
                            }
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
