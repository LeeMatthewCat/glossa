import SwiftUI
import ReadingCore

// @elyx .scratch/phase7-4-ai-polish/phase7-4-contextual-sense-and-phrase.elyx#stateLoading
// @elyx .scratch/phase7-4-ai-polish/phase7-4-contextual-sense-and-phrase.elyx#stateExactMatch
// @elyx .scratch/phase7-4-ai-polish/phase7-4-contextual-sense-and-phrase.elyx#statePartialNuance
// @elyx .scratch/phase7-4-ai-polish/phase7-4-contextual-sense-and-phrase.elyx#stateNewSense
// @elyx .scratch/phase7-4-ai-polish/phase7-4-contextual-sense-and-phrase.elyx#statePhraseFallback
// @elyx .scratch/phase7-4-ai-polish/phase7-4-contextual-sense-and-phrase.elyx#stateOffline

enum LookupDefinitionRowStyle: Equatable, Sendable {
    case standard
    case whiteBoxExact
    case whiteBoxPartialNuance
    case whiteBoxNewSense

    var isWhiteBox: Bool {
        self != .standard
    }
}

struct LookupDefinitionRow: Identifiable, Equatable, Sendable {
    let id: String
    let originalDefinitionIndex: Int?
    let style: LookupDefinitionRowStyle
    let pos: String
    let zh: String
    let en: String
    let nuanceZh: String?
    let fallbackPhrase: ContextualFallbackPhrase?

    var isWhiteBox: Bool { style.isWhiteBox }
}

struct LookupContextualPresentation: Equatable, Sendable {
    let showLoadingRow: Bool
    let allRows: [LookupDefinitionRow]
    let visibleRows: [LookupDefinitionRow]
    let hiddenCount: Int
    let isCollapsible: Bool
    let showFallbackPhrasePill: Bool
    let retryButtonVisible: Bool
    let expandButtonTitle: String
}

enum LookupContextualPresentationPlanner {
    static let maxCollapsedRows = 3

    static func plan(
        definitions: [DictionaryDefinition],
        source: DictionarySource,
        contextualSense: ContextualWordSense?,
        isLoading: Bool,
        isExpanded: Bool,
        selectionMode: ReadingTapMode,
        hasTopPhraseSwitch: Bool,
        canRetry: Bool,
        showEnglishDefinitions: Bool = false,
        maxCollapsedRows: Int = LookupContextualPresentationPlanner.maxCollapsedRows
    ) -> LookupContextualPresentation {
        let showFallbackPhrasePill = !isLoading
            && selectionMode == .word
            && !hasTopPhraseSwitch
            && (contextualSense?.fallbackPhrase != nil)
        let activeFallback = showFallbackPhrasePill ? contextualSense?.fallbackPhrase : nil

        var allRows: [LookupDefinitionRow] = []

        if !isLoading, let sense = contextualSense {
            let trimmedSense = sense.senseZh.trimmingCharacters(in: .whitespacesAndNewlines)

            switch sense.matchKind {
            case .exactMatch:
                if let idx = sense.matchedDefinitionIndex, definitions.indices.contains(idx) {
                    let matched = definitions[idx]
                    let pos = matched.pos.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? sense.pos
                        : matched.pos
                    let zh = matched.zh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? trimmedSense
                        : matched.zh
                    allRows.append(LookupDefinitionRow(
                        id: "def-\(idx)",
                        originalDefinitionIndex: idx,
                        style: .whiteBoxExact,
                        pos: pos,
                        zh: zh,
                        en: matched.en,
                        nuanceZh: nil,
                        fallbackPhrase: activeFallback
                    ))
                    appendStandardDefinitions(definitions, excludingIndex: idx, into: &allRows)
                } else {
                    appendNewSenseAndAllDefinitions(
                        sense: sense,
                        trimmedSense: trimmedSense,
                        fallbackPhrase: activeFallback,
                        definitions: definitions,
                        into: &allRows
                    )
                }

            case .partialNuance:
                if let idx = sense.matchedDefinitionIndex, definitions.indices.contains(idx) {
                    let matched = definitions[idx]
                    let pos = matched.pos.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? sense.pos
                        : matched.pos
                    let baseZh = matched.zh.trimmingCharacters(in: .whitespacesAndNewlines)
                    let useNuance = !trimmedSense.isEmpty && trimmedSense != baseZh
                    allRows.append(LookupDefinitionRow(
                        id: "def-\(idx)",
                        originalDefinitionIndex: idx,
                        style: useNuance ? .whiteBoxPartialNuance : .whiteBoxExact,
                        pos: pos,
                        zh: baseZh.isEmpty ? trimmedSense : matched.zh,
                        en: matched.en,
                        nuanceZh: useNuance ? trimmedSense : nil,
                        fallbackPhrase: activeFallback
                    ))
                    appendStandardDefinitions(definitions, excludingIndex: idx, into: &allRows)
                } else {
                    appendNewSenseAndAllDefinitions(
                        sense: sense,
                        trimmedSense: trimmedSense,
                        fallbackPhrase: activeFallback,
                        definitions: definitions,
                        into: &allRows
                    )
                }

            case .newSense:
                appendNewSenseAndAllDefinitions(
                    sense: sense,
                    trimmedSense: trimmedSense,
                    fallbackPhrase: activeFallback,
                    definitions: definitions,
                    into: &allRows
                )
            }
        } else {
            appendStandardDefinitions(definitions, excludingIndex: nil, into: &allRows)
        }

        // Fold AFTER promotion/insertion so a matched definition originally beyond row 3 stays at index 0.
        let rowCountOverflow = allRows.count > maxCollapsedRows
        let fallbackLongText = source != .offlineReference
            && FallbackDefinitionCollapsePolicy.shouldCollapse(
                definitions: definitions,
                source: source,
                showEnglishDefinitions: showEnglishDefinitions
            )
        let isCollapsible = rowCountOverflow || fallbackLongText
        let visibleRows = (!isExpanded && rowCountOverflow)
            ? Array(allRows.prefix(maxCollapsedRows))
            : allRows
        let hiddenCount = max(0, allRows.count - visibleRows.count)

        let expandButtonTitle: String
        if isExpanded {
            expandButtonTitle = "收合"
        } else if hiddenCount > 0 {
            expandButtonTitle = "展開更多釋義（+\(hiddenCount)）"
        } else {
            expandButtonTitle = "展開完整釋義"
        }

        let retryButtonVisible = !isLoading && canRetry && (allRows.first?.isWhiteBox == true)

        return LookupContextualPresentation(
            showLoadingRow: isLoading,
            allRows: allRows,
            visibleRows: visibleRows,
            hiddenCount: hiddenCount,
            isCollapsible: isCollapsible,
            showFallbackPhrasePill: showFallbackPhrasePill,
            retryButtonVisible: retryButtonVisible,
            expandButtonTitle: expandButtonTitle
        )
    }

