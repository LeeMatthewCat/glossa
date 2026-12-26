import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-3-morpheme-library-quiz/morpheme-library-complete-flow.elyx#rootDetailPage

struct RootHomeOverviewView: View {
    @Bindable var appState: AppState
    @Environment(\.interfaceScale) private var uiScale
    let detail: WordRootDetailSnapshot

    private var palette: ThemePalette { appState.palette }
    private var summary: WordRootLibraryItem { detail.summary }
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        VStack(spacing: 0) {
            returnBar

            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: s.pt(16)) {
                        heroHeader

                        statCardsRow

                        if !detail.familyAllomorphs.isEmpty {
                            cognateVariantsStrip
                        }

                        progressActionCard

                        if summary.progressStatus == .inProgress {
                            resumePreviewCard
                            if let target = appState.rootLibraryHighlightedLemma,
                               !resumePreviewLemmas.contains(target) {
                                commonWordsPreviewCard
                            }
                        } else {
                            commonWordsPreviewCard
                        }

                        if !detail.uncommonWords.isEmpty {
                            uncommonWordsPreviewCard
                        }
                    }
                    .frame(maxWidth: s.pt(920), alignment: .leading)
                    .padding(.horizontal, s.pt(40))
                    .padding(.vertical, s.pt(22))
                    .frame(maxWidth: .infinity, alignment: .top)
                }
                .onAppear {
                    if let target = appState.rootLibraryHighlightedLemma {
                        scrollProxy.scrollTo(target, anchor: .center)
                    }
                }
                .onChange(of: appState.rootLibraryHighlightedLemma) { _, target in
                    if let target {
                        scrollProxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }

    // MARK: - Top Return Bar (#rootDetailPage)

    private var returnBar: some View {
        HStack(alignment: .center, spacing: s.pt(12)) {
            Button {
                appState.returnFromMorphemeDetail()
            } label: {
                Text(appState.morphemeDetailBackButtonLabel(for: .root))
                    .font(s.font(13, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .padding(.leading, appState.sidebarCollapsed ? s.pt(28) : 0)
            }
            .buttonStyle(.plain)
            .pointingHandHover()

            Spacer()

            Text(rootFSRSStatusLabel)
                .font(s.font(12))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, s.pt(32))
        .frame(height: s.pt(44))
        .background(palette.bgSurfaceSoft)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)
        }
    }

    private var rootFSRSStatusLabel: String {
        if let state = detail.morphemeFSRSState {
            return "詞素 FSRS：已排程 · \(state.scheduleSummaryZh())"
        }
        return "詞素 FSRS：尚未標記"
    }

    private var resumePreviewLemmas: Set<String> {
        guard !detail.commonWords.isEmpty else { return [] }
        let lastIdx = max(0, min(summary.viewedCommonCount - 1, detail.commonWords.count - 1))
        let endIdx = min(detail.commonWords.count, lastIdx + 3)
        return Set(detail.commonWords[lastIdx..<endIdx].map(\.lemma))
    }

    // MARK: - Hero Header

    private var heroHeader: some View {
        HStack(alignment: .top, spacing: s.pt(20)) {
            VStack(alignment: .leading, spacing: s.pt(8)) {
                WrappingFlowLayout(horizontalSpacing: s.pt(12), verticalSpacing: s.pt(6)) {
                    Text(summary.surfaceForm)
                        .font(s.customFont("Georgia", size: 34).weight(.bold))
                        .foregroundStyle(palette.inkPrimary)
                        .glossaTextSelection()

                    Text(summary.coreMeaningZh)
                        .font(s.font(19, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .glossaTextSelection()

                    let originChip = summary.originChipDisplayZh.isEmpty
                        ? summary.originDisplayZh
                        : summary.originChipDisplayZh
                    if !originChip.isEmpty {
                        Text(originChip)
                            .font(s.font(12, weight: .medium))
                            .foregroundStyle(palette.rootInk)
                            .padding(.horizontal, s.pt(12))
                            .padding(.vertical, s.pt(4))
                            .background(palette.rootBg, in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(palette.rootBorder, lineWidth: 1)
                            )
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4))
                    }
                }

                if !summary.explanationZh.isEmpty {
                    Text(summary.explanationZh)
                        .font(s.font(13.5))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(s.pt(4))
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: s.pt(5)) {
                Text("詞素熟悉度")
                    .font(s.font(11.5))
                    .foregroundStyle(palette.inkMuted)

                MorphemeFamiliaritySegmentedControl(
                    selected: detail.morphemeFSRSState?.familiarity,
                    palette: palette
                ) { tier in
                    appState.setMorphemeFamiliarity(
                        kind: .root,
                        morphemeId: summary.allomorphId,
                        familiarity: tier
                    )
                }
            }
            .fixedSize()
        }
    }

    // MARK: - 3-Column Equal-Width Stat Cards

    private var statCardsRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: s.pt(225)), spacing: s.pt(12))],
            spacing: s.pt(12)
        ) {
            // Card 1: Total words + dynamic common cutoff
            statCard(title: "收錄詞彙") {
                Text("\(summary.totalWordCount) 字")
                    .font(s.font(22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)
                    .glossaTextSelection()

                Text("常用字 \(summary.commonWordCount)（上限 \(WordRootLibraryPolicy.maxCommonWordCount)）· 較不常用 \(summary.uncommonWordCount)")
                    .font(s.font(12))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(2)
                    .glossaTextSelection()
            }

            // Card 2: In user vocab library
            statCard(title: "已在單字庫") {
                Text("\(summary.savedWordCount) 字")
                    .font(s.font(22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                    .glossaTextSelection()

                Text("不會 \(summary.unknownWordCount) · 不熟 \(summary.learningWordCount) · 已掌握 \(summary.masteredWordCount)")
                    .font(s.font(12))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(2)
                    .glossaTextSelection()
            }

            // Card 3: Reading & quiz unlock status (+ inline 進入測驗 → when unlocked)
            statCard(title: "閱讀與測驗狀態") {
                if summary.isQuizUnlocked {
                    HStack(alignment: .center, spacing: s.pt(8)) {
                        Text("已解鎖測驗")
                            .font(s.font(18, weight: .bold))
                            .foregroundStyle(palette.hlMasteredInk)
                            .lineLimit(1)
                            .glossaTextSelection(hitSlop: EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 4))

                        Spacer(minLength: s.pt(4))

                        Button {
                            appState.launchRootQuizFromLibrary(
                                allomorphId: summary.allomorphId,
                                scopeWordCount: summary.quizScopeWordCount
                            )
                        } label: {
                            Text("進入測驗 →")
                                .font(s.font(12, weight: .semibold))
                                .foregroundStyle(palette.accentInk)
                                .padding(.horizontal, s.pt(10))
                                .padding(.vertical, s.pt(5))
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(7), style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }

                    Text("已瀏覽 \(summary.viewedCount) / \(summary.totalWordCount) 字（常用字已完成）")
                        .font(s.font(12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                        .glossaTextSelection()
                } else if summary.progressStatus == .inProgress {
                    Text("\(summary.viewedCommonCount) / \(summary.commonWordCount) 常用字")
                        .font(s.font(19, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.hlLearningInk)
                        .glossaTextSelection()

                    Text("尚餘 \(summary.remainingCommonWordCount) 字即解鎖字根測驗")
                        .font(s.font(12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                        .glossaTextSelection()
                } else {
                    Text("尚未開始")
                        .font(s.font(19, weight: .bold))
                        .foregroundStyle(palette.inkMuted)
                        .glossaTextSelection()

                    Text("看完 \(summary.commonWordCount) 個常用字即解鎖字根測驗")
                        .font(s.font(12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                        .glossaTextSelection()
                }
            }
        }
    }

    private func statCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: s.pt(6)) {
            Text(title)
                .font(s.font(12, weight: .medium))
                .foregroundStyle(palette.inkMuted)
            content()
        }
        .padding(.horizontal, s.pt(16))
        .padding(.vertical, s.pt(14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Cognate Variants Strip

    private var cognateVariantsStrip: some View {
        WrappingFlowLayout(horizontalSpacing: s.pt(8), verticalSpacing: s.pt(6)) {
            Text("同源變體：")
                .font(s.font(12.5, weight: .medium))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, s.pt(4))

            ForEach(detail.familyAllomorphs) { variant in
                let isActive = variant.allomorphId == summary.allomorphId
                let sample = variant.sampleLemmas.first
                let title: String = {
                    if isActive {
                        return "\(variant.surfaceForm) (\(variant.activeWordCount))"
                    }
                    if let sample, !sample.isEmpty {
                        return "\(variant.surfaceForm) · \(sample) (\(variant.activeWordCount)) ↗"
                    }
                    return "\(variant.surfaceForm) (\(variant.activeWordCount)) ↗"
                }()

                Button {
                    if !isActive {
                        appState.selectRootAllomorph(variant.allomorphId, resetToHome: true)
                    }
                } label: {
                    Text(title)
                        .font(s.font(12.5, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? palette.rootActiveInk : palette.variantInk)
                        .padding(.horizontal, s.pt(11))
                        .padding(.vertical, s.pt(5))
                        .background(
                            isActive ? palette.rootActiveBg : palette.variantBg,
                            in: Capsule()
                        )
                        .overlay {
                            if !isActive {
                                Capsule()
                                    .stroke(palette.variantBorder, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Progress & Action Card

    static func progressSubtitle(summary: WordRootLibraryItem) -> String {
        if summary.isQuizUnlocked {
            return "往下瀏覽較不常用字會動態納入測驗範圍；也可直接展開字卡複習拆解。"
        }
        let startNext = summary.viewedCommonCount + 1
        return "看完第 \(startNext)–\(summary.commonWordCount) 個常用字後，常用字分界線與字根測驗即自動解鎖。"
    }

    private var progressActionCard: some View {
        let ratio: Double = {
            if summary.isQuizUnlocked {
                guard summary.totalWordCount > 0 else { return 1.0 }
                return min(1.0, Double(summary.viewedCount) / Double(summary.totalWordCount))
            }
            guard summary.commonWordCount > 0 else { return 0.0 }
            return min(1.0, Double(summary.viewedCommonCount) / Double(summary.commonWordCount))
        }()

        let progressTitle: String = {
            if summary.isQuizUnlocked {
                return "瀏覽進度：已完成全部 \(summary.commonWordCount) 個常用字（目前已看到第 \(summary.viewedCount) 字）"
            }
            return "常用字進度：已完成 \(summary.viewedCommonCount) / \(summary.commonWordCount)（\(summary.commonProgressPercent)%）"
        }()

        let progressSubtitle = Self.progressSubtitle(summary: summary)

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: s.pt(20)) {
                VStack(alignment: .leading, spacing: s.pt(8)) {
                    Text(progressTitle)
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .fixedSize()
                        .glossaTextSelection()

                    progressBarView(ratio: ratio)

                    Text(progressSubtitle)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .fixedSize()
                        .glossaTextSelection()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: s.pt(8)) {
                    progressActionButtons
                }
                .fixedSize()
            }

            VStack(alignment: .leading, spacing: s.pt(12)) {
                VStack(alignment: .leading, spacing: s.pt(8)) {
                    Text(progressTitle)
                        .font(s.font(14, weight: .semibold))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()

                    progressBarView(ratio: ratio)

                    Text(progressSubtitle)
                        .font(s.font(12.5))
                        .foregroundStyle(palette.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .glossaTextSelection()
                }

                WrappingFlowLayout(horizontalSpacing: s.pt(8), verticalSpacing: s.pt(8)) {
                    progressActionButtons
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, s.pt(18))
        .padding(.vertical, s.pt(16))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func progressBarView(ratio: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.bgSurfaceSoft)
                Capsule()
                    .fill(summary.isQuizUnlocked ? palette.accent : palette.hlLearningDot)
                    .frame(width: max(0, geo.size.width * ratio))
            }
        }
        .frame(height: s.pt(6))
    }

    @ViewBuilder
    private var progressActionButtons: some View {
        if summary.isQuizUnlocked {
            Button {
                appState.openRootCardBrowse(at: summary.lastViewedIndex)
            } label: {
                Text("進入字卡瀏覽 →")
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(8))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            Text("尚未解鎖測驗（剩 \(summary.remainingCommonWordCount) 字）")
                .font(s.font(12.5, weight: .medium))
                .foregroundStyle(palette.inkMuted)
                .padding(.horizontal, s.pt(12))
                .padding(.vertical, s.pt(8))
                .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                        .stroke(palette.borderHairline, lineWidth: 1)
                )

            Button {
                appState.resumeRootCardBrowse()
            } label: {
                Text(summary.viewedCount > 0 ? "從第 \(summary.nextResumeIndex + 1) 個繼續看 →" : "開始字卡瀏覽 →")
                    .font(s.font(13, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .padding(.horizontal, s.pt(14))
                    .padding(.vertical, s.pt(8))
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Resume Preview Card (#rootHomeResume)

    private var resumePreviewCard: some View {
        let lastIdx = max(0, min(summary.viewedCommonCount - 1, detail.commonWords.count - 1))
        let startIdx = max(0, lastIdx)
        let endIdx = min(detail.commonWords.count, startIdx + 3)
        let previewSlice = Array(detail.commonWords[startIdx..<endIdx])

        return VStack(alignment: .leading, spacing: s.pt(14)) {
            HStack {
                Text("續看預覽（上次停在第 \(summary.viewedCommonCount) 字）")
                    .font(s.font(14, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("點任一單字直接跳至該張字卡")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: s.pt(220)), spacing: s.pt(10))], spacing: s.pt(10)) {
                ForEach(previewSlice) { word in
                    let badge: (String, Bool)? = {
                        if word.rank == summary.viewedCommonCount { return ("上次看到此處", false) }
                        if word.rank == summary.viewedCommonCount + 1 { return ("下一張字卡", true) }
                        return ("待瀏覽", false)
                    }()
                    wordMiniCard(word: word, trailingBadge: badge)
                }
            }
        }
        .padding(s.pt(18))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Common Words Preview Card (#rootHomeOverview)

    private var commonWordsPreviewCard: some View {
        VStack(alignment: .leading, spacing: s.pt(14)) {
            HStack {
                Text("常用字總覽預覽（\(detail.commonWords.count) 字 · 依詞頻排序）")
                    .font(s.font(14, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("點任一單字直接跳至該張字卡")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: s.pt(220)), spacing: s.pt(10))], spacing: s.pt(10)) {
                ForEach(detail.commonWords) { word in
                    wordMiniCard(word: word, trailingBadge: nil)
                }
            }
        }
        .padding(s.pt(18))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var uncommonWordsPreviewCard: some View {
        VStack(alignment: .leading, spacing: s.pt(12)) {
            HStack {
                Text("較不常用字（\(detail.uncommonWords.count) 字）")
                    .font(s.font(13.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Text("往後瀏覽會動態加入字根測驗範圍")
                    .font(s.font(12))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: s.pt(220)), spacing: s.pt(10))], spacing: s.pt(10)) {
                ForEach(detail.uncommonWords) { word in
                    wordMiniCard(word: word, trailingBadge: nil)
                }
            }
        }
        .padding(s.pt(18))
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: s.pt(12), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(12), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private func wordMiniCard(
        word: WordRootLibraryWordItem,
        trailingBadge: (text: String, emphasized: Bool)?
    ) -> some View {
        let isHighlighted = (appState.rootLibraryHighlightedLemma == word.lemma)
        let effectiveBadge: (text: String, emphasized: Bool)? = {
            if isHighlighted, let badgeText = appState.rootLibraryHighlightBadge, !badgeText.isEmpty {
                return (badgeText, true)
            }
            return trailingBadge
        }()
        let formula = Self.morphemeFormula(for: word)
        let subline = formula.isEmpty ? word.zhBrief : "\(formula)  ·  \(word.zhBrief)"

        return VStack(alignment: .leading, spacing: s.pt(5)) {
            HStack(spacing: s.pt(6)) {
                Button {
                    appState.openRootCardBrowse(at: word.rank - 1)
                } label: {
                    HStack(spacing: s.pt(6)) {
                        Circle()
                            .fill(familiarityDotColor(for: word.vocabEntry))
                            .frame(width: s.pt(6), height: s.pt(6))

                        Text("#\(word.rank)")
                            .font(s.font(11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)

                        Text(word.lemma)
                            .font(s.font(14, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let badge = effectiveBadge {
                    Text(badge.text)
                        .font(s.font(11, weight: badge.emphasized ? .semibold : .regular))
                        .foregroundStyle(badge.emphasized ? palette.rootInk : palette.inkMuted)
                        .padding(.horizontal, badge.emphasized ? s.pt(7) : 0)
                        .padding(.vertical, badge.emphasized ? s.pt(2) : 0)
                        .background(
                            badge.emphasized ? palette.rootBg : Color.clear,
                            in: Capsule()
                        )
                        .fixedSize()
                } else if word.isCollectedInVocab {
                    Button {
                        appState.jumpFromRootLibraryToVocabDetail(lemma: word.lemma)
                    } label: {
                        Text("單字庫詳情 →")
                            .font(s.font(11, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, s.pt(7))
                            .padding(.vertical, s.pt(2))
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                } else {
                    Text("→")
                        .font(s.font(12))
                        .foregroundStyle(palette.inkMuted)
                }
            }

            Button {
                appState.openRootCardBrowse(at: word.rank - 1)
            } label: {
                Text(subline)
                    .font(s.font(12))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: s.pt(9), style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(9), style: .continuous)
                .stroke(
                    isHighlighted || (effectiveBadge?.emphasized == true) ? palette.rootBorder : palette.borderHairline,
                    lineWidth: isHighlighted ? 1.5 : 1
                )
        )
        .id(word.lemma)
    }

    private func familiarityDotColor(for entry: VocabEntry?) -> Color {
        guard let entry else { return palette.inkMuted.opacity(0.45) }
        return palette.vocabStatusDotColor(entryKind: entry.entryKind, familiarity: entry.familiarity)
    }

    static func morphemeFormula(for word: WordRootLibraryWordItem) -> String {
        guard let breakdown = word.breakdown else { return "" }
        if breakdown.isFreeRoot {
            return breakdown.primaryAllomorphSurfaceForm
        }
        return breakdown.segments.map(\.surface).joined(separator: " + ")
    }
}
