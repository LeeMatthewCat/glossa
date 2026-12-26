import SwiftUI
import ReadingCore

enum FallbackDefinitionCollapsePolicy {
    static let maxCollapsedRows = 3
    static let singleRowZhCharThreshold = 80
    static let multiRowZhCharThreshold = 55
    static let enCharThreshold = 110

    static func shouldShowEnglish(
        for definition: DictionaryDefinition,
        showEnglishDefinitions: Bool
    ) -> Bool {
        let en = definition.en.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !en.isEmpty else { return false }
        let zh = definition.zh.trimmingCharacters(in: .whitespacesAndNewlines)
        return showEnglishDefinitions || zh.isEmpty
    }

    static func shouldCollapse(
        definitions: [DictionaryDefinition],
        source: DictionarySource,
        showEnglishDefinitions: Bool = false
    ) -> Bool {
        guard source != .offlineReference, !definitions.isEmpty else { return false }
        if definitions.count > maxCollapsedRows { return true }

        let zhLimit = definitions.count == 1 ? 3 : 2
        let zhCharThreshold = definitions.count == 1 ? singleRowZhCharThreshold : multiRowZhCharThreshold
        for def in definitions {
            let zh = def.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            let zhLines = zh.isEmpty ? 0 : zh.split(separator: "\n", omittingEmptySubsequences: false).count
            if zh.count >= zhCharThreshold || zhLines > zhLimit {
                return true
            }
            if shouldShowEnglish(for: def, showEnglishDefinitions: showEnglishDefinitions) {
                let en = def.en.trimmingCharacters(in: .whitespacesAndNewlines)
                let enLines = en.isEmpty ? 0 : en.split(separator: "\n", omittingEmptySubsequences: false).count
                if en.count >= enCharThreshold || enLines > 2 {
                    return true
                }
            }
        }
        return false
    }

    static func visibleDefinitions(
        from definitions: [DictionaryDefinition],
        source: DictionarySource,
        isExpanded: Bool,
        showEnglishDefinitions: Bool = false
    ) -> [DictionaryDefinition] {
        guard !isExpanded, shouldCollapse(
            definitions: definitions,
            source: source,
            showEnglishDefinitions: showEnglishDefinitions
        ) else {
            return definitions
        }
        return Array(definitions.prefix(maxCollapsedRows))
    }

    static func zhLineLimit(
        definitionCount: Int,
        isExpanded: Bool,
        isCollapsible: Bool
    ) -> Int? {
        guard !isExpanded, isCollapsible else { return nil }
        return definitionCount == 1 ? 3 : 2
    }

    static func enLineLimit(
        isExpanded: Bool,
        isCollapsible: Bool
    ) -> Int? {
        guard !isExpanded, isCollapsible else { return nil }
        return 2
    }
}

struct CollapsibleDefinitionsView: View {
    let definitions: [DictionaryDefinition]
    let source: DictionarySource
    let showEnglishDefinitions: Bool
    let zhFontSize: CGFloat
    let zhFontWeight: Font.Weight
    let rowSpacing: CGFloat
    let palette: ThemePalette

    @State private var isExpanded: Bool
    @Environment(\.interfaceScale) private var uiScale
    private var s: InterfaceScaler { InterfaceScaler(uiScale) }

    init(
        definitions: [DictionaryDefinition],
        source: DictionarySource,
        showEnglishDefinitions: Bool = false,
        zhFontSize: CGFloat,
        zhFontWeight: Font.Weight,
        rowSpacing: CGFloat,
        palette: ThemePalette,
        initialExpanded: Bool = false
    ) {
        self.definitions = definitions
        self.source = source
        self.showEnglishDefinitions = showEnglishDefinitions
        self.zhFontSize = zhFontSize
        self.zhFontWeight = zhFontWeight
        self.rowSpacing = rowSpacing
        self.palette = palette
        self._isExpanded = State(initialValue: initialExpanded)
    }

    private var isCollapsible: Bool {
        FallbackDefinitionCollapsePolicy.shouldCollapse(
            definitions: definitions,
            source: source,
            showEnglishDefinitions: showEnglishDefinitions
        )
    }

    private var displayedDefinitions: [DictionaryDefinition] {
        FallbackDefinitionCollapsePolicy.visibleDefinitions(
            from: definitions,
            source: source,
            isExpanded: isExpanded,
            showEnglishDefinitions: showEnglishDefinitions
        )
    }

    var body: some View {
        let zhLimit = FallbackDefinitionCollapsePolicy.zhLineLimit(
            definitionCount: displayedDefinitions.count,
            isExpanded: isExpanded,
            isCollapsible: isCollapsible
        )
        let enLimit = FallbackDefinitionCollapsePolicy.enLineLimit(
            isExpanded: isExpanded,
            isCollapsible: isCollapsible
        )

        VStack(alignment: .leading, spacing: s.pt(rowSpacing)) {
            ForEach(Array(displayedDefinitions.enumerated()), id: \.offset) { _, def in
                HStack(alignment: .firstTextBaseline, spacing: s.pt(8)) {
                    if !def.pos.isEmpty {
                        Text(def.pos)
                            .font(s.font(12.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .frame(minWidth: s.pt(24), alignment: .leading)
                            .textSelection(.enabled)
                    }

                    VStack(alignment: .leading, spacing: s.pt(2)) {
                        if !def.zh.isEmpty {
                            Text(def.zh)
                                .font(s.font(zhFontSize, weight: zhFontWeight))
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(zhLimit)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        if FallbackDefinitionCollapsePolicy.shouldShowEnglish(
                            for: def,
                            showEnglishDefinitions: showEnglishDefinitions
                        ) {
                            Text(def.en)
                                .font(s.font(13))
                                .foregroundStyle(palette.inkMuted)
                                .lineLimit(enLimit)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            if isCollapsible {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: s.pt(4)) {
                        Text(isExpanded ? "收合" : "展開完整釋義")
                            .font(s.font(12, weight: .medium))
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(s.icon(10, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.vertical, s.pt(2))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
