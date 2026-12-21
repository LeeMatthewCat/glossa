import SwiftUI
import ReadingCore

// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeOverview
// @elyx .scratch/phase6-2-root-library-quiz/root-library-browse-variants.elyx#rootHomeResume

struct RootHomeOverviewView: View {
    @Bindable var appState: AppState
    let detail: WordRootDetailSnapshot

    private var palette: ThemePalette { appState.palette }
    private var summary: WordRootLibraryItem { detail.summary }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if summary.progressStatus == .inProgress {
                        resumeBanner
                    }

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
                .frame(maxWidth: 960, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.vertical, 26)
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

    private var resumePreviewLemmas: Set<String> {
        guard !detail.commonWords.isEmpty else { return [] }
        let lastIdx = max(0, min(summary.viewedCommonCount - 1, detail.commonWords.count - 1))
        let endIdx = min(detail.commonWords.count, lastIdx + 3)
        return Set(detail.commonWords[lastIdx..<endIdx].map(\.lemma))
    }

    // MARK: - Top Resume Banner (#rootHomeResume)

    private var resumeBanner: some View {
        let lastWord = detail.words.indices.contains(max(0, summary.viewedCommonCount - 1))
            ? detail.words[max(0, summary.viewedCommonCount - 1)].lemma
            : nil
        let wordSuffix = lastWord.map { "（\($0)）" } ?? ""
        let nextRank = summary.nextResumeIndex + 1

        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("上次已看到第 \(summary.viewedCommonCount) / \(summary.commonWordCount) 個常用字\(wordSuffix)")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(palette.inkPrimary)

                Text("再看最後 \(summary.remainingCommonWordCount) 個常用字即可解鎖 \(summary.surfaceForm) 的字根測驗")
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkSecondary)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button {
                    appState.openRootCardBrowse(at: 0)
                } label: {
                    Text("從頭複習")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.borderStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    appState.resumeRootCardBrowse()
                } label: {
                    Text("從第 \(nextRank) 個繼續看 →")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accentInk)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.rootBorder, lineWidth: 1)
        )
    }

    // MARK: - Hero Header

    private var heroHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(summary.surfaceForm)
                    .font(.custom("Georgia", size: 34).weight(.bold))
                    .foregroundStyle(palette.inkPrimary)

                Text(summary.coreMeaningZh)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(palette.accent)

                Spacer(minLength: 12)

                let originChip = summary.originChipDisplayZh.isEmpty
                    ? summary.originDisplayZh
                    : summary.originChipDisplayZh
                if !originChip.isEmpty {
                    Text(originChip)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.rootInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(palette.rootBg, in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(palette.rootBorder, lineWidth: 1)
                        )
                }
            }

            if !summary.explanationZh.isEmpty {
                Text(summary.explanationZh)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.inkSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 3-Column Equal-Width Stat Cards

    private var statCardsRow: some View {
        HStack(spacing: 12) {
            // Card 1: Total words + dynamic common cutoff
            statCard(title: "收錄詞彙") {
                Text("\(summary.totalWordCount) 字")
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkPrimary)

                Text("常用字 \(summary.commonWordCount)（上限 \(WordRootLibraryPolicy.maxCommonWordCount)）· 較不常用 \(summary.uncommonWordCount)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(2)
            }

            // Card 2: In user vocab library
            statCard(title: "已在單字庫") {
                Text("\(summary.savedWordCount) 字")
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)

                Text("不會 \(summary.unknownWordCount) · 不熟 \(summary.learningWordCount) · 已掌握 \(summary.masteredWordCount)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(2)
            }

            // Card 3: Reading & quiz unlock status (+ inline 進入測驗 → when unlocked)
            statCard(title: "閱讀與測驗狀態") {
                if summary.isQuizUnlocked {
                    HStack(alignment: .center, spacing: 8) {
                        Text("已解鎖測驗")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(palette.hlMasteredInk)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Button {
                            appState.launchRootQuizFromLibrary(
                                allomorphId: summary.allomorphId,
                                scopeWordCount: summary.quizScopeWordCount
                            )
                        } label: {
                            Text("進入測驗 →")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.accentInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }

                    Text("已瀏覽 \(summary.viewedCount) / \(summary.totalWordCount) 字（常用字已完成）")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                } else if summary.progressStatus == .inProgress {
                    Text("\(summary.viewedCommonCount) / \(summary.commonWordCount) 常用字")
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.hlLearningInk)

                    Text("尚餘 \(summary.remainingCommonWordCount) 字即解鎖字根測驗")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                } else {
                    Text("尚未開始")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.inkMuted)

                    Text("看完 \(summary.commonWordCount) 個常用字即解鎖字根測驗")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(2)
                }
            }
        }
    }

    private func statCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.inkMuted)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Cognate Variants Strip

    private var cognateVariantsStrip: some View {
        WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 6) {
            Text("同源變體：")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.inkMuted)
                .padding(.vertical, 4)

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
                        .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? palette.rootActiveInk : palette.variantInk)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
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

        let progressSubtitle: String = {
            if summary.isQuizUnlocked {
                return "往下瀏覽較不常用字會動態納入測驗範圍；也可直接展開單字卡複習拆解。"
            }
            let startNext = summary.viewedCommonCount + 1
            return "看完第 \(startNext)–\(summary.commonWordCount) 個常用字後，常用字分界線與「開始字根測驗」按鈕即自動解鎖。"
        }()

        return HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(progressTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.bgSurfaceSoft)
                        Capsule()
                            .fill(summary.isQuizUnlocked ? palette.accent : palette.hlLearningDot)
                            .frame(width: max(0, geo.size.width * ratio))
                    }
                }
                .frame(height: 6)

                Text(progressSubtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                if summary.isQuizUnlocked {
                    Button {
                        appState.launchRootQuizFromLibrary(
                            allomorphId: summary.allomorphId,
                            scopeWordCount: summary.quizScopeWordCount
                        )
                    } label: {
                        Text("開始字根測驗（\(summary.quizScopeWordCount) 字）")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.openRootCardBrowse(at: summary.lastViewedIndex)
                    } label: {
                        Text("進入單字卡瀏覽 →")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("尚未解鎖測驗（剩 \(summary.remainingCommonWordCount) 字）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.inkMuted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(palette.borderHairline, lineWidth: 1)
                        )

                    Button {
                        appState.resumeRootCardBrowse()
                    } label: {
                        Text(summary.viewedCount > 0 ? "從第 \(summary.nextResumeIndex + 1) 個繼續看 →" : "開始單字卡瀏覽 →")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Resume Preview Card (#rootHomeResume)

    private var resumePreviewCard: some View {
        let lastIdx = max(0, min(summary.viewedCommonCount - 1, detail.commonWords.count - 1))
        let startIdx = max(0, lastIdx)
        let endIdx = min(detail.commonWords.count, startIdx + 3)
        let previewSlice = Array(detail.commonWords[startIdx..<endIdx])

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("續看預覽（上次停在第 \(summary.viewedCommonCount) 字）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("點任一單字直接跳至該張字卡")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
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
        .padding(18)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Common Words Preview Card (#rootHomeOverview)

    private var commonWordsPreviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("常用字總覽預覽（\(detail.commonWords.count) 字 · 依詞頻排序）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Text("點任一單字直接跳至該張字卡")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                ForEach(detail.commonWords) { word in
                    wordMiniCard(word: word, trailingBadge: nil)
                }
            }
        }
        .padding(18)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
    }

    private var uncommonWordsPreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("較不常用字（\(detail.uncommonWords.count) 字）")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Text("往後瀏覽會動態加入字根測驗範圍")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkMuted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                ForEach(detail.uncommonWords) { word in
                    wordMiniCard(word: word, trailingBadge: nil)
                }
            }
        }
        .padding(18)
        .background(palette.bgSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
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

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Button {
                    appState.openRootCardBrowse(at: word.rank - 1)
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(familiarityDotColor(for: word.vocabEntry))
                            .frame(width: 6, height: 6)

                        Text("#\(word.rank)")
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkMuted)

                        Text(word.lemma)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let badge = effectiveBadge {
                    Text(badge.text)
                        .font(.system(size: 11, weight: badge.emphasized ? .semibold : .regular))
                        .foregroundStyle(badge.emphasized ? palette.rootInk : palette.inkMuted)
                        .padding(.horizontal, badge.emphasized ? 7 : 0)
                        .padding(.vertical, badge.emphasized ? 2 : 0)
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
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                } else {
                    Text("→")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.inkMuted)
                }
            }

            Button {
                appState.openRootCardBrowse(at: word.rank - 1)
            } label: {
                Text(subline)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.bgSurfaceSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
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