    private static func appendStandardDefinitions(
        _ definitions: [DictionaryDefinition],
        excludingIndex: Int?,
        into rows: inout [LookupDefinitionRow]
    ) {
        for (idx, def) in definitions.enumerated() where idx != excludingIndex {
            rows.append(LookupDefinitionRow(
                id: "def-\(idx)",
                originalDefinitionIndex: idx,
                style: .standard,
                pos: def.pos,
                zh: def.zh,
                en: def.en,
                nuanceZh: nil,
                fallbackPhrase: nil
            ))
        }
    }

    private static func appendNewSenseAndAllDefinitions(
        sense: ContextualWordSense,
        trimmedSense: String,
        fallbackPhrase: ContextualFallbackPhrase?,
        definitions: [DictionaryDefinition],
        into rows: inout [LookupDefinitionRow]
    ) {
        if !trimmedSense.isEmpty {
            rows.append(LookupDefinitionRow(
                id: "contextual-new-\(sense.id)",
                originalDefinitionIndex: nil,
                style: .whiteBoxNewSense,
                pos: sense.pos,
                zh: trimmedSense,
                en: "",
                nuanceZh: nil,
                fallbackPhrase: fallbackPhrase
            ))
        }
        appendStandardDefinitions(definitions, excludingIndex: nil, into: &rows)
    }
}

// MARK: - Unified Lookup Definitions & Contextual White-Box View (#177)

struct LookupUnifiedDefinitionsView: View {
    let definitions: [DictionaryDefinition]
    let source: DictionarySource
    let contextualSense: ContextualWordSense?
    let isLoading: Bool
    let selectionMode: ReadingTapMode
    let hasTopPhraseSwitch: Bool
    let canRetry: Bool
    let showEnglishDefinitions: Bool
    let resetKey: String
    let palette: ThemePalette
    var onRetryContextualSense: (() -> Void)? = nil
    var onSelectFallbackPhrase: ((ContextualFallbackPhrase) -> Void)? = nil

    @State private var isExpanded: Bool = false
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    private var presentation: LookupContextualPresentation {
        LookupContextualPresentationPlanner.plan(
            definitions: definitions,
            source: source,
            contextualSense: contextualSense,
            isLoading: isLoading,
            isExpanded: isExpanded,
            selectionMode: selectionMode,
            hasTopPhraseSwitch: hasTopPhraseSwitch,
            canRetry: canRetry,
            showEnglishDefinitions: showEnglishDefinitions
        )
    }

    private var posColor: Color {
        selectionMode == .phrase ? palette.phraseInk : palette.accent
    }

    var body: some View {
        let state = presentation
        let zhLineLimit: Int? = (!isExpanded && state.isCollapsible && source != .offlineReference)
            ? (state.visibleRows.count == 1 ? 3 : 2)
            : nil
        let enLineLimit: Int? = (!isExpanded && state.isCollapsible && source != .offlineReference) ? 2 : nil

        VStack(alignment: .leading, spacing: s.pt(6)) {
            if state.showLoadingRow {
                loadingRow
                    .transition(.opacity)
            }

            ForEach(state.visibleRows) { row in
                if row.isWhiteBox {
                    whiteBoxRow(
                        row,
                        showRetryButton: state.retryButtonVisible,
                        enLineLimit: enLineLimit
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.99, anchor: .top)))
                } else {
                    standardRow(
                        row,
                        zhLineLimit: zhLineLimit,
                        enLineLimit: enLineLimit
                    )
                }
            }

            if state.isCollapsible {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: s.pt(4)) {
                        Text(state.expandButtonTitle)
                            .font(s.font(11.5, weight: .medium))
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(s.icon(9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkMuted)
                    .padding(.horizontal, s.pt(12))
                    .padding(.top, s.pt(2))
                }
                .buttonStyle(.plain)
                .pointingHandHover()
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.86), value: contextualSense)
        .animation(.easeInOut(duration: 0.18), value: isLoading)
        .onChange(of: resetKey) { _, _ in
            isExpanded = false
        }
    }

    private var loadingRow: some View {
        HStack(alignment: .center, spacing: s.pt(10)) {
            ProgressView()
                .controlSize(.mini)
                .frame(width: s.pt(22), height: s.pt(18), alignment: .center)
            Text("語意判斷中…")
                .font(s.font(12, weight: .regular))
                .foregroundStyle(palette.inkMuted)
        }
        .padding(.horizontal, s.pt(12))
        .padding(.top, s.pt(2))
        .padding(.bottom, s.pt(4))
    }

    private func whiteBoxRow(
        _ row: LookupDefinitionRow,
        showRetryButton: Bool,
        enLineLimit: Int?
    ) -> some View {
        let shouldShowEnglish = FallbackDefinitionCollapsePolicy.shouldShowEnglish(
            for: DictionaryDefinition(pos: row.pos, zh: row.zh, en: row.en),
            showEnglishDefinitions: showEnglishDefinitions
        )

        return VStack(alignment: .leading, spacing: s.pt(7)) {
            HStack(alignment: .center, spacing: s.pt(10)) {
                HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
                    Text(row.pos)
                        .font(s.font(12.5, weight: .bold))
                        .foregroundStyle(posColor)
                        .frame(width: s.pt(22), alignment: .center)

                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        if !row.zh.isEmpty {
                            Text(row.zh)
                                .font(s.font(14, weight: .medium))
                                .foregroundStyle(palette.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if shouldShowEnglish {
                            Text(row.en)
                                .font(s.font(13))
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(enLineLimit)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showRetryButton, let onRetryContextualSense {
                    ContextualSenseRetryButton(
                        palette: palette,
                        action: onRetryContextualSense
                    )
                }
            }

            if row.style == .whiteBoxPartialNuance, let nuanceZh = row.nuanceZh {
                Rectangle()
                    .fill(palette.borderHairline.opacity(0.65))
                    .frame(height: 1)

                HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
                    Text("意")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .frame(width: s.pt(22), height: s.pt(20), alignment: .center)
                        .background(
                            palette.accentSoft,
                            in: RoundedRectangle(cornerRadius: s.pt(5), style: .continuous)
                        )

                    Text(nuanceZh)
                        .font(s.font(13.5, weight: .medium))
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let fallback = row.fallbackPhrase, let onSelectFallbackPhrase {
                Button {
                    onSelectFallbackPhrase(fallback)
                } label: {
                    Text("片語：\(fallback.displayForm) →")
                        .font(s.font(11.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, s.pt(10))
                        .padding(.vertical, s.pt(4))
                        .background(palette.accentSoft, in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(palette.accent.opacity(0.32), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandHover()
                .padding(.leading, s.pt(32))
                .padding(.top, s.pt(1))
                .help("切換至片語「\(fallback.displayForm)」查詞")
            }
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            palette.bgSurface,
            in: RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.pt(8), style: .continuous)
                .stroke(palette.borderHairline, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: s.pt(4), x: 0, y: s.pt(1))
    }

    private func standardRow(
        _ row: LookupDefinitionRow,
        zhLineLimit: Int?,
        enLineLimit: Int?
    ) -> some View {
        let shouldShowEnglish = FallbackDefinitionCollapsePolicy.shouldShowEnglish(
            for: DictionaryDefinition(pos: row.pos, zh: row.zh, en: row.en),
            showEnglishDefinitions: showEnglishDefinitions
        )

        return HStack(alignment: .firstTextBaseline, spacing: s.pt(10)) {
            Text(row.pos)
                .font(s.font(12.5, weight: .bold))
                .foregroundStyle(posColor)
                .frame(width: s.pt(22), alignment: .center)

            VStack(alignment: .leading, spacing: s.pt(2)) {
                if !row.zh.isEmpty {
                    Text(row.zh)
                        .font(s.font(13.5, weight: .regular))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(zhLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if shouldShowEnglish {
                    Text(row.en)
                        .font(s.font(13))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(enLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, s.pt(12))
        .padding(.vertical, s.pt(4))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ContextualSenseRetryButton: View {
    let palette: ThemePalette
    let action: () -> Void

    @State private var isHovered: Bool = false
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .font(s.icon(12.5, weight: .medium))
                .foregroundStyle(isHovered ? palette.accent : palette.inkMuted)
                .frame(width: s.pt(24), height: s.pt(24))
                .background(
                    isHovered ? palette.bgHover : Color.clear,
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointingHandHover()
        .help("換個文字模型重試")
    }
}
